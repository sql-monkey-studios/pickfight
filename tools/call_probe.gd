extends SceneTree
## Real-hub smoke for the call game-state sender (#1411), by hand only: never
## part of the scenario suite. Joins a call code with the
## real CallLink and Godot's real HTTPRequest, queues one scene event, prints one
## line per answered batch and leaves.
##
##   godot --headless --path . -s tools/call_probe.gd -- --code=ZZZZZZ --expect=not_found
##   CALL_PROBE_CODE=<code> godot --headless --path . -s tools/call_probe.gd -- --code=env --expect=ok
##
## --code=env reads the code from the CALL_PROBE_CODE environment variable, so a
## live code is never on a command line; the code is never printed either. Exit
## code 0 when the first answer's action matches --expect (ok, not_found or
## ended), 1 when it does not or no answer came in time, 2 on bad arguments.
##
## The body lives in tools/call_probe_body.gd and is loaded at runtime, the same
## split as tests/run.gd and scenario_runner.gd.


func _initialize() -> void:
	_main.call_deferred()


func _main() -> void:
	var body = load("res://tools/call_probe_body.gd").new(self)
	quit(await body.run())
