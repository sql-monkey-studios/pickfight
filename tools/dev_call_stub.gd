extends Node
## A local stand-in for the hub's `POST /calls/game/<code>` for the scenarios
## (#1411): it records every request on 127.0.0.1 and answers as told.

## The status the next answers carry, with `Retry-After` when `retry_after` > 0.
var status: int = 200
var retry_after: int = 0
## The `accepted` count a 200 carries; -1 is the request's own event count.
var accepted: int = -1
## While true a request is read and recorded but not answered; `release()` answers.
var hold: bool = false
## One per request, oldest first: {"path", "text", "body" (the parsed JSON)}.
var requests: Array = []

var _server := TCPServer.new()
var _open: Array = [] # [{"peer", "bytes", "read", "events"}]

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## Listens on a free port and returns the base url, or "" when it cannot.
func start() -> String:
	if _server.listen(0, "127.0.0.1") != OK:
		return ""
	return "http://127.0.0.1:%d" % _server.get_local_port()

func release() -> void:
	hold = false

## Every event of every request, in the order they arrived.
func events() -> Array:
	var out: Array = []
	for request: Dictionary in requests:
		out.append_array(request["body"].get("events", []))
	return out

func kinds() -> PackedStringArray:
	var out: PackedStringArray = []
	for event: Dictionary in events():
		out.append(str(event.get("kind", "")))
	return out

func _exit_tree() -> void:
	_server.stop()

func _process(_delta: float) -> void:
	while _server.is_connection_available():
		_open.append({"peer": _server.take_connection(), "bytes": PackedByteArray(), "read": false, "events": 0})
	for entry: Dictionary in _open.duplicate():
		var peer: StreamPeerTCP = entry["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_open.erase(entry)
			continue
		if not entry["read"]:
			_read(entry)
		if entry["read"] and not hold:
			_answer(entry)
			_open.erase(entry)

func _read(entry: Dictionary) -> void:
	var peer: StreamPeerTCP = entry["peer"]
	var waiting: int = peer.get_available_bytes()
	if waiting > 0:
		var bytes: PackedByteArray = entry["bytes"]
		bytes.append_array(peer.get_data(waiting)[1])
		entry["bytes"] = bytes
	var all: PackedByteArray = entry["bytes"]
	var text: String = all.get_string_from_utf8()
	var split: int = text.find("\r\n\r\n")
	if split < 0:
		return
	var head: PackedStringArray = text.substr(0, split).split("\r\n")
	var length: int = 0
	for line: String in head:
		if line.to_lower().begins_with("content-length:"):
			length = line.get_slice(":", 1).strip_edges().to_int()
	if all.size() < text.substr(0, split + 4).to_utf8_buffer().size() + length:
		return
	var payload: String = text.substr(split + 4)
	var body: Variant = JSON.parse_string(payload)
	if not body is Dictionary:
		body = {}
	entry["read"] = true
	entry["events"] = (body.get("events", []) as Array).size()
	requests.append({"path": head[0].get_slice(" ", 1), "text": payload, "body": body})

func _answer(entry: Dictionary) -> void:
	var reply: String = JSON.stringify({"ok": true, "accepted": accepted if accepted >= 0 else entry["events"]} if status == 200 else {"error": "stub"})
	var head: String = "HTTP/1.1 %d Stub\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n" % [status, reply.to_utf8_buffer().size()]
	if retry_after > 0:
		head += "Retry-After: %d\r\n" % retry_after
	var peer: StreamPeerTCP = entry["peer"]
	peer.put_data((head + "\r\n" + reply).to_utf8_buffer())
	peer.disconnect_from_host()
