extends SceneTree

## By-hand probe (#1412): what recording the screen costs in a dev call. Not a
## scenario, it asserts nothing. A host with six bots and two Online PC joiner
## processes of its own, through a local relay, all three in a call on a local
## hub; a phase with the recorder's box unticked, then one with it ticked. Prints
## each phase's host frame times and each joiner's round trip (`delay_ms`) and
## stalls.
##
## It needs real windows (not --headless), the recorder
## (tools/fetch_call_recorder.sh) and claude-hive's hub/test/local-call-hub.ts,
## with `pickfight` among its projects, never the real hub:
##
##   godot --path . --audio-driver Dummy -s tools/record_probe.gd -- --code=<the hub's CODE>
##
## Arguments (after `--`):
##   --hub=<url>   the local hub (default http://127.0.0.1:8787)
##   --secs=<n>    length of each phase (default 150)
##   --no-record   leave the box unticked in both phases, for the noise between them
##   --window=WxH  the host's window (default: the game's own, maximized)
## The joiners' windows are small, so they take as little of the graphics card as
## they can.
## (--joiner, --room=, --relay=, --name=, --dir= are how it starts its joiners.)

const RoundManagerType := preload("res://scripts/RoundManager.gd")
const ControllerServerType := preload("res://scripts/ControllerServer.gd")
const BotDirectorType := preload("res://scripts/BotDirector.gd")

const RECORDER: String = "res://addons/call_recorder/call_recorder.gd"
## One stage for both phases, so they draw the same thing.
const STAGE: String = "res://scenes/stages/Battlefield.tscn"
const RELAY_PORT: int = 39480
const BOTS: int = 6
const JOINERS: int = 2
const WARM_SEC: float = 20.0
const JOINER_LIFE_SEC: int = 1200

var _args: Dictionary = {"hub": "http://127.0.0.1:8787", "secs": "150", "code": ""}
var _recorder: Node = null
var _collect: bool = false
var _last_usec: int = 0
var _frames := PackedInt64Array()
var _recording_frames: int = 0
## The live encoder's counts as last seen: it is gone once the recorder stops it.
var _encoder: Dictionary = {}

func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var at: int = arg.find("=")
		_args[arg.substr(2, at - 2) if at > 0 else arg.substr(2)] = arg.substr(at + 1) if at > 0 else ""
	if _args.has("joiner"):
		_run_joiner()
	else:
		_run_host()

# --- Both --------------------------------------------------------------------

func _wait(sec: float) -> void:
	await create_timer(sec, true, false, true).timeout

## The project opens maximized whatever the command line says, so a script sizes it.
static func _window(size: Vector2i, at: Vector2i) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(at)

static func _unix_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

## The Settings panel's Dev call section, the one the game has, at the local hub.
func _dev_section(player: String) -> Node:
	var dev: Node = root.get_node("Sfx").build_settings_ui().dev_call()
	dev.link.hub_url = _args["hub"]
	dev.name_edit.text = player
	dev.code_edit.text = _args["code"]
	return dev

func _spawn(args: Array) -> int:
	var all: PackedStringArray = ["--path", ProjectSettings.globalize_path("res://")]
	all.append_array(PackedStringArray(args))
	return OS.create_process(OS.get_executable_path(), all)

## True once something on this computer listens on `port`.
func _listening(port: int) -> bool:
	for attempt in 150:
		var tcp := StreamPeerTCP.new()
		tcp.connect_to_host("127.0.0.1", port)
		for i in 10:
			tcp.poll()
			if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTING:
				break
			await _wait(0.02)
		var up: bool = tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED
		tcp.disconnect_from_host()
		if up:
			return true
		await _wait(0.2)
	return false

# --- Joiner ------------------------------------------------------------------

func _run_joiner() -> void:
	await process_frame
	_window(Vector2i(480, 270), Vector2i(40, 80 + (str(_args["name"]).right(1).to_int() - 1) * 330))
	var client: Node = (load("res://scenes/RemoteClient.tscn") as PackedScene).instantiate()
	client.settings_path = ""
	client.relay_url = _args["relay"]
	root.add_child(client)
	current_scene = client
	# With its menu open the client never captures this computer's mouse.
	process_frame.connect(func() -> void: client.menu_open = true)
	await process_frame
	client.join(_args["room"], _args["name"])
	var dev: Node = _dev_section(_args["name"])
	dev.join_call()
	var out := FileAccess.open(str(_args["dir"]).path_join(str(_args["name"]) + ".csv"), FileAccess.WRITE)
	for second in JOINER_LIFE_SEC:
		await _wait(1.0)
		if FileAccess.file_exists(str(_args["dir"]).path_join("stop")):
			break
		if client.state != client.State.PLAYING:
			continue
		# Ready, again if the host did not take it (one sent before the seat was bound).
		if not ["playing", "round_end"].has(str(client.lobby.get("phase", ""))) and not client._own_ready():
			client._ready_button.set_pressed_no_signal(false)
			client._ready_button.button_pressed = true
		var delay: int = -1
		for entry: Dictionary in client.lobby.get("players", []):
			if int(entry.get("slot", -1)) == client.slot:
				delay = int(entry.get("ping", -1))
		out.store_line("%d,%d,%d,%d,%d" % [_unix_ms(), delay, client.stall_count, client.frames_applied, int(dev.link.is_confirmed())])
		out.flush()
	dev.leave_call()
	await _wait(1.0)
	quit()

# --- Host --------------------------------------------------------------------

func _run_host() -> void:
	await process_frame
	if not ResourceLoader.exists(RECORDER) or str(_args["code"]).is_empty() or DisplayServer.get_name() == "headless":
		printerr("PROBE: needs a window, --code= and the recorder (tools/fetch_call_recorder.sh)")
		quit(2)
		return
	var dir: String = OS.get_temp_dir().path_join("pf-record-probe-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var relay: String = "ws://127.0.0.1:%d" % RELAY_PORT
	var pids: Array[int] = [_spawn(["--headless", "-s", "relay/relay_main.gd", "--", "--port=%d" % RELAY_PORT])]
	if not await _listening(RELAY_PORT):
		_give_up("the relay never listened", pids)
		return
	# "Host online" reads the relay's url from here: never the real one.
	ProjectSettings.set_setting(ControllerServerType.RELAY_URL_SETTING, relay)

	RoundManagerType.modifier_rolls_enabled = false
	BotDirectorType.extra_args = PackedStringArray(["--bots=%d" % BOTS])
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	var server: Node = main.get_node("ControllerServer")
	server.http_port = 0
	server.ws_port = 0
	var rm: Node = main.get_node("RoundManager")
	var stages: Array[PackedScene] = [load(STAGE) as PackedScene]
	rm.stage_scenes = stages
	rm.balance_log_path = dir.path_join("balance.jsonl")
	root.add_child(main)
	current_scene = main
	await process_frame
	if _args.has("window"):
		var wh: PackedStringArray = str(_args["window"]).split("x")
		_window(Vector2i(wh[0].to_int(), wh[1].to_int()), Vector2i(560, 80))
	server.set_match_kind("online")
	# No host seat: it would capture this computer's mouse for the whole run.
	server._set_host_pc_seat(false)
	for i in 200:
		if server.is_online():
			break
		if server.relay_state() == "error": # the first tries at a fresh relay can fail
			server.go_online(relay)
		await _wait(0.2)
	if not server.is_online():
		print("PROBE: relay state %s, url %s" % [server.relay_state(), ControllerServerType.resolve_relay_url(OS.get_cmdline_user_args())])
		_give_up("the host never came online", pids)
		return
	for i in JOINERS:
		pids.append(_spawn(["--audio-driver", "Dummy", "-s", "tools/record_probe.gd", "--", "--joiner", "--room=" + str(server.online_room_code()), "--relay=" + relay,
			"--code=" + str(_args["code"]), "--hub=" + str(_args["hub"]), "--name=Joiner%d" % (i + 1), "--dir=" + dir]))

	var dev: Node = _dev_section("Host")
	_recorder = (load(RECORDER) as GDScript).new()
	_recorder.hub_url = _args["hub"]
	_recorder.folder_root = dir.path_join("recorder")
	_recorder.status_changed.connect(func(text: String) -> void:
		print("PROBE: %.0f s: the recorder says: %s" % [Time.get_ticks_msec() / 1000.0, text]))
	dev.attach_recorder(_recorder)
	dev.join_call()
	for i in 600:
		if server.claimed_slots().size() == BOTS + JOINERS and int(rm.get("_state")) == 1 and dev.link.is_confirmed():
			break
		await _wait(0.1)
	if server.claimed_slots().size() != BOTS + JOINERS or int(rm.get("_state")) != 1 or not dev.link.is_confirmed():
		_give_up("no match in a call: %d seated, state %d, confirmed %s" % [server.claimed_slots().size(), int(rm.get("_state")), dev.link.is_confirmed()], pids)
		return
	print("PROBE: %s, %s, window %s, screen %.0f Hz, vsync mode %d, %d fighters on %s, recorder available %s" % [
		OS.get_name(), RenderingServer.get_video_adapter_name(), DisplayServer.window_get_size(), DisplayServer.screen_get_refresh_rate(),
		DisplayServer.window_get_vsync_mode(), server.claimed_slots().size(), STAGE.get_file(), _recorder.available()])
	print("PROBE: match kind %s" % server.match_kind())
	process_frame.connect(_on_frame)
	await _wait(WARM_SEC)
	var phases: Array = [await _phase("box unticked", rm, server)]
	if not _args.has("no-record"):
		(dev.get_node("Body/RecordConsent") as CheckBox).button_pressed = true
	await _wait(10.0) # the recorder's own warm-up is not timed
	phases.append(await _phase("box ticked" if not _args.has("no-record") else "box unticked again", rm, server))
	print("PROBE: the encoder's own counts, last seen: ", _encoder)
	dev.leave_call()
	for i in 1500:
		if _recorder.pending_uploads() == 0:
			break
		await _wait(0.1)
	print("PROBE: uploads still pending after the call: %d" % _recorder.pending_uploads())
	FileAccess.open(dir.path_join("stop"), FileAccess.WRITE).close()
	await _wait(3.0)
	for phase: Dictionary in phases:
		_report(phase, dir)
	server.go_offline()
	for pid: int in pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	quit()

func _give_up(why: String, pids: Array[int]) -> void:
	printerr("PROBE: ", why)
	for pid: int in pids:
		OS.kill(pid)
	quit(1)

func _on_frame() -> void:
	var now: int = Time.get_ticks_usec()
	if _collect and _last_usec > 0:
		_frames.append(now - _last_usec)
		if _recorder.is_recording():
			_recording_frames += 1
	_last_usec = now

func _phase(label: String, rm: Node, server: Node) -> Dictionary:
	_frames.clear()
	_recording_frames = 0
	var first_round: int = int(rm.get("_round_number"))
	var from: int = _unix_ms()
	var worst: int = -1
	_collect = true
	for second in int(_args["secs"]):
		await _wait(1.0)
		worst = maxi(worst, server.worst_joiner_ping_msec())
		if _recorder.is_recording():
			_encoder = _recorder._live.native.stats()
	_collect = false
	var frames: PackedInt64Array = _frames.duplicate()
	frames.sort()
	return {"label": label, "from": from, "to": _unix_ms(), "frames": frames, "recording": _recording_frames,
		"rounds": int(rm.get("_round_number")) - first_round, "worst": worst}

func _report(phase: Dictionary, dir: String) -> void:
	var frames: PackedInt64Array = phase["frames"]
	var total: int = 0
	for usec: int in frames:
		total += usec
	var at := func(part: float) -> float: return frames[int((frames.size() - 1) * part)] / 1000.0
	print("PHASE %s: %.0f s, %d frames, host frame ms mean %.2f p50 %.2f p95 %.2f p99 %.2f max %.2f, recording on %d of them, %d new rounds, host's worst joiner delay_ms %d" % [
		phase["label"], (phase["to"] - phase["from"]) / 1000.0, frames.size(), total / 1000.0 / frames.size(), at.call(0.5), at.call(0.95), at.call(0.99), at.call(1.0),
		phase["recording"], phase["rounds"], phase["worst"]])
	for i in JOINERS:
		var rows: Array = []
		for line: String in FileAccess.get_file_as_string(dir.path_join("Joiner%d.csv" % (i + 1))).split("\n", false):
			var row: PackedStringArray = line.split(",")
			if int(row[0]) >= int(phase["from"]) and int(row[0]) <= int(phase["to"]):
				rows.append(row)
		var delays: Array = rows.map(func(r: PackedStringArray) -> int: return int(r[1])).filter(func(d: int) -> bool: return d >= 0)
		if delays.is_empty():
			print("  Joiner%d: no samples" % (i + 1))
			continue
		var sum: int = 0
		for delay: int in delays:
			sum += delay
		var last: PackedStringArray = rows[rows.size() - 1]
		var secs: float = (int(last[0]) - int(rows[0][0])) / 1000.0
		print("  Joiner%d: delay_ms mean %.1f max %d (%d samples), stalls %d, %.1f snapshots/s, in the call %s" % [
			i + 1, float(sum) / delays.size(), delays.max(), delays.size(), int(last[2]) - int(rows[0][2]),
			(int(last[3]) - int(rows[0][3])) / maxf(secs, 1.0), rows.all(func(r: PackedStringArray) -> bool: return r[4] == "1")])
