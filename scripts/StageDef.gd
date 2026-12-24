extends RefCounted

## Stage definition: a versioned JSON description of a stage, validated before
## anything is built from it (#1045, ADR-0026). Never a .tscn, since a scene can
## embed code. Preload by path; there is no class_name.
##
## `validate_text(json)` / `validate(data)` return {"ok": bool, "reason": String,
## "def": Dictionary}. A rejection carries exactly one human-readable reason (the
## first problem found); an accepted definition returns itself normalised in "def",
## always at SCHEMA_VERSION (a schema 1 file is upgraded when it is read).
##
## Shape (schema 2):
##   {"schema": 2, "name": "Ledges",
##    "parts": [{"type": "Platform", "pos": [0, 0], "size": [240, 24], "params": {"one_way": false}},
##              {"type": "BouncePad", "pos": [0, 300], "size": [120, 16], "rotation": 0,
##               "params": {"launch_speed": 2000}},
##              {"type": "KillFloor", "pos": [0, 900]}],
##    "spawns": [[-300, -40], ...],       # at least MIN_SPAWNS points
##    "weapon_spawns": [[0, -40]],        # optional, at most MAX_WEAPON_SPAWNS
##    "modes": ["stock"],                # optional mode tags, from GameModes.IDS
##    "size": "large",                   # optional, absent: the normal view (#1409)
##    "hill_moves": true,                # optional, absent: the hill stays put (#1410)
##    "background": {"layers": ["city"], "sky": "ember", "seed": 7}}  # optional, each key too
##
## #1409: "layers" are StageBackground.KINDS (kept far to near; [] is a bare
## sky), "sky" a Palette.SKIES id and "seed" shapes the skyline (1 to
## MAX_SKYLINE_SEED). Left out, a stage has the backdrop it always had.
##
## Every part type is one entry in CATALOGUE. A part's params are checked against
## its entry's param specs (see `check_param()`): a bool, a number with limits, one
## of a list of choices, a point, or a list of points. A part may carry a
## "rotation" (degrees, -180..180) only when its entry is `rotatable`; a part set
## one-way may tilt no more than MAX_ONE_WAY_TILT (#1400). Each entry
## has a `cost`; a stage's parts together may not exceed MAX_CAPACITY.
##
## Shapes (#1401) are the entries with a "shape": five sized presets and the
## unsized "Polygon", whose "corners" setting lists local [x, y] points about
## "pos". `local_outline()` is the one outline the validator, the builder, the
## editor and the previews read; `outline_problem()` says why an outline is
## refused; `convex_pieces()` splits one for collision.
##
## Wind parts (#1403) are the entries with a "wind": the sized "WindZone" tunnel
## and the unsized "Fan" and "StageGust". They push and are not terrain (no
## outline for the fan and gust). Their "direction" is in degrees (a stage
## gust's is left or right only, `level_aim()`); what they
## really push with is limited by direction (WindLimits.gd), and
## `wind_fault()` holds the stage's wind to its limits. `wind_areas()` is where
## each one pushes, `wind_swept()` all a moving fan passes over.
##
## Movers (#1404) are the entries with a "mover": the "path" one follows its
## "points" (offsets from "pos", the path's first point), the "turn" one turns
## about its centre. All a mover covers (`mover_reach()`) stays in bounds.
##
## Surface patches (#1405) are the entries with a "patch": thin solid strips that
## change how a fighter standing on them moves. Which platform one lies on is not
## in the file (PatchSnap.gd works it out for the editor).
##
## Hazards (#1406) are the entries with a "hazard": "spikes", the "saw" (its
## size is its "radius"; "travel" is where it goes and back) and the falling
## "rock" (placed at the top of its column). None is solid ground. Damage and
## knockback are the parts' own and never settings; a custom stage's hazards
## share a grace (DamageHazard.take_turn), so stacked ones cannot hit at once.
## `hazard_area()` is where each can hurt. The breakables (BreakableWall,
## CollapsingFloor, CrumblingLedge) are ordinary solid parts.
##
## A "TeleporterPair" (#1407) is one part holding both ends of a pair, so a file
## cannot hold half of one: "pos" is one end and its "exit" setting the other,
## from "pos". `pair_fault()` holds the stage's pairs to their limits.
##
## Mode objects (#1410) are the entries with "mode_object": the sized "Goal" and
## "Base" and the points "Flag", "BallSpawn" and "HillSpot" (list order: the
## first is where the hill starts), goals, bases and flags with a required
## "team". They are never ground. `mode_fault()` holds a stage to one of each
## per team, one ball spawn and MAX_HILL_SPOTS; `mode_missing()` names what a
## mode still needs and `for_mode()` leaves out the other modes' objects.
##
## Weapon spawns (#1402) are optional points where pickups appear; without any
## they drop above the stage's centre. A normalised definition always has the
## list; `to_json_data()` writes it only when it holds something, so a file
## without the key reads and writes back as it was. A schema 1 file's key is
## ignored, like any unknown top-level key.

const GameModesScript := preload("res://scripts/GameModes.gd")
const WindLimitsScript := preload("res://scripts/WindLimits.gd")
const MovingPlatformScript := preload("res://scripts/MovingPlatform.gd")
const FallingRockScript := preload("res://scripts/FallingRock.gd")
const StageBackgroundScript := preload("res://scripts/StageBackground.gd")
const PaletteScript := preload("res://scripts/Palette.gd")
const CaptureTheFlagScript := preload("res://scripts/CaptureTheFlag.gd")
const StageScript := preload("res://scripts/Stage.gd")

const SCHEMA_VERSION: int = 2
## Schema 1 files still load (and are upgraded to SCHEMA_VERSION when read). They
## only ever held these two parts, bool params and no rotation.
const SCHEMA_V1: int = 1
const SCHEMA_V1_PARTS: Array = ["Platform", "KillFloor"]
const MAX_NAME_LENGTH: int = 40
const MAX_PARTS: int = 64
const MIN_SPAWNS: int = 8
const MAX_SPAWNS: int = 16
const MAX_WEAPON_SPAWNS: int = 16
## #1409: the one "size" a file may name, and the view a Large stage shows, the
## same as most built-in large stages. Without the key a stage has the normal view.
const SIZE_LARGE: String = "large"
const LARGE_VIEW: Vector2 = Vector2(2240.0, 1260.0)
const MAX_SKYLINE_SEED: int = 999999
## Every position (parts, spawns and weapon spawns) must lie inside
## +/- BOUNDS_X, +/- BOUNDS_Y.
const BOUNDS_X: float = 4000.0
const BOUNDS_Y: float = 3000.0
## Float error allowed when a turned part's extents are checked against the bounds.
const BOUNDS_SLACK: float = 0.01
const MIN_PART_SIDE: float = 8.0
const MAX_PART_WIDTH: float = 2000.0
const MAX_PART_HEIGHT: float = 1000.0
## A "points" param holds between 1 and this many points.
const MAX_POINTS: int = 8
const MAX_ROTATION: float = 180.0
## #1400: the furthest from level (degrees, either way) a one-way part may be
## turned. Measured (ADR-0026): at this tilt a fighter still vaults up through it
## and stays on top; much past it, it slides off.
const MAX_ONE_WAY_TILT: float = 45.0
## #1401: a shape's corners (MIN_CORNERS to MAX_CORNERS a polygon), and the most
## all the shapes of one stage may have between them.
const MIN_CORNERS: int = 3
const MAX_CORNERS: int = 32
const MAX_STAGE_CORNERS: int = 256
## The least area (px²) a shape covers and the shortest edge it has (px).
const MIN_SHAPE_AREA: float = 256.0
const MIN_EDGE: float = 4.0
## Corners this close in x (px) share one cut when an outline is split.
const STRIP_SLACK: float = 0.01
## The most (sine of the angle) a joined piece may bend the wrong way.
const JOIN_SLACK: float = 0.0001
## Edges closer than this (px) where they should not meet count as touching.
const TOUCH_SLACK: float = 1.0
## The preset outlines: how many sides a circle and a half circle have, and a
## rounded slab's corner (a third of its shorter side, up to SLAB_RADIUS).
const CIRCLE_SIDES: int = 24
const SLAB_RADIUS: float = 24.0
const SLAB_STEPS: int = 3
## The stage's capacity: the sum of its parts' costs may not exceed this. A stage
## of MAX_PARTS plain parts (cost 1 each) always fits; expensive parts run out.
const MAX_CAPACITY: int = 100
## #1403: a wind part's "strength" setting (px/s²), whatever its direction.
const WIND_MIN_STRENGTH: float = 400.0
const WIND_MAX_STRENGTH: float = WindLimitsScript.UP
const WIND_STRENGTH_STEP: float = 100.0
## What a strength is held to by direction (WindLimits.gd).
const WIND_STEADY_LIMIT: float = WindLimitsScript.STEADY
const WIND_GUST_LIMIT: float = WindLimitsScript.GUST
## Cost limits: tunnels and fans together, stage gusts, and the tunnels' and fan
## columns' area together (px²; the streaks drawn grow with it).
const MAX_WIND_PARTS: int = 8
const MAX_STAGE_GUSTS: int = 1
const MAX_WIND_AREA: float = 4000000.0
## A stage gust's coverage, about the origin: a custom stage's view x1.5, as the
## Gale modifier covers it (RoundModifiers.GALE_VIEW_MARGIN_SCALE).
const GUST_SIZE: Vector2 = Vector2(2400.0, 1350.0)
## Where a fan's air column starts, along its facing from its centre (Fan.gd).
const FAN_NOZZLE_PX: float = 18.0
## The angle between the columns a sweeping fan's swept area is joined from.
const SWEEP_STEP_DEG: float = 3.0

## The whitelist. Each entry:
##   scene         the part's scene, in the project (never from the definition)
##   label         translation key of the name the editor shows
##   category      the palette tab it sits in (CATEGORIES)
##   placeable     whether the palette offers it
##   sized         whether the part takes a "size" [w, h]
##   rotatable     whether it takes a "rotation" in degrees
##   shows_direction  whether the editor marks its local up with a chevron
##   cost          its share of MAX_CAPACITY
##   default_size  the size the editor places it at
##   min_size      the smallest "size" it takes (default: MIN_PART_SIDE square)
##   shape         set for a shape part (#1401): which outline it has
##   color         its colour in the editor and the drawn preview
##   wind          set for a wind part (#1403): "tunnel", "fan" or "gust"
##   mover         set for a mover (#1404): "path" or "turn"
##   hazard        set for a hazard (#1406): "spikes", "saw" or "rock"
##   pair          set for the teleporter pair (#1407)
##   patch         set for a surface patch (#1405), which the editor lays on platforms
##   icon          its palette icon
##   params        name -> spec. A spec's "type" is one of:
##                 bool (default), number (min, max, step, default), choice
##                 (options, default), point (default), points (default: a list of
##                 points), corners (a shape's outline, MIN_CORNERS to MAX_CORNERS
##                 local points). "required" refuses a part without it. "label"
##                 is the setting's translation key. "prop" names the node
##                 property the value sets (default: the name). "aim" marks a
##                 direction in degrees, set by the editor's turn handle and
##                 built as a unit vector. "unless" names a bool setting that,
##                 when on, leaves this one without effect. A point spec may
##                 carry "min" and "max" points, "offset" (an offset between
##                 two places in the stage, so up to twice a bound) and
##                 "canvas" (set on the canvas, so no sliders). A choice may carry
##                 "option_labels" (translation keys, one per option) and
##                 "values" (what each option sets on the node, when not the
##                 option itself). "only" is [choice setting, option]: without
##                 effect while that setting is another.
const CATALOGUE: Dictionary = {
	"Platform": {"scene": "res://scenes/parts/Platform.tscn", "label": "STAGE_PART_PLATFORM", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 1, "default_size": Vector2(240, 24),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/platform.svg",
		"params": {"one_way": {"type": "bool", "default": false, "label": "STAGE_PARAM_ONE_WAY"}}},
	"KillFloor": {"scene": "res://scenes/parts/KillFloor.tscn", "label": "STAGE_EDITOR_KILL_FLOOR", "category": "Terrain",
		"placeable": false, "sized": false, "rotatable": false, "shows_direction": false, "cost": 1, "default_size": Vector2.ZERO,
		"color": Color("e0503c"), "icon": "", "params": {}},
	"BouncePad": {"scene": "res://scenes/parts/BouncePad.tscn", "label": "STAGE_PART_BOUNCE_PAD", "category": "Launch",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": true, "cost": 2, "default_size": Vector2(120, 16),
		"color": Color(0.25, 0.85, 0.35), "icon": "res://art/stage_parts/bounce_pad.svg",
		"params": {"launch_speed": {"type": "number", "min": 200.0, "max": 4000.0, "step": 50.0, "default": 2000.0,
			"prop": "launch_speed", "label": "STAGE_PARAM_LAUNCH_SPEED"}}},
	"Ramp": {"scene": SHAPE_SCENE, "shape": "ramp", "label": "STAGE_PART_RAMP", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 1,
		"default_size": Vector2(240, 80), "min_size": Vector2(32, 16),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/ramp.svg",
		"params": {"flipped": {"type": "bool", "default": false, "label": "STAGE_PARAM_FLIPPED"}}},
	"Triangle": {"scene": SHAPE_SCENE, "shape": "triangle", "label": "STAGE_PART_TRIANGLE", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 1,
		"default_size": Vector2(240, 80), "min_size": Vector2(32, 16),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/triangle.svg", "params": {}},
	"Circle": {"scene": SHAPE_SCENE, "shape": "circle", "label": "STAGE_PART_CIRCLE", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2,
		"default_size": Vector2(128, 128), "min_size": Vector2(32, 32),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/circle.svg", "params": {}},
	"HalfCircle": {"scene": SHAPE_SCENE, "shape": "half_circle", "label": "STAGE_PART_HALF_CIRCLE", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2,
		"default_size": Vector2(240, 80), "min_size": Vector2(32, 16),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/half_circle.svg", "params": {}},
	"RoundedSlab": {"scene": SHAPE_SCENE, "shape": "rounded_slab", "label": "STAGE_PART_ROUNDED_SLAB", "category": "Terrain",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2,
		"default_size": Vector2(240, 48), "min_size": Vector2(32, 24),
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/rounded_slab.svg", "params": {}},
	# Drawn by the editor's polygon and freehand tools, not placed from the palette.
	"Polygon": {"scene": SHAPE_SCENE, "shape": "polygon", "label": "STAGE_PART_POLYGON", "category": "Terrain",
		"placeable": false, "sized": false, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2.ZERO,
		"color": Color("e8e2d0"), "icon": "res://art/stage_parts/polygon.svg",
		"params": {"corners": {"type": "corners", "required": true, "label": "STAGE_PARAM_CORNERS"}}},
	"WindZone": {"scene": "res://scenes/parts/WindZone.tscn", "wind": "tunnel", "label": "STAGE_PART_WIND_TUNNEL", "category": "Launch",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 3,
		"default_size": Vector2(192, 384), "min_size": Vector2(64, 64),
		"color": Color(0.7, 0.85, 1.0), "icon": "res://art/stage_parts/wind_tunnel.svg",
		"params": {
			"direction": {"type": "number", "min": -180.0, "max": 180.0, "step": 1.0, "default": -90.0, "aim": true, "label": "STAGE_PARAM_DIRECTION"},
			"strength": {"type": "number", "min": WIND_MIN_STRENGTH, "max": WIND_MAX_STRENGTH, "step": WIND_STRENGTH_STEP, "default": 2500.0, "label": "STAGE_PARAM_STRENGTH"},
			"steady": {"type": "bool", "default": true, "label": "STAGE_PARAM_STEADY"},
			"calm_sec": {"type": "number", "min": 2.0, "max": 20.0, "step": 0.5, "default": 2.5, "unless": "steady", "label": "STAGE_PARAM_CALM"},
			"warning_sec": {"type": "number", "min": 1.0, "max": 5.0, "step": 0.5, "default": 1.0, "unless": "steady", "prop": "tell_sec", "label": "STAGE_PARAM_WARNING"},
			"gust_sec": {"type": "number", "min": 0.5, "max": 2.0, "step": 0.5, "default": 1.5, "unless": "steady", "label": "STAGE_PARAM_GUST"}}},
	"Fan": {"scene": "res://scenes/parts/Fan.tscn", "wind": "fan", "label": "STAGE_PART_FAN", "category": "Launch",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 3, "default_size": Vector2(48, 48),
		"color": Color(0.7, 0.85, 1.0), "icon": "res://art/stage_parts/fan.svg",
		"params": {
			"direction": {"type": "number", "min": -180.0, "max": 180.0, "step": 1.0, "default": 0.0, "aim": true, "prop": "facing", "label": "STAGE_PARAM_DIRECTION"},
			"strength": {"type": "number", "min": WIND_MIN_STRENGTH, "max": WIND_MAX_STRENGTH, "step": WIND_STRENGTH_STEP, "default": 1800.0, "label": "STAGE_PARAM_STRENGTH"},
			"column_length": {"type": "number", "min": 100.0, "max": 800.0, "step": 10.0, "default": 300.0, "label": "STAGE_PARAM_COLUMN_LENGTH"},
			"column_width": {"type": "number", "min": 40.0, "max": 400.0, "step": 10.0, "default": 120.0, "label": "STAGE_PARAM_COLUMN_WIDTH"},
			"sweep_deg": {"type": "number", "min": 0.0, "max": 90.0, "step": 5.0, "default": 0.0, "label": "STAGE_PARAM_SWEEP"},
			"sweep_sec": {"type": "number", "min": 2.0, "max": 12.0, "step": 0.5, "default": 4.0, "label": "STAGE_PARAM_SWEEP_SEC"},
			"sweep_reverse": {"type": "bool", "default": false, "omit_default": true, "label": "STAGE_PARAM_SWEEP_REVERSE"},
			"travel": {"type": "point", "min": Vector2(-800, -600), "max": Vector2(800, 600), "step": 8.0, "default": Vector2.ZERO,
				"label": "STAGE_PARAM_TRAVEL_X", "label_y": "STAGE_PARAM_TRAVEL_Y"},
			"travel_sec": {"type": "number", "min": 3.0, "max": 20.0, "step": 0.5, "default": 6.0, "label": "STAGE_PARAM_TRAVEL_SEC"}}},
	"StageGust": {"scene": "res://scenes/parts/StageGust.tscn", "wind": "gust", "label": "STAGE_PART_STAGE_GUST", "category": "Launch",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 3, "default_size": Vector2(48, 48),
		"color": Color(0.7, 0.85, 1.0), "icon": "res://art/stage_parts/stage_gust.svg",
		"params": {
			"direction": {"type": "number", "min": -180.0, "max": 180.0, "step": 1.0, "default": 0.0, "aim": true, "label": "STAGE_PARAM_DIRECTION"},
			"strength": {"type": "number", "min": WIND_MIN_STRENGTH, "max": WIND_MAX_STRENGTH, "step": WIND_STRENGTH_STEP, "default": 1500.0, "label": "STAGE_PARAM_STRENGTH"},
			"calm_sec": {"type": "number", "min": 2.0, "max": 20.0, "step": 0.5, "default": 8.0, "label": "STAGE_PARAM_CALM"},
			"warning_sec": {"type": "number", "min": 1.0, "max": 5.0, "step": 0.5, "default": 1.5, "label": "STAGE_PARAM_WARNING"},
			"gust_sec": {"type": "number", "min": 0.5, "max": 2.0, "step": 0.5, "default": 2.0, "label": "STAGE_PARAM_GUST"}}},
	"TeleporterPair": {"scene": "res://scenes/parts/Teleporter.tscn", "pair": true, "label": "STAGE_PART_TELEPORTER_PAIR", "category": "Launch",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 2, "default_size": Vector2.ONE * TELEPORTER_RADIUS * 2.0,
		"color": Color(0.4, 0.8, 1.0), "icon": "res://art/stage_parts/teleporter_pair.svg",
		"params": {"exit": {"type": "point", "offset": true, "canvas": true, "required": true, "label": "STAGE_PARAM_EXIT"}}},
	"MovingPlatform": {"scene": "res://scenes/parts/MovingPlatform.tscn", "mover": "path", "label": "STAGE_PART_MOVING_PLATFORM", "category": "Movers",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 2, "default_size": Vector2(192, 24),
		"min_size": Vector2(64, 24), "color": Color(0.55, 0.6, 0.85), "icon": "res://art/stage_parts/moving_platform.svg",
		"params": {
			"points": {"type": "points", "default": [Vector2(256, 0)], "prop": "path_points", "label": "STAGE_PARAM_PATH"},
			"speed": {"type": "number", "min": 20.0, "max": 600.0, "step": 10.0, "default": 150.0, "label": "STAGE_PARAM_SPEED"},
			"motion": {"type": "choice", "options": ["back_and_forth", "loop"], "default": "back_and_forth",
				"option_labels": ["STAGE_OPTION_BACK_AND_FORTH", "STAGE_OPTION_LOOP"], "label": "STAGE_PARAM_MOTION"},
			"start": {"type": "number", "min": 0.0, "max": 100.0, "step": 5.0, "default": 0.0, "prop": "path_start", "label": "STAGE_PARAM_START"}}},
	"RotatingPlatform": {"scene": "res://scenes/parts/RotatingPlatform.tscn", "mover": "turn", "label": "STAGE_PART_ROTATING_PLATFORM", "category": "Movers",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2(256, 24),
		"min_size": Vector2(64, 24), "color": Color(0.62, 0.48, 0.85), "icon": "res://art/stage_parts/rotating_platform.svg",
		"params": {
			"mode": {"type": "choice", "options": ["spin", "tilt"], "values": [0, 1], "default": "spin",
				"option_labels": ["STAGE_OPTION_SPIN", "STAGE_OPTION_TILT"], "label": "STAGE_PARAM_MODE"},
			"spin_speed": {"type": "number", "min": 5.0, "max": 180.0, "step": 5.0, "default": 30.0, "only": ["mode", "spin"],
				"prop": "spin_deg_per_sec", "label": "STAGE_PARAM_SPIN_SPEED"},
			"turn": {"type": "choice", "options": ["clockwise", "anticlockwise"], "values": [1.0, -1.0], "default": "clockwise", "only": ["mode", "spin"],
				"option_labels": ["STAGE_OPTION_CLOCKWISE", "STAGE_OPTION_ANTICLOCKWISE"], "prop": "spin_sign", "label": "STAGE_PARAM_TURN_WAY"},
			"max_tilt": {"type": "number", "min": 5.0, "max": 60.0, "step": 5.0, "default": 25.0, "only": ["mode", "tilt"],
				"prop": "max_tilt_deg", "label": "STAGE_PARAM_MAX_TILT"}}},
	"IcePatch": {"scene": "res://scenes/parts/IcePatch.tscn", "patch": true, "label": "STAGE_PART_ICE", "category": "Surfaces",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2(160, 8),
		"min_size": PATCH_MIN_SIZE, "color": Color(0.7, 0.86, 0.96), "icon": "res://art/stage_parts/ice.svg",
		"params": {}},
	"MudPatch": {"scene": "res://scenes/parts/MudPatch.tscn", "patch": true, "label": "STAGE_PART_MUD", "category": "Surfaces",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2(160, 10),
		"min_size": PATCH_MIN_SIZE, "color": Color(0.32, 0.21, 0.12), "icon": "res://art/stage_parts/mud.svg",
		"params": {}},
	"SpeedStrip": {"scene": "res://scenes/parts/SpeedStrip.tscn", "patch": true, "label": "STAGE_PART_SPEED_STRIP", "category": "Surfaces",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2(160, 8),
		"min_size": PATCH_MIN_SIZE, "color": Color(0.1, 0.4, 0.45), "icon": "res://art/stage_parts/speed_strip.svg",
		"params": {}},
	"Conveyor": {"scene": "res://scenes/parts/Conveyor.tscn", "patch": true, "label": "STAGE_PART_CONVEYOR", "category": "Surfaces",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": false, "cost": 2, "default_size": Vector2(240, 12),
		"min_size": PATCH_MIN_SIZE, "color": Color(0.3, 0.3, 0.34), "icon": "res://art/stage_parts/conveyor.svg",
		"params": {
			"direction": {"type": "choice", "options": ["right", "left"], "values": [false, true], "default": "right",
				"option_labels": ["STAGE_OPTION_RIGHT", "STAGE_OPTION_LEFT"], "prop": "reversed", "label": "STAGE_PARAM_BELT_DIRECTION"},
			"speed": {"type": "number", "min": 40.0, "max": 240.0, "step": 10.0, "default": 140.0, "prop": "belt_speed", "label": "STAGE_PARAM_SPEED"}}},
	"Spikes": {"scene": "res://scenes/parts/Spikes.tscn", "hazard": "spikes", "label": "STAGE_PART_SPIKES", "category": "Hazards",
		"placeable": true, "sized": true, "rotatable": true, "shows_direction": true, "cost": 2, "default_size": Vector2(96, 28),
		"min_size": Vector2(24, 16), "color": Color(0.85, 0.15, 0.05), "icon": "res://art/stage_parts/spikes.svg",
		"params": {}},
	"Saw": {"scene": "res://scenes/parts/Saw.tscn", "hazard": "saw", "label": "STAGE_PART_SAW", "category": "Hazards",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 3, "default_size": Vector2(56, 56),
		"color": Color(0.85, 0.15, 0.05), "icon": "res://art/stage_parts/saw.svg",
		"params": {
			"radius": {"type": "number", "min": 16.0, "max": 96.0, "step": 4.0, "default": 28.0, "label": "STAGE_PARAM_RADIUS"},
			"travel": {"type": "point", "min": Vector2(-800, -600), "max": Vector2(800, 600), "step": 8.0, "default": Vector2.ZERO,
				"label": "STAGE_PARAM_TRAVEL_X", "label_y": "STAGE_PARAM_TRAVEL_Y"},
			"travel_sec": {"type": "number", "min": 1.0, "max": 20.0, "step": 0.5, "default": 2.0, "prop": "one_way_sec", "label": "STAGE_PARAM_TRAVEL_SEC"}}},
	"FallingRock": {"scene": "res://scenes/parts/FallingRock.tscn", "hazard": "rock", "label": "STAGE_PART_FALLING_ROCK", "category": "Hazards",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 3, "default_size": Vector2(56, 56),
		"color": Color(0.5, 0.42, 0.34), "icon": "res://art/stage_parts/falling_rock.svg",
		"params": {
			"interval_sec": {"type": "number", "min": 3.0, "max": 30.0, "step": 0.5, "default": 6.0, "label": "STAGE_PARAM_ROCK_EVERY"},
			"warning_sec": {"type": "number", "min": 1.0, "max": 5.0, "step": 0.5, "default": 1.5, "label": "STAGE_PARAM_WARNING"}}},
	"BreakableWall": {"scene": "res://scenes/parts/BreakableWall.tscn", "label": "STAGE_PART_BREAKABLE_WALL", "category": "Hazards",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 2, "default_size": Vector2(32, 200),
		"min_size": Vector2(16, 16), "color": Color(0.62, 0.52, 0.42), "icon": "res://art/stage_parts/breakable_wall.svg",
		"params": {
			"toughness": {"type": "number", "min": 30.0, "max": 600.0, "step": 10.0, "default": 100.0, "prop": "hp", "label": "STAGE_PARAM_TOUGHNESS"}}},
	"CollapsingFloor": {"scene": "res://scenes/parts/CollapsingFloor.tscn", "label": "STAGE_PART_COLLAPSING_FLOOR", "category": "Hazards",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 2, "default_size": Vector2(240, 24),
		"min_size": Vector2(64, 16), "color": Color(0.35, 0.35, 0.4), "icon": "res://art/stage_parts/collapsing_floor.svg",
		"params": {
			"trigger": {"type": "choice", "options": ["stood_on", "timed"], "default": "stood_on",
				"option_labels": ["STAGE_OPTION_STOOD_ON", "STAGE_OPTION_TIMED"], "label": "STAGE_PARAM_COLLAPSES"},
			"stand_sec": {"type": "number", "min": 0.2, "max": 10.0, "step": 0.1, "default": 1.0, "only": ["trigger", "stood_on"], "label": "STAGE_PARAM_STAND_SEC"},
			"collapse_after_sec": {"type": "number", "min": 5.0, "max": 120.0, "step": 1.0, "default": 30.0, "only": ["trigger", "timed"], "label": "STAGE_PARAM_COLLAPSE_AFTER"},
			"warn_sec": {"type": "number", "min": 0.5, "max": 5.0, "step": 0.1, "default": 1.0, "label": "STAGE_PARAM_WARNING"}}},
	"CrumblingLedge": {"scene": "res://scenes/parts/CrumblingLedge.tscn", "label": "STAGE_PART_CRUMBLING_LEDGE", "category": "Hazards",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 2, "default_size": Vector2(200, 24),
		"min_size": Vector2(64, 16), "color": Color(0.35, 0.35, 0.4), "icon": "res://art/stage_parts/crumbling_ledge.svg",
		"params": {
			"warn_sec": {"type": "number", "min": 0.5, "max": 5.0, "step": 0.1, "default": 0.8, "label": "STAGE_PARAM_WARNING"},
			"away_sec": {"type": "number", "min": 1.0, "max": 30.0, "step": 0.5, "default": 3.0, "label": "STAGE_PARAM_RETURNS_AFTER"}}},
	# Mode objects (#1410): what Soccer, Capture the Flag and King of the Hill play on.
	"Goal": {"scene": "res://scenes/parts/GoalZone.tscn", "mode_object": true, "label": "STAGE_PART_GOAL", "category": "Markers",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 0, "default_size": Vector2(182, 170), "min_size": Vector2(96, 96),
		"color": Color(0.9, 0.9, 0.9), "icon": "res://art/stage_parts/goal.svg",
		"params": {"team": TEAM_PARAM}},
	"Base": {"scene": "res://scenes/parts/BaseZone.tscn", "mode_object": true, "label": "STAGE_PART_BASE", "category": "Markers",
		"placeable": true, "sized": true, "rotatable": false, "shows_direction": false, "cost": 0, "default_size": Vector2(308, 180), "min_size": Vector2(96, 96),
		"color": Color(0.9, 0.9, 0.9), "icon": "res://art/stage_parts/base.svg",
		"params": {"team": TEAM_PARAM}},
	"Flag": {"scene": "res://scenes/parts/FlagSpot.tscn", "mode_object": true, "label": "STAGE_PART_FLAG", "category": "Markers",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 0, "default_size": Vector2(48, 48),
		"color": Color(0.9, 0.9, 0.9), "icon": "res://art/stage_parts/flag.svg",
		"params": {"team": TEAM_PARAM}},
	"BallSpawn": {"scene": "res://scenes/parts/BallSpot.tscn", "mode_object": true, "label": "STAGE_PART_BALL_SPAWN", "category": "Markers",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 0, "default_size": Vector2(48, 48),
		"color": Color.WHITE, "icon": "res://art/stage_parts/ball_spawn.svg",
		"params": {}},
	"HillSpot": {"scene": "res://scenes/parts/HillSpot.tscn", "mode_object": true, "label": "STAGE_PART_HILL_SPOT", "category": "Markers",
		"placeable": true, "sized": false, "rotatable": false, "shows_direction": false, "cost": 0, "default_size": Vector2(48, 48),
		"color": Color(1.0, 0.85, 0.2), "icon": "res://art/stage_parts/hill_spot.svg",
		"params": {}},
}
## Which side a goal, base or flag belongs to (#1410): the built part's `team` is 0 or 1.
const TEAM_PARAM: Dictionary = {"type": "choice", "options": ["red", "blue"], "values": [0, 1], "default": "red", "required": true,
	"option_labels": ["TEAM_RED", "TEAM_BLUE"], "prop": "team", "label": "STAGE_PARAM_TEAM"}
const MAX_HILL_SPOTS: int = 8
const PATCH_MIN_SIZE: Vector2 = Vector2(32, 8)
const TELEPORTER_PAIR: String = "TeleporterPair"
## #1407: the most pairs a stage takes, and the least between any two ends
## (centre to centre), so a fighter is never in two rings or sent on again.
const MAX_TELEPORTER_PAIRS: int = 4
const TELEPORTER_MIN_GAP: float = 160.0
## A portal's ring (Teleporter.gd) and a fighter's body (Player.tscn).
const TELEPORTER_RADIUS: float = 30.0
const FIGHTER_RADIUS: float = 24.0
## One colour a pair, by its number; told apart by the number too.
const PAIR_COLORS: Array[Color] = [Color(0.4, 0.8, 1.0), Color(1.0, 0.62, 0.0), Color(0.93, 0.45, 0.75), Color(0.94, 0.89, 0.26)]
## How near a rock's edge and ground count as touching, as physics does.
const TOUCH_PX: float = 0.01
## Past either end of anything the editor or a falling rock reaches.
const _FAR_PX: float = 100000.0
const SHAPE_SCENE: String = "res://scenes/parts/ShapePart.tscn"
## The palette's tabs, in order; one with nothing in it is not shown.
const CATEGORIES: Array[String] = ["Terrain", "Movers", "Launch", "Surfaces", "Hazards", "Markers"]
const KILL_FLOOR: String = "KillFloor"

## Where a part is, how big and how turned: {"pos", "size", "angle" (radians)}.
## The one answer StageBuilder builds from and the editor and previews draw from.
## Takes a part in JSON or normalised shape; an unsized one has its entry's
## default size.
static func part_geometry(part: Dictionary) -> Dictionary:
	var entry: Dictionary = CATALOGUE.get(part.get("type"), {})
	var size: Variant = part.get("size", entry.get("default_size", Vector2.ZERO))
	if entry.get("hazard", "") == "saw": # its "radius" is its size
		size = Vector2.ONE * float(setting(part, "radius")) * 2.0
	return {"pos": _point(part["pos"]), "size": _point(size), "angle": deg_to_rad(float(part.get("rotation", 0.0)))}

## The four corners of a `part_geometry()` box, clockwise from its top left.
static func geometry_corners(geometry: Dictionary) -> PackedVector2Array:
	var at := Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2)
	var half: Vector2 = (geometry["size"] as Vector2) * 0.5
	return PackedVector2Array([at * -half, at * Vector2(half.x, -half.y), at * half, at * Vector2(-half.x, half.y)])

## Whether a part turned `rotation` degrees is too steep to be one-way (#1400).
static func one_way_too_steep(rotation: float) -> bool:
	return absf(rotation) > MAX_ONE_WAY_TILT + 0.001

## Half the width and height a `size` box covers once turned `angle` radians.
static func half_extents(size: Vector2, angle: float) -> Vector2:
	var reach := Vector2.ZERO
	for corner: Vector2 in geometry_corners({"pos": Vector2.ZERO, "size": size, "angle": angle}):
		reach = reach.max(corner.abs())
	return reach

## Whether `type` is a wind part (#1403): it pushes and is not terrain.
static func is_wind(type: Variant) -> bool:
	return wind_kind(type) != ""

## Whether `type` is a goal, base, flag, ball spawn or hill spot (#1410): what a
## mode plays on, never ground.
static func is_mode_object(type: Variant) -> bool:
	return bool((CATALOGUE.get(type, {}) as Dictionary).get("mode_object", false))

## The name Stage.gd reads a mode object `parts[i]` by: "Goal0", "Base1",
## "Flag0" (0 red, 1 blue), "BallSpawn", or "HillSpot0".. in list order.
static func mode_node_name(parts: Array, i: int) -> String:
	var type: String = parts[i]["type"]
	if (CATALOGUE[type]["params"] as Dictionary).has("team"):
		return "%s%d" % [type, (TEAM_PARAM["options"] as Array).find(setting(parts[i], "team"))]
	if type != "HillSpot":
		return type
	return "%s%d" % [type, parts.slice(0, i).filter(func(p: Dictionary) -> bool: return p["type"] == type).size()]

## Which mode object limit `parts` break (JSON or normalised shape): "goals",
## "bases", "flags", "balls", "hills", or "".
static func mode_fault(parts: Array) -> String:
	var seen: Dictionary = {}
	var hills: int = 0
	for i in parts.size():
		if not is_mode_object(parts[i].get("type")):
			continue
		if parts[i]["type"] == "HillSpot":
			hills += 1
			continue
		var taken: String = mode_node_name(parts, i)
		if seen.has(taken):
			return {"Goal": "goals", "Base": "bases", "Flag": "flags", "BallSpawn": "balls"}[parts[i]["type"]]
		seen[taken] = true
	return "hills" if hills > MAX_HILL_SPOTS else ""

static func _mode_reason(fault: String) -> String:
	match fault:
		"goals":
			return "only one goal for each team"
		"bases":
			return "only one base for each team"
		"flags":
			return "only one flag for each team"
		"balls":
			return "only one ball spawn"
		"hills":
			return "too many hill spots (at most %d hill spots)" % MAX_HILL_SPOTS
	return ""

## The mode each mode object is for.
const MODE_OF: Dictionary = {"Goal": GameModesScript.SOCCER, "BallSpawn": GameModesScript.SOCCER,
	"Base": GameModesScript.CAPTURE_THE_FLAG, "Flag": GameModesScript.CAPTURE_THE_FLAG,
	"HillSpot": GameModesScript.KING_OF_THE_HILL}

## `def` (JSON or normalised) without the other modes' objects: what a round of
## `mode_id` is built from, by the host and every Online joiner alike.
static func for_mode(def: Dictionary, mode_id: String) -> Dictionary:
	var out: Dictionary = def.duplicate()
	out["parts"] = (def["parts"] as Array).filter(func(part: Dictionary) -> bool:
		return not is_mode_object(part["type"]) or MODE_OF[part["type"]] == mode_id)
	return out

## What the stage camera shows of `def`, round the origin.
static func view_rect(def: Dictionary) -> Rect2:
	var shown: Vector2 = LARGE_VIEW if def.get("size", "") == SIZE_LARGE else StageScript.DEFAULT_VIEW_SIZE
	return Rect2(-shown * 0.5, shown)

## What `def` (a definition `validate()` accepts, in either shape) still lacks
## to be played in `mode_id`, as translation keys; empty for a mode that needs
## no objects of its own. The side rules are `ModeKit.place_teams()`'s: Red
## starts left of the middle, and a side with no spawn may have no floor.
static func mode_missing(def: Dictionary, mode_id: String) -> Array[String]:
	var out: Array[String] = []
	var parts: Array = def["parts"]
	var at: Dictionary = {} # node name -> centre
	var boxes: Dictionary = {} # node name -> the object's whole box
	for i in parts.size():
		var type: String = parts[i]["type"]
		if not is_mode_object(type) or MODE_OF[type] != mode_id:
			continue
		var centre: Vector2 = _point(parts[i]["pos"])
		var size: Vector2 = _point(parts[i]["size"]) if bool(CATALOGUE[type]["sized"]) else Vector2.ZERO
		at[mode_node_name(parts, i)] = centre
		boxes[mode_node_name(parts, i)] = Rect2(centre - size * 0.5, size)
	var spawns: Array = (def["spawns"] as Array).map(func(p: Variant) -> Vector2: return _point(p))
	var one_sided := func(middle: float, usable: Array) -> bool:
		return usable.all(func(p: Vector2) -> bool: return p.x < middle) or usable.all(func(p: Vector2) -> bool: return p.x >= middle)
	match mode_id:
		GameModesScript.KING_OF_THE_HILL:
			var needed: int = 2 if bool(def.get("hill_moves", false)) else 1
			if at.size() < needed:
				out.append("STAGE_NEEDS_HILL" if at.is_empty() else "STAGE_NEEDS_SECOND_HILL")
		GameModesScript.SOCCER:
			for need: Array in [["Goal0", "STAGE_NEEDS_RED_GOAL"], ["Goal1", "STAGE_NEEDS_BLUE_GOAL"], ["BallSpawn", "STAGE_NEEDS_BALL"]]:
				if not at.has(need[0]):
					out.append(need[1])
			if at.has("BallSpawn"):
				var ball: Vector2 = at["BallSpawn"]
				var goals: Array = ["Goal0", "Goal1"].filter(func(n: String) -> bool: return boxes.has(n)) \
						.map(func(n: String) -> Rect2: return boxes[n])
				if goals.size() == 2 and not (at["Goal0"].x < ball.x and at["Goal1"].x > ball.x):
					out.append("STAGE_NEEDS_GOAL_SIDES")
				if goals.any(func(goal: Rect2) -> bool: return goal.has_point(ball)):
					out.append("STAGE_NEEDS_BALL_CLEAR")
				# Soccer puts nobody inside a goal.
				var usable: Array = spawns.filter(func(p: Vector2) -> bool:
					return not goals.any(func(goal: Rect2) -> bool: return goal.has_point(p)))
				if one_sided.call(ball.x, usable):
					out.append("STAGE_NEEDS_SPAWN_SIDES_BALL")
		GameModesScript.CAPTURE_THE_FLAG:
			for need: Array in [["Flag0", "STAGE_NEEDS_RED_FLAG"], ["Flag1", "STAGE_NEEDS_BLUE_FLAG"],
					["Base0", "STAGE_NEEDS_RED_BASE"], ["Base1", "STAGE_NEEDS_BLUE_BASE"]]:
				if not at.has(need[0]):
					out.append(need[1])
			if at.has("Flag0") and at.has("Flag1") and at.has("Base0") and at.has("Base1") \
					and not (at["Flag0"].x < at["Flag1"].x and at["Base0"].x < at["Base1"].x):
				out.append("STAGE_NEEDS_CTF_SIDES")
			if at.has("Flag0") and at.has("Flag1") and one_sided.call((at["Flag0"].x + at["Flag1"].x) * 0.5, spawns):
				out.append("STAGE_NEEDS_SPAWN_SIDES_FLAGS")
			for team in 2: # a flag in reach of the enemy base would score at a touch
				var flag: String = "Flag%d" % team
				var base: String = "Base%d" % (1 - team)
				if at.has(flag) and boxes.has(base):
					var box: Rect2 = boxes[base]
					if (at[flag] as Vector2).distance_to((at[flag] as Vector2).clamp(box.position, box.end)) <= CaptureTheFlagScript.TOUCH_RADIUS:
						out.append("STAGE_NEEDS_FLAG_CLEAR")
						break
	var view: Rect2 = view_rect(def)
	if boxes.values().any(func(box: Rect2) -> bool: return not view.grow(BOUNDS_SLACK).encloses(box)):
		out.append("STAGE_NEEDS_IN_VIEW")
	return out

## "tunnel", "fan" or "gust" for a wind part's `type`, else "".
static func wind_kind(type: Variant) -> String:
	return String((CATALOGUE.get(type, {}) as Dictionary).get("wind", ""))

## The direction a stage gust takes for `degrees`: 180 (left) or 0 (right).
## Nobody can leave a gust, and side wind with any lift takes away the grip a
## fighter walks against it with, so it only blows level.
static func level_aim(degrees: float) -> float:
	return 180.0 if absf(wrapf(degrees, -180.0, 180.0)) > 90.0 else 0.0

## "spikes", "saw" or "rock" for a hazard part's `type` (#1406), else "".
static func hazard_kind(type: Variant) -> String:
	return String((CATALOGUE.get(type, {}) as Dictionary).get("hazard", ""))

## The solid polygon of `part` as ground, or empty for one that is none (#1410).
static func solid_outline(part: Dictionary) -> PackedVector2Array:
	return PackedVector2Array() if is_pair(part.get("type")) else _solid_outline(part)

## A part's solid outline as a round starts (a mover where it starts), empty for
## one that is no ground.
static func _solid_outline(part: Dictionary) -> PackedVector2Array:
	var type: Variant = part.get("type")
	if type == KILL_FLOOR or is_mode_object(type) or hazard_kind(type) != "" or wind_kind(type) in ["tunnel", "gust"]:
		return PackedVector2Array()
	# A fan's housing is solid.
	return geometry_corners(part_geometry(part)) if wind_kind(type) == "fan" else world_outline(part)

## The y from which and to which a circle moving down the line `x` touches the
## edge `a`-`b`: (from, to), from > to when it never does.
static func _touch_span(x: float, radius: float, a: Vector2, b: Vector2) -> Vector2:
	var span := Vector2(INF, -INF)
	for corner: Vector2 in [a, b]:
		var dx: float = absf(corner.x - x)
		if dx <= radius + TOUCH_PX:
			var half: float = sqrt(maxf(radius * radius - dx * dx, 0.0))
			span = Vector2(minf(span.x, corner.y - half), maxf(span.y, corner.y + half))
	var side: Vector2 = (b - a).orthogonal().normalized() * radius
	for way: float in [-1.0, 1.0]:
		var at: Variant = Geometry2D.segment_intersects_segment(Vector2(x, -_FAR_PX), Vector2(x, _FAR_PX), a + side * way, b + side * way)
		if at != null:
			span = Vector2(minf(span.x, (at as Vector2).y), maxf(span.y, (at as Vector2).y))
	return span

## Where the rock of `parts[i]` lands, as a custom stage's FallingRock finds it:
## the y of its lowest point where its width first meets solid ground, or NAN
## with none. One that starts in ground (`rock_blocked()`) ends where it is.
static func rock_landing(parts: Array, i: int) -> float:
	var from: Vector2 = _point(parts[i]["pos"])
	var radius: float = (part_geometry(parts[i])["size"] as Vector2).x * 0.5
	var depths: PackedFloat32Array = FallingRockScript.fall_depths(1.0 / Engine.physics_ticks_per_second)
	var start: float = from.y + depths[0] # where the round first looks
	var best: float = INF
	for part: Dictionary in parts:
		var outline: PackedVector2Array = _solid_outline(part)
		if outline.size() < 3:
			continue
		if Geometry2D.is_point_in_polygon(Vector2(from.x, start), outline):
			return from.y + radius
		for k in outline.size():
			var span: Vector2 = _touch_span(from.x, radius, outline[k], outline[(k + 1) % outline.size()])
			if span.y < start or span.x >= best:
				continue
			if span.x <= start:
				return from.y + radius
			# A clip shorter than a tick's fall can be stepped over.
			var tick: int = depths.bsearch(span.x - from.y - TOUCH_PX)
			if tick < depths.size() and from.y + depths[tick] <= span.y + TOUCH_PX:
				best = span.x
	return best + radius if best - from.y <= FallingRockScript.MAX_FALL_DISTANCE else NAN

## Whether a rock landing at `landing` (`rock_landing()`) starts in solid ground,
## so it breaks the moment it falls.
static func rock_blocked(part: Dictionary, landing: float) -> bool:
	return landing <= _point(part["pos"]).y + (part_geometry(part)["size"] as Vector2).x * 0.5 + 1.0

## Whether a fighter of body `radius` spawned at `spawn` falls on to the spikes
## `parts[i]`: its body reaches them before ground under its middle catches it.
static func drops_onto(parts: Array, i: int, spawn: Vector2, radius: float) -> bool:
	var spikes: PackedVector2Array = geometry_corners(part_geometry(parts[i]))
	var reached: float = INF
	for k in spikes.size():
		var span: Vector2 = _touch_span(spawn.x, radius, spikes[k], spikes[(k + 1) % spikes.size()])
		if span.x <= span.y and span.y >= spawn.y:
			reached = minf(reached, maxf(span.x, spawn.y))
	if reached == INF:
		return false
	var feet := Vector2(spawn.x, reached + radius)
	for part: Dictionary in parts:
		var outline: PackedVector2Array = _solid_outline(part)
		for k in outline.size():
			if Geometry2D.segment_intersects_segment(spawn, feet, outline[k], outline[(k + 1) % outline.size()]) != null:
				return false
	return true

## Where hazard `parts[i]` can hurt, `grow` px wider all round: the spikes' box,
## all a saw passes over, a rock's column down to where it lands (`landing`, if
## `rock_landing()` is already known). Empty for any other part.
static func hazard_area(parts: Array, i: int, grow: float, landing: Variant = null) -> PackedVector2Array:
	var part: Dictionary = parts[i]
	var pos: Vector2 = _point(part["pos"])
	var geometry: Dictionary = part_geometry(part)
	match hazard_kind(part.get("type")):
		"spikes":
			geometry["size"] = (geometry["size"] as Vector2) + Vector2.ONE * grow * 2.0
			return geometry_corners(geometry)
		"saw":
			var disc := PackedVector2Array()
			for k in CIRCLE_SIDES:
				disc.append(pos + Vector2.from_angle(TAU * k / CIRCLE_SIDES) * ((geometry["size"] as Vector2).x * 0.5 + grow))
			return _hull(disc, Transform2D(0.0, _point(setting(part, "travel"))) * disc)
		"rock":
			var half: float = (geometry["size"] as Vector2).x * 0.5 + grow
			var floor_y: float = rock_landing(parts, i) if landing == null else float(landing)
			if is_nan(floor_y):
				floor_y = pos.y + FallingRockScript.MAX_FALL_DISTANCE
			elif rock_blocked(part, floor_y):
				floor_y = pos.y + half
			return PackedVector2Array([pos + Vector2(-half, -half), pos + Vector2(half, -half), Vector2(pos.x + half, floor_y), Vector2(pos.x - half, floor_y)])
	return PackedVector2Array()

## A part's setting, or its catalogue default when the part leaves it out.
static func setting(part: Dictionary, key: String) -> Variant:
	var params: Variant = part.get("params", {})
	if params is Dictionary and (params as Dictionary).has(key):
		return (params as Dictionary)[key]
	return ((CATALOGUE[part["type"]]["params"] as Dictionary)[key] as Dictionary).get("default")

## Whether `type` is the teleporter pair (#1407).
static func is_pair(type: Variant) -> bool:
	return bool((CATALOGUE.get(type, {}) as Dictionary).get("pair", false))

## A pair's two ends in the world, "pos" first (JSON or normalised shape).
static func pair_ends(part: Dictionary) -> PackedVector2Array:
	var at: Vector2 = _point(part["pos"])
	return PackedVector2Array([at, at + _point(part["params"]["exit"])])

## The number of pair `parts[i]`, from 1 in the order of the file.
static func pair_number(parts: Array, i: int) -> int:
	var number: int = 1
	for k in i:
		if is_pair(parts[k].get("type")):
			number += 1
	return number

static func pair_color(number: int) -> Color:
	return PAIR_COLORS[(number - 1) % PAIR_COLORS.size()]

static func pair_count(parts: Array) -> int:
	return parts.filter(func(part: Dictionary) -> bool: return is_pair(part.get("type"))).size()

## Why one end of a pair may not be at `at`, among `parts`: "bounds" (its ring
## leaves the stage), "ground" (a fighter there would overlap solid ground),
## "close" (another end is within TELEPORTER_MIN_GAP) or "". `others` are the
## ends it must keep clear of.
static func end_fault(parts: Array, at: Vector2, others: PackedVector2Array) -> String:
	if absf(at.x) + TELEPORTER_RADIUS > BOUNDS_X + BOUNDS_SLACK or absf(at.y) + TELEPORTER_RADIUS > BOUNDS_Y + BOUNDS_SLACK:
		return "bounds"
	if in_ground(parts, at):
		return "ground"
	for other: Vector2 in others:
		if at.distance_to(other) < TELEPORTER_MIN_GAP - BOUNDS_SLACK:
			return "close"
	return ""

## Whether a fighter centred at `at` would overlap solid ground.
static func in_ground(parts: Array, at: Vector2) -> bool:
	for part: Dictionary in parts:
		var outline: PackedVector2Array = _solid_outline(part)
		if outline.size() < 3:
			continue
		if Geometry2D.is_point_in_polygon(at, outline):
			return true
		for k in outline.size():
			if _off_segment(at, outline[k], outline[(k + 1) % outline.size()]) < FIGHTER_RADIUS - TOUCH_PX:
				return true
	return false

## Which teleporter limit `parts` break: {} if none, else {"fault" ("count" or an
## `end_fault()`), "part" (its index), "end" (0 or 1)}.
static func pair_fault(parts: Array) -> Dictionary:
	if pair_count(parts) > MAX_TELEPORTER_PAIRS:
		return {"fault": "count", "part": -1, "end": 0}
	var before := PackedVector2Array()
	for i in parts.size():
		if not is_pair(parts[i].get("type")):
			continue
		var ends: PackedVector2Array = pair_ends(parts[i])
		for k in 2:
			var fault: String = end_fault(parts, ends[k], before)
			if fault != "":
				return {"fault": fault, "part": i, "end": k}
			before.append(ends[k])
	return {}

static func _pair_reason(found: Dictionary) -> String:
	match String(found["fault"]):
		"count":
			return "too many teleporter pairs (the cap is %d)" % MAX_TELEPORTER_PAIRS
		"close":
			return "teleporter ends are too close (at least %d px apart)" % int(TELEPORTER_MIN_GAP)
		"ground":
			return "part %d (%s) has an end in solid ground" % [found["part"], TELEPORTER_PAIR]
	return "part %d (%s) has an end out of bounds" % [found["part"], TELEPORTER_PAIR]

## Whether `type` is a surface patch (#1405).
static func is_patch(type: Variant) -> bool:
	return bool((CATALOGUE.get(type, {}) as Dictionary).get("patch", false))

## "path", "turn" or "" (#1404).
static func mover_kind(type: Variant) -> String:
	return String((CATALOGUE.get(type, {}) as Dictionary).get("mover", ""))

## A path mover's "points" (JSON or normalised shape), offsets from its "pos".
static func path_points(part: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Variant in setting(part, "points"):
		out.append(_point(p))
	return out

## Where a path mover starts, from its "pos"; zero for any other part.
static func start_offset(part: Dictionary) -> Vector2:
	if mover_kind(part.get("type")) != "path":
		return Vector2.ZERO
	var points: PackedVector2Array = path_points(part)
	var loop: bool = String(setting(part, "motion")) == MovingPlatformScript.MOTION_LOOP
	var along: float = MovingPlatformScript.path_length(points, loop) * float(setting(part, "start")) / 100.0
	return MovingPlatformScript.path_offset(points, loop, along)

## The box round all a mover ever covers, in the world: its own box at every
## point of its path, or the circle it turns in; a saw's blade at both ends of
## its travel (#1406). Empty for any other part.
static func mover_reach(part: Dictionary) -> Rect2:
	if hazard_kind(part.get("type")) == "saw":
		var blade: Vector2 = part_geometry(part)["size"]
		var near := Rect2(_point(part["pos"]) - blade * 0.5, blade)
		return near.merge(Rect2(near.position + _point(setting(part, "travel")), blade))
	var kind: String = mover_kind(part.get("type"))
	if kind == "":
		return Rect2()
	var pos: Vector2 = _point(part["pos"])
	var size: Vector2 = part_geometry(part)["size"]
	if kind == "turn":
		var radius: float = size.length() * 0.5
		return Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	var out := Rect2(pos - size * 0.5, size)
	for p: Vector2 in path_points(part):
		out = out.merge(Rect2(pos + p - size * 0.5, size))
	return out

## The area a mover passes through, as polygons, its box grown by `grow` px a
## side: each leg of its path, the disc it spins in, or the poses it tips
## through. Empty for any other part.
static func mover_sweep(part: Dictionary, grow: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var kind: String = mover_kind(part.get("type"))
	if kind == "":
		return out
	var pos: Vector2 = _point(part["pos"])
	var size: Vector2 = part_geometry(part)["size"]
	var half: Vector2 = size * 0.5 + Vector2(grow, grow)
	var box := PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	if kind == "path":
		var vertices: PackedVector2Array = MovingPlatformScript.path_vertices(path_points(part),
			String(setting(part, "motion")) == MovingPlatformScript.MOTION_LOOP)
		for i in vertices.size() - 1:
			out.append(_hull(Transform2D(0.0, pos + vertices[i]) * box, Transform2D(0.0, pos + vertices[i + 1]) * box))
	elif String(setting(part, "mode")) == "spin":
		var disc := PackedVector2Array()
		var radius: float = (size.length() * 0.5 + grow) / cos(PI / 32.0)
		for k in 32:
			disc.append(pos + Vector2.from_angle(TAU * k / 32.0) * radius)
		out.append(disc)
	else:
		var tilt: float = float(setting(part, "max_tilt"))
		var steps: int = ceili(tilt * 2.0 / 5.0)
		# Each pose joined to the next, so nothing slips between them; in two
		# halves across the long side, as whole poses joined would also fill
		# beside the pivot, where nothing passes.
		var cut: Vector2 = Vector2(half.x, 0.0) if size.x >= size.y else Vector2(0.0, half.y)
		for side: float in [-0.5, 0.5]:
			var piece: PackedVector2Array = Transform2D(0.0, cut * side) * geometry_corners(
				{"pos": Vector2.ZERO, "size": (half - cut * 0.5) * 2.0, "angle": 0.0})
			var last := PackedVector2Array()
			for k in steps + 1:
				var degrees: float = float(part.get("rotation", 0.0)) - tilt + tilt * 2.0 * k / steps
				var pose: PackedVector2Array = Transform2D(deg_to_rad(degrees), pos) * piece
				if k > 0:
					out.append(_hull(last, pose))
				last = pose
	return out

## The convex hull round two outlines, its first corner not repeated.
static func _hull(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var points: PackedVector2Array = a.duplicate()
	points.append_array(b)
	var hull: PackedVector2Array = Geometry2D.convex_hull(points)
	hull.remove_at(hull.size() - 1)
	return hull

## Whether a mover would leave the stage bounds as it moves.
static func mover_out_of_bounds(part: Dictionary) -> bool:
	var reach: Rect2 = mover_reach(part)
	if not reach.has_area():
		return false
	var limit: Vector2 = Vector2(BOUNDS_X + BOUNDS_SLACK, BOUNDS_Y + BOUNDS_SLACK)
	return reach.position.x < -limit.x or reach.position.y < -limit.y or reach.end.x > limit.x or reach.end.y > limit.y

## Where a wind part's push is held below its "strength" setting: {} if nowhere,
## else {"push" (px/s² it pushes with), "way" ("side" or "down"), "sweep"}. Judged
## at the resting direction; "sweep" when only some sweep angle is held, "push"
## then being the least of them.
static func wind_held(part: Dictionary) -> Dictionary:
	var wind: String = wind_kind(part.get("type"))
	if wind == "":
		return {}
	var gusting: bool = wind == "gust" or (wind == "tunnel" and not bool(setting(part, "steady")))
	var side: float = WIND_GUST_LIMIT if gusting else WIND_STEADY_LIMIT
	var strength: float = float(setting(part, "strength"))
	var sweep: int = int(setting(part, "sweep_deg")) if wind == "fan" else 0
	var found: Dictionary = {}
	for off: int in [0] + range(-sweep, sweep + 1):
		var push: Vector2 = Vector2.from_angle(deg_to_rad(float(setting(part, "direction")) + off)) * strength
		var given: Vector2 = WindLimitsScript.limited(push, side)
		if given.length() > strength - 0.5 or (not found.is_empty() and (not found["sweep"] or given.length() >= float(found["push"]))):
			continue
		found = {"push": given.length(), "way": "down" if given.y > absf(given.x) else "side", "sweep": off != 0}
	return found

## Where a wind part pushes, as world polygons, the area as the part is placed
## first; then a fan's sweep limits, and both again at its travel's far end.
## None for any other part. The editor and the previews draw from this.
static func wind_areas(part: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	match wind_kind(part.get("type")):
		"tunnel":
			out.append(geometry_corners(part_geometry(part)))
		"gust":
			out.append(geometry_corners({"pos": Vector2.ZERO, "size": GUST_SIZE, "angle": 0.0}))
		"fan":
			var aim: float = deg_to_rad(float(setting(part, "direction")))
			var sweep: float = deg_to_rad(float(setting(part, "sweep_deg")))
			var travel: Vector2 = _point(setting(part, "travel"))
			var column: PackedVector2Array = _fan_column(part)
			var turns: Array[float] = [aim]
			if not is_zero_approx(sweep):
				turns.append_array([aim - sweep, aim + sweep])
			var places: Array[Vector2] = [_point(part["pos"])]
			if travel != Vector2.ZERO:
				places.append(_point(part["pos"]) + travel)
			for place: Vector2 in places:
				for turn: float in turns:
					out.append(Transform2D(turn, place) * column)
	return out

## All a moving fan's column passes over, one polygon. A travelling fan's is
## the convex hull of what it covers at both ends: exact without a sweep, a
## little generous with one. None for a part that neither sweeps nor travels.
static func wind_swept(part: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if part.get("type") != "Fan":
		return out
	var travel: Vector2 = _point(setting(part, "travel"))
	var sweeps: bool = float(setting(part, "sweep_deg")) > 0.0
	if not sweeps and travel == Vector2.ZERO:
		return out
	var local: PackedVector2Array = _fan_swept(part) if sweeps \
			else Transform2D(deg_to_rad(float(setting(part, "direction"))), Vector2.ZERO) * _fan_column(part)
	var near: PackedVector2Array = Transform2D(0.0, _point(part["pos"])) * local
	if travel == Vector2.ZERO:
		out.append(near)
		return out
	near.append_array(Transform2D(0.0, _point(part["pos"]) + travel) * local)
	var hull: PackedVector2Array = Geometry2D.convex_hull(near)
	hull.resize(hull.size() - 1) # its last point repeats the first
	out.append(hull)
	return out

## Swept columns by shape, so a redraw does not join them again.
static var _swept_cache: Dictionary = {}
const SWEPT_CACHE_CAP: int = 64

## All a sweeping fan's column passes over, about the fan's centre. Not to be
## changed: it is the cached copy.
static func _fan_swept(part: Dictionary) -> PackedVector2Array:
	var key: Array = [float(setting(part, "direction")), float(setting(part, "sweep_deg")),
		float(setting(part, "column_length")), float(setting(part, "column_width"))]
	if _swept_cache.has(key):
		return _swept_cache[key]
	var sweep: float = deg_to_rad(float(setting(part, "sweep_deg")))
	var aim: float = deg_to_rad(float(setting(part, "direction")))
	var column: PackedVector2Array = _fan_column(part)
	var swept: PackedVector2Array = Transform2D(aim - sweep, Vector2.ZERO) * column
	var steps: int = ceili(rad_to_deg(sweep) * 2.0 / SWEEP_STEP_DEG)
	for k in range(1, steps + 1):
		var next: PackedVector2Array = Transform2D(aim - sweep + 2.0 * sweep * k / steps, Vector2.ZERO) * column
		var largest: float = 0.0
		for polygon: PackedVector2Array in Geometry2D.merge_polygons(swept, next):
			var area: float = outline_box(polygon).get_area() # a hole is smaller
			if area > largest:
				largest = area
				swept = polygon
	if _swept_cache.size() >= SWEPT_CACHE_CAP:
		_swept_cache.clear()
	_swept_cache[key] = swept
	return swept

## A fan's air column about its centre, pointing along +x.
static func _fan_column(part: Dictionary) -> PackedVector2Array:
	var far: float = FAN_NOZZLE_PX + float(setting(part, "column_length"))
	var half: float = float(setting(part, "column_width")) * 0.5
	return PackedVector2Array([Vector2(FAN_NOZZLE_PX, -half), Vector2(far, -half), Vector2(far, half), Vector2(FAN_NOZZLE_PX, half)])

## Which wind limit `parts` break (JSON or normalised shape): "gust_aim" (a
## stage gust not blowing left or right), "gusts", "count", "area", "travel" (a
## fan leaving the bounds), or "".
static func wind_fault(parts: Array) -> String:
	var gusts: int = 0
	var zones: int = 0
	var area: float = 0.0
	for part: Dictionary in parts:
		match wind_kind(part.get("type")):
			"gust":
				var aim: float = absf(float(setting(part, "direction")))
				if aim != 0.0 and aim != 180.0:
					return "gust_aim"
				gusts += 1
			"tunnel":
				zones += 1
				var size: Vector2 = part_geometry(part)["size"]
				area += size.x * size.y
			"fan":
				zones += 1
				area += float(setting(part, "column_length")) * float(setting(part, "column_width"))
				if not _in_bounds(_point(part["pos"]) + _point(setting(part, "travel"))):
					return "travel"
	if gusts > MAX_STAGE_GUSTS:
		return "gusts"
	if zones > MAX_WIND_PARTS:
		return "count"
	return "area" if area > MAX_WIND_AREA else ""

static func _wind_reason(fault: String) -> String:
	match fault:
		"gust_aim":
			return "a stage gust blows left or right only (direction 0 or 180)"
		"gusts":
			return "more than one stage gust"
		"count":
			return "too many wind tunnels and fans (the cap is %d)" % MAX_WIND_PARTS
		"area":
			return "too much wind (the tunnels and fans may cover %d px² together)" % int(MAX_WIND_AREA)
		"travel":
			return "a fan travels out of bounds"
	return ""

## Whether `type` is a shape part (#1401).
static func is_shape(type: Variant) -> bool:
	return (CATALOGUE.get(type, {}) as Dictionary).has("shape")

## The smallest "size" a sized part of `type` takes.
static func min_size(type: Variant) -> Vector2:
	return (CATALOGUE.get(type, {}) as Dictionary).get("min_size", Vector2(MIN_PART_SIDE, MIN_PART_SIDE))

## A part's outline about its "pos", before its turn: a shape's own, a box's
## four corners (clockwise from its top left), nothing for the kill floor or a
## polygon without corners. Takes a part in JSON or normalised shape.
static func local_outline(part: Dictionary) -> PackedVector2Array:
	var entry: Dictionary = CATALOGUE.get(part.get("type"), {})
	var shape: String = String(entry.get("shape", ""))
	var params: Dictionary = part.get("params", {})
	var out := PackedVector2Array()
	if entry.get("hazard", "") in ["saw", "rock"]: # a circle about "pos" (#1406)
		var radius: float = (part_geometry({"type": part["type"], "pos": Vector2.ZERO, "params": params})["size"] as Vector2).x * 0.5
		for i in CIRCLE_SIDES:
			out.append(Vector2.from_angle(TAU * i / CIRCLE_SIDES - PI * 0.5) * radius)
		return out
	if shape == "polygon":
		var corners: Variant = params.get("corners")
		if corners is Array or corners is PackedVector2Array:
			for corner: Variant in corners:
				out.append(_point(corner))
		return out
	if not bool(entry.get("sized", false)):
		return out
	var size: Vector2 = _point(part.get("size", entry["default_size"]))
	var half: Vector2 = size * 0.5
	match shape:
		"ramp":
			if bool(params.get("flipped", false)): # rises to the left
				return PackedVector2Array([-half, half, Vector2(-half.x, half.y)])
			return PackedVector2Array([Vector2(-half.x, half.y), Vector2(half.x, -half.y), half])
		"triangle":
			return PackedVector2Array([Vector2(0, -half.y), half, Vector2(-half.x, half.y)])
		"circle":
			for i in CIRCLE_SIDES:
				out.append(Vector2.from_angle(TAU * i / CIRCLE_SIDES - PI * 0.5) * half)
			return out
		"half_circle": # the dome up, its flat side the bottom of the box
			@warning_ignore("integer_division")
			var sides: int = CIRCLE_SIDES / 2
			for i in sides + 1:
				var at: Vector2 = Vector2.from_angle(PI + PI * i / sides)
				out.append(Vector2(at.x * half.x, half.y + at.y * size.y))
			return out
		"rounded_slab":
			var radius: float = minf(minf(size.x, size.y) / 3.0, SLAB_RADIUS)
			var inner: Vector2 = half - Vector2(radius, radius)
			var centres: Array[Vector2] = [-inner, Vector2(inner.x, -inner.y), inner, Vector2(-inner.x, inner.y)]
			for k in 4:
				for i in SLAB_STEPS + 1:
					out.append(centres[k] + Vector2.from_angle(PI + PI * 0.5 * (k + float(i) / SLAB_STEPS)) * radius)
			return out
	return PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])

## A part's `local_outline()` turned and put at its "pos", a path mover where
## it starts.
static func world_outline(part: Dictionary) -> PackedVector2Array:
	var at := Transform2D(deg_to_rad(float(part.get("rotation", 0.0))), _point(part["pos"]) + start_offset(part))
	return at * local_outline(part)

## The box round `points` (empty without any).
static func outline_box(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var box := Rect2(points[0], Vector2.ZERO)
	for p: Vector2 in points:
		box = box.expand(p)
	return box

## The corners a part counts against MAX_STAGE_CORNERS: a shape's, else none.
static func corner_count(part: Dictionary) -> int:
	return local_outline(part).size() if is_shape(part.get("type")) else 0

## Why a shape cannot have this outline, or "" when it can. Where it may stand
## is checked with the whole part, by `validate()`.
static func outline_problem(outline: PackedVector2Array, turn: float = 0.0, at: Vector2 = Vector2.ZERO) -> String:
	match outline_fault(outline, turn, at):
		"corners":
			return "needs %d to %d corners" % [MIN_CORNERS, MAX_CORNERS]
		"number":
			return "has a corner that is not a number"
		"oversize":
			return "is oversize (max %dx%d)" % [int(MAX_PART_WIDTH), int(MAX_PART_HEIGHT)]
		"edge":
			return "has an edge shorter than %d px" % int(MIN_EDGE)
		"crosses":
			return "crosses or touches itself"
		"area":
			return "covers less than %d px²" % int(MIN_SHAPE_AREA)
		"pieces":
			return "cannot be split into convex pieces"
	return ""

## Which rule `outline_problem()` would give, as a word the editor translates
## ("corners", "number", "oversize", "edge", "crosses", "area", "pieces"), or "".
static func outline_fault(outline: PackedVector2Array, turn: float = 0.0, at: Vector2 = Vector2.ZERO) -> String:
	var n: int = outline.size()
	if n < MIN_CORNERS or n > MAX_CORNERS: # before anything that grows with them
		return "corners"
	for p: Vector2 in outline:
		if not p.is_finite():
			return "number"
	var box: Rect2 = outline_box(outline)
	if box.size.x > MAX_PART_WIDTH + BOUNDS_SLACK or box.size.y > MAX_PART_HEIGHT + BOUNDS_SLACK:
		return "oversize"
	for i in n:
		if outline[i].distance_to(outline[(i + 1) % n]) < MIN_EDGE - BOUNDS_SLACK:
			return "edge"
	if _touches_itself(outline):
		return "crosses"
	if _area(outline) < MIN_SHAPE_AREA - BOUNDS_SLACK:
		return "area"
	# As the part ends up (turned by `turn` radians, at `at`): it must split there
	# and the engine must be able to fill it.
	for points: PackedVector2Array in [outline, Transform2D(turn, at) * outline]:
		if Geometry2D.triangulate_polygon(points).is_empty():
			return "pieces"
	if convex_pieces(outline, turn).is_empty():
		return "pieces"
	return ""

## `outline` as convex polygons that cover it, for a part turned `turn` radians,
## or none when it cannot be split. A convex outline is one piece, so it has no
## seams. A concave one is cut along lines that stand upright in the stage, so no
## seam runs along the ground and no thin wedge lies under it: a fighter walks
## over the joints as over one platform (Godot's own decomposition leaves wedges
## that a body sinks into).
static func convex_pieces(outline: PackedVector2Array, turn: float = 0.0) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = []
	var clean: PackedVector2Array = _without_straight_corners(outline)
	if clean.size() < 3:
		return pieces
	var turns: int = 0
	for i in clean.size():
		var cross: float = (clean[(i + 1) % clean.size()] - clean[i]).cross(clean[(i + 2) % clean.size()] - clean[(i + 1) % clean.size()])
		turns |= 1 if cross > 0.0 else 2
	if turns != 3:
		pieces.append(clean)
		return pieces
	var back := Transform2D(-turn, Vector2.ZERO)
	var covered: float = 0.0
	for piece: PackedVector2Array in _upright_pieces(Transform2D(turn, Vector2.ZERO) * clean):
		if _area(piece) > 0.5:
			pieces.append(back * piece)
			covered += _area(piece)
	# Snapping to the cuts moves an edge a hair at most, so the slack is by length.
	var length: float = 0.0
	for i in outline.size():
		length += outline[i].distance_to(outline[(i + 1) % outline.size()])
	if absf(covered - _area(outline)) > 1.0 + 0.02 * length:
		pieces.clear()
	return pieces

## A simple polygon cut at each corner's x into trapezoids, neighbours joined
## while the two stay convex.
static func _upright_pieces(corners: PackedVector2Array) -> Array[PackedVector2Array]:
	# Corners all but above one another share an x, so no strip is a hair wide.
	var xs: Array[float] = []
	var sorted: Array = Array(corners)
	sorted.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	for p: Vector2 in sorted:
		if xs.is_empty() or p.x - xs[xs.size() - 1] > STRIP_SLACK:
			xs.append(p.x)
	var points: PackedVector2Array = corners.duplicate()
	for i in points.size():
		var near: int = clampi(xs.bsearch(points[i].x, false) - 1, 0, xs.size() - 1)
		points[i].x = xs[near]
	# Each piece: {"top", "bottom"}, its two chains from left to right.
	var made: Array[Dictionary] = []
	var open: Array[Dictionary] = []
	for s in xs.size() - 1:
		var left: float = xs[s]
		var right: float = xs[s + 1]
		var spans: Array[PackedVector2Array] = []
		for i in points.size():
			var a: Vector2 = points[i]
			var b: Vector2 = points[(i + 1) % points.size()]
			if minf(a.x, b.x) <= left and maxf(a.x, b.x) >= right:
				spans.append(PackedVector2Array([Vector2(left, lerpf(a.y, b.y, (left - a.x) / (b.x - a.x))),
						Vector2(right, lerpf(a.y, b.y, (right - a.x) / (b.x - a.x)))]))
		spans.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool: return a[0].y + a[1].y < b[0].y + b[1].y)
		var next: Array[Dictionary] = []
		for k in range(0, spans.size() - 1, 2): # inside, from each edge to the next
			var top: PackedVector2Array = spans[k]
			var bottom: PackedVector2Array = spans[k + 1]
			var joined: Dictionary = {}
			for piece: Dictionary in open:
				if _joins(piece, top, bottom):
					joined = piece
					break
			if joined.is_empty():
				joined = {"top": top, "bottom": bottom}
				made.append(joined)
			else:
				joined["top"] = (joined["top"] as PackedVector2Array) + top.slice(1)
				joined["bottom"] = (joined["bottom"] as PackedVector2Array) + bottom.slice(1)
			next.append(joined)
		open = next
	var out: Array[PackedVector2Array] = []
	for piece: Dictionary in made:
		var round_it: PackedVector2Array = (piece["bottom"] as PackedVector2Array).duplicate()
		round_it.reverse()
		var clean: PackedVector2Array = _without_straight_corners((piece["top"] as PackedVector2Array) + round_it)
		if clean.size() >= 3:
			out.append(clean)
	return out

## Whether the strip from `top` to `bottom` carries `piece` on and stays convex:
## the same side between them, the top bending no way but down and the bottom up.
static func _joins(piece: Dictionary, top: PackedVector2Array, bottom: PackedVector2Array) -> bool:
	var above: PackedVector2Array = piece["top"]
	var below: PackedVector2Array = piece["bottom"]
	if above[above.size() - 1].distance_to(top[0]) > 0.01 or below[below.size() - 1].distance_to(bottom[0]) > 0.01:
		return false
	var was_above: Vector2 = above[above.size() - 1] - above[above.size() - 2]
	var was_below: Vector2 = below[below.size() - 1] - below[below.size() - 2]
	# Unit edges, so the slack is an angle however long they are.
	return was_above.normalized().cross((top[1] - top[0]).normalized()) >= -JOIN_SLACK \
			and was_below.normalized().cross((bottom[1] - bottom[0]).normalized()) <= JOIN_SLACK

## `points` without the corners that lie on the line from one neighbour to the
## next (or on a neighbour), which add nothing to collide with.
static func _without_straight_corners(points: PackedVector2Array) -> PackedVector2Array:
	var apart := PackedVector2Array()
	for p: Vector2 in points:
		if apart.is_empty() or apart[apart.size() - 1].distance_to(p) > 0.05:
			apart.append(p)
	if apart.size() > 1 and apart[0].distance_to(apart[apart.size() - 1]) <= 0.05:
		apart.remove_at(apart.size() - 1)
	# One at a time, each judged against the neighbours still there: of two all
	# but on top of one another, only one goes.
	var k: int = 0
	var kept_run: int = 0
	while apart.size() >= 3 and kept_run < apart.size():
		k %= apart.size()
		if _off_segment(apart[k], apart[k - 1], apart[(k + 1) % apart.size()]) > 0.05:
			k += 1
			kept_run += 1
		else:
			apart.remove_at(k)
			kept_run = 0
	return apart

static func _area(points: PackedVector2Array) -> float:
	var twice: float = 0.0
	for i in points.size():
		twice += points[i].cross(points[(i + 1) % points.size()])
	return absf(twice) * 0.5

## Whether two edges cross or touch anywhere but at the corner neighbours share.
static func _touches_itself(outline: PackedVector2Array) -> bool:
	var n: int = outline.size()
	for i in n:
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[(i + 1) % n]
		# Folded back along itself at corner b.
		var c: Vector2 = outline[(i + 2) % n]
		if _off_segment(c, a, b) < TOUCH_SLACK or _off_segment(a, b, c) < TOUCH_SLACK:
			return true
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			var d: Vector2 = outline[j]
			var e: Vector2 = outline[(j + 1) % n]
			var across: bool = (b - a).cross(d - a) * (b - a).cross(e - a) < 0.0 and (e - d).cross(a - d) * (e - d).cross(b - d) < 0.0
			if across or minf(minf(_off_segment(d, a, b), _off_segment(e, a, b)),
					minf(_off_segment(a, d, e), _off_segment(b, d, e))) < TOUCH_SLACK:
				return true
	return false

static func _off_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

static func _point(v: Variant) -> Vector2:
	return v if v is Vector2 else Vector2(float(v[0]), float(v[1]))

static func validate_text(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _reject("malformed JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()])
	return validate(json.data)

static func validate(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return _reject("the definition must be a JSON object")
	var d: Dictionary = data
	if not d.has("schema") or not _is_int(d["schema"]) or (int(d["schema"]) != SCHEMA_VERSION and int(d["schema"]) != SCHEMA_V1):
		return _reject("unsupported schema version (expected %d or %d)" % [SCHEMA_V1, SCHEMA_VERSION])
	var schema: int = int(d["schema"])
	if typeof(d.get("name")) != TYPE_STRING or String(d["name"]).strip_edges() == "":
		return _reject("name must be a non-empty string")
	if String(d["name"]).length() > MAX_NAME_LENGTH:
		return _reject("name is longer than %d characters" % MAX_NAME_LENGTH)
	if typeof(d.get("parts")) != TYPE_ARRAY:
		return _reject("parts must be an array")
	var parts: Array = d["parts"]
	if parts.size() > MAX_PARTS:
		return _reject("too many parts (%d, the cap is %d)" % [parts.size(), MAX_PARTS])
	var kill_floors: int = 0
	var clean_parts: Array = []
	var capacity: int = 0
	var corners: int = 0
	for i in parts.size():
		var res: Dictionary = _check_part(parts[i], i, schema)
		if res.has("reason"):
			return _reject(res["reason"])
		if res["part"]["type"] == KILL_FLOOR:
			kill_floors += 1
		capacity += int(CATALOGUE[res["part"]["type"]]["cost"])
		corners += corner_count(res["part"])
		if corners > MAX_STAGE_CORNERS:
			return _reject("too many corners in the stage's shapes (the cap is %d)" % MAX_STAGE_CORNERS)
		clean_parts.append(res["part"])
	if kill_floors == 0:
		return _reject("no KillFloor part (every stage needs one)")
	if kill_floors > 1:
		return _reject("more than one KillFloor part")
	if capacity > MAX_CAPACITY:
		return _reject("over capacity (%d of %d; cheaper parts or fewer of them)" % [capacity, MAX_CAPACITY])
	var wind: String = wind_fault(clean_parts)
	if wind != "":
		return _reject(_wind_reason(wind))
	var pairs: Dictionary = pair_fault(clean_parts)
	if not pairs.is_empty():
		return _reject(_pair_reason(pairs))
	var crowded: String = mode_fault(clean_parts)
	if crowded != "":
		return _reject(_mode_reason(crowded))
	if typeof(d.get("spawns")) != TYPE_ARRAY:
		return _reject("spawns must be an array")
	var spawns: Array = d["spawns"]
	if spawns.size() < MIN_SPAWNS:
		return _reject("too few spawns (%d, at least %d needed)" % [spawns.size(), MIN_SPAWNS])
	if spawns.size() > MAX_SPAWNS:
		return _reject("too many spawns (%d, the cap is %d)" % [spawns.size(), MAX_SPAWNS])
	var clean_spawns: Array = []
	for i in spawns.size():
		var p: Variant = _vec(spawns[i])
		if p == null:
			return _reject("spawn %d must be [x, y] numbers" % i)
		if not _in_bounds(p):
			return _reject("spawn %d is out of bounds" % i)
		clean_spawns.append(p)
	var clean_weapon_spawns: Array = []
	if d.has("weapon_spawns") and schema != SCHEMA_V1:
		if typeof(d["weapon_spawns"]) != TYPE_ARRAY:
			return _reject("weapon_spawns must be an array")
		var points: Array = d["weapon_spawns"]
		if points.size() > MAX_WEAPON_SPAWNS:
			return _reject("too many weapon spawns (%d, the cap is %d)" % [points.size(), MAX_WEAPON_SPAWNS])
		for i in points.size():
			var p: Variant = _vec(points[i])
			if p == null:
				return _reject("weapon spawn %d must be [x, y] numbers" % i)
			if not _in_bounds(p):
				return _reject("weapon spawn %d is out of bounds" % i)
			clean_weapon_spawns.append(p)
	var modes: Array = []
	if d.has("modes"):
		if typeof(d["modes"]) != TYPE_ARRAY:
			return _reject("modes must be an array of mode ids")
		for m in d["modes"]:
			if typeof(m) != TYPE_STRING or not GameModesScript.IDS.has(m):
				return _reject("unknown mode tag '%s'" % str(m))
			if not modes.has(m):
				modes.append(m)
	var def: Dictionary = {"schema": SCHEMA_VERSION, "name": String(d["name"]), "parts": clean_parts,
		"spawns": clean_spawns, "weapon_spawns": clean_weapon_spawns, "modes": modes}
	# #1409: kept only when off its default, so older files are written as before.
	if d.has("size") and schema != SCHEMA_V1:
		if typeof(d["size"]) != TYPE_STRING or d["size"] != SIZE_LARGE:
			return _reject("size must be \"%s\" (leave it out for the normal view)" % SIZE_LARGE)
		def["size"] = SIZE_LARGE
	# #1410: written only when true, so older files are written as before.
	if d.has("hill_moves") and schema != SCHEMA_V1:
		if typeof(d["hill_moves"]) != TYPE_BOOL:
			return _reject("hill_moves must be true or false")
		if d["hill_moves"]:
			def["hill_moves"] = true
	if d.has("background") and schema != SCHEMA_V1:
		var checked: Dictionary = _check_background(d["background"])
		if checked.has("reason"):
			return _reject(checked["reason"])
		if not (checked["background"] as Dictionary).is_empty():
			def["background"] = checked["background"]
	return {"ok": true, "reason": "", "def": def}

## {"background"} with a file's "background" normalised (defaults dropped), or
## {"reason"} why it is refused (#1409).
static func _check_background(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"reason": "background must be an object"}
	var given: Dictionary = raw
	for key: Variant in given:
		if not ["layers", "sky", "seed"].has(key):
			return {"reason": "background has unknown field '%s'" % str(key)}
	var out: Dictionary = {}
	if given.has("layers"):
		if typeof(given["layers"]) != TYPE_ARRAY:
			return {"reason": "background layers must be an array"}
		var picked: Array = []
		for kind: Variant in given["layers"]:
			if typeof(kind) != TYPE_STRING or not StageBackgroundScript.KINDS.has(kind):
				return {"reason": "unknown background layer '%s'" % str(kind)}
			if picked.has(kind):
				return {"reason": "background layer '%s' is listed twice" % kind}
			picked.append(kind)
		var ordered: Array = Array(StageBackgroundScript.KINDS).filter(func(kind: String) -> bool: return picked.has(kind))
		if ordered != Array(StageBackgroundScript.DEFAULT_LAYERS):
			out["layers"] = ordered
	if given.has("sky"):
		if typeof(given["sky"]) != TYPE_STRING or not PaletteScript.SKIES.has(given["sky"]):
			return {"reason": "unknown sky '%s'" % str(given["sky"])}
		out["sky"] = String(given["sky"])
	if given.has("seed"):
		var value: Variant = given["seed"]
		if not _is_int(value) or float(value) < 1.0 or float(value) > MAX_SKYLINE_SEED:
			return {"reason": "background seed must be a whole number from 1 to %d" % MAX_SKYLINE_SEED}
		out["seed"] = int(value)
	return {"background": out}

## An accepted (normalised) definition back in its JSON shape: vectors as [x, y]
## arrays, ready for `JSON.stringify()` (#1049: sent to Online joiners; #1047:
## saved to a file). `validate()` of the result gives `def` back.
static func to_json_data(def: Dictionary) -> Dictionary:
	var parts: Array = []
	for part: Dictionary in def.get("parts", []):
		var out: Dictionary = {"type": part["type"], "pos": _arr(part["pos"])}
		if part.has("size"):
			out["size"] = _arr(part["size"])
		if part.has("rotation"):
			out["rotation"] = float(part["rotation"])
		var params: Dictionary = _json_params(part.get("params", {}))
		# A setting newer than the stages already out there ("omit_default") is
		# written only when used, so an older build still reads the rest.
		var specs: Dictionary = (CATALOGUE.get(part["type"], {}) as Dictionary).get("params", {})
		for key: String in specs:
			var spec: Dictionary = specs[key]
			if bool(spec.get("omit_default", false)) and params.has(key) and params[key] == spec["default"]:
				params.erase(key)
		if not params.is_empty():
			out["params"] = params
		parts.append(out)
	var spawns: Array = []
	for p: Vector2 in def.get("spawns", []):
		spawns.append(_arr(p))
	var data: Dictionary = {"schema": SCHEMA_VERSION, "name": String(def.get("name", "")), "parts": parts, "spawns": spawns}
	var weapon_spawns: Array = []
	for p: Variant in def.get("weapon_spawns", []):
		weapon_spawns.append(_arr(_point(p)))
	if not weapon_spawns.is_empty():
		data["weapon_spawns"] = weapon_spawns
	if not (def.get("modes", []) as Array).is_empty():
		data["modes"] = (def["modes"] as Array).duplicate()
	if def.has("size"):
		data["size"] = String(def["size"])
	if bool(def.get("hill_moves", false)):
		data["hill_moves"] = true
	if def.has("background"):
		data["background"] = (def["background"] as Dictionary).duplicate(true)
	return data

## Checks one param value against its spec from CATALOGUE. {"ok": true, "value"}
## with the value normalised (a point as Vector2, a list of points as an Array of
## Vector2), or {"ok": false, "reason"} with the part-free reason. Static, so a
## test can check a spec without a part.
static func check_param(spec: Dictionary, value: Variant) -> Dictionary:
	match String(spec.get("type", "")):
		"bool":
			if typeof(value) != TYPE_BOOL:
				return {"ok": false, "reason": "must be true or false"}
			return {"ok": true, "value": value}
		"number":
			if (typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT) or is_nan(float(value)) or is_inf(float(value)):
				return {"ok": false, "reason": "must be a number"}
			var n: float = float(value)
			if n < float(spec["min"]) or n > float(spec["max"]):
				return {"ok": false, "reason": "must be from %s to %s" % [str(spec["min"]), str(spec["max"])]}
			return {"ok": true, "value": n}
		"choice":
			if typeof(value) != TYPE_STRING or not (spec["options"] as Array).has(value):
				return {"ok": false, "reason": "must be one of %s" % ", ".join(PackedStringArray(spec["options"]))}
			return {"ok": true, "value": String(value)}
		"point":
			var p: Variant = _vec(value)
			if p == null:
				return {"ok": false, "reason": "must be [x, y] numbers"}
			if not _in_bounds(p * 0.5 if bool(spec.get("offset", false)) else p):
				return {"ok": false, "reason": "is out of bounds"}
			if spec.has("min") and (p.x < (spec["min"] as Vector2).x or p.y < (spec["min"] as Vector2).y
					or p.x > (spec["max"] as Vector2).x or p.y > (spec["max"] as Vector2).y):
				return {"ok": false, "reason": "must be from %s to %s" % [str(spec["min"]), str(spec["max"])]}
			return {"ok": true, "value": p}
		"points":
			if typeof(value) != TYPE_ARRAY or (value as Array).is_empty() or (value as Array).size() > MAX_POINTS:
				return {"ok": false, "reason": "must be a list of 1 to %d points" % MAX_POINTS}
			var out: Array = []
			for raw in value:
				var q: Variant = _vec(raw)
				if q == null:
					return {"ok": false, "reason": "must be a list of [x, y] points"}
				# Offsets between two places in the stage, so up to twice a bound (#1404).
				if not _in_bounds(q * 0.5):
					return {"ok": false, "reason": "has a point out of bounds"}
				out.append(q)
			return {"ok": true, "value": out}
		"corners":
			if typeof(value) != TYPE_ARRAY or (value as Array).size() < MIN_CORNERS or (value as Array).size() > MAX_CORNERS:
				return {"ok": false, "reason": "must be a list of %d to %d corners" % [MIN_CORNERS, MAX_CORNERS]}
			var list: Array = []
			for raw in value:
				var at: Variant = _vec(raw)
				if at == null:
					return {"ok": false, "reason": "must be a list of [x, y] corners"}
				if absf(at.x) > MAX_PART_WIDTH or absf(at.y) > MAX_PART_HEIGHT:
					return {"ok": false, "reason": "has a corner too far from its centre"}
				list.append(at)
			return {"ok": true, "value": list}
	return {"ok": false, "reason": "has an unknown setting type"}

static func _json_params(params: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in params:
		var v: Variant = params[k]
		if v is Vector2:
			out[k] = _arr(v)
		elif v is Array:
			var arr: Array = []
			for q in v:
				arr.append(_arr(q))
			out[k] = arr
		else:
			out[k] = v
	return out

static func _arr(v: Vector2) -> Array:
	return [v.x, v.y]

## Why `validate()` would refuse this JSON-shaped part by itself, or "" (#1408:
## the editor checks the parts of a group before it takes them).
static func part_problem(part: Dictionary) -> String:
	return String(_check_part(part, 0).get("reason", ""))

static func _check_part(raw: Variant, i: int, schema: int = SCHEMA_VERSION) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {"reason": "part %d must be an object" % i}
	var p: Dictionary = raw
	var type: Variant = p.get("type")
	if typeof(type) != TYPE_STRING or not CATALOGUE.has(type) or (schema == SCHEMA_V1 and not SCHEMA_V1_PARTS.has(type)):
		return {"reason": "part %d has unknown type '%s'" % [i, str(type)]}
	var spec: Dictionary = CATALOGUE[type]
	var pos: Variant = _vec(p.get("pos"))
	if pos == null:
		return {"reason": "part %d (%s) needs pos [x, y] numbers" % [i, type]}
	if not _in_bounds(pos):
		return {"reason": "part %d (%s) is out of bounds" % [i, type]}
	var clean: Dictionary = {"type": type, "pos": pos}
	if spec["sized"]:
		var size: Variant = _vec(p.get("size"))
		if size == null:
			return {"reason": "part %d (%s) needs size [w, h] numbers" % [i, type]}
		var least: Vector2 = min_size(type)
		if size.x < least.x or size.y < least.y:
			if spec.has("min_size"):
				return {"reason": "part %d (%s) is smaller than %dx%d px" % [i, type, int(least.x), int(least.y)]}
			return {"reason": "part %d (%s) is smaller than %d px on a side" % [i, type, int(MIN_PART_SIDE)]}
		if size.x > MAX_PART_WIDTH or size.y > MAX_PART_HEIGHT:
			return {"reason": "part %d (%s) is oversize (max %dx%d)" % [i, type, int(MAX_PART_WIDTH), int(MAX_PART_HEIGHT)]}
		clean["size"] = size
	elif p.has("size"):
		return {"reason": "part %d (%s) takes no size" % [i, type]}
	if p.has("rotation"):
		if schema == SCHEMA_V1 or not spec["rotatable"]:
			return {"reason": "part %d (%s) takes no rotation" % [i, type]}
		if (typeof(p["rotation"]) != TYPE_FLOAT and typeof(p["rotation"]) != TYPE_INT) or not is_finite(float(p["rotation"])) \
				or absf(float(p["rotation"])) > MAX_ROTATION:
			return {"reason": "part %d (%s) rotation must be a number from -%d to %d degrees" % [i, type, int(MAX_ROTATION), int(MAX_ROTATION)]}
		clean["rotation"] = float(p["rotation"])
	# The whole box, not just its centre, must stay inside the bounds, as turned.
	if spec["sized"]:
		var turn: float = float(clean.get("rotation", 0.0))
		var turned: bool = not is_zero_approx(turn)
		var reach: Vector2 = half_extents(clean["size"], deg_to_rad(turn)) if turned else (clean["size"] as Vector2) * 0.5
		# A path mover's "pos" is worked back from where it is drawn, its start,
		# which rounds a float step out of a corner (#1404).
		var slack: float = BOUNDS_SLACK if turned or mover_kind(type) == "path" else 0.0
		if absf(pos.x) + reach.x > BOUNDS_X + slack or absf(pos.y) + reach.y > BOUNDS_Y + slack:
			return {"reason": "part %d (%s) reaches out of bounds" % [i, type]}
	var params: Variant = p.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		return {"reason": "part %d (%s) params must be an object" % [i, type]}
	var allowed: Dictionary = spec["params"]
	var clean_params: Dictionary = {}
	for k in params:
		if not allowed.has(k):
			return {"reason": "part %d (%s) has unknown param '%s'" % [i, type, str(k)]}
		var checked: Dictionary = check_param(allowed[k], params[k])
		if not checked["ok"]:
			return {"reason": "part %d (%s) param '%s' %s" % [i, type, str(k), checked["reason"]]}
		clean_params[k] = checked["value"]
	clean["params"] = clean_params
	for k: String in allowed:
		if bool((allowed[k] as Dictionary).get("required", false)) and not clean_params.has(k):
			return {"reason": "part %d (%s) needs '%s'" % [i, type, k]}
	if mover_out_of_bounds(clean):
		var leaves: String = {"path": "path reaches out of bounds", "turn": "turns out of bounds"}.get(mover_kind(type), "travels out of bounds")
		return {"reason": "part %d (%s) %s" % [i, type, leaves]}
	if spec.has("shape"):
		var outline: PackedVector2Array = local_outline(clean)
		var problem: String = outline_problem(outline, deg_to_rad(float(clean.get("rotation", 0.0))), pos)
		if problem != "":
			return {"reason": "part %d (%s) %s" % [i, type, problem]}
		if not spec["sized"]: # a sized one's box is checked above
			for corner: Vector2 in world_outline(clean):
				if absf(corner.x) > BOUNDS_X + BOUNDS_SLACK or absf(corner.y) > BOUNDS_Y + BOUNDS_SLACK:
					return {"reason": "part %d (%s) reaches out of bounds" % [i, type]}
	if bool(clean_params.get("one_way", false)) and one_way_too_steep(float(clean.get("rotation", 0.0))):
		return {"reason": "part %d (%s) is too steep to be one-way (at most %d degrees)" % [i, type, int(MAX_ONE_WAY_TILT)]}
	for k in p:
		if not ["type", "pos", "size", "rotation", "params"].has(k):
			return {"reason": "part %d (%s) has unknown field '%s'" % [i, type, str(k)]}
	return {"part": clean}

static func _vec(v: Variant) -> Variant:
	if typeof(v) != TYPE_ARRAY or (v as Array).size() != 2:
		return null
	var a: Array = v
	for n in a:
		if (typeof(n) != TYPE_FLOAT and typeof(n) != TYPE_INT) or is_nan(float(n)) or is_inf(float(n)):
			return null
	return Vector2(float(a[0]), float(a[1]))

static func _in_bounds(p: Vector2) -> bool:
	return absf(p.x) <= BOUNDS_X and absf(p.y) <= BOUNDS_Y

static func _is_int(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT) or (typeof(v) == TYPE_FLOAT and float(v) == floorf(float(v)))

static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "def": {}}
