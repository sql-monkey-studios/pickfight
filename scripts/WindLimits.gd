extends RefCounted

## What custom-stage wind really pushes with (#1403, ADR-0026), in px/s². Its
## own script, preloading nothing: WindZone.gd and StageDef.gd both read it.

## The most custom wind pushes sideways or down, steady and gusting: the
## strongest a fighter can still get upwind in, measured
## (`wind_strength_limit_1403`).
const STEADY: float = 700.0
const GUST: float = 1800.0
## The most it pushes upward, and the most a part's "strength" can be.
const UP: float = 3000.0

## `push` held to `side` sideways and downward and to UP upward, keeping its
## direction.
static func limited(push: Vector2, side: float) -> Vector2:
	var keep: float = 1.0
	if absf(push.x) > side:
		keep = side / absf(push.x)
	if push.y > side:
		keep = minf(keep, side / push.y)
	if -push.y > UP:
		keep = minf(keep, UP / -push.y)
	return push * keep

## What overlapping custom wind gives one body: the `steady` pushes summed and
## held to the steady limit, then with the `gusting` ones held to the gust limit,
## and the whole no longer than UP.
static func total(steady: Vector2, gusting: Vector2) -> Vector2:
	var sum := Vector2(clampf(steady.x, -STEADY, STEADY), minf(steady.y, STEADY)) + gusting
	return Vector2(clampf(sum.x, -GUST, GUST), clampf(sum.y, -UP, GUST)).limit_length(UP)
