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
	_draw_arrows()

	# World layer only: player bodies, not heads.
	_detector = PartKitScript.add_top_detector(self, size, _DETECTOR_ABOVE, _DETECTOR_BELOW)

## The world direction a positive `belt_speed` carries along: the strip's +X.
func carry_direction() -> Vector2:
	return global_transform.x.normalized()

## Lays the arrows where `_scroll` has them, a `Line2D` each.
func _draw_arrows() -> void:
	var lines: Array[PackedVector2Array] = arrows(size, belt_speed, _scroll)
	while _chevrons.get_child_count() > lines.size():
		var extra: Node = _chevrons.get_child(-1)
		_chevrons.remove_child(extra)
		extra.free()
	for i in lines.size():
		if i == _chevrons.get_child_count():
			var line := Line2D.new()
			line.width = CHEVRON_WIDTH
			line.default_color = CHEVRON_COLOR
			_chevrons.add_child(line)
		(_chevrons.get_child(i) as Line2D).points = lines[i]

## The arrows of a `box` belt at signed `speed`, `scroll` along, about its
## centre: one every spacing, pointing the way it runs, clipped to the box so
## each enters at one end and leaves at the other (#1439). The stage editor
## draws them with this too (#1405).
static func arrows(box: Vector2, speed: float, scroll: float) -> Array[PackedVector2Array]:
	var h: float = box.y * 0.35
	var lean: float = h if speed >= 0.0 else -h
	var half: float = box.x / 2.0
	var out: Array[PackedVector2Array] = []
	# The first centre whose arrow can still show at the left end.
	var x: float = fposmod(_CHEVRON_SPACING * 0.5 + scroll + h, _CHEVRON_SPACING) - half - h
	while x - h < half:
		var tip := Vector2(x + lean, 0.0)
		var upper: PackedVector2Array = _clipped(Vector2(x - lean, -h), tip, half)
		var lower: PackedVector2Array = _clipped(tip, Vector2(x - lean, h), half)
		if absf(tip.x) < half and not upper.is_empty() and not lower.is_empty(): # it keeps its point
			upper.append(lower[1])
			out.append(upper)
		else:
			for leg: PackedVector2Array in [upper, lower]:
				if not leg.is_empty():
					out.append(leg)
		x += _CHEVRON_SPACING
	return out

## The stretch of the sloping segment `a`..`b` between x = -half and x = half;
## empty when none of it is.
static func _clipped(a: Vector2, b: Vector2, half: float) -> PackedVector2Array:
	var left: float = (-half - a.x) / (b.x - a.x)
	var right: float = (half - a.x) / (b.x - a.x)
	var from: float = maxf(0.0, minf(left, right))
	var to: float = minf(1.0, maxf(left, right))
	return PackedVector2Array([a.lerp(b, from), a.lerp(b, to)]) if from < to else PackedVector2Array()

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

## Scrolls the chevrons along the belt, the way it runs, wrapping each spacing.
func _animate(delta: float) -> void:
	_scroll = scrolled(_scroll, belt_speed, delta)
	_draw_arrows()
