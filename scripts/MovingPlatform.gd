extends AnimatableBody2D

## Moving platform stage part (issue #18: US-1, US-2, US-7, US-8).
##
## AnimatableBody2D, not StaticBody2D or CharacterBody2D: it is a kinematic
## body moved entirely by script, and with `sync_to_physics` on it reports
## that motion to the physics engine as a swept, velocity-carrying move. That
## is what lets a resting player be carried along rather than sliding out
## from under them (US-2), and what keeps a fast weapon head from tunnelling
## through it the way an unswept teleport could (US-7).
##
## `_ready()` builds the `CollisionShape2D`'s `RectangleShape2D` and the
## `Polygon2D` from `size` so a stage author places this scene, sets a
## handful of exported numbers, and never opens a sub-resource (US-8).
##
## Motion is a ping-pong between the authored position (the "near end") and
## that position plus `travel` (the "far end"), driven every physics tick by
## assigning `global_position` directly -- no `Tween`, no `AnimationPlayer`,
## so a stage's patrol is fully described by the two exported vectors and a
## duration, readable off the platform itself rather than off a side asset.
##
## #1404: a custom stage's platform follows `path_points` instead, at `speed`,
## out and back or round a loop. The path's first point is where the platform
## would be with `path_start` 0, and the node is placed where it starts
## (StageBuilder adds `path_offset()` of the start), so the first point is
## worked back from there in `_ready()`.

## The platform's collision and visual box, centred on the node.
@export var size: Vector2 = Vector2(200, 24)
## Offset of the far end of the patrol from the node's authored position.
@export var travel: Vector2 = Vector2(400, 0)
## Time, in seconds, to cross one leg of the patrol (near end to far end, or
## back).
@export var one_way_sec: float = 2.0
## When false the platform sits at its near end -- the authored position --
## until something calls `start()`. Nothing in the stage rotation calls it
## yet; it exists so a stage can place a platform that waits for a cue.
@export var starts_moving: bool = true
## Optional loop path: offsets from the authored position. When non-empty the
## platform ignores `travel` and cycles origin -> each point -> origin, taking
## `one_way_sec` per leg, instead of ping-ponging.
@export var loop_points: PackedVector2Array = PackedVector2Array()
## #1404: a custom stage's path, offsets from its first point. When non-empty
## the three settings below drive the platform and the ones above do not.
@export var path_points: PackedVector2Array = PackedVector2Array()
## With a path: "back_and_forth" or "loop" (back to the first point).
@export var motion: String = MOTION_BACK_AND_FORTH
## With a path: px/s along it.
@export var speed: float = 150.0
## With a path: how far along it the platform starts, in percent of one way
## out (or of one lap).
@export var path_start: float = 0.0

## The authored position, read once in `_ready()`. Never recomputed from the
## current position -- doing so would let floating-point drift or an
## external nudge walk the patrol's endpoints away from what the stage
## author set.
## Issue #976: what the Online client copies from the host to draw this part
## as the host does (NetSync.gd).
const NET_VARS: Array[String] = ["position"]
const MOTION_BACK_AND_FORTH: String = "back_and_forth"
const MOTION_LOOP: String = "loop"
## With a path: how far along it the platform is, px.
var _travelled: float = 0.0
var _origin: Vector2
var _moving: bool = false
var _heading_to_far: bool = true
var _leg_elapsed: float = 0.0
var _leg_index: int = 0
var _visual: Polygon2D

## A path's vertices about its first point: the origin, `points`, and the
## origin again for a loop.
static func path_vertices(points: PackedVector2Array, loop: bool) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2.ZERO])
	out.append_array(points)
	if loop:
		out.append(Vector2.ZERO)
	return out

## The length of a path, px: one way out, or one lap.
static func path_length(points: PackedVector2Array, loop: bool) -> float:
	var vertices: PackedVector2Array = path_vertices(points, loop)
	var total: float = 0.0
	for i in vertices.size() - 1:
		total += vertices[i].distance_to(vertices[i + 1])
	return total

## Where a platform `distance` px into its motion is, from the path's first
## point: a loop goes round and round, else it goes out and comes back.
static func path_offset(points: PackedVector2Array, loop: bool, distance: float) -> Vector2:
	var total: float = path_length(points, loop)
	if total <= 0.0:
		return Vector2.ZERO
	var left: float = fposmod(distance, total if loop else total * 2.0)
	if left > total:
		left = total * 2.0 - left
	var vertices: PackedVector2Array = path_vertices(points, loop)
	for i in vertices.size() - 1:
		var leg: float = vertices[i].distance_to(vertices[i + 1])
		if left <= leg and leg > 0.0:
			return vertices[i].lerp(vertices[i + 1], left / leg)
		left -= leg
	return vertices[vertices.size() - 1]

## How far the platform goes each way, for the bots: a sideways ferry or a tall
## lift is no ground to plan on.
func bot_travel() -> Vector2:
	if path_points.is_empty():
		return travel
	var box := Rect2()
	for p: Vector2 in path_points:
		box = box.expand(p)
	return box.size

func _ready() -> void:
	sync_to_physics = true
	_origin = global_position
	if not path_points.is_empty():
		var loop: bool = motion == MOTION_LOOP
		_travelled = path_length(path_points, loop) * path_start / 100.0
		_origin -= path_offset(path_points, loop, _travelled)

	var collision_shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	collision_shape.shape = rect
	add_child(collision_shape)

	var visual := Polygon2D.new()
	# The existing stages' terrain is Color(0.35, 0.35, 0.4, 1); lightened
	# and given a cool tint so a moving platform reads as distinct from
	# static ground at a glance.
	visual.color = Color(0.55, 0.6, 0.85, 1)
	var half: Vector2 = size / 2.0
	visual.polygon = PackedVector2Array([
		Vector2(-half.x, -half.y),
		Vector2(half.x, -half.y),
		Vector2(half.x, half.y),
		Vector2(-half.x, half.y),
	])
	add_child(visual)
	_visual = visual

	_moving = starts_moving

## Recolours the platform; Stage.gd calls this with the mood's platform colour.
func set_platform_color(color: Color) -> void:
	if _visual != null:
		_visual.color = color

func platform_color() -> Color:
	return _visual.color if _visual != null else Color.BLACK

## Starts the patrol for a platform authored with `starts_moving = false`.
## Safe to call more than once; a platform already moving just keeps going.
func start() -> void:
	_moving = true

func _physics_process(delta: float) -> void:
	if not _moving:
		return
	if not path_points.is_empty():
		var loop: bool = motion == MOTION_LOOP
		var cycle: float = path_length(path_points, loop) * (1.0 if loop else 2.0)
		if cycle > 0.0:
			_travelled = fposmod(_travelled + speed * delta, cycle)
			global_position = _origin + path_offset(path_points, loop, _travelled)
		return

	var duration: float = maxf(one_way_sec, 0.001)
	_leg_elapsed += delta
	if not loop_points.is_empty():
		while _leg_elapsed >= duration:
			_leg_elapsed -= duration
			_leg_index = (_leg_index + 1) % (loop_points.size() + 1)
		var count: int = loop_points.size() + 1
		var from: Vector2 = Vector2.ZERO if _leg_index == 0 else loop_points[_leg_index - 1]
		var next: int = (_leg_index + 1) % count
		var to: Vector2 = Vector2.ZERO if next == 0 else loop_points[next - 1]
		global_position = _origin + from.lerp(to, _leg_elapsed / duration)
		return
	while _leg_elapsed >= duration:
		_leg_elapsed -= duration
		_heading_to_far = not _heading_to_far

	var t: float = _leg_elapsed / duration
	var progress: float = t if _heading_to_far else 1.0 - t
	global_position = _origin + travel * progress
