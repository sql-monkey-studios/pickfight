extends Area2D

## A custom stage's goal or base (#1410): the named `Area2D` with a rectangle
## `CollisionShape2D` that Stage.gd reads for Soccer and Capture the Flag, and
## the team's tint over it, as the built-in stages draw them. Each instance
## owns its shape (`resource_local_to_scene`). Preload by path.

const TINTS: Array[Color] = [Color(1.0, 0.3, 0.3), Color(0.35, 0.55, 1.0)]

@export var size: Vector2 = Vector2(182, 170):
	set(value):
		size = value
		_apply()
## 0 Red, 1 Blue.
@export var team: int = 0:
	set(value):
		team = value
		_apply()
@export var tint_alpha: float = 0.28

func _notification(what: int) -> void:
	if what == NOTIFICATION_SCENE_INSTANTIATED:
		_apply()

func _apply() -> void:
	var shape: CollisionShape2D = get_node_or_null("Shape") as CollisionShape2D
	var tint: Polygon2D = get_node_or_null("Tint") as Polygon2D
	if shape == null or tint == null:
		return
	(shape.shape as RectangleShape2D).size = size
	var half: Vector2 = size * 0.5
	tint.polygon = PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	tint.color = Color(TINTS[team], tint_alpha)
