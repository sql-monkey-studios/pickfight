extends RefCounted
## Baked stage preview images (#647): art/stage_previews/<StageName>.png, made
## by tools/capture_stage_previews.gd. Consumers preload this script by path.
const StageDefScript := preload("res://scripts/StageDef.gd")
const ModeZoneScript := preload("res://scripts/ModeZone.gd")
const StageBuilderScript := preload("res://scripts/StageBuilder.gd")
const StageScript := preload("res://scripts/Stage.gd")
const StageBackgroundScript := preload("res://scripts/StageBackground.gd")
## #1409: how far a chosen background under the default sky is dimmed, here and
## on the editor's canvas: that sky may be a light one, and parts are drawn pale.
const LIGHT_SKY_SHADE: Color = Color(0.55, 0.55, 0.55)
const DIR: String = "res://art/stage_previews"
static func preview_path(stage_name: String) -> String:
	return "%s/%s.png" % [DIR, stage_name]
## The preview texture, or null when none has been baked for that stage.
static func load_preview(stage_name: String) -> Texture2D:
	var path: String = preview_path(stage_name)
	if not ResourceLoader.exists(path): return null
	return load(path) as Texture2D

## Preview size, the same as the baked ones.
const SIZE: Vector2i = Vector2i(480, 270)
const SKY_TOP: Color = Color("27304a")
const SKY_BOTTOM: Color = Color("5a6b8c")
const PLATFORM: Color = Color("e8e2d0")
const ONE_WAY: Color = Color("b9d7ff")
const KILL: Color = Color("e0503c")
const SPAWN: Color = Color("ffd23f")
const WIND: Color = Color(0.7, 0.85, 1.0)
const ZONE_STRENGTH: float = 0.55 # how much of its team colour a goal or base takes (#1410)

## #1047: a drawn preview of a custom stage (a definition in JSON shape, as
## `StageDef.to_json_data()` gives), which has no baked art: sky, each part in
## its catalogue colour at its own angle (one-way ones lighter), the kill floor's
## line and the spawn points, framed on their bounds, over the stage's chosen
## background when it has one (#1409). Null for anything that is
## not a definition.
static func draw_preview(def: Dictionary) -> Texture2D:
	if not def.get("parts") is Array or not def.get("spawns") is Array:
		return null
	var shapes: Array[PackedVector2Array] = []
	var kinds: Array[Color] = []
	var winds: Array[PackedVector2Array] = []
	var zones: Array[Array] = [] # [corners, team colour]: goals and bases (#1410)
	var marks: Array[Array] = [] # [point, colour]: flags, ball and hill spots
	var kill_y: float = NAN
	var bounds := Rect2()
	var first: bool = true
	for part: Variant in def["parts"]:
		if not part is Dictionary or not part.get("pos") is Array:
			continue
		if part.get("type") == StageDefScript.KILL_FLOOR:
			kill_y = float(part["pos"][1])
			continue
		if StageDefScript.is_mode_object(part.get("type")): # what a mode plays on, not terrain
			var spec: Dictionary = StageDefScript.CATALOGUE[part["type"]]
			var colour: Color = spec["color"]
			if (spec["params"] as Dictionary).has("team"):
				colour = ModeZoneScript.TINTS[1 if StageDefScript.setting(part, "team") == "blue" else 0]
			var corners: PackedVector2Array = StageDefScript.world_outline(part)
			var reach: Rect2 = StageDefScript.outline_box(corners)
			if corners.is_empty():
				var at := Vector2(float(part["pos"][0]), float(part["pos"][1]))
				marks.append([at, colour])
				reach = Rect2(at, Vector2.ZERO)
			else:
				zones.append([corners, colour])
			bounds = reach if first else bounds.merge(reach)
			first = false
			continue
		if StageDefScript.is_wind(part.get("type")): # air, not terrain (#1403)
			if part.get("type") != "StageGust": # it covers the whole view
				var area: PackedVector2Array = StageDefScript.wind_areas(part)[0]
				winds.append(area)
				var reach: Rect2 = StageDefScript.outline_box(area)
				bounds = reach if first else bounds.merge(reach)
				first = false
			continue
		if StageDefScript.is_pair(part.get("type")): # a disc an end, in its pair's colour (#1407)
			if not part.get("params") is Dictionary or not (part["params"] as Dictionary).get("exit") is Array:
				continue
			var color: Color = StageDefScript.pair_color(StageDefScript.pair_number(def["parts"], (def["parts"] as Array).find(part)))
			for end: Vector2 in StageDefScript.pair_ends(part):
				var disc := PackedVector2Array()
				for k in StageDefScript.CIRCLE_SIDES:
					disc.append(end + Vector2.from_angle(TAU * k / StageDefScript.CIRCLE_SIDES) * StageDefScript.TELEPORTER_RADIUS)
				shapes.append(disc)
				kinds.append(color)
				bounds = StageDefScript.outline_box(disc) if first else bounds.merge(StageDefScript.outline_box(disc))
				first = false
			continue
		var corners: PackedVector2Array = StageDefScript.world_outline(part)
		if corners.is_empty():
			continue
		var box: Rect2 = StageDefScript.outline_box(corners)
		shapes.append(corners)
		var one_way: bool = part.get("params") is Dictionary and bool((part["params"] as Dictionary).get("one_way", false))
		var entry: Dictionary = StageDefScript.CATALOGUE.get(part.get("type"), {})
		kinds.append(ONE_WAY if one_way else entry.get("color", PLATFORM) as Color)
		bounds = box if first else bounds.merge(box)
		first = false
	var spawns: Array[Vector2] = []
	for p: Variant in def["spawns"]:
		if p is Array and (p as Array).size() == 2:
			var v := Vector2(float(p[0]), float(p[1]))
			spawns.append(v)
			bounds = Rect2(v, Vector2.ZERO) if first else bounds.expand(v)
			first = false
	if first:
		bounds = Rect2(-800, -450, 1600, 900)
	bounds = bounds.grow(120.0)
	if not is_nan(kill_y):
		bounds = bounds.expand(Vector2(bounds.position.x, kill_y + 40.0))
	# Fit the bounds into SIZE, keeping the aspect.
	var scale: float = minf(SIZE.x / bounds.size.x, SIZE.y / bounds.size.y)
	var offset: Vector2 = (Vector2(SIZE) - bounds.size * scale) * 0.5 - bounds.position * scale
	var image := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var chosen: Dictionary = def["background"] if def.get("background") is Dictionary else {}
	var sky: Array[Color] = [SKY_TOP, SKY_BOTTOM]
	var mood: Dictionary = {}
	var shade := Color.WHITE
	if not chosen.is_empty():
		var preset: String = String(chosen.get("sky", ""))
		mood = StageScript.mood_of(preset, 0, false)
		if preset == "":
			shade = LIGHT_SKY_SHADE
		sky = [(mood["sky_top"] as Color) * shade, (mood["sky_bottom"] as Color) * shade]
	for y in SIZE.y:
		image.fill_rect(Rect2i(0, y, SIZE.x, 1), sky[0].lerp(sky[1], float(y) / SIZE.y))
	if not chosen.is_empty(): # the backdrop's own screen, filling the picture
		var seed_value: int = int(chosen.get("seed", StageBuilderScript.skyline_seed(String(def.get("name", "")))))
		var backdrop: Node2D = StageScript.make_backdrop(mood, StageScript.DEFAULT_SILHOUETTE,
			PackedStringArray(chosen.get("layers", StageBackgroundScript.DEFAULT_LAYERS)), seed_value,
			StageBackgroundScript.VIEW_SIZE, 0, false)
		for silhouette: Dictionary in backdrop.silhouettes():
			_fill_shape(image, silhouette["points"], SIZE.x / StageBackgroundScript.VIEW_SIZE.x, Vector2(SIZE) * 0.5,
				(silhouette["colour"] as Color) * shade)
		backdrop.free()
	for area: PackedVector2Array in winds: # faint, and under the terrain
		_fill_shape(image, area, scale, offset, sky[0].lerp(sky[1], 0.5).lerp(WIND, 0.25))
	for zone: Array in zones: # tinted, and under the terrain
		_fill_shape(image, zone[0], scale, offset, sky[0].lerp(sky[1], 0.5).lerp(zone[1], ZONE_STRENGTH))
	for i in shapes.size():
		_fill_shape(image, shapes[i], scale, offset, kinds[i])
	if not is_nan(kill_y):
		var ky: int = clampi(roundi(kill_y * scale + offset.y), 0, SIZE.y - 3)
		image.fill_rect(Rect2i(0, ky, SIZE.x, 3), KILL)
	for v: Vector2 in spawns:
		var c: Vector2i = (v * scale + offset).round()
		image.fill_rect(Rect2i(c - Vector2i(3, 3), Vector2i(6, 6)), SPAWN)
	for mark: Array in marks:
		var c: Vector2i = ((mark[0] as Vector2) * scale + offset).round()
		image.fill_rect(Rect2i(c - Vector2i(4, 4), Vector2i(8, 8)), mark[1])
	return ImageTexture.create_from_image(image)

## One part's outline on the preview `image`, at least a pixel thick: each row
## is filled between the edges it crosses.
static func _fill_shape(image: Image, corners: PackedVector2Array, scale: float, offset: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for corner: Vector2 in corners:
		points.append(corner * scale + offset)
	var box: Rect2 = StageDefScript.outline_box(points)
	var first: int = clampi(floori(box.position.y), 0, SIZE.y - 1)
	var last: int = clampi(ceili(box.end.y), first + 1, SIZE.y)
	if box.end.y < 0.0 or box.position.y > SIZE.y: # off the picture
		return
	for y in range(first, last):
		# A shape thinner than a pixel is read along its own middle.
		var inset: float = minf(box.size.y * 0.25, 0.5)
		var row: float = clampf(y + 0.5, box.position.y + inset, box.end.y - inset)
		var crossings: Array[float] = []
		for i in points.size():
			var a: Vector2 = points[i]
			var b: Vector2 = points[(i + 1) % points.size()]
			if (a.y <= row) != (b.y <= row):
				crossings.append(lerpf(a.x, b.x, (row - a.y) / (b.y - a.y)))
		crossings.sort()
		for k in range(0, crossings.size() - 1, 2):
			var from: int = roundi(crossings[k])
			image.fill_rect(Rect2i(from, y, maxi(1, roundi(crossings[k + 1]) - from), 1), color)
