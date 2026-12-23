extends RefCounted
## Body of tools/call_probe.gd (see that file for usage). Loaded at runtime.

const ANSWER_TIMEOUT_MS: int = 20000
const EXPECTED: PackedStringArray = ["ok", "not_found", "ended"]

var tree: SceneTree
var _answers: Array = []   # [{kind, status, action, accepted}]


func _init(t: SceneTree) -> void:
	tree = t


func _on_answer(first_kind: String, status: int, action: String, accepted: int) -> void:
	_answers.append({"kind": first_kind, "status": status, "action": action, "accepted": accepted})
	print("kind=%s status=%d action=%s accepted=%d" % [first_kind, status, action, accepted])


# Waits until `count` answers are in, or the timeout. True when they are.
func _wait_answers(count: int) -> bool:
	var started: int = Time.get_ticks_msec()
	while _answers.size() < count:
		if Time.get_ticks_msec() - started > ANSWER_TIMEOUT_MS:
			return false
		await tree.process_frame
	return true


func run() -> int:
	var code: String = ""
	var expect: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--code="):
			code = a.get_slice("=", 1)
		elif a.begins_with("--expect="):
			expect = a.get_slice("=", 1)
		else:
			printerr("PROBE: unknown argument '%s'" % a)
			return 2
	if code == "env":
		code = OS.get_environment("CALL_PROBE_CODE")
	if code == "" or not EXPECTED.has(expect):
		printerr("PROBE: pass --code=<CODE>|env and --expect=ok|not_found|ended")
		return 2
	var link: Node = load("res://scripts/CallLink.gd").new()
	tree.root.add_child(link)
	link.batch_answered.connect(_on_answer)
	link.join(code, "probe", "probe", {"scene": "probe"})
	if not link.is_joined():
		printerr("PROBE: the code is not 6 characters of the hub's alphabet")
		return 2
	if not await _wait_answers(1):
		printerr("PROBE: no answer from the hub in %d s" % (ANSWER_TIMEOUT_MS / 1000))
		return 1
	var first_action: String = str(_answers[0].action)
	if link.is_joined():
		link.queue_event("scene", {"scene": "probe"}, true)
		await _wait_answers(2)
		link.leave({"scene": "probe"})
		await tree.create_timer(1.5).timeout   # let the one-shot leave batch go out
	var matched: bool = first_action == expect
	print("expect=%s first_action=%s %s" % [expect, first_action, "match" if matched else "MISMATCH"])
	return 0 if matched else 1
