extends StaticBody2D

## Conveyor belt stage part (issue #842): a strip of solid ground that carries
## a player's body along it. Running with the belt is faster, against it
## slower, and standing still drifts you along.
##
## A `StaticBody2D`, like `BouncePad`: the strip never moves and its collision
## is ordinary terrain on the world layer. Each physics tick it adds to the
## velocity of every player body resting on its top face a small share of
## `belt_speed`, along the strip's own right (+X); the player's linear damping
## and floor drag turn that steady push into a drift, so nothing is teleported
## and a player's own run adds to or fights it. A rotated strip carries along
## its own local X.
##
## **Who is carried.** Only a player's body (the `players` group) really
## touching the strip, found as `BouncePad` finds it: a thin `Area2D` band
## along the top face picks candidates, the body's contact monitor decides.
##
## **Heads are untouched (ADR-0006, ADR-0010).** The detector masks only the
## world layer, which a weapon head is not on, so a head plants on the belt as
## on any ground. The body's weapon (head and haft) gets the same change of
## velocity as the body, as `BouncePad` does, so the weapon's clamped drive
## has no reach error to haul the body back with.
##
## `_ready()` builds collision, visual and detector from the exports.

## Preloaded by path, never by `class_name` (CLAUDE.md).
const PartKitScript := preload("res://scripts/PartKit.gd")

## The strip's collision and visual box, centred on the node.
@export var size: Vector2 = Vector2(400, 12)
## Belt speed in px/s, signed: positive carries along the strip's +X (right
## when unrotated), negative the other way.
@export var belt_speed: float = 140.0
## Turns `belt_speed` round once, as the belt starts: a custom stage (#1405) sets
## a speed and a direction, and everything else reads the one signed speed.
@export var reversed: bool = false

## Steel grey, a shade off the terrain, with amber chevrons for the direction.
const BELT_COLOR: Color = Color(0.3, 0.3, 0.34, 1)
const CHEVRON_COLOR: Color = Color(0.95, 0.7, 0.2, 1)
## How fast the chevrons scroll, as a multiple of the belt's own speed.
const _SCROLL_SCALE: float = 1.0
## Per-second share of `belt_speed` added to a body's velocity.
const _PUSH_RATE: float = 12.0
const _DETECTOR_ABOVE: float = 6.0
const _DETECTOR_BELOW: float = 2.0
const _CHEVRON_SPACING: float = 40.0
const CHEVRON_WIDTH: float = 2.0

## Issue #976: the chevrons scroll on a clock the Online client keeps in step
## with the host's (NetSync.gd); within a few pixels is in step.
const NET_CLOCKS: Array[String] = ["_scroll"]
const NET_CLOCK_TOLERANCE: float = 4.0

## Issue #1060: a low clunk when a living fighter first steps onto the belt, at
## most once per fighter per second (the `SpeedStrip` whoosh pattern). Played on
## the host only; online clients hear it through the generic Sfx snapshot
## trailer, so nothing here is replicated.
const CLUNK_INTERVAL_SEC: float = 1.0

var _detector: Area2D
## Instance ids of the fighters carried last tick.
var _carried_last: Dictionary = {}
## Instance id -> seconds until that fighter may clunk again.
var _clunk_wait: Dictionary = {}
var _chevrons: Node2D
var _scroll: float = 0.0

func _ready() -> void:
	if reversed:
		belt_speed = -belt_speed
	PartKitScript.add_rect_shape(self, size)

	var belt := Polygon2D.new()
	belt.name = "Belt"
	belt.color = BELT_COLOR
	belt.polygon = PartKitScript.rect_polygon(size)
	add_child(belt)

	_chevrons = Node2D.new()
	_chevrons.name = "Chevrons"
	add_child(_chevrons)
	_rebuild_chevrons()

	# World layer only: player bodies, not heads.
	_detector = PartKitScript.add_top_detector(self, size, _DETECTOR_ABOVE, _DETECTOR_BELOW)

## The world direction a positive `belt_speed` carries along: the strip's +X.
func carry_direction() -> Vector2:
	return global_transform.x.normalized()

func _rebuild_chevrons() -> void:
	for child: Node in _chevrons.get_children():
		child.queue_free()
	for points: PackedVector2Array in chevron_lines(size):
		var chevron := Line2D.new()
		chevron.width = CHEVRON_WIDTH
		chevron.default_color = CHEVRON_COLOR
		chevron.points = points
		_chevrons.add_child(chevron)

## The chevrons of a `box` belt running right, about its centre, unscrolled.
static func chevron_lines(box: Vector2) -> Array[PackedVector2Array]:
	var h: float = box.y * 0.35
	var out: Array[PackedVector2Array] = []
	for i in maxi(1, int(box.x / _CHEVRON_SPACING)):
		var x: float = -box.x / 2.0 + _CHEVRON_SPACING * (float(i) + 0.5)
		out.append(PackedVector2Array([Vector2(x - h, -h), Vector2(x + h, 0), Vector2(x - h, h)]))
	return out

## Where the chevrons of a belt at signed `speed` are, `scroll` along: mirrored
## when it runs backwards. The stage editor draws them with this too (#1405).
static func chevron_frame(speed: float, scroll: float) -> Transform2D:
	return Transform2D(Vector2.RIGHT if speed >= 0.0 else Vector2.LEFT, Vector2.DOWN, Vector2(scroll, 0.0))

## The scroll of a belt at `speed`, `delta` seconds after `scroll`.
static func scrolled(scroll: float, speed: float, delta: float) -> float:
	return fposmod(scroll + speed * _SCROLL_SCALE * delta, _CHEVRON_SPACING)

func _physics_process(delta: float) -> void:
	for id: int in _clunk_wait.keys():
		var left: float = float(_clunk_wait[id]) - delta
		if left <= 0.0:
			_clunk_wait.erase(id)
		else:
			_clunk_wait[id] = left
	var now: Dictionary = {}
	for body: Node2D in _detector.get_overlapping_bodies():
		if body is RigidBody2D and body.is_in_group("players") and PartKitScript.touching(self, body):
			_carry(body as RigidBody2D, delta)
			if bool(body.get("alive")):
				var id: int = body.get_instance_id()
				now[id] = true
				if not _carried_last.has(id) and not _clunk_wait.has(id):
					_clunk_wait[id] = CLUNK_INTERVAL_SEC
					PartKitScript.sfx(self, &"belt_step", body.global_position)
	_carried_last = now
	_animate(delta)

## The weapon (head and haft) moves with the body; see `BouncePad`'s note on
## why.
func _carry(body: RigidBody2D, delta: float) -> void:
	var change: Vector2 = carry_direction() * belt_speed * _PUSH_RATE * delta
	body.linear_velocity += change
	for part: RigidBody2D in PartKitScript.weapon_bodies_of(get_tree(), body):
		part.linear_velocity += change

## Scrolls the chevrons along the belt, wrapping each spacing, and mirrors
## them when the belt runs backwards.
func _animate(delta: float) -> void:
	_scroll = scrolled(_scroll, belt_speed, delta)
	_chevrons.transform = chevron_frame(belt_speed, _scroll)
