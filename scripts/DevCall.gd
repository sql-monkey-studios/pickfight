extends VBoxContainer

## The Feedback box's "Dev call" section (issue #1411), shut behind its own
## button: a name, a call code and Join / Leave. While joined it reports what this screen shows (host or Online
## joiner) to a recorded dev call through `CallLink.gd`, as events: join, scene,
## round_start, round_end, knockout, stage, mode, a snapshot every 30 s and
## leave. The state is numbers and built-in names only: no room code, address,
## account id, other players' names or typed text. Nothing is sent without a
## typed code, and neither the code nor the joined state is ever saved.
##
## Also the typing gate: while a text field of this box has focus (and, after
## that, until the Settings panel closes) no mouse, click or action key moves
## this screen's fighter.
##
## Where tools/fetch_call_recorder.sh has installed the desktop recorder (#1412),
## the section also has its box "Also record the game screen", and the recorder
## follows the call: it is told of a confirmed code and of leaving it, holds its
## uploads through an Online round, and records with the code field secret.
## No `class_name`: consumers preload this by path.

const CallLinkScript: GDScript = preload("res://scripts/CallLink.gd")
const StageBuilderScript: GDScript = preload("res://scripts/StageBuilder.gd")
const PickupWeaponsScript: GDScript = preload("res://scripts/PickupWeapons.gd")
const RemoteHudScript: GDScript = preload("res://scripts/RemoteHud.gd")
const PadMenuScript: GDScript = preload("res://scripts/PadMenu.gd")
const GameModesScript: GDScript = preload("res://scripts/GameModes.gd")
const RoundModifiersScript: GDScript = preload("res://scripts/RoundModifiers.gd")

## Text fields whose focus stops steering (`RemoteClient._typing()` reads it too).
const FIELD_GROUP: StringName = &"typing_fields"
const STAGE_DIR: String = "res://scenes/stages/"
## The weapon every fighter starts with: it is not in `WEAPON_PATHS`.
const DEFAULT_WEAPON: String = "pickaxe"
const POLL_SEC: float = 0.1
const SNAPSHOT_SEC: float = 30.0
const RATE_WINDOW_MSEC: int = 1000
## The phases a host's lobby message may name (`RoundManager.lobby_phase()`).
const PHASES: Array[String] = ["lobby", "countdown", "playing", "round_end", "victory"]
const IN_ROUND: Array[String] = ["playing", "round_end"]
const IN_MATCH: Array[String] = ["playing", "round_end", "victory"]
## An Online match's screens between its lobby and its victory: an upload would
## share the line with them. `round_end` too: its 2 s would start a half-minute
## upload that runs into the next round.
const ROUND_ON: Array[String] = ["countdown", "playing", "round_end"]
## Loaded by path, never preloaded: a fresh clone does not have the addon.
const RECORDER_PATH: String = "res://addons/call_recorder/call_recorder.gd"

## The section was opened or shut: the panel above makes room.
signal expanded_changed(on: bool)

## The Settings layer this sits in (`is_open()`), or null.
var menu: Node = null
## The screen whose state is sent: Main, or the PC client. Null is the current
## scene; a scenario points it at its own.
var source: Node = null
var fps_reader: Callable = func() -> int: return int(Engine.get_frames_per_second())
var snapshot_every_sec: float = SNAPSHOT_SEC
## Whether the mouse is captured; headless captures none, so a scenario sets it.
var mouse_captured_reader: Callable = func() -> bool: return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

var link: Node
var name_edit: LineEdit
var code_edit: LineEdit
var join_button: Button
var status_label: Label
var note_label: Label
## Opens and shuts the section.
var section_button: Button
## The addon's desktop screen recorder, or null without it.
var recorder: Node = null
var _recorder_box: CheckBox
var _recorder_status: Label
## The recorder's ring at the pointer.
var _pointer_ring: CanvasItem
var _was_joined: bool = false
var _body: VBoxContainer
## The last status line's translation key, shown while not joined.
var _status_key: String = ""
var _typing_held: bool = false

var _poll_accum: float = 0.0
var _snapshot_accum: float = 0.0
## What the last look saw, to tell an event from a repeat. Kept across a
## joiner's rejoin; reset on Join and when the screen or the room changes.
## The watched node's instance id (a changed scene frees the node), 0 for none.
var _watched_id: int = 0
var _room: String = ""
var _screen: String = ""
var _mode: String = ""
var _round_started: int = 0
var _round_ended: int = 0
var _alive: int = 0
var _alive_round: int = -1
var _stage: String = ""
var _stage_round: int = -1
## Snapshots a second, over the last full window; -1 is not measured.
var _snap_hz: int = -1
var _rate_msec: int = 0
var _rate_count: int = 0
var _stall_mark: int = 0

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000 # after whatever captured the mouse this frame
	add_to_group(&"dev_call")
	add_child(HSeparator.new())
	section_button = Button.new()
	section_button.name = "Section"
	section_button.toggle_mode = true
	section_button.focus_mode = Control.FOCUS_NONE
	section_button.pressed.connect(func() -> void: set_expanded(not is_expanded()))
	add_child(section_button)
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.visible = false
	add_child(_body)
	var row := HBoxContainer.new()
	_body.add_child(row)
	name_edit = _field("Name", 40, 120.0)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_edit)
	code_edit = _field("Code", CallLinkScript.CODE_LENGTH, 100.0)
	row.add_child(code_edit)
	join_button = Button.new()
	join_button.name = "Join"
	join_button.focus_mode = Control.FOCUS_NONE
	join_button.pressed.connect(_on_join_pressed)
	row.add_child(join_button)
	status_label = _wrapped("Status")
	_body.add_child(status_label)
	note_label = _wrapped("Note")
	_body.add_child(note_label)
	link = CallLinkScript.new()
	link.name = "CallLink"
	link.status_changed.connect(_on_status)
	link.state_changed.connect(_follow_call)
	link.state_changed.connect(_refresh)
	add_child(link)

func _ready() -> void:
	# A `-s` run (the scenarios) never reaches the real hub: they set a stub.
	if get_tree().get_script() != null:
		link.hub_url = ""
	elif ResourceLoader.exists(RECORDER_PATH):
		attach_recorder((load(RECORDER_PATH) as GDScript).new())
	retranslate()

## Adds `node`, the addon's recorder not yet in the tree, with its unticked box
## (the addon's own English label) and a line for what it has to say.
func attach_recorder(node: Node) -> void:
	recorder = node
	add_child(recorder)
	_recorder_box = recorder.make_consent_box()
	_recorder_box.name = "RecordConsent"
	_recorder_box.focus_mode = join_button.focus_mode
	_recorder_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_recorder_box.custom_minimum_size = Vector2(320.0, 0.0)
	_body.add_child(_recorder_box)
	_recorder_status = _wrapped("RecorderStatus")
	_recorder_status.visible = false
	_body.add_child(_recorder_status)
	recorder.status_changed.connect(func(text: String) -> void:
		_recorder_status.text = text
		_recorder_status.visible = true)
	recorder.recording_changed.connect(func() -> void:
		if recorder.is_recording():
			_recorder_status.visible = false)
	_pointer_ring = recorder.find_child("PointerRing", true, false)

## The recorder's half of the call. The code field is secret while joined, before
## the recorder can start, so the code is not in the video. `call_ended` only on
## leaving: it unticks the box, which a tester may tick before joining.
func _follow_call() -> void:
	var joined: bool = link.is_joined()
	if recorder != null and _was_joined and not joined:
		recorder.call_ended()
	_was_joined = joined
	code_edit.secret = joined
	if recorder != null and link.is_confirmed():
		recorder.call_confirmed(link.code(), link.player_name())

## Uploads wait while an Online round is on, so they do not share its line; and
## the recorder's pointer ring would sit mid-screen over a captured mouse.
func _tend_recorder() -> void:
	recorder.hold_uploads(_online_round_on())
	if _pointer_ring != null:
		_pointer_ring.modulate.a = 0.0 if mouse_captured_reader.call() else 1.0

func _online_round_on() -> bool:
	var node: Node = _source()
	if _is_joiner(node):
		return node.state == node.State.PLAYING and ROUND_ON.has(str(node.lobby.get("phase", "")))
	var server: Object = _server(node)
	return server != null and server.has_method("is_online") and server.is_online() \
		and ROUND_ON.has(_rounds(node).lobby_phase())

func _field(node_name: String, length: int, width: float) -> LineEdit:
	var edit := LineEdit.new()
	edit.name = node_name
	edit.max_length = length
	edit.custom_minimum_size = Vector2(width, 0.0)
	edit.add_to_group(FIELD_GROUP)
	# A refused join leaves the field focused: it must keep eating the keys, or the
	# next letters reach the lobby's shortcuts.
	edit.keep_editing_on_text_submit = true
	edit.text_submitted.connect(func(_text: String) -> void: join_call())
	return edit

func _wrapped(node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(320.0, 0.0)
	return label

func is_expanded() -> bool:
	return _body.visible

func set_expanded(on: bool) -> void:
	section_button.set_pressed_no_signal(on)
	if on == _body.visible:
		return
	_body.visible = on
	expanded_changed.emit(on)

func retranslate() -> void:
	section_button.text = tr("DEVCALL_TITLE")
	name_edit.placeholder_text = tr("DEVCALL_NAME")
	code_edit.placeholder_text = tr("DEVCALL_CODE")
	note_label.text = tr("DEVCALL_NOTE")
	_refresh()

func _refresh() -> void:
	var joined: bool = link.is_joined()
	join_button.text = tr("DEVCALL_LEAVE" if joined else "DEVCALL_JOIN")
	name_edit.editable = not joined
	code_edit.editable = not joined
	var key: String = _status_key
	if joined:
		key = "DEVCALL_IN_CALL" if link.is_confirmed() else "DEVCALL_JOINING"
	status_label.text = "" if key.is_empty() else tr(key)
	status_label.visible = not key.is_empty()

func _on_status(key: String) -> void:
	_status_key = "" if key == CallLinkScript.TEXT_JOINING else key
	_refresh()

func _on_join_pressed() -> void:
	if link.is_joined():
		leave_call()
	else:
		join_call()

## Join with what is typed. A name and a well formed code are both needed.
func join_call() -> void:
	if link.is_joined():
		return
	if name_edit.text.strip_edges().is_empty():
		_on_status("DEVCALL_NEED_NAME")
		return
	if CallLinkScript.normalize_code(code_edit.text) == "":
		_on_status(CallLinkScript.TEXT_NOT_FOUND)
		return
	name_edit.release_focus()
	code_edit.release_focus()
	_status_key = ""
	if recorder != null:
		_recorder_status.visible = false
	_watched_id = 0
	_reset_memory()
	_snapshot_accum = 0.0
	var state: Dictionary = call_state()
	link.join(code_edit.text, name_edit.text, _build(), state)
	_stall_mark = _stall_count()

func leave_call() -> void:
	if not link.is_joined():
		return
	_status_key = ""
	link.leave(call_state())

## `QuitGame` calls this on every `dev_call` node; closing the window does too.
func leave_on_quit() -> void:
	leave_call()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and link != null:
		leave_call()

func _process(delta: float) -> void:
	_gate_typing()
	var pad_focus: Control.FocusMode = Control.FOCUS_ALL if PadMenuScript.is_open() else Control.FOCUS_NONE
	if join_button.focus_mode != pad_focus:
		join_button.focus_mode = pad_focus
		section_button.focus_mode = pad_focus
		if recorder != null:
			_recorder_box.focus_mode = pad_focus
	if not link.is_joined():
		return
	if recorder != null:
		_tend_recorder()
	_measure_rate()
	_poll_accum += delta
	_snapshot_accum += delta
	if _poll_accum >= POLL_SEC:
		_poll_accum = 0.0
		_watch()
	if _snapshot_accum >= snapshot_every_sec:
		_snapshot_accum = 0.0
		_queue("snapshot", call_state(), false)

# --- Typing ------------------------------------------------------------------

func _gate_typing() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	var typing: bool = focused != null and focused.is_in_group(FIELD_GROUP)
	_typing_held = typing or (_typing_held and menu != null and menu.is_open())
	var node: Node = _source()
	if _is_joiner(node):
		node.hold_for_typing(_typing_held)
		return
	var server: Object = _server(node)
	if server != null and server.has_method("hold_mouse_for_typing"):
		server.hold_mouse_for_typing(_typing_held)

# --- What is on screen -------------------------------------------------------

func _source() -> Node:
	if is_instance_valid(source):
		return source
	return get_tree().current_scene

static func _is_joiner(node: Node) -> bool:
	return node != null and node.has_method("hold_for_typing")

static func _rounds(node: Node) -> Node:
	return node.get_node_or_null(^"RoundManager") if node != null else null

static func _server(node: Node) -> Object:
	var rm: Node = _rounds(node)
	return rm.get("_controller_server") if rm != null else null

## The project's version, or "dev" while it sets none.
func _build() -> String:
	var version: String = str(ProjectSettings.get_setting("application/config/version", "")).left(40)
	return "dev" if version.is_empty() else version

## The state every event carries, at most 16 keys; what is not measured or not
## on screen is left out, never sent as 0 or "".
func call_state() -> Dictionary:
	var node: Node = _source()
	var state: Dictionary = {"build": _build(), "role": "joiner" if _is_joiner(node) else "host"}
	if _is_joiner(node):
		_joiner_state(node, state)
	elif _rounds(node) != null:
		_host_state(_rounds(node), state)
	else:
		state["screen"] = "editor" if node != null and str(node.name) == "StageEditor" else "other"
	var fps: int = int(fps_reader.call())
	if fps > 0:
		state["fps"] = fps
	_online_numbers(node, state)
	return state

static func _mode_name(id: String) -> String:
	return "classic" if id.is_empty() else id

## A built-in stage's name; anything else (a player's own, whose name they
## typed) is only ever "custom".
static func _stage_name(stage: Node) -> String:
	var path: String = stage.scene_file_path
	if not StageBuilderScript.def_of(stage).is_empty() or not path.begins_with(STAGE_DIR):
		return "custom"
	return path.get_file().get_basename()

func _host_state(rm: Node, state: Dictionary) -> void:
	var server: Object = rm.get("_controller_server")
	var screen: String = rm.lobby_phase()
	var lobby_screen: Variant = rm.get("_lobby_screen")
	if lobby_screen != null and lobby_screen.title_visible():
		screen = "title"
	state["screen"] = screen
	var mode: String = str(rm.get("game_mode"))
	if not IN_MATCH.has(screen) and server != null and server.has_method("game_mode"):
		mode = str(server.game_mode()) # the lobby's pick, not yet latched
	state["mode"] = _mode_name(mode)
	if not IN_MATCH.has(screen):
		return
	var number: int = int(rm.get("_round_number"))
	if number > 0:
		state["round"] = number
	var stage: Variant = rm.get("_current_stage")
	if stage != null and is_instance_valid(stage):
		state["stage"] = _stage_name(stage)
	var scores: PackedStringArray = []
	if rm.team_mode():
		for team: int in rm.team_count():
			scores.append(str(rm.team_score(team)))
	elif server != null:
		for slot: int in server.claimed_slots():
			scores.append(str(rm.score_of(slot)))
	if not scores.is_empty():
		state["score"] = "-".join(scores)
	if not IN_ROUND.has(screen):
		return
	state["alive"] = rm._alive_slots().size()
	var mods: String = rm.active_modifier_id()
	state["mods"] = "none" if mods.is_empty() else mods
	var slot: int = server.host_pc_slot() if server != null and server.has_method("host_pc_slot") else -1
	var players: Array = rm.get("_players")
	if slot >= 0 and slot < players.size() and players[slot] != null:
		var stats: Resource = players[slot].weapon_stats
		state["weapon"] = stats.resource_path.get_file().get_basename() if stats != null else DEFAULT_WEAPON

func _joiner_state(client: Node, state: Dictionary) -> void:
	if client.state != client.State.PLAYING:
		state["screen"] = "join" if client.state == client.State.JOIN else "connecting"
		return
	# What the host sent is only passed on when it is one of the game's own names.
	var lobby: Dictionary = client.lobby
	var screen: String = str(lobby.get("phase", ""))
	if not PHASES.has(screen):
		return
	state["screen"] = screen
	var mode: String = str(lobby.get("game_mode", ""))
	if not GameModesScript.entry(mode).is_empty():
		state["mode"] = _mode_name(mode)
	if not IN_MATCH.has(screen):
		return
	if int(lobby.get("round", 0)) > 0:
		state["round"] = int(lobby["round"])
	var stage: Node = client.shown_stage()
	if stage != null:
		state["stage"] = _stage_name(stage)
	var scores: PackedStringArray = []
	if bool(lobby.get("teams", false)):
		for points: Variant in lobby.get("team_scores", []):
			scores.append(str(int(points)))
	else:
		# [slot, name, score], best first at a round's end: by slot, scores only.
		var board: Array = (client.hud.get("board", []) as Array).duplicate()
		board.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		for row: Array in board:
			scores.append(str(int(row[2])))
	if not scores.is_empty():
		state["score"] = "-".join(scores)
	if not IN_ROUND.has(screen):
		return
	if lobby.get("alive") is Array:
		state["alive"] = (lobby["alive"] as Array).size()
	var mods: PackedStringArray = []
	var unknown: bool = false
	for entry: Variant in client.world().get("modifiers", []):
		var id: String = str(entry.get("name", ""))
		if RoundModifiersScript.IDS.has(id):
			mods.append(id)
		elif id != "night":
			unknown = true
	if not mods.is_empty():
		state["mods"] = ",".join(mods)
	elif not unknown:
		state["mods"] = "none"
	for player: Variant in client.world().get("players", []):
		if int(player.get("player_id", -1)) == client.slot:
			var index: int = int((player.get("weapon", {}) as Dictionary).get("head_shape_index", 0))
			if index == 0:
				state["weapon"] = DEFAULT_WEAPON
			elif index <= PickupWeaponsScript.WEAPON_PATHS.size():
				state["weapon"] = PickupWeaponsScript.WEAPON_PATHS[index - 1].get_file().get_basename()

# --- Online numbers ----------------------------------------------------------

## delay_ms is a round trip (the joiner's own; the host's worst joiner),
## snap_hz snapshots a second received (joiner) or sent (host), stalls the gaps
## over 250 ms between received snapshots since the last event (joiner).
func _online_numbers(node: Node, state: Dictionary) -> void:
	if _is_joiner(node):
		if node.state != node.State.PLAYING:
			return
		for entry: Variant in node.lobby.get("players", []):
			if int(entry.get("slot", -1)) == node.slot and entry.has("ping"):
				state["delay_ms"] = int(entry["ping"])
		if node.frames_applied > 0:
			state["stalls"] = maxi(0, node.stall_count - _stall_mark)
	else:
		var server: Object = _server(node)
		if server != null and server.has_method("worst_joiner_ping_msec"):
			var worst: int = server.worst_joiner_ping_msec()
			if worst >= 0:
				state["delay_ms"] = worst
	if _snap_hz >= 0:
		state["snap_hz"] = _snap_hz

func _stall_count() -> int:
	var node: Node = _source()
	return node.stall_count if _is_joiner(node) else 0

## Snapshots received (joiner) or sent (host) so far, -1 where there are none.
func _snapshot_count(node: Node) -> int:
	if _is_joiner(node):
		return node.frames_applied if node.state == node.State.PLAYING else -1
	var server: Object = _server(node)
	return int(server.get("snapshot_frames_sent")) if server != null and "snapshot_frames_sent" in server else -1

func _measure_rate() -> void:
	var now: int = Time.get_ticks_msec()
	var elapsed: int = now - _rate_msec
	if _rate_msec != 0 and elapsed < RATE_WINDOW_MSEC:
		return
	var node: Node = _source()
	var count: int = _snapshot_count(node)
	_snap_hz = -1
	if _rate_msec != 0 and count >= 0 and _rate_count >= 0:
		var got: int = count - _rate_count
		# A host that sends none has no joiner; a joiner receiving none is stalled.
		if got > 0 or (got == 0 and _is_joiner(node) and count > 0):
			_snap_hz = roundi(got * 1000.0 / elapsed)
	_rate_msec = now
	_rate_count = count

# --- Events ------------------------------------------------------------------

func _queue(kind: String, state: Dictionary, flush: bool) -> void:
	link.queue_event(kind, state, flush)
	_stall_mark = _stall_count()

func _reset_memory() -> void:
	_screen = ""
	_mode = ""
	_round_started = 0
	_round_ended = 0
	_alive_round = -1
	_stage_round = -1
	_snap_hz = -1
	_rate_msec = 0

## Compares what is on screen with what was last reported and queues what changed.
func _watch() -> void:
	var node: Node = _source()
	if node == null:
		return # between two scenes
	var joiner: bool = _is_joiner(node)
	if joiner and node.rejoining():
		return # a dropped connection coming back is not news
	var state: Dictionary = call_state()
	var screen: String = str(state.get("screen", ""))
	if screen.is_empty():
		return
	var room: String = node.room_code if joiner else ""
	var id: int = node.get_instance_id()
	if id != _watched_id or (not room.is_empty() and room != _room and not _room.is_empty()):
		if _watched_id != 0:
			# A changed scene that shows another screen is a `scene` event too.
			var moved: bool = id != _watched_id and not _screen.is_empty() and screen != _screen
			_reset_memory() # another screen or room counts its rounds afresh
			_stall_mark = _stall_count()
			if moved:
				_queue("scene", state, true)
		_watched_id = id
	if not room.is_empty():
		_room = room
	var number: int = int(state.get("round", 0))
	var mode: String = str(state.get("mode", _mode))
	if _screen.is_empty():
		_screen = screen
		_mode = mode
		_round_started = number
		_round_ended = number - 1 if screen == "playing" else number
		_remember_round(screen, number, state)
		return
	if screen != _screen and not (IN_ROUND.has(screen) and IN_ROUND.has(_screen)):
		_queue("scene", state, true)
	if mode != _mode and not _mode.is_empty():
		_queue("mode", state, false)
	_screen = screen
	_mode = mode
	if screen == "playing" and number > _round_started:
		# A joiner's lobby message can run ahead of its snapshot: wait for the stage.
		if joiner and (int(node.world().get("round_phase", 0)) != node.PHASE_ROUND_ACTIVE or not state.has("stage")):
			return
		_round_started = number
		_remember_round(screen, number, state)
		_queue("round_start", state, true)
		return
	if IN_ROUND.has(screen):
		if state.has("alive") and number == _alive_round and int(state["alive"]) < _alive:
			_queue("knockout", state, false)
		if state.has("stage") and number == _stage_round and str(state["stage"]) != _stage:
			_queue("stage", state, false)
	_remember_round(screen, number, state)
	# A joiner's board comes in the `hud` frame, just after the phase: wait for it.
	if joiner and not [RemoteHudScript.STATE_ROUND_END, RemoteHudScript.STATE_VICTORY].has(int(node.hud.get("state", 0))):
		return
	if (screen == "round_end" or screen == "victory") and _round_started > _round_ended:
		_round_ended = _round_started
		_queue("round_end", state, true)

func _remember_round(screen: String, number: int, state: Dictionary) -> void:
	if not IN_ROUND.has(screen):
		return
	if state.has("alive"):
		_alive = int(state["alive"])
		_alive_round = number
	if state.has("stage"):
		_stage = str(state["stage"])
		_stage_round = number
