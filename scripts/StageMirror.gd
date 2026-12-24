extends RefCounted

## Mirroring what a stage holds about an upright line (#1408), for the stage
## editor's mirror mode and "mirror once". An item is a part as a definition
## has it (JSON shape) or a marker's [x, y]. Static; preload by path (CLAUDE.md).

const StageDefScript := preload("res://scripts/StageDef.gd")

## How far (px, degrees or a setting's own units) two items may be off and
## still be the same one: rounding, no more.
const SLACK: float = 0.05
## How far off the line x = 0 a goal, base or flag must be to be on a side.
const LINE: float = 0.5
## Types a half turn leaves as they are.
const HALF_TURN: Array[String] = ["Platform", "RoundedSlab", "Circle", "RotatingPlatform"]
## Choice settings with a handedness: mirrored, each takes its other option.
const HANDED: Array[String] = ["direction", "turn"]
## Settings that say where a part travels: part of the room it takes. (A
## teleporter's "exit" is compared by its ends.)
const REACHES: Array[String] = ["travel", "points"]

## `item` as it looks on the other side of the line x = `axis`.
static func item(what: Variant, axis: float = 0.0) -> Variant:
	if what is Array:
		return _point(what, axis * 2.0)
	return part(what, axis)

## A part mirrored: its place, its turn and whatever in it has a handedness.
## The kill floor is returned as it is.
static func part(of: Dictionary, axis: float = 0.0) -> Dictionary:
	var out: Dictionary = of.duplicate(true)
	if out["type"] == StageDefScript.KILL_FLOOR:
		return out
	out["pos"] = _point(out["pos"], axis * 2.0)
	if out.has("rotation"):
		var turn: float = _wrapped(-float(out["rotation"]))
		if is_zero_approx(turn):
			out.erase("rotation")
		else:
			out["rotation"] = turn
	var specs: Dictionary = StageDefScript.CATALOGUE[out["type"]]["params"]
	if specs.is_empty():
		return out
	var params: Dictionary = out.get("params", {})
	for key: String in specs:
		var spec: Dictionary = specs[key]
		if bool(spec.get("aim", false)):
			params[key] = _wrapped(180.0 - float(StageDefScript.setting(of, key)))
		elif HANDED.has(key):
			var options: Array = spec["options"]
			params[key] = options[1 - options.find(StageDefScript.setting(of, key))]
		elif key == "team": # #1410: only across the line; flipped in place it stays
			var from: float = float(of["pos"][0])
			var to: float = float(out["pos"][0])
			var options: Array = spec["options"]
			var team: String = StageDefScript.setting(of, key)
			var across: bool = minf(from, to) < -LINE and maxf(from, to) > LINE
			params[key] = options[1 - options.find(team)] if across else team
		elif key in ["flipped", "sweep_reverse"]:
			params[key] = not bool(StageDefScript.setting(of, key))
		elif not params.has(key):
			continue
		elif key in ["exit", "travel"]:
			params[key] = _point(params[key], 0.0)
		elif key == "points":
			params[key] = (params[key] as Array).map(func(q: Array) -> Array: return _point(q, 0.0))
		elif key == "corners": # backwards, so the outline still goes the same way round
			var corners: Array = (params[key] as Array).map(func(q: Array) -> Array: return _point(q, 0.0))
			corners.reverse()
			params[key] = corners
	out["params"] = params
	return out

## Whether two items take the same room, whatever their other settings: type,
## place, size, outline and where it travels. Mirror mode makes no copy that
## would sit so on its source.
static func same_footprint(a: Variant, b: Variant) -> bool:
	if a is Array:
		return _close(a, b)
	if a["type"] != b["type"]:
		return false
	for key: String in REACHES:
		if StageDefScript.CATALOGUE[a["type"]]["params"].has(key) \
				and not _close(StageDefScript.setting(a, key), StageDefScript.setting(b, key)):
			return false
	if StageDefScript.is_pair(a["type"]): # either end may be the first
		return _same_points(StageDefScript.pair_ends(a), StageDefScript.pair_ends(b))
	if StageDefScript.is_shape(a["type"]) and not HALF_TURN.has(a["type"]):
		return _same_points(StageDefScript.world_outline(a), StageDefScript.world_outline(b))
	if not _close(a["pos"], b["pos"]) or bool(StageDefScript.CATALOGUE[a["type"]]["sized"]) and not _close(a["size"], b["size"]):
		return false
	var off: float = wrapf(float(a.get("rotation", 0.0)) - float(b.get("rotation", 0.0)), -180.0, 180.0)
	if HALF_TURN.has(a["type"]):
		off = wrapf(off, -90.0, 90.0)
	return absf(off) <= SLACK

## Whether two items are the same thing in the same place: they look and behave
## alike, however each is written.
static func same(a: Variant, b: Variant) -> bool:
	if not same_footprint(a, b):
		return false
	if a is Array or StageDefScript.is_pair(a["type"]):
		return true
	var entry: Dictionary = StageDefScript.CATALOGUE[a["type"]]
	for key: String in entry["params"]:
		var spec: Dictionary = entry["params"][key]
		if key == "corners" or spec.has("only") and StageDefScript.setting(a, spec["only"][0]) != spec["only"][1] \
				or spec.has("unless") and bool(StageDefScript.setting(a, spec["unless"])) \
				or key == "sweep_reverse" and is_zero_approx(float(StageDefScript.setting(a, "sweep_deg"))):
			continue # compared above, or without effect
		var x: Variant = StageDefScript.setting(a, key)
		var y: Variant = StageDefScript.setting(b, key)
		if bool(spec.get("aim", false)):
			if absf(wrapf(float(x) - float(y), -180.0, 180.0)) > SLACK:
				return false
		elif not _close(x, y):
			return false
	return true

## The first item of `items` that is the same as `what`, or -1.
static func find(items: Array, what: Variant) -> int:
	for k in items.size():
		if same(items[k], what):
			return k
	return -1

## Whether an item has no other side and is never copied: a part of the whole
## stage rather than of a place in it (a stage gust), or the one ball (#1410).
static func stage_wide(what: Variant) -> bool:
	return what is Dictionary and (StageDefScript.wind_kind(what["type"]) == "gust" or what["type"] == "BallSpawn")

## The item of `items` that is the mirror of `items[i]` about x = 0, or -1:
## never `i` itself, the kill floor or one in `taken`.
static func twin(items: Array, i: int, taken: Array) -> int:
	var image: Variant = item(items[i])
	for k in items.size():
		if k != i and not taken.has(k) and same(items[k], image):
			return k
	return -1

static func _point(p: Variant, twice_axis: float) -> Array:
	var v := Vector2(twice_axis - float(p[0]), float(p[1]))
	return [float(v.x), float(v.y)]

static func _wrapped(degrees: float) -> float:
	var out: float = wrapf(degrees, -180.0, 180.0)
	return 180.0 if is_equal_approx(out, -180.0) else out + 0.0

static func _close(a: Variant, b: Variant) -> bool:
	if a is Vector2:
		a = [a.x, a.y]
	if b is Vector2:
		b = [b.x, b.y]
	if a is Array:
		if not b is Array or a.size() != b.size():
			return false
		for k in a.size():
			if not _close(a[k], b[k]):
				return false
		return true
	if typeof(a) == TYPE_FLOAT or typeof(a) == TYPE_INT:
		return absf(float(a) - float(b)) <= SLACK
	return a == b

static func _same_points(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for p: Vector2 in a:
		var found: bool = false
		for q: Vector2 in b:
			found = found or p.distance_to(q) <= SLACK
		if not found:
			return false
	return true
