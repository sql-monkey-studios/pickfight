extends RefCounted
## Baked stage preview images (#647): art/stage_previews/<StageName>.png, made
## by tools/capture_stage_previews.gd. Consumers preload this script by path.
const StageDefScript := preload("res://scripts/StageDef.gd")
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

## #1047: a drawn preview of a custom stage (a definition in JSON shape, as
## `StageDef.to_json_data()` gives), which has no baked art: sky, each part in
## its catalogue colour at its own angle (one-way ones lighter), the kill floor's
## line and the spawn points, framed on their bounds. Null for anything that is
## not a definition.
static func draw_preview(def: Dictionary) -> Texture2D:
	if not def.get("parts") is Array or not def.get("spawns") is Array:
		return null
	var shapes: Array[Dictionary] = []
	var kinds: Array[Color] = []
	var kill_y: float = NAN
	var bounds := Rect2()
	var first: bool = true
	for part: Variant in def["parts"]:
		if not part is Dictionary or not part.get("pos") is Array:
			continue
		if part.get("type") == StageDefScript.KILL_FLOOR:
			kill_y = float(part["pos"][1])
			continue
		var geometry: Dictionary = StageDefScript.part_geometry(part)
		if geometry["size"] == Vector2.ZERO:
			geometry["size"] = Vector2(8, 8)
		var box := Rect2(geometry["pos"], Vector2.ZERO)
		for corner: Vector2 in StageDefScript.geometry_corners(geometry):
			box = box.expand(corner)
		shapes.append(geometry)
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
	for y in SIZE.y:
		image.fill_rect(Rect2i(0, y, SIZE.x, 1), SKY_TOP.lerp(SKY_BOTTOM, float(y) / SIZE.y))
	for i in shapes.size():
		_fill_shape(image, shapes[i], scale, offset, kinds[i])
	if not is_nan(kill_y):
		var ky: int = clampi(roundi(kill_y * scale + offset.y), 0, SIZE.y - 3)
		image.fill_rect(Rect2i(0, ky, SIZE.x, 3), KILL)
	for v: Vector2 in spawns:
		var c: Vector2i = (v * scale + offset).round()
		image.fill_rect(Rect2i(c - Vector2i(3, 3), Vector2i(6, 6)), SPAWN)
	return ImageTexture.create_from_image(image)

## One part's box on the preview `image`, at least 2 px on a side.
static func _fill_shape(image: Image, geometry: Dictionary, scale: float, offset: Vector2, color: Color) -> void:
	var pos: Vector2 = (geometry["pos"] as Vector2) * scale + offset
	var size: Vector2 = (geometry["size"] as Vector2) * scale
	if is_zero_approx(float(geometry["angle"])):
		image.fill_rect(Rect2i((pos - size * 0.5).round(), Vector2i(maxi(2, roundi(size.x)), maxi(2, roundi(size.y)))), color)
		return
	var corners: PackedVector2Array = StageDefScript.geometry_corners({"pos": pos, "size": size.max(Vector2(2, 2)), "angle": geometry["angle"]})
	var box := Rect2(corners[0], Vector2.ZERO)
	for corner: Vector2 in corners:
		box = box.expand(corner)
	for y in range(maxi(0, floori(box.position.y)), mini(SIZE.y, ceili(box.end.y))):
		for x in range(maxi(0, floori(box.position.x)), mini(SIZE.x, ceili(box.end.x))):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), corners):
				image.set_pixel(x, y, color)
