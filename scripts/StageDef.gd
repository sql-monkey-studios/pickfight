extends RefCounted

## Stage definition: a versioned JSON description of a stage, validated before
## anything is built from it (#1045, ADR-0026). Never a .tscn, since a scene can
## embed code. Preload by path; there is no class_name.
##
## `validate_text(json)` / `validate(data)` return {"ok": bool, "reason": String,
## "def": Dictionary}. A rejection carries exactly one human-readable reason (the
## first problem found); an accepted definition returns itself normalised in "def",
## always at SCHEMA_VERSION (a schema 1 file is upgraded when it is read).
##
## Shape (schema 2):
##   {"schema": 2, "name": "Ledges",
##    "parts": [{"type": "Platform", "pos": [0, 0], "size": [240, 24], "params": {"one_way": false}},
##              {"type": "BouncePad", "pos": [0, 300], "size": [120, 16], "rotation": 0,
##               "params": {"launch_speed": 2000}},
##              {"type": "KillFloor", "pos": [0, 900]}],
##    "spawns": [[-300, -40], ...],       # at least MIN_SPAWNS points
##    "modes": ["stock"]}                # optional mode tags, from GameModes.IDS
##
## Every part type is one entry in CATALOGUE. A part's params are checked against
## its entry's param specs (see `check_param()`): a bool, a number with limits, one
## of a list of choices, a point, or a list of points. A part may carry a
## "rotation" (degrees, -180..180) only when its entry is `rotatable`; a part set
## one-way may tilt no more than MAX_ONE_WAY_TILT (#1400). Each entry
## has a `cost`; a stage's parts together may not exceed MAX_CAPACITY.

const GameModesScript := preload("res://scripts/GameModes.gd")

const SCHEMA_VERSION: int = 2
## Schema 1 files still load (and are upgraded to SCHEMA_VERSION when read). They
## only ever held these two parts, bool params and no rotation.
const SCHEMA_V1: int = 1
const SCHEMA_V1_PARTS: Array = ["Platform", "KillFloor"]
const MAX_NAME_LENGTH: int = 40
const MAX_PARTS: int = 64
const MIN_SPAWNS: int = 8
const MAX_SPAWNS: int = 16
## Every position (parts and spawns) must lie inside +/- BOUNDS_X, +/- BOUNDS_Y.
const BOUNDS_X: float = 4000.0
const BOUNDS_Y: float = 3000.0
## Float error allowed when a turned part's extents are checked against the bounds.
const BOUNDS_SLACK: float = 0.01
const MIN_PART_SIDE: float = 8.0
const MAX_PART_WIDTH: float = 2000.0
const MAX_PART_HEIGHT: float = 1000.0
## A "points" param holds between 1 and this many points.
const MAX_POINTS: int = 8
const MAX_ROTATION: float = 180.0
## #1400: the furthest from level (degrees, either way) a one-way part may be
## turned. Measured (ADR-0026): at this tilt a fighter still vaults up through it
## and stays on top; much past it, it slides off.
const MAX_ONE_WAY_TILT: float = 45.0
## The stage's capacity: the sum of its parts' costs may not exceed this. A stage
## of MAX_PARTS plain parts (cost 1 each) always fits; expensive parts run out.
const MAX_CAPACITY: int = 100

## The whitelist. Each entry:
##   scene         the part's scene, in the project (never from the definition)
##   label         translation key of the name the editor shows
##   category      the palette tab it sits in (CATEGORIES)
##   placeable     whether the palette offers it
##   sized         whether the part takes a "size" [w, h]
##   rotatable     whether it takes a "rotation" in degrees
##   shows_direction  whether the editor marks its local up with a chevron
##   cost          its share of MAX_CAPACITY
##   default_size  the size the editor places it at
##   color         its colour in the editor and the drawn preview
##   icon          its palette icon
##   params        name -> spec. A spec's "type" is one of:
##                 bool (default), number (min, max, step, default), choice
##                 (options, default), point (default), points (default: a list of
##                 points). "label" is the setting's translation key. "prop" names
##                 the node property the value sets (default: the name).
const CATALOGUE: Dictionary = {
	"Platform": {"scene": "res://scenes/parts/Platform.tscn", "label": "STAGE_PART_PLATFORM", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 1, "default_size": Vector2(240, 24),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/platform.svg",
		"params": {"one_way": {"type": "bool", "default": false, "label": "STAGE_PARAM_ONE_WAY"}}},
	"KillFloor": {"scene": "res://scenes/parts/KillFloor.tscn", "label": "STAGE_EDITOR_KILL_FLOOR", "category": "Terrain",
		"placeable": false, "sized": false, "rotatable": false, "shows_direction": false, "cost": 1, "default_size": Vector2.ZERO,
		"color": Color("e0503c"), "icon": "", "params": {}},
	"BouncePad": {"scene": "res://scenes/parts/BouncePad.tscn", "label": "STAGE_PART_BOUNCE_PAD", "category": "Launch",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": true, "cost": 2, "default_size": Vector2(120, 16),
		"color": Color(0.25, 0.85, 0.35), "icon": "res://art/stage_parts/bounce_pad.svg",
		"params": {"launch_speed": {"type": "number", "min": 200.0, "max": 4000.0, "step": 50.0, "default": 2000.0,
			"prop": "launch_speed", "label": "STAGE_PARAM_LAUNCH_SPEED"}}},
}
## The palette's tabs, in order; one with nothing in it is not shown.
const CATEGORIES: Array[String] = ["Terrain", "Movers", "Launch", "Surfaces", "Hazards", "Markers"]
const KILL_FLOOR: String = "KillFloor"

## Where a part is, how big and how turned: {"pos", "size", "angle" (radians)}.
## The one answer StageBuilder builds from and the editor and previews draw from.
## Takes a part in JSON or normalised shape; an unsized one has its entry's
## default size.
static func part_geometry(part: Dictionary) -> Dictionary:
	var entry: Dictionary = CATALOGUE.get(part.get("type"), {})
	var size: Variant = part.get("size", entry.get("default_size", Vector2.ZERO))
	return {"pos": _point(part["pos"]), "size": _point(size), "angle": deg_to_rad(float(part.get("rotation", 0.0)))}

## The four corners of a `part_geometry()` box, clockwise from its top left.
static func geometry_corners(geometry: Dictionary) -> PackedVector2Array:
	var at := Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2)
	var half: Vector2 = (geometry["size"] as Vector2) * 0.5
	return PackedVector2Array([at * -half, at * Vector2(half.x, -half.y), at * half, at * Vector2(-half.x, half.y)])

## Whether a part turned `rotation` degrees is too steep to be one-way (#1400).
static func one_way_too_steep(rotation: float) -> bool:
	return absf(rotation) > MAX_ONE_WAY_TILT + 0.001

## Half the width and height a `size` box covers once turned `angle` radians.
static func half_extents(size: Vector2, angle: float) -> Vector2:
	var reach := Vector2.ZERO
	for corner: Vector2 in geometry_corners({"pos": Vector2.ZERO, "size": size, "angle": angle}):
		reach = reach.max(corner.abs())
	return reach

static func _point(v: Variant) -> Vector2:
	return v if v is Vector2 else Vector2(float(v[0]), float(v[1]))

static func validate_text(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _reject("malformed JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()])
	return validate(json.data)

static func validate(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return _reject("the definition must be a JSON object")
	var d: Dictionary = data
	if not d.has("schema") or not _is_int(d["schema"]) or (int(d["schema"]) != SCHEMA_VERSION and int(d["schema"]) != SCHEMA_V1):
		return _reject("unsupported schema version (expected %d or %d)" % [SCHEMA_V1, SCHEMA_VERSION])
	var schema: int = int(d["schema"])
	if typeof(d.get("name")) != TYPE_STRING or String(d["name"]).strip_edges() == "":
		return _reject("name must be a non-empty string")
	if String(d["name"]).length() > MAX_NAME_LENGTH:
		return _reject("name is longer than %d characters" % MAX_NAME_LENGTH)
	if typeof(d.get("parts")) != TYPE_ARRAY:
		return _reject("parts must be an array")
	var parts: Array = d["parts"]
	if parts.size() > MAX_PARTS:
		return _reject("too many parts (%d, the cap is %d)" % [parts.size(), MAX_PARTS])
	var kill_floors: int = 0
	var clean_parts: Array = []
	var capacity: int = 0
	for i in parts.size():
		var res: Dictionary = _check_part(parts[i], i, schema)
		if res.has("reason"):
			return _reject(res["reason"])
		if res["part"]["type"] == KILL_FLOOR:
			kill_floors += 1
		capacity += int(CATALOGUE[res["part"]["type"]]["cost"])
		clean_parts.append(res["part"])
	if kill_floors == 0:
		return _reject("no KillFloor part (every stage needs one)")
	if kill_floors > 1:
		return _reject("more than one KillFloor part")
	if capacity > MAX_CAPACITY:
		return _reject("over capacity (%d of %d; cheaper parts or fewer of them)" % [capacity, MAX_CAPACITY])
	if typeof(d.get("spawns")) != TYPE_ARRAY:
		return _reject("spawns must be an array")
	var spawns: Array = d["spawns"]
	if spawns.size() < MIN_SPAWNS:
		return _reject("too few spawns (%d, at least %d needed)" % [spawns.size(), MIN_SPAWNS])
	if spawns.size() > MAX_SPAWNS:
		return _reject("too many spawns (%d, the cap is %d)" % [spawns.size(), MAX_SPAWNS])
	var clean_spawns: Array = []
	for i in spawns.size():
		var p: Variant = _vec(spawns[i])
		if p == null:
			return _reject("spawn %d must be [x, y] numbers" % i)
		if not _in_bounds(p):
			return _reject("spawn %d is out of bounds" % i)
		clean_spawns.append(p)
	var modes: Array = []
	if d.has("modes"):
		if typeof(d["modes"]) != TYPE_ARRAY:
			return _reject("modes must be an array of mode ids")
		for m in d["modes"]:
			if typeof(m) != TYPE_STRING or not GameModesScript.IDS.has(m):
				return _reject("unknown mode tag '%s'" % str(m))
			if not modes.has(m):
				modes.append(m)
	return {"ok": true, "reason": "", "def": {
		"schema": SCHEMA_VERSION, "name": String(d["name"]), "parts": clean_parts,
		"spawns": clean_spawns, "modes": modes}}

## An accepted (normalised) definition back in its JSON shape: vectors as [x, y]
## arrays, ready for `JSON.stringify()` (#1049: sent to Online joiners; #1047:
## saved to a file). `validate()` of the result gives `def` back.
static func to_json_data(def: Dictionary) -> Dictionary:
	var parts: Array = []
	for part: Dictionary in def.get("parts", []):
		var out: Dictionary = {"type": part["type"], "pos": _arr(part["pos"])}
		if part.has("size"):
			out["size"] = _arr(part["size"])
		if part.has("rotation"):
			out["rotation"] = float(part["rotation"])
		if not (part.get("params", {}) as Dictionary).is_empty():
			out["params"] = _json_params(part["params"])
		parts.append(out)
	var spawns: Array = []
	for p: Vector2 in def.get("spawns", []):
		spawns.append(_arr(p))
	var data: Dictionary = {"schema": SCHEMA_VERSION, "name": String(def.get("name", "")), "parts": parts, "spawns": spawns}
	if not (def.get("modes", []) as Array).is_empty():
		data["modes"] = (def["modes"] as Array).duplicate()
	return data

## Checks one param value against its spec from CATALOGUE. {"ok": true, "value"}
## with the value normalised (a point as Vector2, a list of points as an Array of
## Vector2), or {"ok": false, "reason"} with the part-free reason. Static, so a
## test can check a spec without a part.
static func check_param(spec: Dictionary, value: Variant) -> Dictionary:
	match String(spec.get("type", "")):
		"bool":
			if typeof(value) != TYPE_BOOL:
				return {"ok": false, "reason": "must be true or false"}
			return {"ok": true, "value": value}
		"number":
			if (typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT) or is_nan(float(value)) or is_inf(float(value)):
				return {"ok": false, "reason": "must be a number"}
			var n: float = float(value)
			if n < float(spec["min"]) or n > float(spec["max"]):
				return {"ok": false, "reason": "must be from %s to %s" % [str(spec["min"]), str(spec["max"])]}
			return {"ok": true, "value": n}
		"choice":
			if typeof(value) != TYPE_STRING or not (spec["options"] as Array).has(value):
				return {"ok": false, "reason": "must be one of %s" % ", ".join(PackedStringArray(spec["options"]))}
			return {"ok": true, "value": String(value)}
		"point":
			var p: Variant = _vec(value)
			if p == null:
				return {"ok": false, "reason": "must be [x, y] numbers"}
			if not _in_bounds(p):
				return {"ok": false, "reason": "is out of bounds"}
			return {"ok": true, "value": p}
		"points":
			if typeof(value) != TYPE_ARRAY or (value as Array).is_empty() or (value as Array).size() > MAX_POINTS:
				return {"ok": false, "reason": "must be a list of 1 to %d points" % MAX_POINTS}
			var out: Array = []
			for raw in value:
				var q: Variant = _vec(raw)
				if q == null:
					return {"ok": false, "reason": "must be a list of [x, y] points"}
				if not _in_bounds(q):
					return {"ok": false, "reason": "has a point out of bounds"}
				out.append(q)
			return {"ok": true, "value": out}
	return {"ok": false, "reason": "has an unknown setting type"}

static func _json_params(params: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in params:
		var v: Variant = params[k]
		if v is Vector2:
			out[k] = _arr(v)
		elif v is Array:
			var arr: Array = []
			for q in v:
				arr.append(_arr(q))
			out[k] = arr
		else:
			out[k] = v
	return out

static func _arr(v: Vector2) -> Array:
	return [v.x, v.y]

static func _check_part(raw: Variant, i: int, schema: int = SCHEMA_VERSION) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"reason": "part %d must be an object" % i}
	var p: Dictionary = raw
	var type: Variant = p.get("type")
	if typeof(type) != TYPE_STRING or not CATALOGUE.has(type) or (schema == SCHEMA_V1 and not SCHEMA_V1_PARTS.has(type)):
		return {"reason": "part %d has unknown type '%s'" % [i, str(type)]}
	var spec: Dictionary = CATALOGUE[type]
	var pos: Variant = _vec(p.get("pos"))
	if pos == null:
		return {"reason": "part %d (%s) needs pos [x, y] numbers" % [i, type]}
	if not _in_bounds(pos):
		return {"reason": "part %d (%s) is out of bounds" % [i, type]}
	var clean: Dictionary = {"type": type, "pos": pos}
	if spec["sized"]:
		var size: Variant = _vec(p.get("size"))
		if size == null:
			return {"reason": "part %d (%s) needs size [w, h] numbers" % [i, type]}
		if size.x < MIN_PART_SIDE or size.y < MIN_PART_SIDE:
			return {"reason": "part %d (%s) is smaller than %d px on a side" % [i, type, int(MIN_PART_SIDE)]}
		if size.x > MAX_PART_WIDTH or size.y > MAX_PART_HEIGHT:
			return {"reason": "part %d (%s) is oversize (max %dx%d)" % [i, type, int(MAX_PART_WIDTH), int(MAX_PART_HEIGHT)]}
		clean["size"] = size
	elif p.has("size"):
		return {"reason": "part %d (%s) takes no size" % [i, type]}
	if p.has("rotation"):
		if schema == SCHEMA_V1 or not spec["rotatable"]:
			return {"reason": "part %d (%s) takes no rotation" % [i, type]}
		if (typeof(p["rotation"]) != TYPE_FLOAT and typeof(p["rotation"]) != TYPE_INT) or not is_finite(float(p["rotation"])) \
				or absf(float(p["rotation"])) > MAX_ROTATION:
			return {"reason": "part %d (%s) rotation must be a number from -%d to %d degrees" % [i, type, int(MAX_ROTATION), int(MAX_ROTATION)]}
		clean["rotation"] = float(p["rotation"])
	# The whole box, not just its centre, must stay inside the bounds, as turned.
	if spec["sized"]:
		var turn: float = float(clean.get("rotation", 0.0))
		var turned: bool = not is_zero_approx(turn)
		var reach: Vector2 = half_extents(clean["size"], deg_to_rad(turn)) if turned else (clean["size"] as Vector2) * 0.5
		var slack: float = BOUNDS_SLACK if turned else 0.0
		if absf(pos.x) + reach.x > BOUNDS_X + slack or absf(pos.y) + reach.y > BOUNDS_Y + slack:
			return {"reason": "part %d (%s) reaches out of bounds" % [i, type]}
	var params: Variant = p.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		return {"reason": "part %d (%s) params must be an object" % [i, type]}
	var allowed: Dictionary = spec["params"]
	var clean_params: Dictionary = {}
	for k in params:
		if not allowed.has(k):
			return {"reason": "part %d (%s) has unknown param '%s'" % [i, type, str(k)]}
		var checked: Dictionary = check_param(allowed[k], params[k])
		if not checked["ok"]:
			return {"reason": "part %d (%s) param '%s' %s" % [i, type, str(k), checked["reason"]]}
		clean_params[k] = checked["value"]
	clean["params"] = clean_params
	if bool(clean_params.get("one_way", false)) and one_way_too_steep(float(clean.get("rotation", 0.0))):
		return {"reason": "part %d (%s) is too steep to be one-way (at most %d degrees)" % [i, type, int(MAX_ONE_WAY_TILT)]}
	for k in p:
		if not ["type", "pos", "size", "rotation", "params"].has(k):
			return {"reason": "part %d (%s) has unknown field '%s'" % [i, type, str(k)]}
	return {"part": clean}

static func _vec(v: Variant) -> Variant:
	if typeof(v) != TYPE_ARRAY or (v as Array).size() != 2:
		return null
	var a: Array = v
	for n in a:
		if (typeof(n) != TYPE_FLOAT and typeof(n) != TYPE_INT) or is_nan(float(n)) or is_inf(float(n)):
			return null
	return Vector2(float(a[0]), float(a[1]))

static func _in_bounds(p: Vector2) -> bool:
	return absf(p.x) <= BOUNDS_X and absf(p.y) <= BOUNDS_Y

static func _is_int(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT) or (typeof(v) == TYPE_FLOAT and float(v) == floorf(float(v)))

static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "def": {}}
