extends RefCounted

## Issue #1299: a bot's map of a stage, for getting between its levels.
##
## Built once a stage read (`Bot._read_stage`) from the stage's fixed terrain:
## every rectangle collision shape on a `StaticBody2D` that is not one of
## `SKIP_SCRIPTS` (parts that move, turn, break or give way) gives the face that
## points most upward as a **surface**, level or sloped, when that face is tilted
## no more than MAX_WALK_SLOPE (#1400). A shape part (#1401) gives every edge of
## its outline that faces up no more steeply than that, a run of them (a dome)
## straightened to within SHAPE_FLAT. Level tops at the same height that touch
## or overlap merge into one; a surface with no open space just above it (buried
## under other terrain) is left out. Bounce pads are not surfaces; they are
## where a launch link starts.
##
## Links between surfaces, each with the point the bot heads for to take it
## (`start`) and where it arrives (`land`); a link whose landing point is inside
## terrain is left out. DROP, LEAP, CLIMB and PAD measure from the surfaces' end
## heights:
## - **WALK** (#1400): between a sloped surface and any surface it touches or
##   sinks into (within WALK_MEET), at an end or in the middle of it.
## - **DROP**: walk off an end of A and land on B below, the body falling no more
##   than the bot's MAX_DROP, when no bounce pad is in the way of the landing (a
##   pad throws the bot back up).
## - **LEAP**: from an end of A across a gap of up to LEAP_GAP to a ledge B no
##   more than LEAP_DROP lower (Summit's tower to its steps: the gap between is
##   over a pad, so only a jump across gets down).
## - **CLIMB**: from an end of A up to a ledge B at most CLIMB_RISE higher whose
##   near end is within CLIMB_GAP. Kept short: Summit's 60-70 px climbs across
##   50-70 px gaps failed too often to route through.
## - **PAD**: from a level pad set in A, a launch up to any surface B whose near
##   end is within PAD_REACH of the launch column and within the launch height.
##
## `next_hop` runs a cheapest-path search (the walk to each link, a cost per link,
## and the last walk to the goal itself) and returns the first link of the route.
## The bot steers to it with the moves it already has; with no route it uses its
## own rules.
##
## Preloaded by path (`Bot.gd`), never referenced by `class_name` (CLAUDE.md).

const DROP: int = 0
const LEAP: int = 1
const CLIMB: int = 2
const PAD: int = 3
const WALK: int = 4

## #1400: the steepest slope (degrees) a bot plans on walking: what it is shown
## to climb (`bot_crosses_a_stage_by_its_only_ramp_1400`).
const MAX_WALK_SLOPE: float = 30.0
## Surfaces within this of each other (px), up or along, meet: a lip no higher
## than a body's radius is rolled over.
const WALK_MEET: float = 24.0
## How far on to the next surface a walk link aims, and the least it needs.
const WALK_IN: float = 48.0
const WALK_ROOM: float = 8.0
## A surface whose ends differ by less than this (px) is level.
const LEVEL: float = 0.5

## Parts that are no fixed terrain to plan on.
const SKIP_SCRIPTS: Array[Script] = [
	preload("res://scripts/MovingPlatform.gd"), preload("res://scripts/RotatingPlatform.gd"),
	preload("res://scripts/BreakableWall.gd"), preload("res://scripts/FallingRock.gd"),
	preload("res://scripts/CrumblingLedge.gd"), preload("res://scripts/CollapsingFloor.gd"),
]
const PAD_SCRIPT: Script = preload("res://scripts/BouncePad.gd")
const SHAPE_SCRIPT: Script = preload("res://scripts/ShapePart.gd")
## A shape's walkable edges stay within this (px) of the surfaces made of them,
## and one rising less than this is level.
const SHAPE_FLAT: float = 4.0

## Gaps and heights a bot can manage (px).
const LEAP_GAP: float = 90.0
const LEAP_DROP: float = 130.0
const CLIMB_RISE: float = 50.0
const CLIMB_GAP: float = 60.0
const PAD_REACH: float = 60.0
## A pad is set in the surface whose top is within this of the pad's top.
const PAD_IN_SURFACE: float = 40.0
## A pad counts as under a landing when its centre is no more than this below it.
const PAD_UNDER_LANDING: float = 20.0
## The body's radius, and how far past an end the bot aims to be off it.
const BODY_RADIUS: float = 24.0
const PAST_END: float = 10.0
## Tops this close in height, touching or overlapping along x, are one surface.
const SAME_LEVEL: float = 4.0
## A point counts as on a surface when its ground is this close to the top.
const ON_SURFACE: float = 8.0
## How far above a top the open-space check looks (a body's width, less a little).
const OPEN_ABOVE: float = 20.0
## What a link costs over and above the walk to it, in px of walking.
const COST: Dictionary = {DROP: 60.0, LEAP: 220.0, CLIMB: 260.0, PAD: 180.0, WALK: 10.0}

## Each surface: {"x0", "x1", "y0", "y1"}, the heights at its left and right ends.
var surfaces: Array[Dictionary] = []
## Each link: {"kind", "from", "to", "start": Vector2, "land": Vector2, "pad": Node2D or null}.
var links: Array[Dictionary] = []

var _space: PhysicsDirectSpaceState2D = null
var _exclude: Array[RID] = []

## Forgets the map (a stage with nothing to read).
func clear() -> void:
	surfaces.clear()
	links.clear()

## Reads `stage` in `space` (`exclude`: the players' bodies). `pads` are the
## stage's bounce pads; `launch_x` gives the clear launch x for one
## (Callable(pad) -> float) and `launch_height` how high it throws
## (Callable(pad) -> float). `max_drop`: the furthest the bot's body may fall.
func build(stage: Node, space: PhysicsDirectSpaceState2D, exclude: Array[RID], pads: Array[Node2D],
		launch_x: Callable, launch_height: Callable, max_drop: float) -> void:
	clear()
	if stage == null or space == null:
		return
	_space = space
	_exclude = exclude
	for node: Node in stage.find_children("*", "StaticBody2D", true, false):
		var script: Script = node.get_script()
		if script == PAD_SCRIPT or script in SKIP_SCRIPTS:
			continue
		if script == SHAPE_SCRIPT:
			var body := node as Node2D
			_add_shape_faces(body.global_transform * (node.get("outline") as PackedVector2Array))
			continue
		for child: Node in node.get_children():
			if not (child is CollisionShape2D) or not ((child as CollisionShape2D).shape is RectangleShape2D):
				continue
			var shape := child as CollisionShape2D
			if shape.disabled:
				continue
			var size: Vector2 = (shape.shape as RectangleShape2D).size * shape.global_scale.abs()
			var face: Dictionary = _up_face(shape.global_position, size, shape.global_rotation)
			if not face.is_empty():
				surfaces.append(face)
	_merge()
	surfaces = surfaces.filter(func(s: Dictionary) -> bool: return _open_above(s))
	surfaces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var top_a: float = minf(a["y0"], a["y1"])
		var top_b: float = minf(b["y0"], b["y1"])
		return top_a < top_b or (top_a == top_b and a["x0"] < b["x0"]))
	_link_ends(pads, max_drop)
	_link_pads(pads, launch_x, launch_height)
	_link_walks()
	links = links.filter(func(l: Dictionary) -> bool: return _free(l["land"]))

## The height of surface `s` at `x`, held at its end heights past its ends.
static func y_at(s: Dictionary, x: float) -> float:
	var span: float = s["x1"] - s["x0"]
	if span <= 0.0:
		return s["y0"]
	return lerpf(s["y0"], s["y1"], clampf((x - s["x0"]) / span, 0.0, 1.0))

static func is_level(s: Dictionary) -> bool:
	return absf(s["y1"] - s["y0"]) < LEVEL

## The face of a `size` box at `at`, turned `turn` radians, that points most
## upward, as a surface; {} when that face is steeper than MAX_WALK_SLOPE.
static func _up_face(at: Vector2, size: Vector2, turn: float) -> Dictionary:
	if is_zero_approx(turn):
		var top: float = at.y - size.y * 0.5
		return {"x0": at.x - size.x * 0.5, "x1": at.x + size.x * 0.5, "y0": top, "y1": top}
	# The four faces' outward normals, a quarter turn apart, from the top one.
	var face: int = 0
	for k in range(1, 4):
		if Vector2.UP.rotated(turn + k * PI * 0.5).y < Vector2.UP.rotated(turn + face * PI * 0.5).y:
			face = k
	var normal: Vector2 = Vector2.UP.rotated(turn + face * PI * 0.5)
	if absf(rad_to_deg(Vector2.UP.angle_to(normal))) > MAX_WALK_SLOPE + 0.1:
		return {}
	var out_by: float = size.y * 0.5 if face % 2 == 0 else size.x * 0.5
	var half: float = size.x * 0.5 if face % 2 == 0 else size.y * 0.5
	var along := Vector2(-normal.y, normal.x) # rightward, as the normal points up
	var left: Vector2 = at + normal * out_by - along * half
	var right: Vector2 = at + normal * out_by + along * half
	var y1: float = left.y if absf(right.y - left.y) < LEVEL else right.y
	return {"x0": left.x, "x1": right.x, "y0": left.y, "y1": y1}

## The walkable surfaces of a shape's `outline` (world points): each run of
## edges that face up no more steeply than MAX_WALK_SLOPE, straightened.
func _add_shape_faces(outline: PackedVector2Array) -> void:
	var n: int = outline.size()
	var twice: float = 0.0
	for i in n:
		twice += outline[i].cross(outline[(i + 1) % n])
	var points: PackedVector2Array = outline.duplicate()
	if twice < 0.0: # clockwise on screen, so a top edge runs left to right
		points.reverse()
	var walkable: Array[bool] = []
	for i in n:
		var edge: Vector2 = points[(i + 1) % n] - points[i]
		var normal := Vector2(edge.y, -edge.x)
		walkable.append(absf(rad_to_deg(Vector2.UP.angle_to(normal))) <= MAX_WALK_SLOPE + 0.1)
	var start: int = walkable.find(false) # a closed outline always has one
	if start < 0:
		return
	var run := PackedVector2Array()
	for k in range(1, n + 1):
		var i: int = (start + k) % n
		if walkable[i]:
			if run.is_empty():
				run.append(points[i])
			run.append(points[(i + 1) % n])
		elif not run.is_empty():
			_add_run(run)
			run = PackedVector2Array()

## `run` (a left-to-right line of walkable edges) as straight surfaces: split at
## the point furthest from the chord until all lie within SHAPE_FLAT of it.
func _add_run(run: PackedVector2Array) -> void:
	var last: int = run.size() - 1
	var furthest: int = -1
	var off: float = SHAPE_FLAT
	for i in range(1, last):
		var away: float = run[i].distance_to(Geometry2D.get_closest_point_to_segment(run[i], run[0], run[last]))
		if away > off:
			furthest = i
			off = away
	if furthest >= 0:
		_add_run(run.slice(0, furthest + 1))
		_add_run(run.slice(furthest))
		return
	var y0: float = run[0].y
	var y1: float = run[last].y
	if run[last].x - run[0].x < WALK_ROOM:
		return
	if absf(y1 - y0) < SHAPE_FLAT: # level, at the highest it gets
		for p: Vector2 in run:
			y0 = minf(y0, p.y)
		y1 = y0
	surfaces.append({"x0": run[0].x, "x1": run[last].x, "y0": y0, "y1": y1})

## The surface a point stands over: the one that is at `ground_y` (the ground
## the caller found straight below the point) at its x, or -1. Where a slope
## meets another surface, the one nearer the ground.
func surface_at(x: float, ground_y: float) -> int:
	var found: int = -1
	var found_off: float = INF
	for i in surfaces.size():
		var s: Dictionary = surfaces[i]
		var off: float = absf(y_at(s, x) - ground_y)
		if off > ON_SURFACE or x < s["x0"] - 1.0 or x > s["x1"] + 1.0:
			continue
		if found < 0 or (off < found_off and not (is_level(s) and is_level(surfaces[found]))):
			found = i
			found_off = off
	return found

## The first link of the cheapest route from surface `from` (the bot at x
## `from_x`) to the goal at x `goal_x` on surface `to`, or an empty Dictionary
## when there is none or the two are the same surface.
func next_hop(from: int, from_x: float, to: int, goal_x: float) -> Dictionary:
	if from < 0 or to < 0 or from == to:
		return {}
	var best: Dictionary = {from: 0.0}
	var at_x: Dictionary = {from: from_x}
	var first: Dictionary = {}
	var open: Array[int] = [from]
	var done: Dictionary = {}
	# The links by the surface they leave: a stage of many shapes has thousands.
	var leaving: Dictionary = {}
	for link: Dictionary in links:
		var of: int = link["from"]
		if not leaving.has(of):
			leaving[of] = []
		(leaving[of] as Array).append(link)
	while not open.is_empty():
		var cur: int = open[0]
		for o: int in open:
			if float(best[o]) < float(best[cur]):
				cur = o
		open.erase(cur)
		if cur == to:
			return first.get(cur, {})
		done[cur] = true
		for link: Dictionary in leaving.get(cur, []):
			if done.has(link["to"]):
				continue
			var nxt: int = link["to"]
			var land_x: float = (link["land"] as Vector2).x
			var cost: float = float(best[cur]) + absf((link["start"] as Vector2).x - float(at_x[cur])) + float(COST[link["kind"]])
			if nxt == to:
				cost += absf(goal_x - land_x)   # and the walk on to the goal
			if not best.has(nxt) or cost < float(best[nxt]):
				best[nxt] = cost
				at_x[nxt] = land_x
				first[nxt] = first[cur] if first.has(cur) else link
				if not open.has(nxt):
					open.append(nxt)
	return {}

## Merges level tops at the same height that touch or overlap, until none do.
func _merge() -> void:
	var changed: bool = true
	while changed:
		changed = false
		for i in surfaces.size():
			for j in range(i + 1, surfaces.size()):
				var a: Dictionary = surfaces[i]
				var b: Dictionary = surfaces[j]
				if is_level(a) and is_level(b) and absf(a["y0"] - b["y0"]) <= SAME_LEVEL and b["x0"] <= a["x1"] and b["x1"] >= a["x0"]:
					a["x0"] = minf(a["x0"], b["x0"])
					a["x1"] = maxf(a["x1"], b["x1"])
					a["y0"] = minf(a["y0"], b["y0"])
					a["y1"] = a["y0"]
					surfaces.remove_at(j)
					changed = true
					break
			if changed:
				break

## Whether a surface has open space just above it somewhere along it (its middle
## or near either end): one buried under other terrain is no surface.
func _open_above(s: Dictionary) -> bool:
	var inset: float = minf(BODY_RADIUS, (s["x1"] - s["x0"]) * 0.5)
	for x: float in [s["x0"] + inset, (s["x0"] + s["x1"]) * 0.5, s["x1"] - inset]:
		if _free(Vector2(x, y_at(s, x) - OPEN_ABOVE)):
			return true
	return false

## Whether `point` is outside all terrain.
func _free(point: Vector2) -> bool:
	if _space == null:
		return true
	var query := PhysicsPointQueryParameters2D.new()
	query.position = point
	query.collision_mask = 1
	query.exclude = _exclude
	return _space.intersect_point(query, 1).is_empty()

func _link_ends(pads: Array[Node2D], max_drop: float) -> void:
	# Between surface tops: the body falls from its centre, BODY_RADIUS above.
	var top_drop: float = max_drop - BODY_RADIUS
	for i in surfaces.size():
		var a: Dictionary = surfaces[i]
		for d: float in [-1.0, 1.0]:
			var end: float = a["x1"] if d > 0.0 else a["x0"]
			var end_y: float = y_at(a, end)
			# A slope's end sunk into other terrain is no place to leave it from.
			if not is_level(a) and not _free(Vector2(end, end_y - OPEN_ABOVE)):
				continue
			var off := Vector2(end + d * (BODY_RADIUS + PAST_END), end_y - BODY_RADIUS)
			# DROP: the highest surface under the column just past the end.
			var landing: int = -1
			var landing_y: float = INF
			for j in surfaces.size():
				var b: Dictionary = surfaces[j]
				var y: float = y_at(b, off.x)
				if j == i or y <= end_y or y - end_y > top_drop:
					continue
				if off.x < b["x0"] or off.x > b["x1"]:
					continue
				if y < landing_y:
					landing = j
					landing_y = y
			if landing >= 0 and not _pad_between(pads, off.x, end_y, landing_y):
				links.append({"kind": DROP, "from": i, "to": landing, "start": off,
						"land": Vector2(off.x, landing_y - BODY_RADIUS), "pad": null})
			for j in surfaces.size():
				if j == i:
					continue
				var b: Dictionary = surfaces[j]
				var near: float = b["x0"] if d > 0.0 else b["x1"]
				var near_y: float = y_at(b, near)
				var gap: float = (near - end) * d
				var on_x: float = near + d * (BODY_RADIUS + PAST_END)
				var onto := Vector2(on_x, y_at(b, on_x) - BODY_RADIUS)
				var start := Vector2(end - d * BODY_RADIUS, y_at(a, end - d * BODY_RADIUS) - BODY_RADIUS)
				# LEAP: across a gap to a ledge a little lower.
				if gap > 0.0 and gap <= LEAP_GAP and near_y > end_y and near_y - end_y <= LEAP_DROP:
					links.append({"kind": LEAP, "from": i, "to": j, "start": start, "land": onto, "pad": null})
				# CLIMB: up to a ledge whose near end is close.
				elif gap >= -BODY_RADIUS and gap <= CLIMB_GAP and near_y < end_y and end_y - near_y <= CLIMB_RISE:
					links.append({"kind": CLIMB, "from": i, "to": j, "start": start, "land": onto, "pad": null})

func _link_pads(pads: Array[Node2D], launch_x: Callable, launch_height: Callable) -> void:
	for pad: Node2D in pads:
		if not is_instance_valid(pad) or not is_zero_approx(pad.global_rotation):
			continue
		var top: float = pad.global_position.y - _pad_half(pad).y
		var lx: float = launch_x.call(pad)
		# The surface the pad is set in: the nearest top to the pad's that spans its column.
		var under: int = -1
		for i in surfaces.size():
			var s: Dictionary = surfaces[i]
			var off: float = absf(y_at(s, lx) - top)
			if off > PAD_IN_SURFACE or lx < s["x0"] - PAD_REACH or lx > s["x1"] + PAD_REACH:
				continue
			if under < 0 or off < absf(y_at(surfaces[under], lx) - top):
				under = i
		if under < 0:
			continue
		var height: float = launch_height.call(pad)
		for j in surfaces.size():
			if j == under:
				continue
			var b: Dictionary = surfaces[j]
			var near: float = b["x1"] if b["x1"] < lx else (b["x0"] if b["x0"] > lx else lx)
			var near_y: float = y_at(b, near)
			if near_y >= top or top - near_y > height:
				continue
			if absf(near - lx) > PAD_REACH or (b["x0"] <= lx and b["x1"] >= lx):
				continue
			var side: float = signf(near - lx)
			var on_x: float = near + side * (BODY_RADIUS + PAST_END)
			links.append({"kind": PAD, "from": under, "to": j, "start": Vector2(lx, pad.global_position.y),
					"land": Vector2(on_x, y_at(b, on_x) - BODY_RADIUS), "pad": pad})

## WALK links (#1400): each way between a slope and whatever it meets.
func _link_walks() -> void:
	for i in surfaces.size():
		for j in surfaces.size():
			var a: Dictionary = surfaces[i]
			var b: Dictionary = surfaces[j]
			if i == j or (is_level(a) and is_level(b)):
				continue
			var meet: float = _meet_x(a, b)
			if is_nan(meet):
				continue
			# On along `b`: up it when it is a slope with room above the meeting
			# point, else the way `a` was leading; the other way if there is no room.
			var onward: float = 1.0 if meet >= (a["x0"] + a["x1"]) * 0.5 else -1.0
			if not is_level(b):
				var uphill: float = 1.0 if b["y1"] < b["y0"] else -1.0
				onward = uphill if _room(b, meet, uphill) >= WALK_IN else -uphill
			if _room(b, meet, onward) < WALK_ROOM:
				onward = -onward
			var room: float = _room(b, meet, onward)
			if room < WALK_ROOM:
				continue
			var from_x: float = clampf(meet, a["x0"], a["x1"])
			var to_x: float = clampf(meet + onward * minf(WALK_IN, room), b["x0"], b["x1"])
			links.append({"kind": WALK, "from": i, "to": j, "start": Vector2(from_x, y_at(a, from_x) - BODY_RADIUS),
					"land": Vector2(to_x, y_at(b, to_x) - BODY_RADIUS), "pad": null})

## How far surface `s` runs from `x` toward `way` (-1 or 1).
func _room(s: Dictionary, x: float, way: float) -> float:
	return (s["x1"] - x) if way > 0.0 else (x - s["x0"])

## The x where `a` and `b` cross, or else come nearest within WALK_MEET; NAN
## when they do not meet.
func _meet_x(a: Dictionary, b: Dictionary) -> float:
	var lo: float = maxf(a["x0"], b["x0"])
	var hi: float = minf(a["x1"], b["x1"])
	if lo - hi > WALK_MEET:
		return NAN
	# Both run straight between these, so a crossing shows as a change of sign.
	var xs: Array[float] = [minf(lo, hi), maxf(lo, hi)]
	var best: float = NAN
	var best_off: float = WALK_MEET
	var last: float = y_at(a, xs[0]) - y_at(b, xs[0])
	for k in xs.size():
		var off: float = y_at(a, xs[k]) - y_at(b, xs[k])
		if k > 0 and last * off < 0.0:
			return lerpf(xs[k - 1], xs[k], last / (last - off))
		if absf(off) <= best_off:
			best = xs[k]
			best_off = absf(off)
		last = off
	return best

## Whether a bounce pad lies under x between heights `above` and `below`.
func _pad_between(pads: Array[Node2D], x: float, above: float, below: float) -> bool:
	for pad: Node2D in pads:
		if not is_instance_valid(pad):
			continue
		if absf(x - pad.global_position.x) <= _pad_half(pad).x + BODY_RADIUS \
				and pad.global_position.y > above and pad.global_position.y <= below + PAD_UNDER_LANDING:
			return true
	return false

## Half a pad's size (its `size` export, scaled), or a body's radius without one.
func _pad_half(pad: Node2D) -> Vector2:
	var size: Variant = pad.get("size")
	return (size as Vector2) * pad.global_scale.abs() * 0.5 if size is Vector2 else Vector2(BODY_RADIUS, 0.0)
