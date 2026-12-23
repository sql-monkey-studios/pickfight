extends RefCounted
## The call recorder's outside parts for the scenarios (#1412): a stand-in for
## the native encoder and for the upload, set on the real addon's recorder
## before it enters the tree. Cut down from claude-hive's game-recorder/tests/fakes.gd.
## No `class_name`: consumers preload this by path.

## The handle of the game's picture, as `Native.game_picture()` gives it.
const GAME_HANDLE: int = 111

class Native extends RefCounted:
	## Every handle passed to capture, in order.
	var captures: Array = []
	## Every recorder made, the warm-up's too.
	var instances: Array = []

	func available() -> bool:
		return true

	func make() -> Object:
		var instance := Instance.new()
		instance.seen = captures
		instances.append(instance)
		return instance

	func game_picture(_node: Node) -> Dictionary:
		return {"handle": GAME_HANDLE, "width": 1600, "height": 900}

	func blank_picture() -> Dictionary:
		return {"handle": 999, "width": 854, "height": 480}

	## The recorder that is taking the game's picture now, or null.
	func live() -> Instance:
		for instance: Instance in instances:
			if instance.running and not instance.folder.ends_with("warm"):
				return instance
		return null

class Instance extends RefCounted:
	var seen: Array
	var folder: String = ""
	var running: bool = false
	var _out: Array = []
	var _files: int = 0

	func start(p_folder: String, _w: int, _h: int, _fps: int, _kbps: int) -> bool:
		folder = p_folder
		running = true
		DirAccess.make_dir_recursive_absolute(folder)
		return true

	func capture(handle: int, _w: int, _h: int) -> void:
		if running:
			seen.append(handle)

	## A finished minute of video, with its file, for the next poll().
	func segment() -> void:
		var path: String = folder.path_join("seg-%d-%d.mp4" % [get_instance_id(), _files])
		_files += 1
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_64(0)
		file.close()
		_out.append({"path": path, "at": int(Time.get_unix_time_from_system() * 1000.0) - 60000, "dur": 60000, "bytes": 8, "error": ""})

	func poll() -> Array:
		var got: Array = _out
		_out = []
		return got

	func stop() -> void:
		running = false

	func stats() -> Dictionary:
		return {"finished": not running, "reason": ""}

class Transport extends RefCounted:
	## The requests sent: {url, at, file, headers}.
	var sent: Array = []
	var _answer: Dictionary = {}

	func send(request: Dictionary) -> int:
		sent.append(request.duplicate())
		return OK

	func poll() -> Dictionary:
		var answer: Dictionary = _answer
		_answer = {}
		return answer

	func cancel() -> void:
		_answer = {}

	## The hub's answer to the request that is out.
	func respond(code: int) -> void:
		_answer = {"result": HTTPRequest.RESULT_SUCCESS, "code": code, "retry_after": 0}
