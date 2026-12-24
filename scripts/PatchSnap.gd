extends RefCounted

## Laying surface patches (#1405: ice, mud, speed strip, conveyor) on platforms,
## for the stage editor. Static; preload by path (CLAUDE.md).
##
## Whether a patch is stuck to a platform is never stored: it is read from where
## they are. A patch is stuck when its underside lies on one of the platform's
## faces, at that face's angle, with its middle on the face. A platform here is
## anything that stands still and carries fighters: `Platform` and the shapes
## (#1401), never a mover, wind, the kill floor or another patch.

const StageDefScript := preload("res://scripts/StageDef.gd")

## The steepest face (degrees from level) a patch is laid on.
const MAX_TILT: float = 60.0
## How far (px, degrees) a stuck patch may be off its face: rounding, no more.
const REST_SLACK: float = 0.5
const ANGLE_SLACK: float = 0.1

static func is_host(part: Dictionary) -> bool:
	return part.get("type") == "Platform" or StageDefScript.is_shape(part.get("type"))

## A platform's faces in the world, one per edge of its outline and in that
## order, as [left end, right end] seen from outside with the platform below.
static func faces(part: Dictionary) -> Array[PackedVector2Array]:
	var outline: PackedVector2Array = StageDefScript.world_outline(part)
	var twice: float = 0.0
	for k in outline.size():
		twice += outline[k].cross(outline[(k + 1) % outline.size()])
	var out: Array[PackedVector2Array] = []
	for k in outline.size():
		var edge := PackedVector2Array([outline[k], outline[(k + 1) % outline.size()]])
		if twice < 0.0: # an outline drawn the other way round
			edge.reverse()
		out.append(edge)
	return out

## Whether a patch at least `least` px wide can be laid on `face`: it looks up,
## and is long enough.
static func _is_top(face: PackedVector2Array, least: float) -> bool:
	var along: Vector2 = face[1] - face[0]
	return along.length() >= least and absf(rad_to_deg(along.angle())) <= MAX_TILT + ANGLE_SLACK

## The platform top nearest to `p`, or an empty array without one.
static func nearest_top(hosts: Array, p: Vector2, least: float) -> PackedVector2Array:
	var best := PackedVector2Array()
	var nearest: float = INF
	for part: Dictionary in hosts:
		if not is_host(part):
			continue
		for face: PackedVector2Array in faces(part):
			var away: float = Geometry2D.get_closest_point_to_segment(p, face[0], face[1]).distance_to(p)
			if away < nearest and _is_top(face, least):
				nearest = away
				best = face
	return best

## Where a `size` patch lies on `face` with its middle nearest to `p`: {"pos",
## "size", "rotation"} in JSON shape. It is trimmed to the face, never under
## `least`, and stepped along it by `step` px.
static func laid(face: PackedVector2Array, p: Vector2, size: Vector2, least: float, step: float) -> Dictionary:
	var along: Vector2 = face[1] - face[0]
	var length: float = along.length()
	var way: Vector2 = along / length
	var width: float = maxf(minf(size.x, length), least)
	var left: float = snappedf((p - face[0]).dot(way) - width * 0.5, step) if step > 0.0 else (p - face[0]).dot(way) - width * 0.5
	left = clampf(left, minf(0.0, length - width), maxf(0.0, length - width)) if width <= length else (length - width) * 0.5
	var centre: Vector2 = face[0] + way * (left + width * 0.5) + way.orthogonal() * size.y * 0.5
	return _placed(centre, Vector2(width, size.y), rad_to_deg(way.angle()))

## A patch `tall` px high drawn along `face` from beside `a` to beside `b`, its
## ends on `step`; at least `least` long, from `a`. As `laid()` gives it.
static func drawn(face: PackedVector2Array, a: Vector2, b: Vector2, tall: float, least: float, step: float) -> Dictionary:
	var length: float = face[0].distance_to(face[1])
	var way: Vector2 = (face[1] - face[0]) / length
	var from: float = clampf(snappedf((a - face[0]).dot(way), step), 0.0, length)
	var to: float = clampf(snappedf((b - face[0]).dot(way), step), 0.0, length)
	if absf(to - from) < least:
		to = from + (least if (b - a).dot(way) >= 0.0 else -least)
	return laid(face, face[0] + way * (from + to) * 0.5, Vector2(absf(to - from), tall), least, 0.0)

## The face of `host` that `patch` is stuck to, or -1.
static func resting_on(patch: Dictionary, host: Dictionary) -> int:
	var geometry: Dictionary = StageDefScript.part_geometry(patch)
	var angle: float = geometry["angle"]
	var under: Vector2 = (geometry["pos"] as Vector2) + Vector2.DOWN.rotated(angle) * (geometry["size"] as Vector2).y * 0.5
	var edges: Array[PackedVector2Array] = faces(host)
	for k in edges.size():
		var along: Vector2 = edges[k][1] - edges[k][0]
		if absf(rad_to_deg(angle_difference(along.angle(), angle))) <= ANGLE_SLACK \
				and Geometry2D.get_closest_point_to_segment(under, edges[k][0], edges[k][1]).distance_to(under) <= REST_SLACK:
			return k
	return -1

## `patch`, stuck to `host` as it was, where it goes now that the platform is
## `now`. Moved or turned, the platform takes it along; with another outline it
## stays where it is along the same face, trimmed to it (with a corner more or
## less: along the nearest top, or as it was when nothing under it changed).
static func followed(patch: Dictionary, host: Dictionary, now: Dictionary, least: float) -> Dictionary:
	var out: Dictionary = patch.duplicate(true)
	var geometry: Dictionary = StageDefScript.part_geometry(patch)
	var pos: Vector2 = geometry["pos"]
	var size: Vector2 = geometry["size"]
	var was_outline: PackedVector2Array = StageDefScript.local_outline(host)
	var outline: PackedVector2Array = StageDefScript.local_outline(now)
	if outline == was_outline:
		var shift: Transform2D = _frame(now) * _frame(host).affine_inverse()
		out.merge(_placed(shift * pos, size, rad_to_deg(float(geometry["angle"]) + shift.get_rotation())), true)
		return _level(out)
	var face := PackedVector2Array()
	if outline.size() == was_outline.size():
		face = faces(now)[resting_on(patch, host)]
	elif resting_on(patch, now) < 0:
		face = nearest_top([now], pos, least)
	if not face.is_empty():
		out.merge(laid(face, pos, size, least, 0.0), true)
	return _level(out)

static func _frame(part: Dictionary) -> Transform2D:
	var geometry: Dictionary = StageDefScript.part_geometry(part)
	return Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2)

## Kept inside the bounds, and rounded to three decimals: no trace of the turning
## in a size, or in an angle that came back to level.
static func _placed(centre: Vector2, size: Vector2, degrees: float) -> Dictionary:
	degrees = wrapf(degrees, -180.0, 180.0)
	var limit: Vector2 = Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y) \
			- StageDefScript.half_extents(size, deg_to_rad(degrees))
	centre = centre.clamp(-limit, limit)
	return {"pos": _short(centre), "size": _short(size), "rotation": String.num(degrees, 3).to_float() + 0.0}

## In the single precision a stage file reads back with, as StageEditor._arr().
static func _short(v: Vector2) -> Array:
	var near := Vector2(String.num(v.x, 3).to_float(), String.num(v.y, 3).to_float())
	return [float(near.x), float(near.y)]

## A level part carries no "rotation".
static func _level(part: Dictionary) -> Dictionary:
	if is_zero_approx(float(part.get("rotation", 0.0))):
		part.erase("rotation")
	return part
