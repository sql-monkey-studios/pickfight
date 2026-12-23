extends Node

# Sends the game's state to a recorded dev call (#1411). Ported from match3's
# CallLink (#349). A tester types a call code in the Feedback box's "Dev call"
# section (that is the consent); while joined, game events (join, scene,
# round_start, ...) are batched and POSTed to the hive hub at
# /calls/game/<CODE>, where they land as [game] lines beside the call notes.
# Wire contract: claude-hive docs/hub/call-recorder.md, "Game state".
#
# The rules (codes, batching, answers, back-off) are pure statics. The node adds
# the queue, the 5 s timer and one HTTPRequest, which never blocks the game.
# Its transport seam is `_send` (out) and `_deliver` (in), and `hub_url` points
# the scenarios at a local stub ("" sends nothing at all). It depends on no
# autoload, so tools/call_probe can load it by itself. Nothing here is saved.
# No `class_name`: consumers preload this by path.

# One batch's status line after an answer, or a change of joined / confirmed.
signal status_changed(text: String)
signal state_changed()
# One line per answered batch: its first event kind, the HTTP status, the action
# decide() chose and the hub's `accepted` count (-1 if unreadable). Never the code.
signal batch_answered(first_kind: String, status: int, action: String, accepted: int)

const HUB_URL: String = "https://hive-hub.fly.dev"
const GAME: String = "pickfight"
# The hub's code alphabet: no 0, 1, O, I or L.
const CODE_ALPHABET: String = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"
const CODE_LENGTH: int = 6
const NAME_MAX: int = 40
const DEFAULT_NAME: String = "player"
const MAX_BATCH_EVENTS: int = 50
# The hub refuses a body over 16 KB; stay clear of the edge.
const MAX_BODY_BYTES: int = 15000
const MAX_QUEUE: int = 200
# The hub drops an event more than 10 minutes behind sentAt; drop ours at 9.
const MAX_AGE_MS: int = 9 * 60 * 1000
const SEND_INTERVAL_S: float = 5.0
const LIVENESS_MS: int = 30000
const BACKOFF_SECONDS: Array = [5, 10, 20, 40, 60]
const DEFAULT_RETRY_AFTER_S: int = 10
const MAX_RETRY_AFTER_S: int = 3600
const REQUEST_TIMEOUT_S: float = 15.0

## Status lines, as translation keys: whoever shows one translates it.
const TEXT_JOINING: String = "DEVCALL_JOINING"
const TEXT_NOT_FOUND: String = "DEVCALL_NOT_FOUND"
const TEXT_ENDED: String = "DEVCALL_ENDED"
const TEXT_FULL: String = "DEVCALL_FULL"
const TEXT_REFUSED: String = "DEVCALL_REFUSED"

# Test hook: when >= 0 it is the clock (epoch ms) instead of the system time.
var now_ms_override: int = -1
var hub_url: String = HUB_URL

var _joined: bool = false
var _confirmed: bool = false
var _code: String = ""
var _name: String = DEFAULT_NAME
var _version: String = ""
var _session: int = 0              # bumped on every join and leave; stale answers are dropped
var _next_id: int = 0
var _queue: Array = []             # [{id, at, kind, state}], oldest first
var _in_flight: Array = []         # the events of the batch awaiting an answer
var _in_flight_active: bool = false
var _in_flight_session: int = 0
var _in_flight_is_join: bool = false
var _wait_until_ms: int = 0        # no send before this (429 wait or back-off)
var _backoff_step: int = 0
var _last_send_ms: int = 0
var _request: HTTPRequest = null
var _timer: Timer = null
var _oneshots: int = 0             # leave batches still going out


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # a paused match is still on the call
	add_to_group("telemetry_sender") # the quit path waits for the leave batch
	_request = HTTPRequest.new()
	_request.timeout = REQUEST_TIMEOUT_S
	add_child(_request)
	_request.request_completed.connect(_deliver)
	_timer = Timer.new()
	_timer.wait_time = SEND_INTERVAL_S
	_timer.one_shot = false
	_timer.autostart = true
	add_child(_timer)
	_timer.timeout.connect(tick)


# --- Pure rules ---------------------------------------------------------------

# The code upper-cased and trimmed, or "" when it is not 6 characters of the alphabet.
static func normalize_code(raw: String) -> String:
	var code: String = raw.strip_edges().to_upper()
	if code.length() != CODE_LENGTH:
		return ""
	for i in range(code.length()):
		if not CODE_ALPHABET.contains(code[i]):
			return ""
	return code


static func clean_name(raw: String) -> String:
	var n: String = raw.strip_edges().left(NAME_MAX).strip_edges()
	return DEFAULT_NAME if n.is_empty() else n


# Drops events older than 9 minutes, then keeps only the newest 200.
static func prune(events: Array, now_ms: int) -> Array:
	var out: Array = []
	for e in events:
		if int(e.at) >= now_ms - MAX_AGE_MS:
			out.append(e)
	if out.size() > MAX_QUEUE:
		out = out.slice(out.size() - MAX_QUEUE)
	return out


# The oldest events that fit one batch: at most 50 and, with the body around
# them, at most 15,000 bytes. Always at least one event if there is one.
static func next_batch(events: Array, player: String, version: String, sent_at: int) -> Array:
	var batch: Array = []
	var size: int = body_text(version, player, sent_at, []).to_utf8_buffer().size()
	for e in events:
		if batch.size() >= MAX_BATCH_EVENTS:
			break
		var piece: int = JSON.stringify(_wire_event(e, sent_at)).to_utf8_buffer().size() + 1
		if not batch.is_empty() and size + piece > MAX_BODY_BYTES:
			break
		size += piece
		batch.append(e)
	return batch


# The newest events that fit one batch, kept in order (the leave batch: the last
# event, `leave`, must make it).
static func last_batch(events: Array, player: String, version: String, sent_at: int) -> Array:
	var batch: Array = []
	var size: int = body_text(version, player, sent_at, []).to_utf8_buffer().size()
	for i in range(events.size() - 1, -1, -1):
		if batch.size() >= MAX_BATCH_EVENTS:
			break
		var piece: int = JSON.stringify(_wire_event(events[i], sent_at)).to_utf8_buffer().size() + 1
		if not batch.is_empty() and size + piece > MAX_BODY_BYTES:
			break
		size += piece
		batch.push_front(events[i])
	return batch


# One event as the hub reads it. `at` never passes sentAt (a clock that stepped
# back must not make the hub drop the event), and both are integers.
static func _wire_event(e: Dictionary, sent_at: int) -> Dictionary:
	return {"at": mini(int(e.at), sent_at), "kind": str(e.kind), "state": e.state}


# The request body before stringifying (JSON.parse_string hands numbers back as
# floats, so the integer check has to happen here).
static func body_dict(version: String, player: String, sent_at: int, events: Array) -> Dictionary:
	var wire: Array = []
	for e in events:
		wire.append(_wire_event(e, sent_at))
	return {"game": GAME, "version": version, "player": player, "sentAt": sent_at, "events": wire}


static func body_text(version: String, player: String, sent_at: int, events: Array) -> String:
	return JSON.stringify(body_dict(version, player, sent_at, events))


static func build_body(version: String, player: String, sent_at: int, events: Array) -> String:
	return body_text(version, player, sent_at, events)


# What to do with the hub's answer to a batch.
#   {action: "ok"|"wait"|"backoff"|"drop"|"not_found"|"ended"|"full"|"refused",
#    wait_s: int, text: String}
# `retry_after` is already parsed (retry_after_seconds), `accepted` is the hub's
# count or -1 when unreadable, `confirmed` says an earlier batch already got a 2xx,
# `is_join` says this batch held the join event.
static func decide(result: int, code: int, retry_after: int, accepted: int, confirmed: bool, is_join: bool) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"action": "backoff", "wait_s": 0, "text": ""}
	if code >= 200 and code < 300:
		if is_join and accepted == 0:
			return {"action": "full", "wait_s": 0, "text": TEXT_FULL}
		return {"action": "ok", "wait_s": 0, "text": ""}
	if code == 404:
		if confirmed:
			return {"action": "ended", "wait_s": 0, "text": TEXT_ENDED}
		return {"action": "not_found", "wait_s": 0, "text": TEXT_NOT_FOUND}
	if code == 410:
		return {"action": "ended", "wait_s": 0, "text": TEXT_ENDED}
	if code == 429:
		return {"action": "wait", "wait_s": retry_after, "text": ""}
	if code >= 500:
		return {"action": "backoff", "wait_s": 0, "text": ""}
	# 400, 413 and anything else: the batch is bad. On the join batch a 400 means
	# the hub refused us (e.g. the device clock is over 12 hours off).
	if is_join and code == 400:
		return {"action": "refused", "wait_s": 0, "text": TEXT_REFUSED}
	return {"action": "drop", "wait_s": 0, "text": ""}


static func backoff_seconds(step: int) -> int:
	return int(BACKOFF_SECONDS[clampi(step, 0, BACKOFF_SECONDS.size() - 1)])


# Retry-After from the response headers (name matched case-insensitively), or 10.
static func retry_after_seconds(headers: PackedStringArray) -> int:
	for h in headers:
		var colon: int = h.find(":")
		if colon <= 0 or h.substr(0, colon).strip_edges().to_lower() != "retry-after":
			continue
		var v: String = h.substr(colon + 1).strip_edges()
		if v.is_valid_int() and int(v) > 0:
			return mini(int(v), MAX_RETRY_AFTER_S)
	return DEFAULT_RETRY_AFTER_S


# --- The session ----------------------------------------------------------------

func now_ms() -> int:
	if now_ms_override >= 0:
		return now_ms_override
	return int(Time.get_unix_time_from_system() * 1000.0)


func is_joined() -> bool:
	return _joined


# True once the hub took a batch with at least one event: the tester is in the call.
func is_confirmed() -> bool:
	return _confirmed


func code() -> String:
	return _code


func player_name() -> String:
	return _name


func queued_count() -> int:
	return _queue.size()


## Whether a leave batch is still on its way out (Music's quit wait asks).
func is_busy() -> bool:
	return _oneshots > 0


# Start a session and send the join batch at once. `state` is the `join` event's
# state. A bad code is refused with a status line and nothing is sent.
func join(raw_code: String, player: String, version: String, state: Dictionary) -> void:
	var normalized: String = normalize_code(raw_code)
	if normalized == "":
		status_changed.emit(TEXT_NOT_FOUND)
		return
	if _joined:
		_end_session()
	_session += 1
	_joined = true
	_confirmed = false
	_code = normalized
	_name = clean_name(player)
	_version = version
	_queue = []
	_in_flight = []
	_in_flight_active = false
	_wait_until_ms = 0
	_backoff_step = 0
	_last_send_ms = now_ms()
	status_changed.emit(TEXT_JOINING)
	state_changed.emit()
	queue_event("join", state, true)


# Queue an event. `flush` asks for an immediate send (when nothing is in flight
# and no wait is pending); otherwise the next tick sends it.
func queue_event(kind: String, state: Dictionary, flush: bool) -> void:
	if not _joined:
		return
	_queue.append({"id": _next_id, "at": now_ms(), "kind": kind, "state": state.duplicate(true)})
	_next_id += 1
	if _queue.size() > MAX_QUEUE:
		_queue = _queue.slice(_queue.size() - MAX_QUEUE)
	if flush:
		_try_send(false)


# Leave: the session ends at once. If the call was confirmed, or the join is
# still unanswered, and no wait is pending, the queued events plus `leave` go
# out on a one-shot request (its answer is ignored), so a pending round_end is
# not lost and a tester who leaves at once is not left in the call.
func leave(state: Dictionary) -> void:
	if not _joined:
		return
	var body: String = ""
	var joining: bool = _in_flight_active and _in_flight_is_join
	if (_confirmed or joining) and now_ms() >= _wait_until_ms:
		var now: int = now_ms()
		var events: Array = prune(_queue, now)
		events.append({"id": _next_id, "at": now, "kind": "leave", "state": state.duplicate(true)})
		body = build_body(_version, _name, now, last_batch(events, _name, _version, now))
	var url: String = _url()
	_end_session()
	state_changed.emit()
	if body != "":
		_send(url, _headers(), body, true)


# Called by the 5 s Timer (and by tests).
func tick() -> void:
	if not _joined:
		return
	if _queue.is_empty():
		# Liveness poll: an empty batch, so a closed code answers 410 even for an
		# idle tester. It stores nothing on the hub.
		if _confirmed and not _in_flight_active and now_ms() - _last_send_ms >= LIVENESS_MS:
			_try_send(true)
		return
	_try_send(false)


func _url() -> String:
	return hub_url + "/calls/game/" + _code


func _headers() -> PackedStringArray:
	return PackedStringArray(["Content-Type: application/json"])


func _try_send(liveness: bool) -> void:
	if not _joined or _in_flight_active or now_ms() < _wait_until_ms:
		return
	var now: int = now_ms()
	_queue = prune(_queue, now)
	var batch: Array = [] if liveness else next_batch(_queue, _name, _version, now)
	if batch.is_empty() and not liveness:
		return
	_in_flight = batch
	_in_flight_active = true
	_in_flight_session = _session
	_in_flight_is_join = false
	for e in batch:
		if e.kind == "join":
			_in_flight_is_join = true
	_last_send_ms = now
	var err: int = _send(_url(), _headers(), build_body(_version, _name, now, batch), false)
	if err != OK:
		_apply(decide(HTTPRequest.RESULT_CANT_CONNECT, 0, DEFAULT_RETRY_AFTER_S, -1, _confirmed, _in_flight_is_join), 0, -1)


# The transport. Tests override it. `oneshot` sends on a fresh request that frees
# itself (the leave batch); otherwise on the session's request. Returns the Godot error.
func _send(url: String, headers: PackedStringArray, body: String, oneshot: bool) -> int:
	if hub_url.is_empty():
		return ERR_UNCONFIGURED
	if oneshot:
		if not is_inside_tree():
			return ERR_UNCONFIGURED
		var once := HTTPRequest.new()
		once.timeout = REQUEST_TIMEOUT_S
		add_child(once)
		once.request_completed.connect(func(_r: int, _c: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
			_oneshots -= 1
			once.queue_free())
		var once_err: int = once.request(url, headers, HTTPClient.METHOD_POST, body)
		if once_err != OK:
			once.queue_free()
		else:
			_oneshots += 1
		return once_err
	if _request == null:
		return ERR_UNCONFIGURED
	return _request.request(url, headers, HTTPClient.METHOD_POST, body)


# The main request's answer (all four request_completed arguments).
func _deliver(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _in_flight_active or _in_flight_session != _session:
		return   # an answer from before a leave or rejoin
	var accepted: int = -1
	var json := JSON.new() # `parse_string` would log an error for the empty body of a failed request
	var parsed: Variant = json.data if json.parse(body.get_string_from_utf8()) == OK else null
	if parsed is Dictionary and (parsed as Dictionary).has("accepted") and (parsed["accepted"] is int or parsed["accepted"] is float):
		accepted = int(parsed["accepted"])
	var d: Dictionary = decide(result, code, retry_after_seconds(headers), accepted, _confirmed, _in_flight_is_join)
	var first_kind: String = "" if _in_flight.is_empty() else str(_in_flight[0].kind)
	batch_answered.emit(first_kind, code, str(d.action), accepted)
	_apply(d, code, accepted)


func _apply(d: Dictionary, code: int, accepted: int) -> void:
	var sent_ids: Dictionary = {}
	for e in _in_flight:
		sent_ids[e.id] = true
	_in_flight = []
	_in_flight_active = false
	match str(d.action):
		"ok":
			_drop_sent(sent_ids)
			_backoff_step = 0
			_wait_until_ms = 0
			# accepted 0 on a later batch (dedupe, or the call's caps) is not a stop.
			if not _confirmed and accepted != 0:
				_confirmed = true
				state_changed.emit()
		"wait":
			_wait_until_ms = now_ms() + int(d.wait_s) * 1000
		"backoff":
			_wait_until_ms = now_ms() + backoff_seconds(_backoff_step) * 1000
			_backoff_step += 1
		"drop":
			_drop_sent(sent_ids)
			_backoff_step = 0
			_wait_until_ms = 0
			push_warning("[CallLink] a batch was refused with HTTP %d and dropped" % code)
		_:
			# not_found, ended, full, refused: the session is over.
			_end_session()
			state_changed.emit()
			status_changed.emit(str(d.text))


func _drop_sent(sent_ids: Dictionary) -> void:
	var rest: Array = []
	for e in _queue:
		if not sent_ids.has(e.id):
			rest.append(e)
	_queue = rest


# Stop sending: cancel the request, forget the queue, bump the session.
func _end_session() -> void:
	if _request != null and is_instance_valid(_request):
		_request.cancel_request()
	_session += 1
	_joined = false
	_confirmed = false
	_queue = []
	_in_flight = []
	_in_flight_active = false
	_wait_until_ms = 0
	_backoff_step = 0
