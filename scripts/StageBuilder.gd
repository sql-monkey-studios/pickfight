extends RefCounted

## Runtime stage builder (#1046, ADR-0026, ADR-0008): turns a validated stage
## definition (`scripts/StageDef.gd`) into a stage node that behaves like a
## built-in stage. Preload by path; there is no class_name.
##
## The node is a `Node2D` running `scripts/Stage.gd`, so everything that reads a
## built-in stage reads this one: `Marker2D` children `Spawn0..` for
## `get_spawn_points()`, `PickupSpawn0..` for `get_pickup_spawn_points()`
## (#1402, none without weapon spawns), a `KillZone` (an instance of
## `scenes/parts/KillFloor.tscn`, the node name RoundManager rises), a
## `Platform.tscn` instance per Platform part (so the mood tint reaches it
## through `set_platform_color()`), and the stage's own backdrop and preview
## framing (`get_view_rect()`), built by Stage.gd when the node enters the tree.
## Nothing here runs code from the definition: parts come from a whitelist of
## scenes already in the project.
##
## Parts are named `Part0`, `Part1`, ... in definition order (a definition
## carries no part names), except mode objects (#1410), named as Stage.gd reads
## them (`StageDef.mode_node_name()`). Every mode object in the definition is
## built; a round's own stage comes from `StageDef.for_mode()`. A teleporter
## pair (#1407) is two Teleporter nodes, `PartN` and `PartNB`, each the other's
## `twin`. Not wired into the rotation or the host toggles yet; that waits for
## the editor (#1047).
##
## #1049: every built stage carries its definition, in its JSON shape
## (`StageDef.to_json_data()`), as the `DEF_META` metadata, which `pack()` keeps.
## The host sends it to each Online joiner, who rebuilds the same stage with this
## same builder after checking it with the same limits.

const StageDefScript := preload("res://scripts/StageDef.gd")
const StageScript := preload("res://scripts/Stage.gd")
const GameModesScript := preload("res://scripts/GameModes.gd")

## The rotation weight a mode tag gives a stage in that mode, and in any other,
## the same as the built-in mode stages (Bastion, Mesa, Pitch).
const TAGGED_MODE_WEIGHT: float = 4.0
const OTHER_MODE_WEIGHT: float = 0.3
## The metadata key a built stage keeps its definition under (#1049).
const DEF_META: StringName = &"stage_def"

## Builds a stage from JSON text. {"ok", "reason", "stage"}: the stage is null
## when the definition is rejected, and "reason" says why.
static func build_text(text: String) -> Dictionary:
	return _wrap(StageDefScript.validate_text(text))

## Builds a stage from a parsed definition (validated here; an invalid one is
## never built). Same result shape as `build_text()`.
static func build(data: Variant) -> Dictionary:
	return _wrap(StageDefScript.validate(data))

## The definition a stage was built from, in its JSON shape, or {} for a
## built-in stage (#1049).
static func def_of(stage: Node) -> Dictionary:
	if stage == null or not stage.has_meta(DEF_META):
		return {}
	var def: Variant = stage.get_meta(DEF_META)
	return def if def is Dictionary else {}

## A built stage (not yet in the tree) as a PackedScene the rotation can hold
## like a built-in one; its definition rides along as metadata (#1049). Null
## (and an error) if packing fails.
static func pack(stage: Node2D) -> PackedScene:
	for child in stage.get_children():
		child.owner = stage
	var scene := PackedScene.new()
	var err: Error = scene.pack(stage)
	if err != OK:
		push_error("StageBuilder: packing '%s' failed (%s)" % [stage.name, error_string(err)])
		return null
	return scene

## Builds from a definition `StageDef.validate()` already accepted (its "def",
## vectors and all), without checking it a second time (#1049: the Online
## client validates once on receipt).
static func build_valid(def: Dictionary) -> Node2D:
	return _build_valid(def)

static func _wrap(checked: Dictionary) -> Dictionary:
	if not bool(checked["ok"]):
		return {"ok": false, "reason": checked["reason"], "stage": null}
	return {"ok": true, "reason": "", "stage": _build_valid(checked["def"])}

static func _node_name(stage_name: String) -> String:
	var out: String = stage_name.validate_node_name()
	return out if out != "" else "CustomStage"

## The skyline seed Stage.gd gives a stage named `stage_name` without its own.
static func skyline_seed(stage_name: String) -> int:
	return hash(_node_name(stage_name))

## One part node from its catalogue entry (StageDef.CATALOGUE): the entry's scene,
## a shape's outline (#1401), else its size if sized, its rotation if given, and each param set on the node by
## its spec's "prop" (default: the param's name). A param left out takes its
## spec's default. A choice with "values" sets the chosen option's value, and a
## path mover (#1404) is placed where its motion starts. The kill floor is named
## `KillZone`, which RoundManager rises.
static func _build_part(i: int, part: Dictionary) -> Node2D:
	var type: String = part["type"]
	var entry: Dictionary = StageDefScript.CATALOGUE[type]
	var node: Node2D = (load(entry["scene"]) as PackedScene).instantiate() as Node2D
	node.name = "KillZone" if type == StageDefScript.KILL_FLOOR else "Part%d" % i
	var geometry: Dictionary = StageDefScript.part_geometry(part)
	if entry.has("shape"):
		node.set("outline", StageDefScript.local_outline(part))
	elif entry["sized"]:
		node.set("size", geometry["size"])
	var given: Dictionary = part.get("params", {})
	var specs: Dictionary = entry["params"]
	for key: String in specs:
		var spec: Dictionary = specs[key]
		if bool(entry.get("pair", false)):
			break # the other end is a node of its own (`_build_exit()`)
		var value: Variant = given.get(key, spec.get("default"))
		if bool(spec.get("aim", false)):
			value = Vector2.from_angle(deg_to_rad(float(value)))
		if spec.has("values"):
			value = spec["values"][(spec["options"] as Array).find(value)]
		if spec["type"] == "points":
			value = PackedVector2Array(value)
		node.set(String(spec.get("prop", key)), value)
	if part.has("rotation"):
		node.rotation = geometry["angle"]
	node.position = (geometry["pos"] as Vector2) + StageDefScript.start_offset(part)
	if entry.has("hazard"): # custom hazards share a grace (#1406)
		node.set("capped", true)
	if part["type"] == "CrumblingLedge": # never turns solid round a fighter (#1406)
		node.set("waits_for_room", true)
	if entry.has("wind"): # custom wind, limited by direction and overlap (#1403)
		node.set("capped", true)
		if StageDefScript.wind_kind(part["type"]) == "gust": # the whole view, wherever its marker sits
			node.set("size", StageDefScript.GUST_SIZE)
			node.position = Vector2.ZERO
	return node

## The other end of the pair `parts[i]`, built as `node`: the two are linked and
## given the pair's number and colour (#1407).
static func _build_exit(node: Node2D, parts: Array, i: int) -> Node2D:
	var other: Node2D = (load(node.scene_file_path) as PackedScene).instantiate() as Node2D
	other.name = "%sB" % node.name
	var ends: PackedVector2Array = StageDefScript.pair_ends(parts[i])
	other.position = ends[1]
	var number: int = StageDefScript.pair_number(parts, i)
	for end: Node2D in [node, other]:
		end.set("radius", StageDefScript.TELEPORTER_RADIUS)
		end.set("number", number)
		end.set("ring_color", StageDefScript.pair_color(number))
	node.set("twin", NodePath("../%s" % other.name))
	other.set("twin", NodePath("../%s" % node.name))
	return other

static func _build_valid(def: Dictionary) -> Node2D:
	var stage := Node2D.new()
	stage.set_script(StageScript)
	stage.name = _node_name(def["name"])
	stage.set_meta("custom_stage_name", def["name"])
	stage.set_meta(DEF_META, StageDefScript.to_json_data(def))
	# #1410: a Soccer or Capture the Flag tag counts once the objects are all there.
	var weights: Dictionary = {}
	for mode: String in def["modes"]:
		if not (GameModesScript.needs_own_stages(mode) and not StageDefScript.mode_missing(def, mode).is_empty()):
			weights[mode] = TAGGED_MODE_WEIGHT
	if not weights.is_empty():
		weights["_other"] = OTHER_MODE_WEIGHT
		stage.mode_weights = weights
	stage.hill_moves = bool(def.get("hill_moves", false))
	# #1409: a Large stage, which the rotation gives only to big enough rounds.
	if def.get("size", "") == StageDefScript.SIZE_LARGE:
		stage.view_size = StageDefScript.LARGE_VIEW
	# #1409: a chosen background shows just what was picked, without dressing.
	var background: Dictionary = def.get("background", {})
	if not background.is_empty():
		stage.background_dressing = false
		if background.has("layers"):
			stage.background_layers = PackedStringArray(background["layers"])
		stage.sky_preset = String(background.get("sky", ""))
		stage.background_seed = int(background.get("seed", 0))
	var parts: Array = def["parts"]
	for i in parts.size():
		var node: Node2D = _build_part(i, parts[i])
		if StageDefScript.is_mode_object(parts[i]["type"]):
			node.name = StageDefScript.mode_node_name(parts, i)
		stage.add_child(node)
		if StageDefScript.is_pair(parts[i]["type"]):
			stage.add_child(_build_exit(node, parts, i))
	var spawns: Array = def["spawns"]
	for i in spawns.size():
		var marker := Marker2D.new()
		marker.name = "Spawn%d" % i
		marker.position = spawns[i]
		stage.add_child(marker)
	var weapon_spawns: Array = def.get("weapon_spawns", [])
	for i in weapon_spawns.size():
		var marker := Marker2D.new()
		marker.name = "PickupSpawn%d" % i
		marker.position = weapon_spawns[i]
		stage.add_child(marker)
	return stage
