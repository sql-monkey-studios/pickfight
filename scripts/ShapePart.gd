extends StaticBody2D

## A platform of any outline (#1401, `scenes/parts/ShapePart.tscn`): a ramp, a
## circle, a drawn polygon. Solid terrain that looks and tints like
## `Platform.gd`'s box. `outline` (`StageDef.local_outline()`) is the one source
## of truth: the collision is its convex pieces, one `ConvexPolygonShape2D`
## child each, and the visual is the outline itself. The children are named as
## a platform's are -- `<Name>Shape`, `<Name>Shape2`, ... and `<Name>Visual`.

## Preloaded by path, never by `class_name` (CLAUDE.md).
const StageDefScript := preload("res://scripts/StageDef.gd")
const PlatformRimScript := preload("res://scripts/PlatformRim.gd")

## The corners about the node, in order.
@export var outline: PackedVector2Array = PackedVector2Array():
	set(value):
		outline = value
		_rebuild()

## The visual's fill before `Stage` applies its mood, as `Platform.gd`'s.
@export var color: Color = Color(0.35, 0.35, 0.4, 1):
	set(value):
		color = value
		if _visual != null:
			_visual.color = color

var _shapes: Array[CollisionShape2D] = []
## The turn the pieces were cut for (`StageDef.convex_pieces()`).
var _cut_turn: float = 0.0
var _visual: Polygon2D

func _init() -> void:
	_visual = Polygon2D.new()
	_visual.color = color
	add_child(_visual)
	_name_children()

## The seams stand upright as the part ends up turned, however it got so.
func _ready() -> void:
	if not is_equal_approx(rotation, _cut_turn):
		_rebuild()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PARENTED or what == NOTIFICATION_PATH_RENAMED:
		_name_children()

## Takes the stage mood's platform colour (`Stage._tint_bodies`).
func set_platform_color(value: Color) -> void:
	color = value

## Outlines the shape in a dark mood's `rim` (`Stage._tint_bodies`).
func set_platform_rim(rim: Color) -> void:
	PlatformRimScript.outline(_visual, rim)

func _rebuild() -> void:
	if _visual == null:
		return
	for old: CollisionShape2D in _shapes:
		remove_child(old)
		old.queue_free()
	_shapes.clear()
	_cut_turn = rotation
	for piece: PackedVector2Array in StageDefScript.convex_pieces(outline, _cut_turn):
		var shape := CollisionShape2D.new()
		var convex := ConvexPolygonShape2D.new()
		convex.points = piece
		shape.shape = convex
		add_child(shape)
		_shapes.append(shape)
	_visual.polygon = outline
	PlatformRimScript.refit(_visual)
	_name_children()

func _name_children() -> void:
	if _visual == null:
		return
	for i in _shapes.size():
		_shapes[i].name = "%sShape%s" % [name, "" if i == 0 else str(i + 1)]
	_visual.name = String(name) + "Visual"
