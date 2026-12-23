extends SceneTree
## Issue #1427 measuring tool. A standalone script, never loaded by the game.
## Run it through tools/dedicated_spike.py; roles (after `--`, `--role=`):
##   relay   relay/Relay.gd unmodified, with the shortened idle sleep #1422 used
##   host    today's shape: match kind "online", the host-PC seat on, Start pressed
##   server  the seatless host; --embed-relay=1 runs Relay.gd in the same process
##   client  the real RemoteClient.tscn, four directions, one flip every 700 ms
##   load    a cheap protocol-only client for capacity runs
## The bot count is --spike-bots: the game itself reads --bots and would seat
## them at boot, leaving the clients out of the running match.
## Every relay URL must be ws://127.0.0.1:<port>; anything else is refused.
## The relay it runs listens on 127.0.0.1 only; --bind=* is for containers.
## The host and client loops are the ones #1422 used (its scripts were never
## committed), with a sleeping variant of the pacing for CPU measurements.

const DIRS: Array[Vector2] = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
const FLIP_MSEC: int = 700
const KIND_INPUT: int = 0
const KIND_TEXT: int = 1
const KIND_SNAPSHOT: int = 2

var opts := {"role": "", "relay": "", "codefile": "", "out": "", "fps": "60", "pace": "spin",
		"secs": "30", "warm": "5", "clients": "2", "spike-bots": "0", "name": "A", "port": "0",
		"mode": "latency", "embed-relay": "0", "idle": "0", "bind": "127.0.0.1"}
var _due: int = 0

func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=", true, 1)
		if p.size() == 2:
			opts[p[0]] = p[1]
	match str(opts.role):
		"relay":
			_run_relay()
		"host", "server", "client", "load":
			# Before anything that could open a socket.
			if not _guard():
				quit(2)
				return
			match str(opts.role):
				"client": _run_client()
				"load": _run_load()
				_: _run_match(opts.role == "host")
		_:
			print("unknown --role")
			quit(2)

static func _is_loopback(url: String) -> bool:
	return RegEx.create_from_string("^ws://127\\.0\\.0\\.1:[0-9]{1,5}$").search(url) != null

## Both the URL this script uses and the one the game would pick for itself
## (match kind "online", match statistics) must be loopback.
func _guard() -> bool:
	var game_url: String = load("res://scripts/ControllerServer.gd").resolve_relay_url(OS.get_cmdline_user_args())
	for url: String in [str(opts.relay), game_url]:
		if not _is_loopback(url):
			print("REFUSED relay url is not ws://127.0.0.1:<port>: %s" % url)
			return false
	return true

func _setup_loop() -> void:
	Engine.max_fps = 0
	OS.low_processor_usage_mode_sleep_usec = 200

## One frame at --fps. "spin" is #1422's busy wait; "sleep" costs no CPU.
func _frame() -> void:
	await process_frame
	var step := int(1000000.0 / float(opts.fps))
	_due = maxi(_due + step, Time.get_ticks_usec() - step)
	if opts.pace == "spin":
		while Time.get_ticks_usec() < _due:
			pass
	else:
		while _due - Time.get_ticks_usec() > 1500:
			OS.delay_usec(1000)

static func _pct(a: Array, q: float) -> float:
	if a.is_empty():
		return -1.0
	var s := a.duplicate()
	s.sort()
	return float(s[clampi(int(ceil(q * s.size())) - 1, 0, s.size() - 1)])

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(path + ".tmp", path)

## The container's own cgroup counters (Linux, S4). Empty anywhere else.
func _cgroup() -> Dictionary:
	var out := {}
	for file_name: String in ["cpu.stat", "memory.peak"]:
		var f := FileAccess.open("/sys/fs/cgroup/" + file_name, FileAccess.READ)
		if f == null:
			continue
		while not f.eof_reached():
			var p := f.get_line().split(" ", false)
			if p.size() == 2:
				out[p[0]] = int(p[1])
			elif p.size() == 1:
				out[file_name] = int(p[0])
	return out

func _finish(data: Dictionary) -> void:
	_write(opts.out, JSON.stringify(data))
	print("DONE %s" % opts.role)
	quit()

func _run_relay() -> void:
	# macOS stretches the default 6.9 ms idle sleep far past itself (#1422).
	OS.low_processor_usage_mode_sleep_usec = 1000
	var err := _start_relay(int(opts.port))
	print("relay listening on port %d" % int(opts.port) if err == OK else "relay failed %d" % err)

## Relay.gd listens on every interface. Here its listener is reopened on --bind:
## 127.0.0.1, or "*" in a container, where the published port (itself on the Mac's
## 127.0.0.1) arrives on the container's own interface.
func _start_relay(port: int) -> int:
	var relay: Node = load("res://relay/Relay.gd").new()
	root.add_child(relay)
	var err: int = relay.start(port)
	if err != OK:
		return err
	var listener: TCPServer = relay.get("_server")
	listener.stop()
	return listener.listen(port, str(opts.bind))

# --- host and server ----------------------------------------------------------

func _remote_pcs(server: Node) -> int:
	var n := 0
	for slot in 8:
		if server.slot_is_online_pc(slot):
			n += 1
	return n

func _phase(server: Node) -> String:
	return str((server.get("_lobby_state") as Dictionary).get("phase", "lobby"))

func _run_match(is_host: bool) -> void:
	await process_frame
	_setup_loop()
	if not is_host and opts["embed-relay"] == "1":
		_start_relay(int(str(opts.relay).get_slice(":", 2)))
	var round_script: GDScript = load("res://scripts/RoundManager.gd")
	if opts.mode == "latency":
		round_script.modifier_rolls_enabled = false
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	var server: Node = main.get_node("ControllerServer")
	server.http_port = 0
	server.ws_port = 0
	var rm: Node = main.get_node("RoundManager")
	# Never the owner's real match statistics (HOME is a temporary folder too).
	rm.balance_log_path = str(opts.out) + ".balance.jsonl"
	if opts.mode == "latency":
		var scenes: Array[PackedScene] = [load("res://scenes/stages/Flatlands.tscn")]
		rm.stage_scenes = scenes
		rm.lobby_countdown_sec = 0.3
		rm.round_end_pause_sec = 0.5
	root.add_child(main)
	await process_frame
	if is_host:
		server.set_match_kind("online") # connects at once, to --relay= (guarded above)
	else:
		server.go_online(opts.relay)
	while not server.is_online():
		await _frame()
	server.apply_host_command("target", 99)
	_write(opts.codefile, server.online_room_code())
	print("ROOM unix=%f" % Time.get_unix_time_from_system())
	var idle: bool = opts.idle == "1"
	if not idle:
		while _remote_pcs(server) < int(opts.clients):
			await _frame()
		if int(opts["spike-bots"]) > 0:
			print("bots seated %d" % server.set_bot_count(int(opts["spike-bots"])))
		_write(str(opts.codefile) + ".go", "go")

	var probe: Node = load("res://scripts/RemoteClient.gd").new() if is_host else null # its felt rules; never in the tree
	var start_at: int = Time.get_ticks_msec() + 2000
	var started := false
	var open_at := -1
	var open_unix := 0.0
	var close_unix := 0.0
	var frames_ms: Array = []
	var felts: Array = []
	var seen := 0
	var di := 0
	var flip := Time.get_ticks_msec()
	var last_usec := 0
	var sent0 := 0
	var sent1 := 0
	var phys0 := 0
	var phys1 := 0
	var stages := {}
	var in_round_min := 99
	var in_round_max := 0
	var cgroup_open := {}
	var cgroup_close := {}
	var window_msec := int(float(opts.secs) * 1000.0)
	while not FileAccess.file_exists(str(opts.codefile) + ".stop"):
		await _frame()
		var now := Time.get_ticks_msec()
		var usec := Time.get_ticks_usec()
		if is_host and not started and now >= start_at:
			started = server.apply_host_command("start")
		if open_at < 0 and (idle or _phase(server) == "playing"):
			open_at = now + int(float(opts.warm) * 1000.0)
		var inside: bool = open_at >= 0 and now >= open_at and now < open_at + window_msec
		if inside:
			if open_unix == 0.0:
				open_unix = Time.get_unix_time_from_system()
				sent0 = server.snapshot_frames_sent
				phys0 = Engine.get_physics_frames()
				cgroup_open = _cgroup()
				_write(str(opts.codefile) + ".window", "open")
			elif last_usec > 0:
				frames_ms.append((usec - last_usec) / 1000.0)
			close_unix = Time.get_unix_time_from_system()
			sent1 = server.snapshot_frames_sent
			var fighters: int = (rm.get("_in_round") as Variant).size()
			if fighters > 0:
				in_round_min = mini(in_round_min, fighters)
				in_round_max = maxi(in_round_max, fighters)
			phys1 = Engine.get_physics_frames()
			var stage: Variant = rm.get("_current_stage")
			if stage != null and is_instance_valid(stage):
				stages[str(stage.scene_file_path).get_file()] = true
		elif open_unix > 0.0:
			if cgroup_close.is_empty():
				cgroup_close = _cgroup()
			if idle:
				break
		last_usec = usec
		if is_host and server.host_pc_slot() != -1:
			var player: Variant = rm.get("_players")[server.host_pc_slot()]
			if player != null and is_instance_valid(player):
				probe._felt_note_drawn(player.global_position, player.weapon_head_position(), player.get_instance_id() if player.alive else 0)
				if probe._felt_n > seen and inside:
					felts.append(probe.felt_last_msec)
				seen = probe._felt_n
			var motion := Vector2.ZERO
			if now - flip >= FLIP_MSEC:
				flip = now
				di = (di + 1) % 4
				motion = DIRS[di] * 100000.0 # far past the drag radius: the vector becomes DIRS[di]
			server.host_pc_mouse_motion(motion)
			probe._felt_note_sent(DIRS[di])
	if cgroup_close.is_empty():
		cgroup_close = _cgroup()
	var span: float = maxf(close_unix - open_unix, 0.001)
	_finish({"role": opts.role, "fps": frames_ms.size() / span, "snap_hz": (sent1 - sent0) / span,
			"phys_hz": (phys1 - phys0) / span, "frame_ms_p50": _pct(frames_ms, 0.5),
			"frame_ms_p95": _pct(frames_ms, 0.95), "frame_ms_max": _pct(frames_ms, 1.0),
			"open_unix": open_unix, "close_unix": close_unix, "span_sec": span, "felts": felts,
			"stages": stages.keys(), "bots": int(opts["spike-bots"]), "in_round_min": in_round_min, "in_round_max": in_round_max,
			"cgroup_open": cgroup_open, "cgroup_close": cgroup_close})

# --- client (the real RemoteClient) -------------------------------------------

func _code() -> String:
	while not FileAccess.file_exists(opts.codefile):
		await _frame()
	return FileAccess.get_file_as_string(opts.codefile)

func _run_client() -> void:
	await process_frame
	_setup_loop()
	var client: Node = load("res://scenes/RemoteClient.tscn").instantiate()
	client.settings_path = ""
	client.relay_url = opts.relay
	root.add_child(client)
	await process_frame
	client.join(await _code(), opts.name)
	while client.state != 2:
		await _frame()
	while not FileAccess.file_exists(str(opts.codefile) + ".go"):
		await _frame()
	var ready_at := Time.get_ticks_msec() + 800
	while Time.get_ticks_msec() < ready_at:
		await _frame()
	client._ready_button.button_pressed = true
	while client.frames_applied == 0 or int(client.world().get("round_phase", 0)) != 1:
		await _frame()
	var start := Time.get_ticks_msec()
	var warm := int(float(opts.warm) * 1000.0)
	var end := start + warm + int(float(opts.secs) * 1000.0)
	var di := 0
	var flip := start
	var felts: Array = []
	var gaps: Array = []
	var seen: int = client.frames_applied
	var seen_n: int = client._felt_n
	var seen0 := -1
	var last := start
	var frames := 0
	while Time.get_ticks_msec() < end:
		await _frame()
		var now := Time.get_ticks_msec()
		if now - flip >= FLIP_MSEC:
			flip = now
			di = (di + 1) % 4
			client.input_vector = DIRS[di]
		var k: int = client.frames_applied - seen
		if now - start > warm:
			if seen0 < 0:
				seen0 = seen
			frames += 1
			if k > 0:
				gaps.append(now - last)
			if client._felt_n > seen_n:
				felts.append(client.felt_last_msec)
		if k > 0:
			last = now
		seen = client.frames_applied
		seen_n = client._felt_n
	var secs := float(opts.secs)
	_finish({"role": "client", "name": opts.name, "fps": frames / secs, "snap_hz": (seen - maxi(seen0, 0)) / secs,
			"gap_p95": _pct(gaps, 0.95), "gap_max": _pct(gaps, 1.0), "felts": felts})

# --- load (protocol only) -----------------------------------------------------

func _envelope(socket: WebSocketPeer, kind: int, payload: PackedByteArray) -> int:
	var frame := PackedByteArray([kind])
	frame.append_array(payload)
	socket.send(frame, WebSocketPeer.WRITE_MODE_BINARY)
	return frame.size()

func _say(socket: WebSocketPeer, data: Dictionary) -> int:
	return _envelope(socket, KIND_TEXT, JSON.stringify(data).to_utf8_buffer())

func _run_load() -> void:
	await process_frame
	_setup_loop()
	var protocol: int = load("res://scripts/ControllerServer.gd").PROTOCOL_VERSION
	var code: String = await _code()
	var socket := WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.connect_to_url(opts.relay)
	var joined := false
	var seated := false
	var readied := false
	var opened := -1
	var rx := 0
	var tx := 0
	var messages := 0
	var snapshots := 0
	var gaps: Array = []
	var last_snap := -1
	var window_msec := int(float(opts.secs) * 1000.0)
	var di := 0
	var flip := Time.get_ticks_msec()
	while true:
		await _frame()
		var now := Time.get_ticks_msec()
		if opened < 0 and FileAccess.file_exists(str(opts.codefile) + ".window"):
			opened = now
		if opened >= 0 and now - opened >= window_msec:
			break
		var inside := opened >= 0
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			break
		if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if not joined:
			joined = true
			socket.send_text(JSON.stringify({"t": "join", "room": code}))
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			var is_text := socket.was_string_packet()
			if inside:
				rx += packet.size()
				messages += 1
			if is_text:
				var relay_msg: Variant = JSON.parse_string(packet.get_string_from_utf8())
				if relay_msg is Dictionary and relay_msg.get("t") == "welcome":
					_say(socket, {"id": "spike-%s" % opts.name, "proto": protocol, "demo": false})
				continue
			if packet.size() < 2:
				continue
			if packet[0] == KIND_SNAPSHOT and inside:
				snapshots += 1
				if last_snap >= 0:
					gaps.append(now - last_snap)
				last_snap = now
			elif packet[0] == KIND_TEXT:
				var msg: Variant = JSON.parse_string(packet.slice(1).get_string_from_utf8())
				if msg is Dictionary:
					if msg.has("slot") and not seated:
						seated = true
					elif msg.get("t") == "ping":
						_say(socket, {"t": "pong", "n": msg.get("n", 0), "felt": -1, "share": false, "fps": 60, "gap": -1})
		if not seated:
			continue
		if not readied and FileAccess.file_exists(str(opts.codefile) + ".go"):
			readied = true
			_say(socket, {"t": "ready", "v": true})
		if now - flip >= FLIP_MSEC:
			flip = now
			di = (di + 1) % 4
		var body := PackedByteArray()
		body.resize(10)
		body.encode_float(0, DIRS[di].x)
		body.encode_float(4, DIRS[di].y)
		var sent := _envelope(socket, KIND_INPUT, body)
		if inside:
			tx += sent
	var secs := float(opts.secs)
	_finish({"role": "load", "name": opts.name, "seated": seated, "snapshots": snapshots, "snap_hz": snapshots / secs,
			"gap_p95": _pct(gaps, 0.95), "gap_max": _pct(gaps, 1.0), "rx_bytes_per_sec": rx / secs,
			"tx_bytes_per_sec": tx / secs, "messages_per_sec": messages / secs})
