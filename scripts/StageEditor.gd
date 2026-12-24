extends Node2D

## The stage editor (#1047, ADR-0026): one stage definition at a time, on the
## host PC with mouse and keyboard. Opened from the title screen by
## `StageTestPlay.open_editor()`; its own scene, `scenes/StageEditor.tscn`.
##
## The working definition is kept in its JSON shape (`StageDef.to_json_data()`:
## vectors as [x, y], every number a float), so what is saved, exported or
## test-played is exactly what is edited. A platform's `pos` is its centre.
##
## The canvas is the "World" child, moved and scaled as the view (no Camera2D,
## so the editor never changes the viewport's own transform): a faint 8 px grid,
## the StageDef bounds, and the normal 1600x900 screen centred on the origin.
## Tools: Select/Move (V), Platform (P) and Spawn (S); positions snap to the
## grid unless Shift is held. A selected rotatable part turns (#1400) by the
## round handle above it (15 degree steps, Shift freely), by Q / E, or by the
## card's angle field; its resize handles turn with it. A wind part (#1403) is
## turned by the same three, with an arrow handle that sets its "direction"
## setting instead of a rotation; a stage gust's is only ever left or right (the
## handle takes the pointer's side, Q / E flip it). The palette along the
## bottom (#1398) picks any part StageDef.CATALOGUE marks placeable (or the
## spawn point), with a capacity meter; the card beside a selected part holds
## its settings, built from the catalogue's param specs.
##
## Weapon spawns (#1402), drawn as crates, are the palette's other marker: picked,
## placed, moved and deleted like a spawn. A line in the side panel warns of one
## inside terrain or with no ground below it, without blocking a save; the
## panel's help is hidden while it shows.
##
## A teleporter pair (#1407) takes two clicks, one an end (Esc, right-click or
## undo drops the first). Either end is dragged on its own; deleting either
## deletes both, and Ctrl+D or the card's button copies both. Each pair shows its
## number and colour, and a dashed line joining its ends (editor only).
##
## Shapes (#1401): the sized presets are placed like a platform. The Terrain tab
## also holds two drawing tools that make a "Polygon": Polygon (G) takes a click
## per corner, closed by a click on the first one or Enter (Backspace or a
## right-click takes the last back), and Freehand (F) takes a drag, closed and
## simplified on release. With Select or either tool, a selected polygon's
## corners drag, a dot on an edge adds one and a right-click removes one; its
## "pos" stays at the centre of its outline's box. A refused shape or edit says
## why and changes nothing.
##
## Surface patches (#1405) are laid on platforms: while one is placed or moved it
## rests on the nearest platform's or shape's top, at its angle and no wider than
## it (Shift: anywhere). Moving, turning or reshaping a platform takes the patches
## stuck to it along, in the same undo step (`_carry_patches()`, PatchSnap.gd).
##
## Hazards (#1406) are drawn with the parts' own outlines; a saw shows where it
## travels and a rock the column it falls down to its landing. One that would
## hurt a fighter standing at a player spawn (or spikes one falls on to from a
## spawn), or a rock starting in solid ground, gets a red "!" and a line in the
## side panel; it still saves.
##
## The side panel holds
## the name, a live status line (StageDef's reason, or "Ready to save") and
## New / Open / Save / Import / Export / Test / Back to title.
##
## Goals, bases, flags, the ball spawn and hill spots (#1410) are placed like any
## part and drawn as a round draws them. One goal, base and flag per team (a new
## one takes its side's), one ball. Setup ticks a mode only once the stage has
## what it needs (`StageDef.mode_missing()`); an edit that breaks a ticked mode
## unticks it in the same undo step (`_untick_broken()`).
##
## Multi-select and the clipboard (#1408): Shift-click or a dragged box select
## several, which move, turn, delete, copy, paste, duplicate and Alt-drag as one
## undo step; arrow keys nudge the selection, lines show what is level with it,
## and "]" / "[" draw it over or under the rest. Mirroring (StageMirror.gd)
## flips the selection, copies the left half onto the right, or, in mirror mode,
## keeps the other side of x = 0 matching every edit. An edit of something with
## no other side gives it one, except a part its own mirror would cover and a
## stage-wide one; two items that would end up stacked are left as one.
##
## Every edit goes through the seams below (`world_press()`, `world_drag()`,
## `world_release()`, `delete_selected()`, ...), so a scenario can drive the
## editor without a mouse; the real input handlers are thin wrappers over them.
## Preloaded by path, never referenced by `class_name` (CLAUDE.md).

const StageDefScript := preload("res://scripts/StageDef.gd")
const CustomStagesScript := preload("res://scripts/CustomStages.gd")
const StageTestPlayScript := preload("res://scripts/StageTestPlay.gd")
const RemoteClientScript := preload("res://scripts/RemoteClient.gd")
const HostSettingsScript := preload("res://scripts/HostSettings.gd")
const StagePreviewsScript := preload("res://scripts/StagePreviews.gd")
const PatchSnapScript := preload("res://scripts/PatchSnap.gd")
const StageMirrorScript := preload("res://scripts/StageMirror.gd")
const ConveyorScript := preload("res://scripts/Conveyor.gd")
const SpikesScript := preload("res://scripts/Spikes.gd")
const SawScript := preload("res://scripts/Saw.gd")
const FallingRockScript := preload("res://scripts/FallingRock.gd")
const CollapsingFloorScript := preload("res://scripts/CollapsingFloor.gd")
const ScreenKitScript := preload("res://scripts/ScreenKit.gd")
const UiThemeScript := preload("res://scripts/UiTheme.gd")
const StageRotationScript := preload("res://scripts/StageRotation.gd")
const StageScript := preload("res://scripts/Stage.gd")
const StageBackgroundScript := preload("res://scripts/StageBackground.gd")
const StageBuilderScript := preload("res://scripts/StageBuilder.gd")
const PaletteScript := preload("res://scripts/Palette.gd")
const GameModesScript := preload("res://scripts/GameModes.gd")
const TeamBadgeScript := preload("res://scripts/TeamBadge.gd")
const CaptureTheFlagScript := preload("res://scripts/CaptureTheFlag.gd")
const KingOfTheHillScript := preload("res://scripts/KingOfTheHill.gd")
const SoccerScript := preload("res://scripts/Soccer.gd")
const ModeZoneScript := preload("res://scripts/ModeZone.gd")

const TOOL_SELECT: String = "select"
const TOOL_PLATFORM: String = "platform"
const TOOL_SPAWN: String = "spawn"
## Placing weapon spawns (#1402), picked from the Markers tab.
const TOOL_WEAPON_SPAWN: String = "weapon_spawn"
## Placing any picked part but a platform (`picked_part()` says which).
const TOOL_PART: String = "part"
## The drawing tools (#1401), picked from the Terrain tab or by key.
const TOOL_POLYGON: String = "polygon"
const TOOL_FREEHAND: String = "freehand"
const SHAPE_TOOLS: Array[String] = [TOOL_POLYGON, TOOL_FREEHAND]
## The toolbar's buttons.
const TOOLS: Array[String] = [TOOL_SELECT, TOOL_PLATFORM, TOOL_SPAWN]
## The palette's items that are not catalogue parts.
const SPAWN_ITEM: String = "Spawn"
const SPAWN_ICON: String = "res://art/stage_parts/spawn.svg"
const WEAPON_SPAWN_ITEM: String = "WeaponSpawn"
const WEAPON_SPAWN_ICON: String = "res://art/stage_parts/weapon_spawn.svg"
## A weapon spawn's crate on the canvas: half its side in screen px, and its wood.
const CRATE_HALF_PX: float = 13.0
## Where `CaptureTheFlag.build_flag()` draws, about its spot (#1410).
const FLAG_ART: Rect2 = Rect2(-4.0, -72.0, 46.0, 72.0)
const CRATE_COLOR: Color = Color("c8894a")
## Half the height of KillFloor.tscn's box: its surface is this far above its "pos".
const KILL_SURFACE_RISE: float = 20.0
## A weapon spawn is buried when the points this far off it on all four
## diagonals are each inside some part: a shared edge is, a top face is not.
const BURIED_PROBE_PX: float = 1.0
const DIAGONALS: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
const POLYGON_ITEM: String = "PolygonTool"
const FREEHAND_ITEM: String = "FreehandTool"
const FREEHAND_ICON: String = "res://art/stage_parts/freehand.svg"
## The part the drawing tools make.
const DRAWN_PART: String = "Polygon"
## Screen px: the dot that adds a corner; an edge shorter than the second on
## screen has none, so it never covers the corners.
const MIDPOINT_PX: float = 5.0
const MIDPOINT_MIN_EDGE_PX: float = 28.0
## A freehand stroke: a point every so many screen px, never more than the cap,
## and how far (screen px) simplifying may stray from it.
const STROKE_STEP_PX: float = 2.0
const STROKE_CAP: int = 1024
const STROKE_TOLERANCE_PX: float = 4.0
## How near its start, in tolerances, a stroke running past it counts as closed.
const STROKE_REACH: float = 6.0
const TAB_KEYS: Dictionary = {"Terrain": "STAGE_TAB_TERRAIN", "Movers": "STAGE_TAB_MOVERS", "Launch": "STAGE_TAB_LAUNCH",
	"Surfaces": "STAGE_TAB_SURFACES", "Hazards": "STAGE_TAB_HAZARDS", "Markers": "STAGE_TAB_MARKERS"}

## The snap grid, in world px.
const GRID: float = 8.0
## The definition's lists that hold items.
const LISTS: Array[String] = ["parts", "spawns", "weapon_spawns"]
## What an undo step did to the order of the lists.
enum StepKind { PLAIN, REORDER, REWRITE }
## The normal screen, outlined about the origin for scale.
const SCREEN_SIZE: Vector2 = Vector2(1600, 900)
## #1409: where a kill floor goes when a Large view would bring it on screen,
## as on the built-in large stages.
const LARGE_KILL_FLOOR_Y: float = 700.0
const SETUP_WIDTH_PX: float = 1040.0
## A new stage's name. Not translated: a stage's file key keeps only ASCII
## letters and digits (`CustomStages.file_key()`).
const NEW_STAGE_NAME: String = "New stage"
const UNDO_CAP: int = 100
## How far a copy of a teleporter pair is looked for room (#1407).
const COPY_REACH_PX: float = 1600.0
const ZOOM_MIN: float = 0.1
const ZOOM_MAX: float = 4.0
const ZOOM_STEP: float = 1.15
## Keyboard pan speed, in screen px per second.
const PAN_SPEED_PX: float = 900.0
## S is both the Spawn tool and WASD's down: it pans only once held this long.
const S_PAN_DELAY_SEC: float = 0.2
## Screen-px sizes, the same at every zoom.
const SPAWN_RADIUS_PX: float = 14.0
const HANDLE_PX: float = 7.0
const PICK_PX: float = 8.0
## The turn handle: how far above the part's top face its centre sits, and its radius.
const ROTATE_GAP_PX: float = 36.0
const ROTATE_RADIUS_PX: float = 8.0
## A stage gust's arrow handle, and the arrows drawn over a wind part's area:
## their spacing (world px) and length (screen px).
const GUST_ARROW_PX: float = 90.0
const WIND_ARROW_GAP: float = 160.0
const WIND_ARROW_PX: float = 28.0
const WindZoneScript := preload("res://scripts/WindZone.gd")
const RotatingPlatformScript := preload("res://scripts/RotatingPlatform.gd")
const MovingPlatformScript := preload("res://scripts/MovingPlatform.gd")
## A fighter's body radius: how near a spawn a mover may pass unwarned (#1404).
const SPAWN_BODY_PX: float = 24.0
## One see-saw rock in the preview, s: in a round it tips only under weight.
const TILT_PREVIEW_SEC: float = 3.0
## What a turn snaps to, and what Q and E add (degrees).
const TURN_STEP: float = 15.0
## The direction chevron: its gap above the part's top face, height and half width.
const CHEVRON_GAP_PX: float = 10.0
const CHEVRON_HEIGHT_PX: float = 8.0
const CHEVRON_HALF_PX: float = 10.0
## A placing press and release closer than this (screen px) is a plain click.
const CLICK_PX: float = 4.0
## Where an arrow key moves the selection (#1408).
const ARROWS: Dictionary = {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
## How far off a paste or duplicate lands with no pointer to place it.
const COPY_OFFSET: Vector2 = Vector2(32, 32)
const ALIGN_SLACK_PX: float = 0.5
const ALIGN_SHOW_SEC: float = 1.0
const ALIGN_COLOR: Color = Color("ff5fd2")
const MIRROR_COLOR: Color = Color(1.0, 0.85, 0.3, 0.8)
## How near x = 0 (px) a middle counts as on the centre line.
const LINE_SLACK: float = 0.5
const TOOLBAR_UNDER_Y: float = 80.0
const PANEL_WIDTH_PX: float = 380.0
const TEXT_PX: int = 18
## The palette strip's height, which the canvas view keeps clear of.
const PALETTE_HEIGHT_PX: float = 164.0
const SETTINGS_WIDTH_PX: float = 320.0
## Space left under the help text for the Settings button over that corner.
const HELP_FOOT_PX: float = 22.0

const CANVAS_COLOR: Color = Color("1B2036")
const BOUNDS_COLOR: Color = Color(1.0, 1.0, 1.0, 0.55)
const SELECT_COLOR: Color = UiThemeScript.YELLOW
const HOVER_COLOR: Color = Color(1.0, 1.0, 1.0, 0.7)

## Which edges a resize handle moves; handles run clockwise from the top-left
## corner: 0 TL, 1 T, 2 TR, 3 R, 4 BR, 5 B, 6 BL, 7 L.
const HANDLE_LEFT: Array[int] = [0, 6, 7]
const HANDLE_RIGHT: Array[int] = [2, 3, 4]
const HANDLE_TOP: Array[int] = [0, 1, 2]
const HANDLE_BOTTOM: Array[int] = [4, 5, 6]

var _def: Dictionary = {}
## The saved file's key ("" until saved or opened).
var _key: String = ""
var _dirty: bool = false
var _tool: String = TOOL_SELECT
## The selected item: "" (none), "part", "spawn" or "weapon_spawn", and its index.
var _sel_kind: String = ""
## Setting it drops the rest of a selection of several.
var _sel_index: int = -1:
	set(value):
		_sel_index = value
		_extra.clear()
		_align_sec = 0.0
## The items selected beside that primary one (#1408), each {"kind", "index"}.
var _extra: Array[Dictionary] = []
## What Ctrl+C took (`_clipping()`), {} before that.
var _clipboard: Dictionary = {}
## Mirror mode (#1408): the editor's own setting, never in the stage.
var _mirroring: bool = false
var _mirror_button: Button
## Seconds the alignment lines still show after a nudge.
var _align_sec: float = 0.0
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
## [stack entry, StepKind] of each step where an item's place in its list does
## not say which item it is. Entries are told apart by identity, not by value.
var _marks: Array = []
## "name" while the last undo step is a run of name typing, "param:<part>:<key>"
## while it is a run of one setting's slider (one step for either).
var _last_action: String = ""
var _view_center: Vector2 = Vector2.ZERO
var _zoom: float = 0.5
## The drag in progress: {"mode": "move"/"resize"/"rotate"/"corner"/"draw"/
## "freehand", ...}; {} when none.
var _drag: Dictionary = {}
## The polygon tool's corners so far (world), and the freehand stroke.
var _draft := PackedVector2Array()
## #1407: the first end of a pair being placed (empty: none), and which end of
## the selected pair was picked.
var _pair_first := PackedVector2Array()
var _sel_end: int = 0
var _stroke := PackedVector2Array()
## The last shape refusal shown, cleared by the next accepted edit.
var _refusal: String = ""
## The part whose path is being clicked out (#1404), -1 none; whether the next
## click starts it afresh, and the stage as drawing began.
var _path_for: int = -1
const NO_STEP := 1 << 30 # no point drawn yet
var _path_fresh: bool = false
var _path_depth: int = 0 # undo steps then
var _path_first: int = NO_STEP # undo steps before the first drawn point
var _path_kept: bool = false # the first point left the path as it was: no step
var _path_redo_floor: int = 0 # redo steps from before then, left untouched
var _preview: bool = false
var _preview_sec: float = 0.0
var _preview_button: Button
## Seconds the belts' arrows have run (#1405).
var _belt_sec: float = 0.0
## Per part, why a mover is warned of: "ground", "spawn", both or "".
var _crush: Array[String] = []
## What each mover covers and which grounds it crosses, by the mover as text.
var _sweeps: Dictionary = {}
var _sweeps_built: int = 0
var _panning: bool = false
var _hover: Vector2 = Vector2.ZERO
var _hover_valid: bool = false
var _hover_free: bool = false
## The catalogue part being placed, "" when none.
var _picked: String = ""
var _tab: String = "Terrain"
var _tab_buttons: Dictionary = {}
var _item_buttons: Dictionary = {}
var _capacity_label: Label
var _capacity_bar: ProgressBar
var _settings_card: PanelContainer
var _settings_rows: VBoxContainer
## "<index>|<type>" of the part the settings card is built for, "" when none.
var _settings_for: String = ""
## The card's exact angle field, null when the card has none.
var _angle_edit: LineEdit = null
var _s_held_sec: float = 0.0
var _message: String = ""
var _builtins: PackedStringArray = PackedStringArray()
var _builtins_read: bool = false

var _world: Node2D
var _ui: CanvasLayer
var _ui_root: Control
var _name_edit: LineEdit
var _status_label: Label
var _counts_label: Label
var _warning_label: Label
## Each rock's `StageDef.rock_landing()` by part index, worked out once after a
## `_refresh()`, and how many have been (#1406).
var _landings: Dictionary = {}
var _landings_built: int = 0
## `_weapon_warnings()` of the definition as `_refresh()` last saw it.
var _warnings: Array[String] = []
## `_mode_warnings()` as of the last refresh, and the nodes over the mode objects.
var _mode_warns: Array[String] = []
var _mode_marks: Node2D
var _test_mode: String = GameModesScript.CLASSIC
var _message_label: Label
var _help_label: Label
var _tool_buttons: Dictionary = {}
var _overlay: Control
var _confirm_action: Callable = Callable()
var _confirm_cancel: Callable = Callable()
var _file_dialog: FileDialog
## The Stage setup popup's column (#1409), while that popup is open.
var _setup: VBoxContainer
## The flat canvas colour, under everything, and over it the chosen backdrop
## (#1409) with what it was made from.
var _canvas: Node2D
var _backdrop: Node2D
var _backdrop_key: Array = []

func _ready() -> void:
	_world = Node2D.new()
	_world.name = "World"
	_world.draw.connect(_draw_world)
	add_child(_world)
	_canvas = Node2D.new()
	_canvas.name = "Canvas"
	_canvas.z_as_relative = false
	_canvas.z_index = StageBackgroundScript.Z + 1
	_canvas.draw.connect(_draw_canvas)
	_world.add_child(_canvas)
	_build_ui()
	if not StageTestPlayScript.editor_state.is_empty():
		var state: Dictionary = StageTestPlayScript.editor_state.duplicate(true)
		StageTestPlayScript.editor_state = {}
		restore(state)
	else:
		new_stage()

func _process(delta: float) -> void:
	if _align_sec > 0.0:
		_align_sec -= delta
		if _align_sec <= 0.0 and _world != null:
			_world.queue_redraw()
	_keyboard_pan(delta)
	_apply_view()

func _physics_process(delta: float) -> void:
	if _preview: # in step with the physics, as a round's movers are
		_preview_sec += delta
	_belt_sec += delta

# --- The definition -------------------------------------------------------------

## A new stage that validates at once: one 1200x24 platform at (0, 200), the
## kill floor at y 900 and eight spawns along the platform's top.
static func new_stage_def() -> Dictionary:
	var spawns: Array = []
	for i in StageDefScript.MIN_SPAWNS:
		spawns.append([-525.0 + 150.0 * i, 160.0])
	return {"schema": StageDefScript.SCHEMA_VERSION, "name": NEW_STAGE_NAME, "spawns": spawns, "parts": [
		{"type": "Platform", "pos": [0.0, 200.0], "size": [1200.0, 24.0], "params": {"one_way": false}},
		{"type": StageDefScript.KILL_FLOOR, "pos": [0.0, 900.0]}]}

## The working definition (JSON shape), a copy.
func working_def() -> Dictionary:
	return _def.duplicate(true)

## The built-in stages' names, which a custom stage may not take.
func builtin_names() -> PackedStringArray:
	if not _builtins_read:
		_builtins_read = true
		for path: String in RemoteClientScript.stage_paths():
			_builtins.append(HostSettingsScript.name_of(path))
	return _builtins

## Starts a new stage at once, dropping any unsaved changes (`request_new()`
## asks first).
func new_stage() -> void:
	_load_def(new_stage_def(), "")
	_message = ""
	frame_stage()

## The definition's status: StageDef's reason, the name's problem, or "Ready
## to save"; then the part, spawn and weapon spawn counts, and any warning.
func status_text() -> String:
	var lines := PackedStringArray([_status_line(), _counts_line()])
	var warning: String = _warning_text()
	if warning != "":
		lines.append(warning)
	return "\n".join(lines)

func _status_line() -> String:
	var checked: Dictionary = StageDefScript.validate(_def)
	if not bool(checked["ok"]):
		return String(checked["reason"])
	var problem: String = CustomStagesScript.name_problem(String(_def.get("name", "")), builtin_names())
	return problem if problem != "" else tr("STAGE_EDITOR_READY")

func _counts_line() -> String:
	var counts: String = _trf("STAGE_EDITOR_COUNTS", [_parts().size(), StageDefScript.MAX_PARTS, _spawns().size(),
		StageDefScript.MIN_SPAWNS, StageDefScript.MAX_SPAWNS])
	var weapons: int = _weapon_spawns().size()
	return "%s\n%s" % [counts, tr("STAGE_EDITOR_WEAPONS_MIDDLE") if weapons == 0 \
			else _trf("STAGE_EDITOR_WEAPON_COUNT", [weapons, StageDefScript.MAX_WEAPON_SPAWNS])]

## Why each weapon spawn deserves a warning (#1402): "inside" terrain,
## "no_ground" (nothing solid below it above the kill floor's surface), or "".
## Every part with an outline is terrain, one-way platforms and pads included.
## Costly: `_refresh()` runs it once and everything else reads `_warnings`.
func _weapon_warnings() -> Array[String]:
	var out: Array[String] = []
	var outlines: Array[PackedVector2Array] = []
	var surface: float = INF
	for part: Dictionary in _parts():
		if part.get("type") == StageDefScript.KILL_FLOOR:
			surface = _vec(part["pos"]).y - KILL_SURFACE_RISE
		elif not _weapon_spawns().is_empty() and not StageDefScript.is_wind(part.get("type")) \
				and not StageDefScript.is_mode_object(part.get("type")) and StageDefScript.hazard_kind(part.get("type")) == "":
			outlines.append(StageDefScript.world_outline(part))
	for raw: Variant in _weapon_spawns():
		var p: Vector2 = _vec(raw)
		var buried: Array[bool] = [false, false, false, false]
		var ground: bool = false
		for outline: PackedVector2Array in outlines:
			for c in DIAGONALS.size():
				buried[c] = buried[c] or Geometry2D.is_point_in_polygon(p + DIAGONALS[c] * BURIED_PROBE_PX, outline)
			for k in outline.size():
				var a: Vector2 = outline[k]
				var b: Vector2 = outline[(k + 1) % outline.size()]
				if p.x >= minf(a.x, b.x) and p.x <= maxf(a.x, b.x):
					var y: float = minf(a.y, b.y) if is_equal_approx(a.x, b.x) \
							else lerpf(a.y, b.y, (p.x - a.x) / (b.x - a.x))
					ground = ground or (y >= p.y - 0.5 and y < surface)
		out.append("inside" if not buried.has(false) else ("" if ground else "no_ground"))
	return out

## The warning of weapon spawn `i`, as `_weapon_warnings()` names it.
func weapon_spawn_warning(i: int) -> String:
	return _warnings[i] if i >= 0 and i < _warnings.size() else ""

## The side panel's warning lines, one per kind of trouble, "" without any.
func weapon_warning_text() -> String:
	var lines := PackedStringArray()
	if _warnings.has("inside"):
		lines.append(tr("STAGE_EDITOR_WEAPON_IN_TERRAIN"))
	if _warnings.has("no_ground"):
		lines.append(tr("STAGE_EDITOR_WEAPON_NO_GROUND"))
	return "\n".join(lines)

## #1409: what the stage's screen (Normal or Large) leaves wrong: a kill floor
## a Large view shows, or a spawn outside the view.
func view_warning_text() -> String:
	var view: Vector2 = stage_view_size()
	var lines := PackedStringArray()
	var kill: int = _kill_floor_index()
	if view != SCREEN_SIZE and kill >= 0 and _vec(_parts()[kill]["pos"]).y - KILL_SURFACE_RISE < view.y * 0.5:
		lines.append(tr("STAGE_EDITOR_KILL_ON_SCREEN"))
	if _spawns().any(func(spawn: Variant) -> bool: return not Rect2(-view * 0.5, view).has_point(_vec(spawn))):
		lines.append(tr("STAGE_EDITOR_SPAWN_OFF_SCREEN"))
	return "\n".join(lines)

# --- Stage setup (#1409) ----------------------------------------------------------

## The world view the stage's round shows: its screen outline.
func stage_view_size() -> Vector2:
	return StageDefScript.LARGE_VIEW if _def.get("size", "") == StageDefScript.SIZE_LARGE else SCREEN_SIZE

## The fewest players the rotation gives a Large stage to.
static func large_min_players() -> int:
	return StageRotationScript.new().large_stage_min_players

## Makes the stage Large or Normal, one undo step; false when it already is. A
## kill floor the Large view would bring on screen moves below it in that step.
func set_stage_size(large: bool) -> bool:
	_end_drag()
	if large == _def.has("size"):
		return false
	var before: Dictionary = working_def()
	if large:
		_def["size"] = StageDefScript.SIZE_LARGE
		var kill: int = _kill_floor_index()
		if kill >= 0:
			var at: Vector2 = _vec(_parts()[kill]["pos"])
			var top: float = at.y - KILL_SURFACE_RISE
			if top >= SCREEN_SIZE.y * 0.5 and top < StageDefScript.LARGE_VIEW.y * 0.5:
				_parts()[kill]["pos"] = _arr(Vector2(at.x, LARGE_KILL_FLOOR_Y))
	else:
		_def.erase("size")
	_record(before)
	_refresh()
	return true

## The chosen backdrop on the canvas, null while the stage keeps the default.
func backdrop() -> Node2D:
	return _backdrop

## Makes the canvas backdrop again when what it shows has changed.
func _sync_backdrop() -> void:
	if _world == null:
		return
	var chosen: Dictionary = _def.get("background", {})
	var key: Array = [] if chosen.is_empty() else [String(chosen.get("sky", "")),
		PackedStringArray(chosen.get("layers", StageBackgroundScript.DEFAULT_LAYERS)),
		int(chosen.get("seed", StageBuilderScript.skyline_seed(String(_def.get("name", ""))))), stage_view_size()]
	if key == _backdrop_key:
		return
	_backdrop_key = key
	if _backdrop != null:
		_world.remove_child(_backdrop)
		_backdrop.queue_free()
		_backdrop = null
	if key.is_empty():
		return
	# As the round makes it, at the first place in the rotation (a test play).
	_backdrop = StageScript.make_backdrop(StageScript.mood_of(key[0], 0, false), StageScript.DEFAULT_SILHOUETTE,
		key[1], key[2], key[3], 0, false)
	if key[0] == "":
		_backdrop.modulate = StagePreviewsScript.LIGHT_SKY_SHADE
	_world.add_child(_backdrop)

## Turns backdrop layer `kind` on or off, one undo step.
func set_layer(kind: String, on: bool) -> bool:
	if not StageBackgroundScript.KINDS.has(kind):
		return false
	var has: Array = _layers()
	var layers: Array = Array(StageBackgroundScript.KINDS).filter(
			func(k: String) -> bool: return on if k == kind else has.has(k))
	return _set_background("layers", null if layers == Array(StageBackgroundScript.DEFAULT_LAYERS) else layers)

func _layers() -> Array:
	return (_def.get("background", {}) as Dictionary).get("layers", Array(StageBackgroundScript.DEFAULT_LAYERS))

## Picks the sky preset `id`, "" for the default, one undo step.
func set_sky(id: String) -> bool:
	if id != "" and not PaletteScript.SKIES.has(id):
		return false
	return _set_background("sky", null if id == "" else id)

## A new skyline, one undo step.
func shuffle_skyline() -> bool:
	var old: int = int((_def.get("background", {}) as Dictionary).get("seed", 0))
	var made: int = old
	while made == old:
		made = randi_range(1, StageDefScript.MAX_SKYLINE_SEED)
	return _set_background("seed", float(made)) # floats, as a loaded file's (`_as_floats()`)

## Back to the skyline the stage's name gives.
func reset_skyline() -> bool:
	return _set_background("seed", null)

## Sets one "background" key (null: leaves it out, the default).
func _set_background(key: String, value: Variant) -> bool:
	_end_drag()
	var before: Dictionary = working_def()
	var background: Dictionary = (_def.get("background", {}) as Dictionary).duplicate(true)
	if value == null:
		background.erase(key)
	else:
		background[key] = value
	if background.is_empty():
		_def.erase("background")
	else:
		_def["background"] = background
	if before == _def:
		return false
	_record(before)
	_refresh()
	return true

## The modes a custom stage can be tagged with: those the host can pick, except
## Stock, which draws its stage evenly (`resolve_stock_pin()`), so a tag cannot
## favour one.
static func offered_modes() -> Array[String]:
	var out: Array[String] = []
	for id: String in GameModesScript.IDS:
		if GameModesScript.selectable(id) and id != GameModesScript.STOCK:
			out.append(id)
	return out

## Tags or untags the stage for mode `id`, one undo step. Tags the editor does
## not offer stay as they are. Ticking a mode the stage lacks objects for is
## refused, saying what (#1410).
func set_mode(id: String, on: bool) -> bool:
	_end_drag()
	var modes: Array = (_def.get("modes", []) as Array).duplicate()
	if not offered_modes().has(id) or on == modes.has(id):
		return false
	var before: Dictionary = working_def()
	if on and not StageDefScript.mode_missing(before, id).is_empty():
		_refuse(missing_text(id))
		_refresh()
		return false
	_clear_refusal()
	if on:
		modes.append(id)
	else:
		modes.erase(id)
	if modes.is_empty():
		_def.erase("modes")
	else:
		_def["modes"] = modes
	_record(before)
	_refresh()
	return true

## What the stage still lacks to be ticked for mode `id`, "" when nothing.
func missing_text(id: String) -> String:
	var missing: Array[String] = StageDefScript.mode_missing(working_def(), id)
	if missing.is_empty():
		return ""
	var names := PackedStringArray()
	for key: String in missing:
		names.append(tr(key))
	return _trf("STAGE_EDITOR_MODE_NEEDS", [GameModesScript.display_name(id), ", ".join(names)])

## Unticks each ticked mode whose objects the edit from `before` broke, as part
## of that edit's undo step, and says so (#1410). A tag that was unmet already
## stays.
func _untick_broken(before: Dictionary) -> void:
	var modes: Array = (_def.get("modes", []) as Array).duplicate()
	var now: Dictionary = working_def()
	var names := PackedStringArray()
	for id: String in offered_modes():
		if modes.has(id) and (before.get("modes", []) as Array).has(id) \
				and StageDefScript.mode_missing(before, id).is_empty() and not StageDefScript.mode_missing(now, id).is_empty():
			modes.erase(id)
			names.append(GameModesScript.display_name(id))
	if names.is_empty():
		return
	if modes.is_empty():
		_def.erase("modes")
	else:
		_def["modes"] = modes
	_message = _trf("STAGE_EDITOR_MODE_UNTICKED", ", ".join(names))

## Whether the King of the Hill hill moves between the hill spots, one undo step.
func set_hill_moves(on: bool) -> bool:
	_end_drag()
	if on == bool(_def.get("hill_moves", false)):
		return false
	var before: Dictionary = working_def()
	if on:
		_def["hill_moves"] = true
	else:
		_def.erase("hill_moves")
	_record(before)
	_refresh()
	return true

## The mode Test plays: Classic ("") or a ticked one. Kept with the editor's
## state, never in the file.
func set_test_mode(id: String) -> bool:
	if id != GameModesScript.CLASSIC and not (_def.get("modes", []) as Array).has(id):
		return false
	_test_mode = id
	_refresh()
	return true

func test_mode() -> String:
	return _test_mode if (_def.get("modes", []) as Array).has(_test_mode) else GameModesScript.CLASSIC

## The size, background and modes, in one popup.
func show_setup() -> void:
	_apply_pending_angle()
	_end_drag()
	var column: VBoxContainer = _open_popup("Setup", SETUP_WIDTH_PX)
	_setup = column
	column.add_theme_constant_override("separation", 10) # fits 900 px in every language
	ScreenKitScript.popup_head(column, tr("STAGE_EDITOR_SETUP"), 34, close_popup)
	var sizes: HFlowContainer = _setup_row(column, "STAGE_EDITOR_SIZE")
	_setup_button(sizes, "Size_normal", tr("STAGE_EDITOR_SIZE_NORMAL"), set_stage_size.bind(false))
	_setup_button(sizes, "Size_large", tr("STAGE_EDITOR_SIZE_LARGE"), set_stage_size.bind(true))
	column.add_child(ScreenKitScript.themed_label(tr("STAGE_EDITOR_LARGE_NOTE") % large_min_players(), TEXT_PX,
		UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "SizeNote", TextServer.AUTOWRAP_WORD_SMART))
	var layers: HFlowContainer = _setup_row(column, "STAGE_EDITOR_BACKGROUND")
	for kind: String in StageBackgroundScript.KINDS:
		_setup_button(layers, "Layer_" + kind, tr("STAGE_LAYER_" + kind.to_upper()),
			func() -> void: set_layer(kind, not _layers().has(kind)))
	var skies: HFlowContainer = _setup_row(column, "STAGE_EDITOR_SKY")
	for id: String in [""] + PaletteScript.SKIES.keys():
		var sky_key: String = id if id != "" else "default"
		_setup_button(skies, "Sky_" + sky_key, tr("STAGE_SKY_" + sky_key.to_upper()), set_sky.bind(id))
	var skyline := HFlowContainer.new()
	skyline.add_theme_constant_override("h_separation", 10)
	column.add_child(skyline)
	_setup_button(skyline, "Shuffle", tr("STAGE_EDITOR_SHUFFLE"), shuffle_skyline)
	_setup_button(skyline, "SkylineReset", tr("STAGE_EDITOR_SKYLINE_RESET"), reset_skyline)
	var modes: HFlowContainer = _setup_row(column, "STAGE_EDITOR_MODES")
	for id: String in offered_modes():
		_setup_button(modes, "Mode_" + id, GameModesScript.display_name(id),
			func() -> void: set_mode(id, not (_def.get("modes", []) as Array).has(id)))
	_setup_button(modes, "HillMoves", tr("STAGE_EDITOR_HILL_MOVES"),
		func() -> void: set_hill_moves(not bool(_def.get("hill_moves", false))))
	column.add_child(ScreenKitScript.themed_label("", TEXT_PX,
		UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "ModesMissing", TextServer.AUTOWRAP_WORD_SMART))
	column.add_child(ScreenKitScript.themed_label(tr("STAGE_EDITOR_MODES_NOTE"), TEXT_PX,
		UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "ModesNote", TextServer.AUTOWRAP_WORD_SMART))
	var tests: HFlowContainer = _setup_row(column, "STAGE_EDITOR_TEST_IN")
	for id: String in [GameModesScript.CLASSIC] + offered_modes():
		_setup_button(tests, "TestIn_" + (id if id != "" else "classic"), GameModesScript.display_name(id),
			set_test_mode.bind(id))
	_sync_setup()
	(sizes.find_child("Size_normal", true, false) as Button).grab_focus()

## A headed row of the setup popup, wrapping in a long language.
func _setup_row(column: VBoxContainer, heading: String) -> HFlowContainer:
	column.add_child(ScreenKitScript.themed_label(tr(heading), 20, UiThemeScript.INK_BOLD_LABEL))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	column.add_child(row)
	return row

func _setup_button(row: Container, button_name: String, text: String, action: Callable) -> Button:
	var button: Button = ScreenKitScript.themed_button(text, UiThemeScript.SEG_BUTTON, button_name, true)
	button.add_theme_font_size_override("font_size", 20)
	button.pressed.connect(func() -> void: action.call())
	row.add_child(button)
	return button

## Shows the open setup popup's choices as the definition has them.
func _sync_setup() -> void:
	if _overlay == null or not is_instance_valid(_setup) or not _overlay.is_ancestor_of(_setup):
		return
	var large: bool = _def.has("size")
	_show_chosen("Size_normal", not large)
	_show_chosen("Size_large", large)
	for kind: String in StageBackgroundScript.KINDS:
		_show_chosen("Layer_" + kind, _layers().has(kind))
	var sky: String = (_def.get("background", {}) as Dictionary).get("sky", "")
	for id: String in [""] + PaletteScript.SKIES.keys():
		_show_chosen("Sky_" + (id if id != "" else "default"), id == sky)
	var ticked: Array = _def.get("modes", [])
	var lacking := PackedStringArray()
	for id: String in offered_modes():
		_show_chosen("Mode_" + id, ticked.has(id))
		var missing: String = "" if ticked.has(id) else missing_text(id)
		(_setup.find_child("Mode_" + id, true, false) as Button).disabled = missing != ""
		if missing != "":
			lacking.append(missing)
	var note: Label = _setup.find_child("ModesMissing", true, false) as Label
	note.text = "\n".join(lacking)
	note.visible = not lacking.is_empty()
	_show_chosen("HillMoves", bool(_def.get("hill_moves", false)))
	for id: String in [GameModesScript.CLASSIC] + offered_modes():
		var button_name: String = "TestIn_" + (id if id != "" else "classic")
		_show_chosen(button_name, id == test_mode())
		(_setup.find_child(button_name, true, false) as Button).visible = id == "" or ticked.has(id)

func _show_chosen(button_name: String, chosen: bool) -> void:
	var button: Button = _setup.find_child(button_name, true, false) as Button
	button.theme_type_variation = UiThemeScript.SEG_BUTTON_ON if chosen else UiThemeScript.SEG_BUTTON

func _warning_text() -> String:
	var lines := PackedStringArray()
	for line: String in [weapon_warning_text(), crush_warning_text(), pair_warning_text(), view_warning_text(),
			mode_warning_text()]:
		if line != "":
			lines.append(line)
	return "\n".join(lines)

## The side panel's line about a teleporter pair the stage cannot be saved with
## (#1407), such as ground moved over an end; "" without one.
func pair_warning_text() -> String:
	var found: Dictionary = StageDefScript.pair_fault(_parts())
	return "" if found.is_empty() else _pair_fault_text(found["fault"])

## Which movers could crush someone (#1404): they pass through solid ground
## (any part but a mover, wind or hazard) or within a body of a player spawn.
## A hazard (#1406) is "hazard" when a body at a spawn is where it can hurt, or
## falls from a spawn on to it (spikes); a rock starting in ground is "blocked".
## With teleporter pairs (#1407), a mover passing through an end is "portal" and
## a pair with an end on a spawn is "sent".
func _crush_warnings() -> Array[String]:
	var out: Array[String] = []
	var solid: Array[PackedVector2Array] = []
	for part: Dictionary in _parts():
		if part.get("type") != StageDefScript.KILL_FLOOR and not StageDefScript.is_wind(part.get("type")) \
				and not StageDefScript.is_mode_object(part.get("type")) \
				and StageDefScript.mover_kind(part.get("type")) == "" and StageDefScript.hazard_kind(part.get("type")) == "":
			solid.append(StageDefScript.world_outline(part))
	var portals: Array[PackedVector2Array] = []
	for end: Vector2 in _other_ends(-1):
		portals.append(_disc(end, StageDefScript.TELEPORTER_RADIUS))
	# Kept from the last time, so only a mover or ground that changed is redone.
	var kept: Dictionary = {}
	for i in _parts().size():
		var part: Dictionary = _parts()[i]
		var why := PackedStringArray()
		if StageDefScript.is_pair(part.get("type")) \
				and Array(StageDefScript.pair_ends(part)).any(_end_on_spawn):
			why.append("sent")
		if StageDefScript.hazard_kind(part.get("type")) != "":
			var kind: String = StageDefScript.hazard_kind(part.get("type"))
			var landing: Variant = _rock_landing(i) if kind == "rock" else null
			var area: PackedVector2Array = StageDefScript.hazard_area(_parts(), i, SPAWN_BODY_PX, landing)
			if _spawns().any(func(spawn: Variant) -> bool: return Geometry2D.is_point_in_polygon(_vec(spawn), area) \
					or (kind == "spikes" and StageDefScript.drops_onto(_parts(), i, _vec(spawn), SPAWN_BODY_PX))):
				why.append("hazard")
			if kind == "rock" and StageDefScript.rock_blocked(part, landing):
				why.append("blocked")
		if StageDefScript.mover_kind(part.get("type")) != "":
			var key: String = var_to_str(part)
			var sweep: Dictionary = _sweeps.get(key, {})
			if sweep.is_empty():
				sweep = _sweep_of(part)
			var hits: Dictionary = {}
			for ground: PackedVector2Array in solid + portals:
				hits[ground] = sweep["hits"][ground] if sweep["hits"].has(ground) else _crosses(sweep, ground)
			sweep["hits"] = hits
			kept[key] = sweep
			if solid.any(func(ground: PackedVector2Array) -> bool: return hits[ground]):
				why.append("ground")
			if portals.any(func(portal: PackedVector2Array) -> bool: return hits[portal]):
				why.append("portal")
			if (sweep["near"] as Array).any(func(area: PackedVector2Array) -> bool:
					return _spawns().any(func(spawn: Variant) -> bool: return Geometry2D.is_point_in_polygon(_vec(spawn), area))):
				why.append("spawn")
		out.append(" ".join(why))
	_sweeps = kept
	return out

## Why each part deserves a warning as a mode object (#1410): a hill spot with
## too little floor under it for a round to use it ("no_floor"), a ball or flag
## spot inside solid ground ("buried"), or "". The stage still saves.
func _mode_warnings() -> Array[String]:
	var out: Array[String] = []
	var outlines: Array[PackedVector2Array] = []
	for part: Dictionary in _parts():
		var outline: PackedVector2Array = StageDefScript.solid_outline(part)
		if not outline.is_empty():
			outlines.append(outline)
	var has_floor := func(from: Vector2) -> bool:
		var to: Vector2 = from + Vector2(0.0, KingOfTheHillScript.FLOOR_REACH)
		for outline: PackedVector2Array in outlines:
			if Geometry2D.is_point_in_polygon(from, outline): # a ray from inside does not hit it
				continue
			for k in outline.size():
				if Geometry2D.segment_intersects_segment(from, to, outline[k], outline[(k + 1) % outline.size()]) != null:
					return true
		return false
	for part: Dictionary in _parts():
		var why: String = ""
		if part.get("type") == "HillSpot":
			if not KingOfTheHillScript.floor_holds(_vec(part["pos"]), hill_radius(), has_floor):
				why = "no_floor"
		elif part.get("type") in ["BallSpawn", "Flag"]:
			var p: Vector2 = _vec(part["pos"])
			if Array(DIAGONALS).all(func(way: Vector2) -> bool: return outlines.any(func(outline: PackedVector2Array) -> bool:
					return Geometry2D.is_point_in_polygon(p + way * BURIED_PROBE_PX, outline))):
				why = "buried"
		out.append(why)
	return out

## The warning of part `i`, as `_mode_warnings()` names it.
func mode_warning(i: int) -> String:
	return _mode_warns[i] if i >= 0 and i < _mode_warns.size() else ""

## The side panel's lines about hill, ball and flag spots, "" without any.
func mode_warning_text() -> String:
	var lines := PackedStringArray()
	if _mode_warns.has("no_floor"):
		lines.append(tr("STAGE_EDITOR_HILL_NO_FLOOR"))
	for i in _mode_warns.size():
		if _mode_warns[i] == "buried":
			var line: String = tr("STAGE_EDITOR_BALL_BURIED" if _parts()[i]["type"] == "BallSpawn" else "STAGE_EDITOR_FLAG_BURIED")
			if not lines.has(line):
				lines.append(line)
	return "\n".join(lines)

## The radius of this stage's hill, as a round on its screen has it.
func hill_radius() -> float:
	return KingOfTheHillScript.radius_for_view(stage_view_size().x)

## Whether a fighter at a player spawn would touch a teleporter end at `end`.
func _end_on_spawn(end: Vector2) -> bool:
	return _spawns().any(func(spawn: Variant) -> bool:
			return _vec(spawn).distance_to(end) < StageDefScript.TELEPORTER_RADIUS + SPAWN_BODY_PX)

static func _disc(center: Vector2, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 32:
		out.append(center + Vector2.from_angle(TAU * k / 32.0) * radius)
	return out

## What mover `part` covers: "areas" for ground, shrunk by a px so one that only
## touches is left alone, their "boxes", "near" (for spawns) and no "hits" yet.
func _sweep_of(part: Dictionary) -> Dictionary:
	_sweeps_built += 1
	var areas: Array[PackedVector2Array] = StageDefScript.mover_sweep(part, -1.0)
	return {"areas": areas, "boxes": areas.map(StageDefScript.outline_box),
		"near": StageDefScript.mover_sweep(part, SPAWN_BODY_PX), "hits": {}}

static func _crosses(sweep: Dictionary, ground: PackedVector2Array) -> bool:
	var box: Rect2 = StageDefScript.outline_box(ground)
	for k in (sweep["areas"] as Array).size():
		if box.intersects(sweep["boxes"][k]) and not Geometry2D.intersect_polygons(sweep["areas"][k], ground).is_empty():
			return true
	return false

## How many mover sweeps have been worked out (a scenario's measure of the cache).
func sweeps_built() -> int:
	return _sweeps_built

func _rock_landing(i: int) -> float:
	if not _landings.has(i):
		_landings[i] = StageDefScript.rock_landing(_parts(), i)
		_landings_built += 1
	return _landings[i]

## How many rock landings have been worked out (a scenario's measure of the cache).
func landings_built() -> int:
	return _landings_built

## The warning of part `i`, as `_crush_warnings()` names it.
func crush_warning(i: int) -> String:
	return _crush[i] if i >= 0 and i < _crush.size() else ""

## The side panel's lines about movers that could crush someone, hazards on a
## spawn, blocked rocks and teleporter ends in the way, "" without any.
func crush_warning_text() -> String:
	var lines := PackedStringArray()
	for kind: String in ["ground", "spawn", "hazard", "blocked", "portal", "sent"]:
		if _crush.any(func(why: String) -> bool: return why.contains(kind)):
			lines.append(tr("STAGE_EDITOR_CRUSH_" + kind.to_upper()))
	return "\n".join(lines)

## `tr(key) % args`; when the translation row is missing (a fresh CSV row not
## yet imported) the key and its arguments plainly, never a format error.
func _trf(key: String, args: Variant) -> String:
	var text: String = tr(key)
	if text == key or not text.contains("%"):
		return "%s %s" % [text, str(args)]
	return text % args

## The last action's feedback (saved, refused, ...), "" when none.
func message_text() -> String:
	return _message

func is_dirty() -> bool:
	return _dirty

func saved_key() -> String:
	return _key

func current_tool() -> String:
	return _tool

## The selection as {"kind": "part"/"spawn"/"weapon_spawn", "index": i}, or {}
## when none.
func selection() -> Dictionary:
	if _sel_kind == "":
		return {}
	return {"kind": _sel_kind, "index": _sel_index}

## The view: {"center": Vector2, "zoom": float}.
func view() -> Dictionary:
	return {"center": _view_center, "zoom": _zoom}

func set_view(center: Vector2, zoom: float) -> void:
	_view_center = center
	_zoom = clampf(zoom, ZOOM_MIN, ZOOM_MAX)
	_apply_view()

func set_tool(tool_name: String) -> void:
	if tool_name == TOOL_PLATFORM:
		pick_part("Platform")
		return
	if not TOOLS.has(tool_name) and not SHAPE_TOOLS.has(tool_name) and tool_name != TOOL_WEAPON_SPAWN:
		return
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	if tool_name != _tool:
		cancel_draft()
	_tool = tool_name
	_picked = ""
	if tool_name == TOOL_SPAWN or tool_name == TOOL_WEAPON_SPAWN:
		_tab = "Markers"
	elif SHAPE_TOOLS.has(tool_name):
		_tab = "Terrain"
	_refresh()

## Picks the catalogue part to place (a palette item). False when `type` is not
## a placeable part.
func pick_part(type: String) -> bool:
	if not _is_placeable(type):
		return false
	_apply_pending_angle()
	_end_drag()
	cancel_draft()
	_path_for = -1
	_picked = type
	_tool = TOOL_PLATFORM if type == "Platform" else TOOL_PART
	_tab = String(StageDefScript.CATALOGUE[type]["category"])
	_refresh()
	return true

## The catalogue part being placed, "" when the tool is not placing one.
func picked_part() -> String:
	return _picked

static func _is_placeable(type: String) -> bool:
	return StageDefScript.CATALOGUE.has(type) and bool(StageDefScript.CATALOGUE[type]["placeable"])

# --- Palette --------------------------------------------------------------------

## The items under a palette tab: the catalogue's placeable parts, then the two
## drawing tools under Terrain and the two spawn markers under Markers.
func palette_items(category: String) -> Array[String]:
	var out: Array[String] = []
	for type: String in StageDefScript.CATALOGUE:
		if _is_placeable(type) and StageDefScript.CATALOGUE[type]["category"] == category:
			out.append(type)
	if category == "Terrain":
		out.append_array([POLYGON_ITEM, FREEHAND_ITEM])
	if category == "Markers":
		out.append_array([SPAWN_ITEM, WEAPON_SPAWN_ITEM])
	return out

## The tabs shown: those with something in them.
func palette_tabs() -> Array[String]:
	var out: Array[String] = []
	for category: String in StageDefScript.CATEGORIES:
		if not palette_items(category).is_empty():
			out.append(category)
	return out

func show_tab(category: String) -> void:
	if palette_tabs().has(category):
		_tab = category
		_refresh()

## Picks a palette item: a part, a drawing tool or a spawn marker.
func pick_item(item: String) -> void:
	match item:
		SPAWN_ITEM:
			set_tool(TOOL_SPAWN)
		WEAPON_SPAWN_ITEM:
			set_tool(TOOL_WEAPON_SPAWN)
		POLYGON_ITEM:
			set_tool(TOOL_POLYGON)
		FREEHAND_ITEM:
			set_tool(TOOL_FREEHAND)
		_:
			pick_part(item)

## The capacity the stage's parts use, of StageDef.MAX_CAPACITY.
func capacity_used() -> int:
	return _cost_of(_parts())

## Renames the stage (the name field's seam); a run of renames is one undo step.
func set_stage_name(stage_name: String) -> void:
	stage_name = stage_name.left(StageDefScript.MAX_NAME_LENGTH)
	if stage_name == String(_def.get("name", "")):
		return
	var before: Dictionary = working_def()
	_def["name"] = stage_name
	if _last_action == "name" and not _undo.is_empty():
		_dirty = true
	else:
		_push_undo(before)
		_last_action = "name"
	if _name_edit != null and _name_edit.text != stage_name:
		_name_edit.text = stage_name
	_refresh()

func _parts() -> Array:
	return _def.get("parts", []) as Array

func _spawns() -> Array:
	return _def.get("spawns", []) as Array

## The list in the definition itself: `_load_def()` puts one there.
func _weapon_spawns() -> Array:
	return _def.get("weapon_spawns", []) as Array

## The marker list the selection `kind` ("spawn" or "weapon_spawn") indexes.
func _markers(kind: String) -> Array:
	return _weapon_spawns() if kind == TOOL_WEAPON_SPAWN else _spawns()

static func _is_marker(kind: String) -> bool:
	return kind == TOOL_SPAWN or kind == TOOL_WEAPON_SPAWN

func _kill_floor_index() -> int:
	var parts: Array = _parts()
	for i in parts.size():
		if (parts[i] as Dictionary).get("type") == StageDefScript.KILL_FLOOR:
			return i
	return -1

## Part `i` is a box on the canvas (every part but the kill floor's line).
func _is_box(i: int) -> bool:
	return i >= 0 and i < _parts().size() and (_parts()[i] as Dictionary).get("type") != StageDefScript.KILL_FLOOR

static func _vec(a: Variant) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

static func _arr(v: Vector2) -> Array:
	return [float(v.x), float(v.y)]

## `StageDef.part_geometry()` where the part is drawn: a path mover where it
## starts (#1404).
static func _drawn_geometry(part: Dictionary) -> Dictionary:
	var geometry: Dictionary = StageDefScript.part_geometry(part)
	geometry["pos"] = (geometry["pos"] as Vector2) + StageDefScript.start_offset(part)
	return geometry

## The part's box before its rotation, as drawn.
static func _part_rect(part: Dictionary) -> Rect2:
	var geometry: Dictionary = _drawn_geometry(part)
	var size: Vector2 = geometry["size"]
	return Rect2((geometry["pos"] as Vector2) - size * 0.5, size)

## Shifts mover `i` (#1404) in as far as all it covers needs to stay in bounds.
func _hold_mover(i: int) -> void:
	var part: Dictionary = _parts()[i]
	var reach: Rect2 = StageDefScript.mover_reach(part)
	if not reach.has_area():
		return
	var bounds := Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y)
	var shift: Vector2 = (-bounds - reach.position).max(Vector2.ZERO) + (bounds - reach.end).min(Vector2.ZERO)
	if shift != Vector2.ZERO:
		part["pos"] = _arr(_vec(part["pos"]) + shift)

## What the canvas draws and picks for part `i`: StageDef.part_geometry(), what
## the round builds (a path mover at its start), and its "corners"; a wind
## part's pushed "areas" too.
func drawn_part(i: int) -> Dictionary:
	var geometry: Dictionary = _drawn_geometry(_parts()[i])
	if StageDefScript.is_pair(_parts()[i]["type"]): # two rings (#1407)
		var number: int = StageDefScript.pair_number(_parts(), i)
		geometry.merge({"corners": StageDefScript.geometry_corners(geometry), "ends": StageDefScript.pair_ends(_parts()[i]),
			"number": number, "color": StageDefScript.pair_color(number), "chevron": PackedVector2Array()})
		return geometry
	geometry["corners"] = StageDefScript.world_outline(_parts()[i])
	if _preview and StageDefScript.mover_kind(_parts()[i]["type"]) != "":
		_pose_preview(_parts()[i], geometry)
	if StageDefScript.is_wind(_parts()[i]["type"]): # where it pushes (#1403)
		geometry["areas"] = StageDefScript.wind_areas(_parts()[i])
		geometry["swept"] = StageDefScript.wind_swept(_parts()[i])
		geometry["corners"] = (geometry["areas"] as Array[PackedVector2Array])[0].duplicate()
	var art: PackedVector2Array = _hazard_art(_parts()[i], geometry)
	if not art.is_empty(): # the outline the round draws (#1406)
		geometry["art"] = art
	if StageDefScript.hazard_kind(_parts()[i]["type"]) == "rock":
		geometry["landing"] = _rock_landing(i)
	var marked: bool = bool(StageDefScript.CATALOGUE[_parts()[i]["type"]]["shows_direction"])
	geometry["chevron"] = _chevron(geometry) if marked else PackedVector2Array()
	return geometry

## A hazard's outline in the world, from the part's own drawing code (#1406);
## empty for any other part.
static func _hazard_art(part: Dictionary, geometry: Dictionary) -> PackedVector2Array:
	var size: Vector2 = geometry["size"]
	var local := PackedVector2Array()
	match StageDefScript.hazard_kind(part["type"]):
		"spikes":
			local = SpikesScript.teeth_points(size)
		"saw":
			local = SawScript.blade_points(size.x * 0.5)
		"rock":
			local = FallingRockScript.outline_of(size.x * 0.5)
		_:
			return local
	return Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2) * local

## A chevron just past a `part_geometry()` box's top face, pointing along its
## local up: left end, tip, right end, the same screen size at every zoom.
func _chevron(geometry: Dictionary) -> PackedVector2Array:
	var up: Vector2 = Vector2.UP.rotated(float(geometry["angle"]))
	var right: Vector2 = Vector2.RIGHT.rotated(float(geometry["angle"]))
	var base: Vector2 = (geometry["pos"] as Vector2) + up * ((geometry["size"] as Vector2).y * 0.5 + CHEVRON_GAP_PX / _zoom)
	var half: Vector2 = right * (CHEVRON_HALF_PX / _zoom)
	return PackedVector2Array([base - half, base + up * (CHEVRON_HEIGHT_PX / _zoom), base + half])

## `rect` kept to StageDef's size limits (`least` the part's smallest) and bounds.
static func _boxed(rect: Rect2, least: Vector2) -> Rect2:
	var size := Vector2(
		clampf(rect.size.x, least.x, StageDefScript.MAX_PART_WIDTH),
		clampf(rect.size.y, least.y, StageDefScript.MAX_PART_HEIGHT))
	var origin := Vector2(
		clampf(rect.position.x, -StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_X - size.x),
		clampf(rect.position.y, -StageDefScript.BOUNDS_Y, StageDefScript.BOUNDS_Y - size.y))
	return Rect2(origin, size)

## Writes the drawn box `rect` to part `i` (an unsized part takes only its centre).
func _set_box(i: int, rect: Rect2) -> void:
	var part: Dictionary = _parts()[i]
	if not bool(StageDefScript.CATALOGUE[part["type"]]["sized"]):
		part["pos"] = _arr(_held(part, rect.get_center()))
		return
	var boxed: Rect2 = _boxed(rect, StageDefScript.min_size(part["type"]))
	var turn: float = deg_to_rad(float(part.get("rotation", 0.0)))
	if not is_zero_approx(turn): # kept inside the bounds as turned, as StageDef checks it
		var limit: Vector2 = Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y) - StageDefScript.half_extents(boxed.size, turn)
		boxed.position = rect.get_center().clamp(-limit, limit) - boxed.size * 0.5
	part["pos"] = _arr(boxed.get_center() - StageDefScript.start_offset(part))
	part["size"] = _arr(boxed.size)

## Where an unsized `part` centred at `at` goes: in bounds, and a polygon's
## turned corners with it (#1401).
static func _held(part: Dictionary, at: Vector2) -> Vector2:
	var local: Rect2 = StageDefScript.outline_box(
		Transform2D(deg_to_rad(float(part.get("rotation", 0.0))), Vector2.ZERO) * StageDefScript.local_outline(part))
	var bounds := Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y)
	return at.clamp(-bounds - local.position.min(Vector2.ZERO), bounds - local.end.max(Vector2.ZERO))

## A part's settings at their catalogue defaults, in JSON shape.
static func _default_params(type: String) -> Dictionary:
	var out: Dictionary = {}
	var specs: Dictionary = (StageDefScript.CATALOGUE.get(type, {}) as Dictionary).get("params", {})
	for key: String in specs:
		if (specs[key] as Dictionary).has("default"):
			out[key] = _json_value(specs[key]["default"])
	return out

static func _json_value(v: Variant) -> Variant:
	if v is Vector2:
		return _arr(v)
	if v is Array:
		return (v as Array).map(_json_value)
	return float(v) if typeof(v) == TYPE_INT else v

static func _clamp_point(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_X),
		clampf(p.y, -StageDefScript.BOUNDS_Y, StageDefScript.BOUNDS_Y))

## `p` on the 8 px grid, or rounded to whole px when `free` (Shift).
static func snap(p: Vector2, free: bool = false) -> Vector2:
	if free:
		return p.round()
	return (p / GRID).round() * GRID

func _load_def(data: Dictionary, key: String) -> void:
	_def = _as_floats(data.duplicate(true))
	if not _def.has("weapon_spawns"): # a stage without any has no key (#1402)
		_def["weapon_spawns"] = []
	for part: Dictionary in _parts():
		var params: Dictionary = _default_params(String(part.get("type", "")))
		params.merge(part.get("params", {}), true)
		if not params.is_empty():
			part["params"] = params
	_key = key
	_dirty = false
	_undo.clear()
	_redo.clear()
	_marks.clear()
	_last_action = ""
	_drag = {}
	_draft.clear()
	_pair_first.clear()
	_stroke.clear()
	_path_for = -1
	_preview = false
	_test_mode = GameModesScript.CLASSIC
	_clear_selection()
	if _name_edit != null:
		_name_edit.text = String(_def.get("name", ""))
	_refresh()

## Every number in `v` as a float, so equal definitions compare equal.
static func _as_floats(v: Variant) -> Variant:
	if v is Dictionary:
		var d: Dictionary = v
		for k: Variant in d.keys():
			d[k] = _as_floats(d[k])
		return d
	if v is Array:
		var a: Array = v
		for i in a.size():
			a[i] = _as_floats(a[i])
		return a
	if typeof(v) == TYPE_INT:
		return float(v)
	return v

# --- Undo -----------------------------------------------------------------------

## Records `before` as an undo step when the definition has changed since. The
## patches stuck to a platform that changed go with it, in the same step, and in
## mirror mode so does the other side. False when that side may not be: the
## whole edit is then taken back, with why shown.
func _push_undo(before: Dictionary) -> bool:
	_last_action = ""
	for i in _parts().size():
		_carry_patches(before, i)
	return _record_mirrored(before)

## `_push_undo()` without the patches following.
func _record_mirrored(before: Dictionary) -> bool:
	var refused: bool = _mirror_refused(before)
	if not refused:
		_record(before)
	return not refused

## Records `before` as an undo step, and no more.
func _record(before: Dictionary) -> void:
	_last_action = ""
	if before == _def:
		return
	_untick_broken(before)
	_undo.append(before)
	while _undo.size() > UNDO_CAP:
		_undo.pop_front()
		_path_depth -= 1
		_path_first -= 1
	_redo.clear()
	if _path_fresh: # not a point, and no drawn one is left to redo
		_path_first = NO_STEP
	_path_redo_floor = 0
	_dirty = true

## Puts the patches that were stuck to platform `i` in `before` where it takes
## them now, and holds it back from the bounds as far as they need. Always worked
## from `before`, so it may run on every step of a drag.
func _carry_patches(before: Dictionary, i: int) -> void:
	var was: Array = before["parts"]
	if was.size() != _parts().size() or not PatchSnapScript.is_platform(was[i]) or was[i]["type"] != _parts()[i]["type"]:
		return
	if was[i] == _parts()[i] and _drag.is_empty(): # not dragged back to where it began
		return
	var stuck: Array[int] = []
	for k in was.size():
		if StageDefScript.is_patch(was[k]["type"]) and PatchSnapScript.resting_on(was[k], was[i]) >= 0 and _platform_under(was, k) == i:
			stuck.append(k)
	_follow(was, i, stuck)
	var over := Vector2.ZERO
	for k in stuck:
		var out: Vector2 = PatchSnapScript.outside(_parts()[k])
		for axis in 2:
			if absf(out[axis]) > maxf(absf(over[axis]), StageDefScript.BOUNDS_SLACK):
				over[axis] = out[axis]
	if over != Vector2.ZERO:
		# Whole pixels, so pushing on at the edge comes to the same place.
		var back: Vector2 = (over.abs() - Vector2.ONE * StageDefScript.BOUNDS_SLACK).ceil() * over.sign()
		_parts()[i]["pos"] = _arr(_vec(_parts()[i]["pos"]) - back)
		_follow(was, i, stuck)

## Puts the `stuck` patches where platform `i`, once as in `was`, takes them.
func _follow(was: Array, i: int, stuck: Array[int]) -> void:
	for k in stuck:
		_parts()[k] = (was[k] as Dictionary).duplicate(true) if was[i] == _parts()[i] \
				else PatchSnapScript.followed(was[k], was[i], _parts()[i], StageDefScript.min_size(was[k]["type"]).x)

## The platform in `parts` that patch `k` is stuck to, or -1.
static func _platform_under(parts: Array, k: int) -> int:
	for i in parts.size():
		if PatchSnapScript.is_platform(parts[i]) and PatchSnapScript.resting_on(parts[k], parts[i]) >= 0:
			return i
	return -1

func undo() -> bool:
	_end_drag() # a move in progress is the step undone
	if remove_draft_point(): # a corner being drawn, and nothing before it
		return true
	if _undo.is_empty():
		return false
	var old: Dictionary = working_def()
	_redo.append(old)
	_def = _undo.pop_back()
	if _undo.size() < _path_depth: # a step from before the drawing
		_path_for = -1
	_follow_selection(old, _pass_mark(_def, old))
	_after_history()
	return true

func redo() -> bool:
	_end_drag()
	if not _draft.is_empty() or not _pair_first.is_empty() or _redo.is_empty(): # what is being drawn is kept
		return false
	if _redo.size() <= _path_redo_floor: # likewise
		_path_for = -1
	var old: Dictionary = working_def()
	_undo.append(old)
	_def = _redo.pop_back()
	_follow_selection(old, _pass_mark(_def, old))
	_after_history()
	return true

func undo_depth() -> int:
	return _undo.size()

func redo_depth() -> int:
	return _redo.size()

## Notes the kind of the step that goes on a stack as `entry`.
func _mark(entry: Dictionary, kind: StepKind) -> void:
	if kind != StepKind.PLAIN:
		_marks.append([entry, kind])

## The kind of the step taken from the stack as `entry`, handed on to `other`,
## which goes on the other stack for it.
func _pass_mark(entry: Dictionary, other: Dictionary) -> StepKind:
	var kind: StepKind = _kind_of(entry)
	_mark(other, kind)
	return kind

## The kind noted for the stack entry `entry`.
func _kind_of(entry: Dictionary) -> StepKind:
	var kind: StepKind = StepKind.PLAIN
	for mark: Array in _marks:
		if is_same(mark[0], entry):
			kind = maxi(kind, mark[1]) as StepKind
	return kind

## After a step back or forth from `old`, keeps the selection on the same items
## where `_moved_to()` can tell where each went, and drops the others.
func _follow_selection(old: Dictionary, kind: StepKind) -> void:
	var items: Array[Dictionary] = selected_items()
	var kept: Array[Dictionary] = []
	if kind != StepKind.REWRITE:
		var moved: Dictionary = {}
		for item: Dictionary in items:
			var list: String = _list_of(item["kind"])
			if not moved.has(list):
				moved[list] = _moved_to(old.get(list, []), _def.get(list, []), kind == StepKind.REORDER)
			var k: int = moved[list][item["index"]]
			if k >= 0:
				kept.append({"kind": item["kind"], "index": k})
	if kept == items:
		return
	if kept.is_empty():
		_clear_selection()
		return
	_path_for = -1
	_sel_kind = kept[0]["kind"]
	_sel_index = kept[0]["index"]
	_extra = kept.slice(1)

## Whether all of `few` is in `many`, in the same order.
static func _in_order(few: Array, many: Array) -> bool:
	var j: int = 0
	for what: Variant in few:
		while j < many.size() and many[j] != what:
			j += 1
		if j == many.size():
			return false
		j += 1
	return true

## Where each item of `old` is in `now`, no two in one place, -1 for one that is
## gone. After a change of order (`reordered`) items are found by what they are;
## when some were only added or taken out, by what stayed in order; otherwise by
## place (additions go on the end): an edited item may now look like another one.
static func _moved_to(old: Array, now: Array, reordered: bool) -> Array[int]:
	var at: Array[int] = []
	at.resize(old.size())
	at.fill(-1)
	if old.size() == now.size():
		if not reordered:
			at.assign(range(old.size()))
			return at
		var free: Array = range(now.size())
		for i in old.size():
			for k: int in free:
				if now[k] == old[i]:
					at[i] = k
					free.erase(k)
					break
		return at
	var taken: bool = old.size() > now.size()
	var few: Array = now if taken else old
	var many: Array = old if taken else now
	if not _in_order(few, many): # edited too
		for i in mini(old.size(), now.size()):
			at[i] = i
		return at
	var j: int = 0
	for i in few.size():
		while many[j] != few[i]:
			j += 1
		if taken:
			at[j] = i
		else:
			at[i] = j
		j += 1
	return at

func _after_history() -> void:
	_dirty = true
	_last_action = ""
	_drag = {}
	_fix_selection()
	if _path_for >= 0: # only drawn steps back or forth: the same part still
		_path_fresh = _undo.size() <= _path_first and not _path_kept # all points undone
	if _name_edit != null:
		_name_edit.text = String(_def.get("name", ""))
	_refresh()

# --- Selection and hit-testing ----------------------------------------------------

func _clear_selection() -> void:
	_sel_kind = ""
	_sel_index = -1
	_path_for = -1

func _fix_selection() -> void:
	if (_sel_kind == "part" and _sel_index >= _parts().size()) or (_is_marker(_sel_kind) and _sel_index >= _markers(_sel_kind).size()):
		_clear_selection()
		return
	var kept: Array[Dictionary] = []
	for item: Dictionary in _extra:
		if _can_group(item["kind"], item["index"]):
			kept.append(item)
	_extra = kept

## The item at world point `p`: {"kind": "part"/"spawn"/"weapon_spawn",
## "index": i}, or {}. Spawns are on top, then weapon spawns, then parts (the
## last drawn first, a fan's housing and a gust's marker among them), then wind
## tunnels, then the kill floor.
func item_at(p: Vector2) -> Dictionary:
	var spawns: Array = _spawns()
	for i in range(spawns.size() - 1, -1, -1):
		if _vec(spawns[i]).distance_to(p) <= SPAWN_RADIUS_PX / _zoom:
			return {"kind": "spawn", "index": i}
	var crates: Array = _weapon_spawns()
	var reach := Vector2.ONE * (CRATE_HALF_PX / _zoom)
	for i in range(crates.size() - 1, -1, -1):
		var off: Vector2 = (p - _vec(crates[i])).abs()
		if off.x <= reach.x and off.y <= reach.y:
			return {"kind": "weapon_spawn", "index": i}
	var parts: Array = _parts()
	var tolerance: float = PICK_PX / _zoom
	# Solid parts, then the mode objects' spots and zones (#1410), then the air.
	for layer: int in [0, 1, 2, 3]: # a tunnel is all air, and lies under the terrain (#1403)
		var air: bool = layer == 3
		for i in range(parts.size() - 1, -1, -1):
			if StageDefScript.is_pair(parts[i]["type"]): # either end (#1407)
				var end: int = -1 if layer != 0 else _pair_end_at(parts[i], p, tolerance * 0.5)
				if end >= 0:
					return {"kind": "part", "index": i, "end": end}
				continue
			var mode_object: bool = StageDefScript.is_mode_object(parts[i]["type"])
			var on: int = 3 if StageDefScript.wind_kind(parts[i]["type"]) == "tunnel" else 0
			if mode_object:
				on = 2 if bool(StageDefScript.CATALOGUE[parts[i]["type"]]["sized"]) else 1
			if _is_box(i) and on == layer and _part_has_point(parts[i], p, tolerance * 0.5):
				return {"kind": "part", "index": i}
	var kill: int = _kill_floor_index()
	if kill >= 0 and absf(_vec(parts[kill]["pos"]).y - p.y) <= tolerance:
		return {"kind": "part", "index": kill}
	return {}

static func _part_has_point(part: Dictionary, p: Vector2, slack: float) -> bool:
	if StageDefScript.is_shape(part["type"]): # its outline, not its box (#1401)
		var outline: PackedVector2Array = StageDefScript.world_outline(part)
		for i in outline.size():
			if Geometry2D.get_closest_point_to_segment(p, outline[i], outline[(i + 1) % outline.size()]).distance_to(p) <= slack:
				return true
		return Geometry2D.is_point_in_polygon(p, outline)
	if part["type"] == "Flag" and FLAG_ART.has_point(p - _vec(part["pos"])): # the flag as drawn
		return true
	var geometry: Dictionary = _drawn_geometry(part)
	var local: Vector2 = Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2).affine_inverse() * p
	var size: Vector2 = geometry["size"]
	return Rect2(-size * 0.5, size).grow(slack).has_point(local)

## Selects the item at `p` (or nothing). True when something was selected.
func select_at(p: Vector2) -> bool:
	_path_for = -1
	var item: Dictionary = item_at(p)
	if item.is_empty():
		_clear_selection()
	else:
		_sel_kind = item["kind"]
		_sel_index = item["index"]
		_sel_end = item.get("end", 0)
	_refresh()
	return not item.is_empty()

## A box's handles, world points, in HANDLE_* order.
func _handles(rect: Rect2) -> Array[Vector2]:
	var c: Vector2 = rect.get_center()
	return [rect.position, Vector2(c.x, rect.position.y), Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, c.y),
		rect.end, Vector2(c.x, rect.end.y), Vector2(rect.position.x, rect.end.y), Vector2(rect.position.x, c.y)]

## Only a sized part has resize handles.
func _has_handles(i: int) -> bool:
	return _is_box(i) and bool(StageDefScript.CATALOGUE[_parts()[i]["type"]]["sized"])

## Whether part `i` can be turned (#1400) or aimed (#1403).
func _is_rotatable(i: int) -> bool:
	return _is_box(i) and (bool(StageDefScript.CATALOGUE[_parts()[i]["type"]]["rotatable"]) or _is_aimed(_parts()[i]))

## A wind part's turn handle, Q / E and angle field set its direction (#1403).
static func _is_aimed(part: Dictionary) -> bool:
	return StageDefScript.is_wind(part.get("type"))

## A stage gust, which only blows left or right.
static func _is_level(part: Dictionary) -> bool:
	return StageDefScript.wind_kind(part.get("type")) == "gust"

## The angle the turning controls read and set: a wind part's direction, else
## the part's rotation.
static func _aim_of(part: Dictionary) -> float:
	return float(StageDefScript.setting(part, "direction")) if _is_aimed(part) else _degrees_of(part)

static func _degrees_of(part: Dictionary) -> float:
	return float(part.get("rotation", 0.0))

## The selected part's handle at `p`, or -1.
func handle_at(p: Vector2) -> int:
	if _sel_kind != "part" or not _extra.is_empty() or not _has_handles(_sel_index):
		return -1
	var rect: Rect2 = _part_rect(_parts()[_sel_index])
	# Looked for in the part's own frame, where its box is square to the axes.
	var turn: float = deg_to_rad(_degrees_of(_parts()[_sel_index]))
	if not is_zero_approx(turn):
		p = rect.get_center() + (p - rect.get_center()).rotated(-turn)
	var reach: float = (HANDLE_PX + 2.0) / _zoom
	if rect.has_point(p): # inside a thin box, leave its middle to the move drag
		reach = minf(reach, minf(rect.size.x, rect.size.y) * 0.25)
	var handles: Array[Vector2] = _handles(rect)
	var best: int = -1
	for i in handles.size(): # the nearest: a thin part's handles are close together
		var away: float = handles[i].distance_to(p)
		if away <= reach:
			best = i
			reach = away
	return best

## A part's handles as turned, world points, in HANDLE_* order.
func _handle_points(part: Dictionary) -> Array[Vector2]:
	var rect: Rect2 = _part_rect(part)
	var out: Array[Vector2] = _handles(rect)
	var turn: float = deg_to_rad(_degrees_of(part))
	if is_zero_approx(turn):
		return out
	var c: Vector2 = rect.get_center()
	for i in out.size():
		out[i] = c + (out[i] - c).rotated(turn)
	return out

## A selected part's handle point in world px (a scenario's way to grab it).
func handle_point(handle: int) -> Vector2:
	if _sel_kind != "part" or not _has_handles(_sel_index):
		return Vector2.ZERO
	return _handle_points(_parts()[_sel_index])[handle]

## The selected part's turn handle in world px, above its top face as turned;
## Vector2.ZERO when the selection does not turn.
func rotate_handle_point() -> Vector2:
	if _sel_kind != "part" or not _is_rotatable(_sel_index):
		return Vector2.ZERO
	var geometry: Dictionary = StageDefScript.part_geometry(_parts()[_sel_index])
	if _is_aimed(_parts()[_sel_index]): # the tip of the arrow along its direction
		return (geometry["pos"] as Vector2) + Vector2.from_angle(deg_to_rad(_aim_of(_parts()[_sel_index]))) * _arrow_reach(_parts()[_sel_index])
	var up: Vector2 = Vector2.UP.rotated(float(geometry["angle"]))
	var above: float = -StageDefScript.outline_box(StageDefScript.local_outline(_parts()[_sel_index])).position.y
	return (geometry["pos"] as Vector2) + up * (above + ROTATE_GAP_PX / _zoom)

## How far from a wind part's centre its arrow handle sits: past the tunnel's
## edge, at the end of a fan's column, a fixed screen length for a stage gust.
func _arrow_reach(part: Dictionary) -> float:
	match StageDefScript.wind_kind(part["type"]):
		"tunnel":
			var half: Vector2 = (StageDefScript.part_geometry(part)["size"] as Vector2) * 0.5
			var way: Vector2 = Vector2.from_angle(deg_to_rad(_aim_of(part))).abs()
			return minf(half.x / maxf(way.x, 0.001), half.y / maxf(way.y, 0.001)) + ROTATE_GAP_PX / _zoom
		"fan":
			return StageDefScript.FAN_NOZZLE_PX + float(StageDefScript.setting(part, "column_length"))
	return GUST_ARROW_PX / _zoom

func _on_rotate_handle(p: Vector2) -> bool:
	return _sel_kind == "part" and _is_rotatable(_sel_index) and rotate_handle_point().distance_to(p) <= (ROTATE_RADIUS_PX + 3.0) / _zoom

# --- Turning (#1400) ----------------------------------------------------------------

## `degrees` kept in (-180, 180].
static func wrap_degrees(degrees: float) -> float:
	if degrees > -180.0 and degrees <= 180.0:
		return degrees
	var out: float = fposmod(degrees + 180.0, 360.0) - 180.0
	return 180.0 if is_equal_approx(out, -180.0) else out

## A copy of `part` turned to `degrees`, moved in as far as its turned corners
## need to stay inside the bounds. Level parts carry no "rotation".
static func _turned(part: Dictionary, degrees: float) -> Dictionary:
	var out: Dictionary = part.duplicate(true)
	if is_zero_approx(degrees):
		out.erase("rotation")
	else:
		out["rotation"] = degrees
	if not bool(StageDefScript.CATALOGUE[part["type"]]["sized"]):
		var held: Vector2 = _held(out, _vec(part["pos"]))
		if held != _vec(part["pos"]):
			out["pos"] = _arr(held)
		return out
	var size: Vector2 = StageDefScript.part_geometry(part)["size"]
	var limit: Vector2 = Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y) - StageDefScript.half_extents(size, deg_to_rad(degrees))
	var at: Vector2 = _vec(part["pos"])
	if at.clamp(-limit, limit) != at:
		out["pos"] = _arr(at.clamp(-limit, limit))
	return out

func _too_steep_text() -> String:
	return _trf("STAGE_EDITOR_ONE_WAY_TOO_STEEP", int(StageDefScript.MAX_ONE_WAY_TILT))

func _clear_too_steep() -> void:
	if _message == _too_steep_text():
		_message = ""

## Puts part `i`, taken as `from`, at `degrees`. False (with the reason shown,
## nothing changed) when that would tilt a one-way part too far.
func _turn_part(i: int, from: Dictionary, degrees: float) -> bool:
	if _is_aimed(from):
		var aimed: Dictionary = from.duplicate(true)
		var params: Dictionary = aimed.get("params", {})
		params["direction"] = degrees
		aimed["params"] = params
		_parts()[i] = aimed
		_clear_refusal()
		return true
	if bool((from.get("params", {}) as Dictionary).get("one_way", false)) and StageDefScript.one_way_too_steep(degrees):
		_message = _too_steep_text()
		return false
	var turned: Dictionary = _turned(from, degrees)
	if StageDefScript.is_shape(turned["type"]):
		var refusal: String = _shape_refusal(turned)
		if refusal != "":
			_refuse(refusal)
			return false
	_parts()[i] = turned
	_clear_too_steep()
	_clear_refusal()
	return true

## Turns the selected part to `degrees` (wrapped into (-180, 180]), one undo
## step. False when it does not turn, the turn is refused or `degrees` is no
## finite number.
func set_angle(degrees: float) -> bool:
	if not is_finite(degrees) or _sel_kind != "part" or not _is_rotatable(_sel_index):
		return false
	if not _extra.is_empty(): # the group turns as far as the primary one is asked to
		return _rotate_group(wrap_degrees(degrees - _aim_of(_parts()[_sel_index])))
	_end_drag()
	var before: Dictionary = working_def()
	degrees = wrap_degrees(degrees)
	var now: float = _aim_of(_parts()[_sel_index])
	if _is_level(_parts()[_sel_index]):
		degrees = StageDefScript.level_aim(degrees)
		now = StageDefScript.level_aim(now)
	if is_equal_approx(degrees, now):
		return true
	var done: bool = _turn_part(_sel_index, _parts()[_sel_index], degrees) and _push_undo(before)
	_refresh()
	return done

## Turns the selected part by `degrees` (Q / E).
func rotate_selected(degrees: float) -> bool:
	if not _extra.is_empty():
		return _rotate_group(degrees)
	if _sel_kind != "part" or not _is_rotatable(_sel_index):
		return false
	_end_drag()
	var aim: float = _aim_of(_parts()[_sel_index])
	if _is_level(_parts()[_sel_index]): # either turn key flips it
		return set_angle(180.0 - StageDefScript.level_aim(aim))
	return set_angle(aim + degrees)

# --- Shapes (#1401) ---------------------------------------------------------------

func _refuse(text: String) -> void:
	_message = text
	_refusal = text

func _clear_refusal() -> void:
	if _refusal != "" and _message == _refusal:
		_message = ""
	_refusal = ""

## A `StageDef.outline_fault()` in the player's language.
func _fault_text(fault: String) -> String:
	match fault:
		"corners":
			return _trf("STAGE_EDITOR_SHAPE_CORNERS", [StageDefScript.MIN_CORNERS, StageDefScript.MAX_CORNERS])
		"oversize":
			return _trf("STAGE_EDITOR_SHAPE_OVERSIZE", [int(StageDefScript.MAX_PART_WIDTH), int(StageDefScript.MAX_PART_HEIGHT)])
		"edge":
			return _trf("STAGE_EDITOR_SHAPE_SHORT_EDGE", int(StageDefScript.MIN_EDGE))
		"crosses":
			return tr("STAGE_EDITOR_SHAPE_CROSSES")
		"area":
			return _trf("STAGE_EDITOR_SHAPE_SMALL", int(StageDefScript.MIN_SHAPE_AREA))
	return tr("STAGE_EDITOR_SHAPE_UNSPLITTABLE")

## Why the stage cannot take this drawn part as it is, or "".
func _shape_refusal(part: Dictionary) -> String:
	var fault: String = StageDefScript.outline_fault(StageDefScript.local_outline(part),
		deg_to_rad(_degrees_of(part)), _vec(part["pos"]))
	if fault != "":
		return _fault_text(fault)
	var points: PackedVector2Array = StageDefScript.world_outline(part)
	points.append(_vec(part["pos"]))
	for p: Vector2 in points:
		if absf(p.x) > StageDefScript.BOUNDS_X + StageDefScript.BOUNDS_SLACK or absf(p.y) > StageDefScript.BOUNDS_Y + StageDefScript.BOUNDS_SLACK:
			return tr("STAGE_EDITOR_SHAPE_OUT_OF_BOUNDS")
	return ""

## Why `more` corners would be too many for the stage's shapes, or "".
func _corner_cap_refusal(more: int) -> String:
	if more > 0 and _corners_in(_parts()) + more > StageDefScript.MAX_STAGE_CORNERS:
		return _trf("STAGE_EDITOR_SHAPE_STAGE_CORNERS", StageDefScript.MAX_STAGE_CORNERS)
	return ""

## Why the stage has no room for another `type` part of `corners` corners, or "".
func _room_refusal(type: String, corners: int) -> String:
	var cost: int = int(StageDefScript.CATALOGUE[type]["cost"])
	var left: int = StageDefScript.MAX_CAPACITY - capacity_used()
	if _parts().size() >= StageDefScript.MAX_PARTS:
		return _trf("STAGE_EDITOR_TOO_MANY_PARTS", StageDefScript.MAX_PARTS)
	if cost > left:
		return _trf("STAGE_EDITOR_OVER_CAPACITY", [cost, maxi(left, 0)])
	return _corner_cap_refusal(corners)

## A polygon `part` with `local` as its corners and its "pos" moved to the centre
## of their box, so that no corner moves in the world, turned or not.
static func _recentred(part: Dictionary, local: PackedVector2Array) -> Dictionary:
	var centre: Vector2 = StageDefScript.outline_box(local).get_center()
	var corners: Array = []
	for p: Vector2 in local:
		corners.append(_arr(p - centre))
	var out: Dictionary = part.duplicate(true)
	out["pos"] = _arr(_vec(part["pos"]) + centre.rotated(deg_to_rad(_degrees_of(part))))
	out["params"]["corners"] = corners
	return out

## A polygon with `points` (world) as its outline, selected, one undo step;
## refused (with why) when it may not be in the stage.
func _add_polygon(points: PackedVector2Array) -> bool:
	var part: Dictionary = _recentred({"type": DRAWN_PART, "pos": [0.0, 0.0], "params": {"corners": []}}, points)
	var refusal: String = _room_refusal(DRAWN_PART, 0)
	if refusal == "":
		refusal = _shape_refusal(part)
	if refusal == "":
		refusal = _corner_cap_refusal(points.size())
	if refusal != "":
		_refuse(refusal)
		_refresh()
		return false
	var before: Dictionary = working_def()
	_parts().append(part)
	if not _push_undo(before):
		_refresh()
		return false
	_message = ""
	_sel_kind = "part"
	_sel_index = _parts().size() - 1
	_refresh()
	return true

# --- The polygon and freehand tools ---

## The polygon tool's corners so far, world points.
func draft_points() -> PackedVector2Array:
	return _draft.duplicate()

## Drops the polygon or freehand outline being drawn. True when there was one.
func cancel_draft() -> bool:
	var drawing: bool = not _draft.is_empty() or not _pair_first.is_empty()
	_pair_first.clear()
	if not _drag.is_empty() and _drag["mode"] == "freehand":
		_drag = {}
		drawing = true
	_draft.clear()
	_stroke.clear()
	if drawing:
		_clear_refusal()
		_refresh()
	return drawing

## Takes back the polygon tool's last corner. True when there was one.
func remove_draft_point() -> bool:
	if not _pair_first.is_empty(): # a pair has only the one point to take back
		return cancel_draft()
	if _draft.is_empty():
		return false
	_draft.remove_at(_draft.size() - 1)
	_clear_refusal()
	_refresh()
	return true

## Closes the drawn corners into a polygon. False when there is nothing to close
## or it is refused, the corners then kept to be fixed.
func close_polygon() -> bool:
	if _draft.is_empty() or not _add_polygon(_draft.duplicate()):
		return false
	_draft.clear()
	_refresh()
	return true

## A polygon-tool click: on the first corner closes, else it is the next corner.
func _click_corner(p: Vector2, shift: bool) -> void:
	var at: Vector2 = snap(p, shift)
	var count: int = _draft.size()
	if count > 0 and (at == _draft[0] or p.distance_to(_draft[0]) <= (HANDLE_PX + 3.0) / _zoom):
		if count >= StageDefScript.MIN_CORNERS: # too few to close: the click adds nothing
			close_polygon()
		return
	if count > 0 and at.distance_to(_draft[count - 1]) < StageDefScript.MIN_EDGE: # a second click on the spot
		return
	if count >= StageDefScript.MAX_CORNERS:
		_refuse(_fault_text("corners"))
		return
	if count == 0:
		_clear_selection()
		_message = ""
	_draft.append(at)

func _extend_stroke(p: Vector2) -> void:
	if p.distance_to(_stroke[_stroke.size() - 1]) * _zoom < STROKE_STEP_PX:
		return
	_stroke.append(p)
	if _stroke.size() >= STROKE_CAP: # an endless scribble keeps every other point
		_stroke = _thinned(_stroke)

## Every other point of `line`.
static func _thinned(line: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, line.size(), 2):
		out.append(line[i])
	return out

## A drawn stroke as a closed outline of at most StageDef.MAX_CORNERS whole-px
## corners: an end run over the start is cut off, then it is simplified
## (Ramer-Douglas-Peucker), straying `tolerance` px, or more to fit the cap.
static func freehand_outline(stroke: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	while stroke.size() > STROKE_CAP: # bounds what simplifying can cost
		stroke = _thinned(stroke)
	var ring: PackedVector2Array = _cut_overshoot(stroke, tolerance * STROKE_REACH)
	var out: PackedVector2Array = _simplified_ring(ring, tolerance)
	while out.size() > StageDefScript.MAX_CORNERS:
		tolerance *= 2.0 if out.size() > 4 * StageDefScript.MAX_CORNERS else 1.25 # far over: fewer passes
		out = _simplified_ring(ring, tolerance)
	return out

## `stroke` without what was run on past its start: cut where its last quarter
## first crosses its first quarter, or, running alongside without crossing,
## where it came closest to the start within `reach` px.
static func _cut_overshoot(stroke: PackedVector2Array, reach: float) -> PackedVector2Array:
	var n: int = stroke.size()
	@warning_ignore("integer_division")
	var quarter: int = n / 4
	for j in range(n - 1 - quarter, n - 1):
		for i in range(mini(quarter, j - 1) - 1, -1, -1):
			var hit: Variant = Geometry2D.segment_intersects_segment(stroke[i], stroke[i + 1], stroke[j], stroke[j + 1])
			if hit != null:
				var loop := PackedVector2Array([hit])
				loop.append_array(stroke.slice(i + 1, j + 1))
				return loop
	var near: int = -1
	for j in range(n - quarter, n):
		if stroke[j].distance_to(stroke[0]) <= (reach if near < 0 else stroke[near].distance_to(stroke[0])):
			near = j
	return stroke if near < 0 else stroke.slice(0, near + 1)

static func _simplified_ring(ring: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	if ring.size() < 3:
		return ring.duplicate()
	var far: int = 0
	for i in ring.size():
		if ring[0].distance_squared_to(ring[i]) > ring[0].distance_squared_to(ring[far]):
			far = i
	var line: PackedVector2Array = _simplified_line(ring.slice(0, far + 1), tolerance)
	var back: PackedVector2Array = ring.slice(far)
	back.append(ring[0])
	var rest: PackedVector2Array = _simplified_line(back, tolerance)
	line.append_array(rest.slice(1, rest.size() - 1))
	var apart := PackedVector2Array() # corners all but on top of one another are one
	var merge: float = maxf(StageDefScript.MIN_EDGE, tolerance)
	for p: Vector2 in line:
		if apart.is_empty() or apart[apart.size() - 1].distance_to(p.round()) >= merge:
			apart.append(p.round())
	while apart.size() > 1 and apart[apart.size() - 1].distance_to(apart[0]) < merge:
		apart.remove_at(apart.size() - 1)
	# The two points the ring was split at were never judged: drop what lies on a line.
	var k: int = 0
	while k < apart.size() and apart.size() > StageDefScript.MIN_CORNERS:
		var on: Vector2 = Geometry2D.get_closest_point_to_segment(apart[k], apart[k - 1], apart[(k + 1) % apart.size()])
		if apart[k].distance_to(on) < tolerance * 0.5:
			apart.remove_at(k)
		else:
			k += 1
	return apart

## Ramer-Douglas-Peucker on an open line, without recursion (a stroke is long).
static func _simplified_line(line: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	var n: int = line.size()
	if n < 3:
		return line.duplicate()
	var kept := PackedByteArray()
	kept.resize(n)
	kept[0] = 1
	kept[n - 1] = 1
	var spans: Array[Vector2i] = [Vector2i(0, n - 1)]
	while not spans.is_empty():
		var span: Vector2i = spans.pop_back()
		var furthest: int = -1
		var off: float = tolerance
		for i in range(span.x + 1, span.y):
			var away: float = line[i].distance_to(Geometry2D.get_closest_point_to_segment(line[i], line[span.x], line[span.y]))
			if away > off:
				furthest = i
				off = away
		if furthest >= 0:
			kept[furthest] = 1
			spans.append(Vector2i(span.x, furthest))
			spans.append(Vector2i(furthest, span.y))
	var out := PackedVector2Array()
	for i in n:
		if kept[i] == 1:
			out.append(line[i])
	return out

# --- A selected polygon's corners ---

## The selected part when it is a polygon and nothing is being drawn, else -1.
func _selected_polygon() -> int:
	if _sel_kind != "part" or not _extra.is_empty() or not _draft.is_empty() or _parts()[_sel_index]["type"] != DRAWN_PART:
		return -1
	return _sel_index

## `_selected_polygon()` under a tool that edits corners.
func _edited_polygon() -> int:
	return _selected_polygon() if _tool == TOOL_SELECT or SHAPE_TOOLS.has(_tool) else -1

## The selected polygon's corner `k` in world px (a scenario's way to grab it).
func corner_point(k: int) -> Vector2:
	var i: int = _selected_polygon()
	if i < 0:
		return Vector2.ZERO
	return StageDefScript.world_outline(_parts()[i])[k]

## The dot that adds a corner between `k` and the next, or Vector2.ZERO when that
## edge is too short on screen to carry one.
func midpoint_point(k: int) -> Vector2:
	var i: int = _selected_polygon()
	if i < 0:
		return Vector2.ZERO
	var outline: PackedVector2Array = StageDefScript.world_outline(_parts()[i])
	var next: Vector2 = outline[(k + 1) % outline.size()]
	return (outline[k] + next) * 0.5 if outline[k].distance_to(next) * _zoom >= MIDPOINT_MIN_EDGE_PX else Vector2.ZERO

## The selected polygon's corner handle at `p`, or -1.
func corner_at(p: Vector2) -> int:
	var i: int = _edited_polygon()
	if i < 0:
		return -1
	var outline: PackedVector2Array = StageDefScript.world_outline(_parts()[i])
	var reach: float = _corner_reach(p, _parts()[i])
	var best: int = -1
	for k in outline.size():
		if outline[k].distance_to(p) <= reach:
			best = k
			reach = outline[k].distance_to(p)
	return best

## The edge whose dot is at `p`, or -1.
func midpoint_at(p: Vector2) -> int:
	var i: int = _edited_polygon()
	if i < 0:
		return -1
	var reach: float = _corner_reach(p, _parts()[i])
	var best: int = -1
	for k in StageDefScript.local_outline(_parts()[i]).size():
		var at: Vector2 = midpoint_point(k)
		if at != Vector2.ZERO and at.distance_to(p) <= reach:
			best = k
			reach = at.distance_to(p)
	return best

## How near a press must be to a corner or dot. Inside a small shape it is less,
## leaving its middle to the move drag.
func _corner_reach(p: Vector2, part: Dictionary) -> float:
	var reach: float = (HANDLE_PX + 2.0) / _zoom
	if Geometry2D.is_point_in_polygon(p, StageDefScript.world_outline(part)):
		var size: Vector2 = StageDefScript.outline_box(StageDefScript.local_outline(part)).size
		reach = minf(reach, minf(size.x, size.y) * 0.25)
	return reach

## A left press on a corner or dot of the edited polygon starts its drag. True
## when the press was one of them.
func _press_corner(p: Vector2) -> bool:
	var i: int = _edited_polygon()
	if i < 0:
		return false
	var before: Dictionary = working_def()
	var corner: int = corner_at(p)
	if corner < 0:
		var edge: int = midpoint_at(p)
		if edge < 0:
			return false
		var local: PackedVector2Array = StageDefScript.local_outline(_parts()[i])
		local.insert(edge + 1, (local[edge] + local[(edge + 1) % local.size()]) * 0.5)
		var candidate: Dictionary = _recentred(_parts()[i], local)
		var refusal: String = _shape_refusal(candidate)
		if refusal == "":
			refusal = _corner_cap_refusal(1)
		if refusal != "":
			_refuse(refusal)
			return true
		_parts()[i] = candidate
		_clear_refusal()
		corner = edge + 1
	_drag = {"mode": "corner", "press": p, "index": i, "corner": corner,
		"part": (_parts()[i] as Dictionary).duplicate(true), "before": before}
	return true

## The held corner follows to `p`, snapped. A step the stage would refuse is not
## applied, and why is shown.
func _drag_corner(p: Vector2, shift: bool) -> void:
	var from: Dictionary = _drag["part"]
	var press: Vector2 = _drag["press"]
	var next: Dictionary = from.duplicate(true)
	if press.distance_to(p) * _zoom >= CLICK_PX:
		var turn: float = deg_to_rad(_degrees_of(from))
		var centre: Vector2 = _vec(from["pos"])
		var local: PackedVector2Array = StageDefScript.local_outline(from)
		var k: int = _drag["corner"]
		var to: Vector2 = snap(centre + local[k].rotated(turn) + p - press, shift)
		local[k] = (to - centre).rotated(-turn)
		next = _recentred(from, local)
		var refusal: String = _shape_refusal(next)
		if refusal != "":
			_refuse(refusal)
			return
	_parts()[_drag["index"]] = next
	_clear_refusal()

## Removes corner `k` of the selected polygon, one undo step. False (with why)
## when what is left would be refused: it never has fewer than three.
func delete_corner(k: int) -> bool:
	_end_drag()
	var i: int = _selected_polygon()
	if i < 0:
		return false
	var local: PackedVector2Array = StageDefScript.local_outline(_parts()[i])
	if k < 0 or k >= local.size():
		return false
	local.remove_at(k)
	var candidate: Dictionary = _recentred(_parts()[i], local)
	var refusal: String = _shape_refusal(candidate)
	if refusal != "":
		_refuse(refusal)
		_refresh()
		return false
	var before: Dictionary = working_def()
	_parts()[i] = candidate
	if not _push_undo(before):
		_refresh()
		return false
	_clear_refusal()
	_refresh()
	return true

# --- Paths (#1404) ------------------------------------------------------------------

## The selected moving platform, whose path the canvas edits, or -1.
func _selected_path() -> int:
	if _sel_kind != "part" or not _extra.is_empty() or not _draft.is_empty() or _preview \
			or StageDefScript.mover_kind(_parts()[_sel_index]["type"]) != "path":
		return -1
	return _sel_index

## Part `i`'s path in world px: where it was placed, each point, and back to the
## start for a loop.
func _path_vertices_of(i: int) -> PackedVector2Array:
	var part: Dictionary = _parts()[i]
	return Transform2D(0.0, _vec(part["pos"])) * MovingPlatformScript.path_vertices(
		StageDefScript.path_points(part), StageDefScript.setting(part, "motion") == MovingPlatformScript.MOTION_LOOP)

func _set_points(i: int, points: PackedVector2Array) -> void:
	var out: Array = []
	for p: Vector2 in points:
		out.append(_arr(p))
	_parts()[i]["params"]["points"] = out

## `offset` as a point of part `i`'s path: on the grid from where the platform
## was placed (so a level or upright leg is exactly that; Shift places freely),
## and held where its box fits inside the stage bounds.
func _path_offset(i: int, offset: Vector2, shift: bool) -> Vector2:
	var limit: Vector2 = Vector2(StageDefScript.BOUNDS_X, StageDefScript.BOUNDS_Y) - _vec(_parts()[i]["size"]) * 0.5
	var pos: Vector2 = _vec(_parts()[i]["pos"])
	return (pos + snap(offset, shift)).clamp(-limit, limit) - pos

## The selected platform's path point `k` in world px (a scenario's way to grab
## it); point 0 is the first after where the platform was placed.
func path_point(k: int) -> Vector2:
	var i: int = _selected_path()
	if i < 0:
		return Vector2.ZERO
	return _vec(_parts()[i]["pos"]) + StageDefScript.path_points(_parts()[i])[k]

## The dot that adds a point on leg `leg` (leg 0 starts where the platform was
## placed), or Vector2.ZERO when there is none.
func path_midpoint(leg: int) -> Vector2:
	var dot: Variant = _leg_dot(leg)
	return Vector2.ZERO if dot == null else dot as Vector2

## `path_midpoint()`, null for a leg that is not there or too short on screen,
## and for a dot inside the platform as drawn, where a press drags it.
func _leg_dot(leg: int) -> Variant:
	var i: int = _selected_path()
	if i < 0:
		return null
	var vertices: PackedVector2Array = _path_vertices_of(i)
	if leg < 0 or leg + 1 >= vertices.size() or vertices[leg].distance_to(vertices[leg + 1]) * _zoom < MIDPOINT_MIN_EDGE_PX:
		return null
	var dot: Vector2 = (vertices[leg] + vertices[leg + 1]) * 0.5
	return null if _part_has_point(_parts()[i], dot, 0.0) else dot

## The path point at `p`, or -1.
func path_point_at(p: Vector2) -> int:
	var i: int = _selected_path()
	if i < 0:
		return -1
	var reach: float = (HANDLE_PX + 2.0) / _zoom
	var best: int = -1
	for k in StageDefScript.path_points(_parts()[i]).size():
		if path_point(k).distance_to(p) <= reach:
			best = k
			reach = path_point(k).distance_to(p)
	return best

## The leg whose dot is at `p`, or -1.
func path_midpoint_at(p: Vector2) -> int:
	var i: int = _selected_path()
	if i < 0:
		return -1
	for leg in _path_vertices_of(i).size() - 1:
		var dot: Variant = _leg_dot(leg)
		if dot != null and (dot as Vector2).distance_to(p) <= (HANDLE_PX + 2.0) / _zoom:
			return leg
	return -1

## A left press on a path point or dot of the selected platform starts its drag.
## True when the press was one of them.
func _press_path(p: Vector2) -> bool:
	var i: int = _selected_path()
	if i < 0:
		return false
	var before: Dictionary = working_def()
	var k: int = path_point_at(p)
	if k < 0:
		var leg: int = path_midpoint_at(p)
		if leg < 0:
			return false
		var points: PackedVector2Array = StageDefScript.path_points(_parts()[i])
		if points.size() >= StageDefScript.MAX_POINTS:
			_refuse(_trf("STAGE_EDITOR_PATH_FULL", StageDefScript.MAX_POINTS))
			return true
		points.insert(leg, path_midpoint(leg) - _vec(_parts()[i]["pos"]))
		_set_points(i, points)
		_clear_refusal()
		k = leg
	_drag = {"mode": "point", "press": p, "index": i, "point": k,
		"from": StageDefScript.path_points(_parts()[i]), "before": before}
	return true

func _drag_point(p: Vector2, shift: bool) -> void:
	var i: int = _drag["index"]
	var k: int = _drag["point"]
	var press: Vector2 = _drag["press"]
	var points: PackedVector2Array = (_drag["from"] as PackedVector2Array).duplicate()
	if press.distance_to(p) * _zoom >= CLICK_PX:
		points[k] = _path_offset(i, points[k] + p - press, shift)
	_set_points(i, points)

## Removes path point `k` of the selected platform, one undo step. A path keeps
## at least one.
func delete_path_point(k: int) -> bool:
	_end_drag()
	var i: int = _selected_path()
	if i < 0:
		return false
	var points: PackedVector2Array = StageDefScript.path_points(_parts()[i])
	if k < 0 or k >= points.size():
		return false
	if points.size() <= 1:
		_refuse(tr("STAGE_EDITOR_PATH_LAST"))
		_refresh()
		return false
	var before: Dictionary = working_def()
	points.remove_at(k)
	_set_points(i, points)
	if not _push_undo(before):
		_refresh()
		return false
	_clear_refusal()
	_refresh()
	return true

## Whether clicks on the canvas are drawing the selected platform's path.
func is_drawing_path() -> bool:
	return _path_for >= 0 and _path_for == _selected_path()

## Starts or finishes clicking out the selected platform's path (the card's
## button). The first click starts a new path.
func set_path_drawing(on: bool) -> void:
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	if on:
		_preview = false
		_path_for = _selected_path()
		_path_fresh = true
		_path_kept = false
		_path_depth = _undo.size()
		_path_first = NO_STEP
		_path_redo_floor = _redo.size()
		_message = ""
	_refresh()

## A click while drawing: the next point, one undo step. Clicking the last point
## again, or placing the last one a path holds, finishes.
func _click_path(p: Vector2, shift: bool) -> void:
	var i: int = _path_for
	var points: PackedVector2Array = StageDefScript.path_points(_parts()[i])
	if not _path_fresh and path_point(points.size() - 1).distance_to(p) <= (HANDLE_PX + 2.0) / _zoom:
		_path_for = -1
		return
	var offset: Vector2 = _path_offset(i, p - _vec(_parts()[i]["pos"]), shift)
	if _path_fresh:
		if offset.is_zero_approx(): # on the platform's own start: no path yet
			return
		points = PackedVector2Array()
	var before: Dictionary = working_def()
	points.append(offset)
	_set_points(i, points)
	var fresh: bool = _path_fresh
	if fresh:
		_path_kept = before == _def
		_path_first = _undo.size()
	_path_fresh = false
	if not _push_undo(before):
		_path_fresh = fresh
		return
	_clear_refusal()
	if points.size() >= StageDefScript.MAX_POINTS:
		_path_for = -1

## While drawing, takes the last point back, or with nothing to take back
## finishes. False when not drawing.
func _remove_drawn_path_point() -> bool:
	if not is_drawing_path():
		return false
	var count: int = StageDefScript.path_points(_parts()[_path_for]).size()
	if _path_fresh or count <= 1:
		set_path_drawing(false)
	else:
		delete_path_point(count - 1)
	return true

# --- Teleporter pairs (#1407) ----------------------------------------------------

## The selected part when it is a pair, else -1.
func _selected_pair() -> int:
	return _sel_index if _sel_kind == "part" and _extra.is_empty() and StageDefScript.is_pair(_parts()[_sel_index]["type"]) else -1

## Both ends of every pair but part `skip`'s.
func _other_ends(skip: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in _parts().size():
		if i != skip and StageDefScript.is_pair(_parts()[i]["type"]):
			out.append_array(StageDefScript.pair_ends(_parts()[i]))
	return out

## Which end of pair `part` is at `p`, or -1; the second is drawn on top.
static func _pair_end_at(part: Dictionary, p: Vector2, slack: float) -> int:
	var ends: PackedVector2Array = StageDefScript.pair_ends(part)
	for k in [1, 0]:
		if ends[k].distance_to(p) <= StageDefScript.TELEPORTER_RADIUS + slack:
			return k
	return -1

static func _set_ends(part: Dictionary, ends: PackedVector2Array) -> void:
	part["pos"] = _arr(ends[0])
	part["params"]["exit"] = _arr(ends[1] - ends[0])

## Why a pair's end is refused (`StageDef.end_fault()`, or "count").
func _pair_fault_text(fault: String) -> String:
	match fault:
		"count":
			return _trf("STAGE_EDITOR_PAIR_TOO_MANY", StageDefScript.MAX_TELEPORTER_PAIRS)
		"close":
			return _trf("STAGE_EDITOR_PAIR_TOO_CLOSE", int(StageDefScript.TELEPORTER_MIN_GAP))
		"ground":
			return tr("STAGE_EDITOR_PAIR_IN_GROUND")
		"bounds":
			return tr("STAGE_EDITOR_PAIR_OUT")
	return ""

## Why the stage takes no further pair, or "".
func _pair_room_refusal() -> String:
	if StageDefScript.pair_count(_parts()) >= StageDefScript.MAX_TELEPORTER_PAIRS:
		return _pair_fault_text("count")
	return _room_refusal(StageDefScript.TELEPORTER_PAIR, 0)

## A click placing a pair: the first end, then the other, which adds the part
## (one undo step). A refused click changes nothing.
func _click_pair(p: Vector2, shift: bool) -> void:
	var at: Vector2 = _clamp_point(snap(p, shift))
	var why: String = ""
	if _pair_first.is_empty():
		_clear_selection()
		why = _pair_room_refusal()
	if why == "":
		why = _pair_fault_text(StageDefScript.end_fault(_parts(), at, _other_ends(-1) + _pair_first))
	if why != "":
		_refuse(why)
	elif _pair_first.is_empty():
		_pair_first = PackedVector2Array([at])
		_refuse(tr("STAGE_EDITOR_PAIR_SECOND"))
	else:
		var part: Dictionary = {"type": StageDefScript.TELEPORTER_PAIR, "pos": [0.0, 0.0], "params": {"exit": [0.0, 0.0]}}
		_set_ends(part, PackedVector2Array([_pair_first[0], at]))
		_pair_first.clear()
		_add_pair(part, 1)

## Appends the pair `part` as one undo step, its end `end` selected. False,
## nothing changed, when mirror mode refuses it (why shown).
func _add_pair(part: Dictionary, end: int) -> bool:
	var before: Dictionary = working_def()
	_parts().append(part)
	if not _push_undo(before):
		return false
	_clear_refusal()
	_message = ""
	_sel_kind = "part"
	_sel_index = _placed_at(_parts(), before["parts"].size(), part)
	_sel_end = end
	_path_for = -1
	return true

## The picked end of a pair follows the pointer, the other staying; a place it
## may not be leaves it where it last could, with why shown.
func _drag_pair(p: Vector2, shift: bool) -> void:
	var i: int = _drag["index"]
	var k: int = _drag["end"]
	var from: Dictionary = _drag["part"]
	var press: Vector2 = _drag["press"]
	if press.distance_to(p) * _zoom < CLICK_PX:
		_parts()[i] = from.duplicate(true)
		_clear_refusal()
		return
	var ends: PackedVector2Array = StageDefScript.pair_ends(from)
	ends[k] = _clamp_point(snap(ends[k] + p - press, shift))
	var why: String = StageDefScript.end_fault(_parts(), ends[k], _other_ends(i) + PackedVector2Array([ends[1 - k]]))
	if why != "":
		_refuse(_pair_fault_text(why))
		return
	_set_ends(_parts()[i], ends)
	_clear_refusal()

## Copies the selected pair, both ends, as one undo step, to the nearest place
## beside it where the copy may be. False with no room.
func _duplicate_pair() -> bool:
	var i: int = _selected_pair()
	var why: String = _pair_room_refusal()
	var ends: PackedVector2Array = StageDefScript.pair_ends(_parts()[i])
	var reach: float = StageDefScript.TELEPORTER_MIN_GAP
	while why == "" and reach <= COPY_REACH_PX:
		for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			var moved: PackedVector2Array = Transform2D(0.0, way * reach) * ends
			var others: PackedVector2Array = _other_ends(-1)
			if StageDefScript.end_fault(_parts(), moved[0], others) == "" \
					and StageDefScript.end_fault(_parts(), moved[1], others + PackedVector2Array([moved[0]])) == "":
				var part: Dictionary = (_parts()[i] as Dictionary).duplicate(true)
				_set_ends(part, moved)
				var before: Dictionary = working_def()
				_parts().append(part)
				var mirrored: String = _mirror_trial(before)
				_parts().pop_back()
				if mirrored == "":
					var added: bool = _add_pair(part, _sel_end)
					_refresh()
					return added
		reach += GRID * 8.0
	_refuse(why if why != "" else tr("STAGE_EDITOR_PAIR_NO_ROOM"))
	_refresh()
	return false

## One end as the round draws it, with its number.
func _draw_end(at: Vector2, number: int, color: Color) -> void:
	var radius: float = StageDefScript.TELEPORTER_RADIUS
	_world.draw_circle(at, radius, Color(UiThemeScript.INK, 0.55))
	_world.draw_arc(at, radius, 0.0, TAU, 32, color, 3.0)
	_world.draw_arc(at, radius * 0.65, 0.0, TAU, 32, color.lightened(0.5), 1.5)
	_world.draw_string(ThemeDB.fallback_font, at + Vector2(-radius, 9.0), str(number), HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 24, color.lightened(0.5))

## A pair: its two ends and the line joining them.
func _draw_pair(i: int, hovered: Dictionary) -> void:
	var drawn: Dictionary = drawn_part(i)
	var ends: PackedVector2Array = drawn["ends"]
	var selected: bool = _is_selected("part", i)
	var lit: bool = hovered.get("kind") == "part" and hovered.get("index") == i
	var color: Color = drawn["color"]
	_world.draw_dashed_line(ends[0], ends[1], Color(color, 1.0 if selected else 0.6), (3.0 if selected else 2.0) / _zoom, 10.0 / _zoom)
	for k in 2:
		_draw_end(ends[k], drawn["number"], color)
		if selected or lit:
			_world.draw_arc(ends[k], StageDefScript.TELEPORTER_RADIUS + 5.0 / _zoom, 0.0, TAU, 32,
				SELECT_COLOR if selected else HOVER_COLOR, 2.0 / _zoom)
		if StageDefScript.in_ground(_parts(), ends[k]) or _end_on_spawn(ends[k]):
			_draw_bang(ends[k] + Vector2(StageDefScript.TELEPORTER_RADIUS, -StageDefScript.TELEPORTER_RADIUS))

# --- Preview (#1404) ------------------------------------------------------------

## Plays the movers on the canvas as a round would, without starting one.
func set_preview(on: bool) -> void:
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	_preview = on
	_preview_sec = 0.0
	_refresh()

func is_previewing() -> bool:
	return _preview

## Moves a mover's drawn `geometry` to where the preview has got: its platform's
## own path sum, its spin, or (for a see-saw, which a round tips only under
## weight) a rock out to its limit each way.
func _pose_preview(part: Dictionary, geometry: Dictionary) -> void:
	if StageDefScript.mover_kind(part["type"]) == "path":
		var points: PackedVector2Array = StageDefScript.path_points(part)
		var loop: bool = StageDefScript.setting(part, "motion") == MovingPlatformScript.MOTION_LOOP
		var along: float = MovingPlatformScript.path_length(points, loop) * float(StageDefScript.setting(part, "start")) / 100.0 \
				+ float(StageDefScript.setting(part, "speed")) * _preview_sec
		geometry["pos"] = _vec(part["pos"]) + MovingPlatformScript.path_offset(points, loop, along)
	elif StageDefScript.setting(part, "mode") == "spin":
		var spec: Dictionary = StageDefScript.CATALOGUE[part["type"]]["params"]["turn"]
		var way: float = spec["values"][(spec["options"] as Array).find(StageDefScript.setting(part, "turn"))]
		geometry["angle"] += deg_to_rad(float(StageDefScript.setting(part, "spin_speed")) * way) * _preview_sec
	else:
		geometry["angle"] += deg_to_rad(float(StageDefScript.setting(part, "max_tilt"))) * sin(TAU * _preview_sec / TILT_PREVIEW_SEC)
	geometry["corners"] = StageDefScript.geometry_corners(geometry)

# --- Editing seams ------------------------------------------------------------------

## Ends a canvas drag in progress before something else edits the stage: a move,
## resize, turn or corner drag becomes its own undo step, a part being drawn is
## dropped.
func _end_drag() -> void:
	if _drag.is_empty():
		return
	var drag: Dictionary = _drag
	_drag = {}
	_stroke.clear()
	if drag.has("before"):
		_def = drag.get("plain", _def)
		_push_undo(drag["before"])
	_refresh()

## A mouse press at world point `p`, `shift` and `alt` as held. With Select,
## `shift` on an item adds it to the selection or takes it out (told from a drag
## once the pointer moves or lets go), a press on nothing drags out a box over
## several, and `alt` drags out a copy (#1408). During a preview it only ends it. While a
## path is being drawn the left button adds a point and the right one takes it
## back. Right-click deletes what is under it (while
## drawing a polygon, its last corner; on the edited polygon's corner, that
## corner; on a path point, that point); the left button on the selected part's turn handle turns it, in any
## tool, and else acts by tool: Select grabs a handle or item to drag (or clears
## the selection), a picked part starts drawing one, Spawn and Weapon spawn
## add one, and Polygon and Freehand draw unless the press is on the edited
## polygon's corner.
func world_press(p: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, alt: bool = false) -> void:
	_apply_pending_angle()
	_align_sec = 0.0
	_hover = p
	_hover_valid = true
	if _preview:
		set_preview(false)
		return
	if button == MOUSE_BUTTON_RIGHT:
		if remove_draft_point() or _remove_drawn_path_point():
			return
		var corner: int = corner_at(p)
		if corner >= 0:
			delete_corner(corner)
		elif path_point_at(p) >= 0:
			delete_path_point(path_point_at(p))
		else:
			delete_at(p)
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	_drag = {}
	if is_drawing_path():
		_click_path(p, shift)
		_refresh()
		return
	if alt and _tool == TOOL_SELECT and not item_at(p).is_empty():
		_press_select(p, shift, true)
		_refresh()
		return
	if _on_rotate_handle(p):
		_drag = {"mode": "rotate", "press": p, "index": _sel_index,
			"part": (_parts()[_sel_index] as Dictionary).duplicate(true), "before": working_def()}
		if not _extra.is_empty():
			_drag.merge({"kind": "group", "items": selected_items(), "about": _group_about(selected_items())})
		_refresh()
		return
	# A resize handle wins over a path dot or point under it.
	if not (_tool == TOOL_SELECT and handle_at(p) >= 0) and _press_path(p):
		_refresh()
		return
	match _tool:
		TOOL_SELECT:
			_press_select(p, shift)
		TOOL_PLATFORM, TOOL_PART:
			if StageDefScript.is_pair(_picked):
				_click_pair(p, shift)
			else:
				_drag = {"mode": "draw", "press": p, "start": snap(p, shift)}
		TOOL_SPAWN:
			add_spawn(p, shift)
		TOOL_WEAPON_SPAWN:
			add_weapon_spawn(p, shift)
		TOOL_POLYGON:
			if not _press_corner(p):
				_click_corner(p, shift)
		TOOL_FREEHAND:
			if not _press_corner(p):
				_clear_selection() # so Delete or Q mid-stroke cannot reach another shape
				_message = ""
				_drag = {"mode": "freehand", "press": p}
				_stroke = PackedVector2Array([p])
	_refresh()

## A press with the Select tool: a corner or handle of a single item, else an
## item to drag (with Alt, a copy of it; with Shift, told from a click once the
## pointer moves or lets go), else a box to drag out over several.
func _press_select(p: Vector2, shift: bool = false, alt: bool = false) -> void:
	if not alt and _press_corner(p):
		return
	var handle: int = -1 if alt else handle_at(p)
	if handle >= 0:
		_drag = {"mode": "resize", "press": p, "handle": handle, "index": _sel_index,
			"rect": _part_rect(_parts()[_sel_index]), "before": working_def()}
		return
	var item: Dictionary = item_at(p)
	if item.is_empty():
		var base: Array[Dictionary] = []
		if shift:
			base = selected_items()
		else:
			select_at(p)
		_drag = {"mode": "box", "press": p, "to": p, "base": base}
	elif alt:
		if not _is_selected(item["kind"], item["index"]):
			select_at(p)
		_drag = {"mode": "copy", "kind": "group", "press": p, "items": _led_by(item), "before": working_def()}
	elif shift:
		_drag = {"mode": "shift", "press": p}
	else:
		_grab(p)

## Takes hold of the item at `p` to drag it, and the whole selection with it
## when it is one of several.
func _grab(p: Vector2) -> void:
	var item: Dictionary = item_at(p)
	if not _extra.is_empty() and _is_selected(item["kind"], item["index"]):
		_drag = {"mode": "group", "kind": "group", "press": p, "items": _led_by(item), "before": working_def()}
		return
	select_at(p)
	if _selected_pair() >= 0:
		_drag = {"mode": "pair", "press": p, "index": _sel_index, "end": _sel_end,
			"part": (_parts()[_sel_index] as Dictionary).duplicate(true), "before": working_def()}
		return
	var origin: Vector2
	if _is_marker(_sel_kind):
		origin = _vec(_markers(_sel_kind)[_sel_index])
	elif _is_box(_sel_index):
		origin = _part_rect(_parts()[_sel_index]).position
	else:
		origin = _vec(_parts()[_sel_index]["pos"])
	_drag = {"mode": "move", "press": p, "kind": _sel_kind, "index": _sel_index, "origin": origin, "before": working_def()}

## The mouse moved to world point `p`: a drag in progress follows it, else only
## the ghost does.
func world_drag(p: Vector2, shift: bool = false) -> void:
	_hover = p
	_hover_valid = true
	_hover_free = shift
	if _drag.is_empty():
		return
	if (_drag["press"] as Vector2).distance_to(p) * _zoom >= CLICK_PX:
		_drag["moved"] = true
	if _drag["mode"] == "shift":
		if not _drag.has("moved"):
			return
		var press: Vector2 = _drag["press"]
		_drag = {}
		_grab(press) # a free move: Shift is still down
		if _drag.is_empty():
			return
		_drag["moved"] = true
	# A drag works on the stage without the other side's copies, which are then
	# made afresh; a step they refuse leaves the stage as it last was.
	var good: Dictionary = working_def()
	var picked: Array[Dictionary] = selected_items()
	if _drag.has("plain"):
		_def = (_drag["plain"] as Dictionary).duplicate(true)
	match String(_drag["mode"]):
		"box":
			_drag["to"] = p
			_refresh()
			return
		"group":
			var press: Vector2 = _drag["press"]
			var delta: Vector2 = Vector2.ZERO if press.distance_to(p) * _zoom < CLICK_PX else snap(p - press, shift)
			_try_group(_drag["before"], _drag["items"], delta, 0.0)
		"copy":
			_drag_copy(p, shift)
		"move":
			_drag_move(p, shift)
		"resize":
			_drag_resize(p, shift)
		"rotate":
			_drag_rotate(p, shift)
		"corner":
			_drag_corner(p, shift)
		"point":
			_drag_point(p, shift)
		"pair":
			_drag_pair(p, shift)
		"freehand":
			_extend_stroke(p)
			return # nothing in the stage changes until it is let go
	if _drag.has("before") and _drag.get("kind", "part") == "part":
		_carry_patches(_drag["before"], _drag["index"])
	if _mirroring and _drag.has("before"):
		var plain: Dictionary = working_def()
		var why: String = _mirror(_drag["before"])
		if why == "":
			_drag["plain"] = plain
		else:
			_def = good
			if _drag["mode"] == "copy":
				select_items(picked)
			_refuse(why)
	_refresh()

func _drag_move(p: Vector2, shift: bool) -> void:
	if _drag["kind"] == "part" and StageDefScript.is_patch(_parts()[_drag["index"]]["type"]) and _drag_patch(p, shift):
		return
	var to: Vector2 = snap(_drag["origin"] + (p - _drag["press"]), shift)
	var i: int = _drag["index"]
	if _drag["kind"] == "part" and _parts()[i]["type"] == DRAWN_PART:
		# Moved by whole grid steps, so corners drawn on the grid stay on it.
		to = _drag["origin"] + snap(p - _drag["press"], shift)
	if _is_marker(_drag["kind"]):
		_markers(_drag["kind"])[i] = _arr(_clamp_point(to))
	elif _is_box(i):
		var was: Dictionary = (_parts()[i] as Dictionary).duplicate(true)
		_set_box(i, Rect2(to, _part_rect(_parts()[i]).size))
		_hold_mover(i)
		if not _limit_refused(i, was):
			_clear_refusal()
	else: # the kill floor moves only up and down
		var pos: Vector2 = _drag["origin"]
		_parts()[i]["pos"] = _arr(Vector2(pos.x, clampf(to.y, -StageDefScript.BOUNDS_Y, StageDefScript.BOUNDS_Y)))

## The held patch laid where its middle, moved with the pointer, is nearest to a
## platform; worked from the patch as the drag found it. False when it moves like
## any other part: with Shift, or with no platform to lie on.
func _drag_patch(p: Vector2, shift: bool) -> bool:
	var i: int = _drag["index"]
	var from: Dictionary = _drag["before"]["parts"][i]
	_parts()[i] = from.duplicate(true)
	var press: Vector2 = _drag["press"]
	if press.distance_to(p) * _zoom < CLICK_PX:
		return true
	if shift:
		return false
	var laid: Dictionary = _laid(from["type"], _vec(from["pos"]) + p - press, _vec(from["size"]))
	if laid.is_empty():
		return false
	_lay(i, laid)
	return true

## Where a `type` patch of `size` with its middle at `at` lies on the nearest
## platform (PatchSnap.laid()), or {} with none to lie on.
func _laid(type: String, at: Vector2, size: Vector2) -> Dictionary:
	var least: float = StageDefScript.min_size(type).x
	var top: PackedVector2Array = PatchSnapScript.nearest_top(_parts(), at, least)
	return {} if top.is_empty() else PatchSnapScript.laid(top, at, size, least, GRID)

## Writes a `_laid()` place to part `i`.
func _lay(i: int, laid: Dictionary) -> void:
	var part: Dictionary = _parts()[i]
	part.merge(laid, true)
	PatchSnapScript.level(part)

## The turn handle dragged to `p`: the angle swept about the part's centre since
## the press, added to where it began and snapped. Always worked from the part as
## the drag found it, so turning out and back leaves it where it was.
func _drag_rotate(p: Vector2, shift: bool) -> void:
	var from: Dictionary = _drag["part"]
	var centre: Vector2 = _drag.get("about", _vec(from["pos"]))
	var start: float = _aim_of(from)
	var press: Vector2 = _drag["press"]
	var target: float = start
	if press.distance_to(p) * _zoom >= CLICK_PX:
		if _is_level(from): # whichever side the pointer is on
			var side: float = 180.0 if p.x < centre.x else 0.0
			target = start if side == StageDefScript.level_aim(start) else side
		else:
			var swept: float = rad_to_deg((press - centre).angle_to(p - centre))
			target = wrap_degrees(snappedf(start + swept, 1.0 if shift else TURN_STEP))
	if _drag.has("items"): # a group, about its middle
		_try_group(_drag["before"], _drag["items"], Vector2.ZERO, 0.0 if is_equal_approx(target, start) else wrap_degrees(target - start))
	elif is_equal_approx(target, start):
		_parts()[_drag["index"]] = from.duplicate(true)
		_clear_too_steep()
	else:
		_turn_part(_drag["index"], from, target)

## A turned part's resize, in its own frame: the opposite edge or corner stays
## where it is, the new side snaps to the grid, and a step that would leave the
## bounds is not applied.
func _drag_resize_turned(p: Vector2, shift: bool, turn: float) -> void:
	var r: Rect2 = _drag["rect"]
	var h: int = _drag["handle"]
	var c: Vector2 = r.get_center()
	var m: Vector2 = (p - c).rotated(-turn) # in the part's frame, about its centre
	var step: float = 1.0 if shift else GRID
	var least: Vector2 = StageDefScript.min_size(_parts()[_drag["index"]]["type"])
	var low: Vector2 = -r.size * 0.5
	var high: Vector2 = r.size * 0.5
	if HANDLE_LEFT.has(h):
		low.x = high.x - clampf(snappedf(high.x - m.x, step), least.x, StageDefScript.MAX_PART_WIDTH)
	if HANDLE_RIGHT.has(h):
		high.x = low.x + clampf(snappedf(m.x - low.x, step), least.x, StageDefScript.MAX_PART_WIDTH)
	if HANDLE_TOP.has(h):
		low.y = high.y - clampf(snappedf(high.y - m.y, step), least.y, StageDefScript.MAX_PART_HEIGHT)
	if HANDLE_BOTTOM.has(h):
		high.y = low.y + clampf(snappedf(m.y - low.y, step), least.y, StageDefScript.MAX_PART_HEIGHT)
	var size: Vector2 = high - low
	var centre: Vector2 = c + ((low + high) * 0.5).rotated(turn)
	var reach: Vector2 = centre.abs() + StageDefScript.half_extents(size, turn)
	if reach.x > StageDefScript.BOUNDS_X + StageDefScript.BOUNDS_SLACK or reach.y > StageDefScript.BOUNDS_Y + StageDefScript.BOUNDS_SLACK:
		return
	var part: Dictionary = _parts()[_drag["index"]]
	part["pos"] = _arr(centre)
	part["size"] = _arr(size)

func _drag_resize(p: Vector2, shift: bool) -> void:
	var i: int = _drag["index"]
	var was: Dictionary = (_parts()[i] as Dictionary).duplicate(true)
	_resize_to(p, shift)
	if not _limit_refused(i, was) and (StageDefScript.is_wind(was["type"]) or StageDefScript.mover_kind(was["type"]) != ""):
		_clear_refusal()

## Why the stage cannot take a wind fault (`StageDef.wind_fault()`).
func _wind_fault_text(fault: String) -> String:
	match fault:
		"gusts":
			return tr("STAGE_EDITOR_WIND_ONE_GUST")
		"count":
			return _trf("STAGE_EDITOR_WIND_TOO_MANY", StageDefScript.MAX_WIND_PARTS)
		"area":
			return tr("STAGE_EDITOR_WIND_TOO_MUCH")
	return tr("STAGE_EDITOR_WIND_TRAVEL_OUT")

## Whether part `i`, just changed from `was`, now breaks a wind limit (#1403);
## if so it is put back and why is shown.
func _wind_refused(i: int, was: Dictionary) -> bool:
	if not StageDefScript.is_wind(was["type"]):
		return false
	var fault: String = StageDefScript.wind_fault(_parts())
	if fault == "":
		return false
	_parts()[i] = was
	_refuse(_wind_fault_text(fault))
	return true

## Whether part `i`, just changed from `was`, now breaks a wind limit or (a
## mover, #1404) leaves the bounds; if so it is put back and why is shown.
func _limit_refused(i: int, was: Dictionary) -> bool:
	if _wind_refused(i, was):
		return true
	if StageDefScript.is_pair(was["type"]):
		var ends: PackedVector2Array = StageDefScript.pair_ends(_parts()[i])
		for k in 2:
			var why: String = StageDefScript.end_fault(_parts(), ends[k], _other_ends(i) + PackedVector2Array([ends[1 - k]]))
			if why != "":
				_parts()[i] = was
				_refuse(_pair_fault_text(why))
				return true
		return false
	if not StageDefScript.mover_out_of_bounds(_parts()[i]):
		return false
	_parts()[i] = was
	_refuse(tr("STAGE_EDITOR_SAW_OUT" if was["type"] == "Saw" else "STAGE_EDITOR_PATH_OUT"))
	return true

func _resize_to(p: Vector2, shift: bool) -> void:
	var turn: float = deg_to_rad(_degrees_of(_parts()[_drag["index"]]))
	if not is_zero_approx(turn):
		_drag_resize_turned(p, shift, turn)
		return
	var m: Vector2 = snap(p, shift)
	var least: Vector2 = StageDefScript.min_size(_parts()[_drag["index"]]["type"])
	var r: Rect2 = _drag["rect"]
	var h: int = _drag["handle"]
	var left: float = r.position.x
	var right: float = r.end.x
	var top: float = r.position.y
	var bottom: float = r.end.y
	if HANDLE_LEFT.has(h):
		left = clampf(m.x, maxf(right - StageDefScript.MAX_PART_WIDTH, -StageDefScript.BOUNDS_X), right - least.x)
	if HANDLE_RIGHT.has(h):
		right = clampf(m.x, left + least.x, minf(left + StageDefScript.MAX_PART_WIDTH, StageDefScript.BOUNDS_X))
	if HANDLE_TOP.has(h):
		top = clampf(m.y, maxf(bottom - StageDefScript.MAX_PART_HEIGHT, -StageDefScript.BOUNDS_Y), bottom - least.y)
	if HANDLE_BOTTOM.has(h):
		bottom = clampf(m.y, top + least.y, minf(top + StageDefScript.MAX_PART_HEIGHT, StageDefScript.BOUNDS_Y))
	_set_box(_drag["index"], Rect2(left, top, right - left, bottom - top))

## The left button let go at world point `p`: the picked part is placed (a plain
## click at its default size), a freehand stroke becomes a polygon, and a move,
## resize, turn or corner drag becomes one undo step.
func world_release(p: Vector2, shift: bool = false) -> void:
	if _drag.is_empty():
		return
	var drag: Dictionary = _drag
	_drag = {}
	match String(drag["mode"]):
		"box":
			if (drag["press"] as Vector2).distance_to(p) * _zoom >= CLICK_PX:
				select_items(drag["base"])
				select_box(Rect2(drag["press"], p - (drag["press"] as Vector2)), true)
		"shift":
			toggle_selected(drag["press"])
		"draw":
			_add_part(_picked, _placing_rect(drag, p, shift), _placing_laid(drag, p, shift))
		"freehand":
			_extend_stroke(p)
			var stroke: PackedVector2Array = _stroke
			_stroke = PackedVector2Array()
			if StageDefScript.outline_box(stroke).size.length() * _zoom >= CLICK_PX: # a plain click draws nothing
				_add_polygon(freehand_outline(stroke, STROKE_TOLERANCE_PX / _zoom))
		_:
			_def = drag.get("plain", _def)
			if not _push_undo(drag["before"]):
				_fix_selection()
	_refresh()

## The box the picked part would take with the mouse at `p`: its default size
## centred there, or (`drag` a draw that has moved) the box drawn so far.
func _placing_rect(drag: Dictionary, p: Vector2, shift: bool) -> Rect2:
	var entry: Dictionary = StageDefScript.CATALOGUE[_picked]
	var size: Vector2 = entry["default_size"]
	if not bool(entry["sized"]):
		var at: Vector2 = _clamp_point(snap(p, shift))
		return Rect2(at - size * 0.5, size)
	if drag.is_empty() or (drag["press"] as Vector2).distance_to(p) * _zoom < CLICK_PX:
		return _boxed(Rect2(snap(p - size * 0.5, shift), size), StageDefScript.min_size(_picked))
	var least: Vector2 = StageDefScript.min_size(_picked)
	return _boxed(_drawn_rect(drag["start"], snap(p, shift), least), least)

## The place on a platform the picked patch would take with the mouse at `p`
## (`_laid()`): at its default size, or as long as the drag along the platform
## nearest to where it began. {} for any other part, with Shift, or with no
## platform to lie on.
func _placing_laid(drag: Dictionary, p: Vector2, shift: bool) -> Dictionary:
	if shift or not StageDefScript.is_patch(_picked):
		return {}
	var size: Vector2 = StageDefScript.CATALOGUE[_picked]["default_size"]
	if drag.is_empty() or (drag["press"] as Vector2).distance_to(p) * _zoom < CLICK_PX:
		return _laid(_picked, p, size)
	var from: Vector2 = drag["press"]
	var least: float = StageDefScript.min_size(_picked).x
	var top: PackedVector2Array = PatchSnapScript.nearest_top(_parts(), from, least)
	return {} if top.is_empty() else PatchSnapScript.drawn(top, from, p, size.y, least, GRID)

## What a press here would place, as {"type", "pos", "size", "angle"}, or {}
## when nothing is being placed.
func ghost() -> Dictionary:
	if not _hover_valid or (not _drag.is_empty() and _drag["mode"] != "draw"):
		return {}
	if _drag.is_empty() and _on_rotate_handle(_hover): # a press there turns
		return {}
	if _preview or is_drawing_path() or path_point_at(_hover) >= 0 or path_midpoint_at(_hover) >= 0:
		return {} # a press there edits the path, or ends the preview
	if _is_marker(_tool):
		return {"type": WEAPON_SPAWN_ITEM if _tool == TOOL_WEAPON_SPAWN else SPAWN_ITEM,
			"pos": _clamp_point(snap(_hover, _hover_free)), "size": Vector2.ZERO, "angle": 0.0}
	if _picked == "":
		return {}
	if StageDefScript.is_pair(_picked):
		var end: Dictionary = {"type": _picked, "pos": _clamp_point(snap(_hover, _hover_free)),
			"size": StageDefScript.CATALOGUE[_picked]["default_size"], "angle": 0.0}
		if not _pair_first.is_empty():
			end["from"] = _pair_first[0]
		return end
	var laid: Dictionary = _placing_laid(_drag, _hover, _hover_free)
	if not laid.is_empty():
		return {"type": _picked, "pos": _vec(laid["pos"]), "size": _vec(laid["size"]), "angle": deg_to_rad(laid["rotation"])}
	var rect: Rect2 = _placing_rect(_drag, _hover, _hover_free)
	return {"type": _picked, "pos": rect.get_center(), "size": rect.size, "angle": 0.0}

## The box drawn from corner `a` to `b`, kept to the size limits from `a`.
static func _drawn_rect(a: Vector2, b: Vector2, least: Vector2) -> Rect2:
	var w: float = clampf(absf(b.x - a.x), least.x, StageDefScript.MAX_PART_WIDTH)
	var h: float = clampf(absf(b.y - a.y), least.y, StageDefScript.MAX_PART_HEIGHT)
	return Rect2(a.x if b.x >= a.x else a.x - w, a.y if b.y >= a.y else a.y - h, w, h)

## Places a `type` part in `rect` (a patch at `laid`, when it lies on a platform),
## selected, at its default settings; refused (with why) past StageDef.MAX_PARTS,
## MAX_CAPACITY or MAX_STAGE_CORNERS.
func _add_part(type: String, rect: Rect2, laid: Dictionary = {}) -> bool:
	var entry: Dictionary = StageDefScript.CATALOGUE[type]
	var corners: int = StageDefScript.corner_count({"type": type, "size": _arr(entry["default_size"])})
	var refusal: String = _room_refusal(type, corners)
	if refusal != "":
		_refuse(refusal)
	else:
		var before: Dictionary = working_def()
		var part: Dictionary = {"type": type, "pos": [0.0, 0.0]}
		if bool(entry["sized"]):
			part["size"] = [0.0, 0.0]
		var params: Dictionary = _default_params(type)
		if not params.is_empty():
			part["params"] = params
		_parts().append(part)
		var i: int = _parts().size() - 1
		if laid.is_empty():
			_set_box(i, rect)
		else:
			_lay(i, laid)
		_hold_mover(i)
		_assign_team(i, [])
		var crowded: String = StageDefScript.mode_fault(_parts())
		if crowded != "" and crowded != StageDefScript.mode_fault(before["parts"]):
			_parts().remove_at(i)
			_refuse(_mode_fault_text(crowded))
			_refresh()
			return false
		var fault: String = StageDefScript.wind_fault(_parts())
		if fault != "" or StageDefScript.mover_out_of_bounds(_parts()[i]):
			_parts().remove_at(i)
			_refuse(_wind_fault_text(fault) if fault != "" else tr("STAGE_EDITOR_PATH_OUT"))
			_refresh()
			return false
		_message = ""
		if not _push_undo(before):
			_refresh()
			return false
		_sel_kind = "part"
		_sel_index = _placed_at(_parts(), i, part)
		_path_for = -1
		_refresh()
		return true
	_refresh()
	return false

## Gives part `i`, a new goal, base or flag, the team of its side of x = 0, or
## the other when that one is placed; `pending` are parts still to be given one.
func _assign_team(i: int, pending: Array) -> void:
	var part: Dictionary = _parts()[i]
	if not _has_team(part):
		return
	var taken: Array = []
	for k in _parts().size():
		if k != i and not pending.has(k) and _parts()[k]["type"] == part["type"]:
			taken.append(StageDefScript.setting(_parts()[k], "team"))
	var team: String = "red" if _vec(part["pos"]).x <= LINE_SLACK else "blue"
	if taken.has(team):
		team = "blue" if team == "red" else "red"
	_set_team(i, team)

static func _has_team(part: Dictionary) -> bool:
	return (StageDefScript.CATALOGUE[part["type"]]["params"] as Dictionary).has("team")

## A new dictionary, as the part's may be shared with an earlier definition.
func _set_team(i: int, team: String) -> void:
	var params: Dictionary = (_parts()[i].get("params", {}) as Dictionary).duplicate()
	params["team"] = team
	_parts()[i]["params"] = params

## The goal, base or flag that had team `team` takes the one part `i` had, so
## there stays one of each.
func _swap_team(i: int, had: String, team: String) -> void:
	for k in _parts().size():
		if k != i and _parts()[k]["type"] == _parts()[i]["type"] and StageDefScript.setting(_parts()[k], "team") == team:
			_set_team(k, had)
			return

## Why one more mode object is refused (`StageDef.mode_fault()`), in words.
func _mode_fault_text(fault: String) -> String:
	match fault:
		"goals":
			return tr("STAGE_EDITOR_ONE_GOAL")
		"bases":
			return tr("STAGE_EDITOR_ONE_BASE")
		"flags":
			return tr("STAGE_EDITOR_ONE_FLAG")
		"balls":
			return tr("STAGE_EDITOR_ONE_BALL")
	return _trf("STAGE_EDITOR_TOO_MANY_HILLS", StageDefScript.MAX_HILL_SPOTS)

## Adds a spawn at world point `p` (snapped unless `shift`); refused past
## StageDef.MAX_SPAWNS. True when added.
func add_spawn(p: Vector2, shift: bool = false) -> bool:
	if _spawns().size() >= StageDefScript.MAX_SPAWNS:
		_message = _trf("STAGE_EDITOR_TOO_MANY_SPAWNS", StageDefScript.MAX_SPAWNS)
		_refresh()
		return false
	var before: Dictionary = working_def()
	var at: Array = _arr(_clamp_point(snap(p, shift)))
	_spawns().append(at)
	if not _push_undo(before):
		_refresh()
		return false
	_sel_kind = "spawn"
	_sel_index = _placed_at(_spawns(), before["spawns"].size(), at)
	_path_for = -1
	_refresh()
	return true

## Adds a weapon spawn at world point `p` (snapped unless `shift`); refused past
## StageDef.MAX_WEAPON_SPAWNS. True when added.
func add_weapon_spawn(p: Vector2, shift: bool = false) -> bool:
	if _weapon_spawns().size() >= StageDefScript.MAX_WEAPON_SPAWNS:
		_message = _trf("STAGE_EDITOR_TOO_MANY_WEAPON_SPAWNS", StageDefScript.MAX_WEAPON_SPAWNS)
		_refresh()
		return false
	var before: Dictionary = working_def()
	var at: Array = _arr(_clamp_point(snap(p, shift)))
	_weapon_spawns().append(at)
	_message = ""
	if not _push_undo(before):
		_refresh()
		return false
	_sel_kind = "weapon_spawn"
	_sel_index = _placed_at(_weapon_spawns(), before["weapon_spawns"].size(), at)
	_path_for = -1
	_refresh()
	return true

## Deletes the selected item. The kill floor stays: every stage needs exactly
## one. True when something was deleted.
func delete_selected() -> bool:
	_end_drag()
	if _sel_kind == "":
		return false
	if _extra.is_empty() and _sel_kind == "part" and not _is_box(_sel_index):
		_message = tr("STAGE_EDITOR_KILL_FLOOR_STAYS")
		_refresh()
		return false
	return _delete_group()

## Deletes the item at world point `p` (right-click). True when deleted.
func delete_at(p: Vector2) -> bool:
	_end_drag()
	if not select_at(p):
		return false
	return delete_selected()

## The catalogue's spec of setting `key` on the selected part, or {}.
func _selected_spec(key: String) -> Dictionary:
	if _sel_kind != "part":
		return {}
	var entry: Dictionary = StageDefScript.CATALOGUE.get(_parts()[_sel_index].get("type"), {})
	return (entry.get("params", {}) as Dictionary).get(key, {})

## Sets setting `key` of the selected part, one undo step; with `run` (a slider)
## every value until `end_param_run()` or another selection is the same step.
## False when the part has no such setting or refuses the value.
func set_param(key: String, value: Variant, run: bool = false) -> bool:
	# Switching one-way off goes first: a steep angle typed with it fits only then.
	var angle_last: bool = key == "one_way" and value == false
	if not angle_last:
		_apply_pending_angle()
	var spec: Dictionary = _selected_spec(key)
	if spec.is_empty():
		return false
	var checked: Dictionary = StageDefScript.check_param(spec, value)
	if not bool(checked["ok"]):
		return false
	var part: Dictionary = _parts()[_sel_index]
	var params: Dictionary = part.get("params", {})
	var new_value: Variant = _json_value(checked["value"])
	if key == "direction" and _is_level(part):
		new_value = StageDefScript.level_aim(float(new_value))
	if params.has(key) and params[key] == new_value:
		return true
	if key == "one_way" and new_value == true and StageDefScript.one_way_too_steep(_degrees_of(part)):
		_message = _too_steep_text()
		_refresh() # puts the switch back
		return false
	_clear_too_steep()
	_end_drag() # a move in progress is its own step
	var before: Dictionary = working_def()
	var was: Dictionary = part.duplicate(true)
	params[key] = new_value
	part["params"] = params
	if key == "team":
		_swap_team(_sel_index, StageDefScript.setting(was, "team"), new_value)
	if _limit_refused(_sel_index, was):
		_refresh() # puts the control back
		return false
	_clear_refusal()
	var run_key: String = "param:%d:%s" % [_sel_index, key]
	if run and _last_action == run_key and not _undo.is_empty():
		if _mirror_refused(before, _undo.back()):
			_refresh()
			return false
		_untick_broken(before)
		_dirty = true
	else:
		if not _push_undo(before):
			_refresh()
			return false
		if run:
			_last_action = run_key
	_refresh()
	if angle_last:
		_apply_pending_angle()
	return true

## One axis of the point setting `key`, from its slider.
func _set_point_axis(value: float, key: String, axis: int) -> void:
	var at: Array = (_parts()[_sel_index]["params"][key] as Array).duplicate()
	at[axis] = value
	set_param(key, at, true)

## A slider drag ended: the next change is a new undo step.
func end_param_run() -> void:
	if not _last_action.begins_with("param:"):
		return
	_last_action = ""
	if not _undo.is_empty() and _undo.back() == _def: # dragged back to where it began
		_undo.pop_back()

## Toggles one-way on the selected part. True when it has that setting.
func toggle_one_way() -> bool:
	if _selected_spec("one_way").is_empty():
		return false
	return set_param("one_way", not bool((_parts()[_sel_index].get("params", {}) as Dictionary).get("one_way", false)))

# --- Groups, the clipboard, nudging and order (#1408) ------------------------------

## Every selected item as {"kind", "index"}, the primary one (`selection()`, what
## the settings card and the handles work on) first.
func selected_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _sel_kind != "":
		out.append({"kind": _sel_kind, "index": _sel_index})
		out.append_array(_extra.duplicate(true))
	return out

## The definition's list the selection `kind` indexes.
static func _list_of(kind: String) -> String:
	return "parts" if kind == "part" else kind + "s"

## The box round `boxes`, of which there is at least one.
static func _union(boxes: Array[Rect2]) -> Rect2:
	var out: Rect2 = boxes[0]
	for box: Rect2 in boxes:
		out = out.merge(box)
	return out

## The corners `parts` hold against MAX_STAGE_CORNERS.
static func _corners_in(parts: Array) -> int:
	var used: int = 0
	for part: Dictionary in parts:
		used += StageDefScript.corner_count(part)
	return used

## What `parts` cost against MAX_CAPACITY.
static func _cost_of(parts: Array) -> int:
	var used: int = 0
	for part: Dictionary in parts:
		used += int((StageDefScript.CATALOGUE.get(part.get("type"), {}) as Dictionary).get("cost", 0))
	return used

## Where an item's middle is, across.
static func _x_of(what: Variant) -> float:
	return float(what[0]) if what is Array else _part_box(what).get_center().x

## The side of x = 0 an item leads from in mirror mode: -1 left (and on the
## line), 1 right.
static func _side_of(what: Variant) -> float:
	return 1.0 if _x_of(what) > LINE_SLACK else -1.0

## Of the places `picked` of `list`, those that mirror another of them, which
## mirror mode then sees to: {follower: leader}. Of two, the one further to
## `side` leads.
static func _followers(list: Array, picked: Array, side: float) -> Dictionary:
	var items: Array = picked.map(func(i: int) -> Variant: return list[i])
	var out: Dictionary = {}
	var used: Array = []
	for a in items.size():
		var b: int = -1 if used.has(a) else StageMirrorScript.twin(items, a, used)
		if b < 0:
			continue
		used.append_array([a, b])
		var first: bool = _x_of(items[a]) * side >= _x_of(items[b]) * side
		out[picked[b if first else a]] = picked[a if first else b]
	return out

## The indices `items` (selection entries) hold in the list `list`.
static func _indices(items: Array, list: String) -> Array:
	return items.filter(func(item: Dictionary) -> bool: return _list_of(item["kind"]) == list) \
			.map(func(item: Dictionary) -> int: return item["index"])

## The selection with `item` first, so that its side leads in mirror mode.
func _led_by(item: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"kind": item["kind"], "index": item["index"]}]
	for other: Dictionary in selected_items():
		if other != out[0]:
			out.append(other)
	return out

static func _index_of(items: Array, kind: String, index: int) -> int:
	for k in items.size():
		if items[k]["kind"] == kind and int(items[k]["index"]) == index:
			return k
	return -1

func _is_selected(kind: String, index: int) -> bool:
	return (_sel_kind == kind and _sel_index == index) or _index_of(_extra, kind, index) >= 0

## Whether the item is there and may be one of several: not the kill floor.
func _can_group(kind: String, index: int) -> bool:
	if kind == "part":
		return _is_box(index)
	return _is_marker(kind) and index >= 0 and index < _markers(kind).size()

## Selects `items`, the first as the primary one; the kill floor is left out of
## any selection of more than one.
func select_items(items: Array) -> void:
	var picked: Array[Dictionary] = []
	for item: Dictionary in items:
		var kind: String = String(item["kind"])
		var index: int = int(item["index"])
		var floor_alone: bool = items.size() == 1 and kind == "part" and index == _kill_floor_index()
		if (_can_group(kind, index) or floor_alone) and _index_of(picked, kind, index) < 0:
			picked.append({"kind": kind, "index": index})
	_path_for = -1
	if picked.is_empty():
		_clear_selection()
	else:
		_sel_kind = picked[0]["kind"]
		_sel_index = picked[0]["index"] # drops the others
		_sel_end = 0
		_extra = picked.slice(1)
	_refresh()

## Shift-click: adds the item at `p` to the selection, or takes it out. False
## when there is none, or it is the kill floor and something else is selected.
func toggle_selected(p: Vector2) -> bool:
	var item: Dictionary = item_at(p)
	if item.is_empty():
		return false
	var items: Array[Dictionary] = selected_items()
	var k: int = _index_of(items, item["kind"], item["index"])
	if k >= 0:
		items.remove_at(k)
	elif items.is_empty() or _can_group(item["kind"], item["index"]):
		items.append({"kind": item["kind"], "index": item["index"]})
	else:
		return false
	select_items(items)
	return true

## Selects what the world box `rect` touches (with `additive`, as well as what
## is selected), never the kill floor. Returns how many are then selected.
func select_box(rect: Rect2, additive: bool = false) -> int:
	var items: Array = selected_items() if additive else []
	var area: Rect2 = rect.abs().grow(0.5)
	for i in _parts().size():
		if _is_box(i) and _touches(_parts()[i], area):
			items.append({"kind": "part", "index": i})
	for kind: String in ["spawn", TOOL_WEAPON_SPAWN]:
		var reach: float = (SPAWN_RADIUS_PX if kind == "spawn" else CRATE_HALF_PX) / _zoom
		for i in _markers(kind).size():
			if area.grow(reach).has_point(_vec(_markers(kind)[i])):
				items.append({"kind": kind, "index": i})
	select_items(items)
	return selected_items().size()

## A part's outline as the canvas picks it.
static func _outline_of(part: Dictionary) -> PackedVector2Array:
	if StageDefScript.is_shape(part["type"]):
		return StageDefScript.world_outline(part)
	return StageDefScript.geometry_corners(_drawn_geometry(part))

static func _touches(part: Dictionary, area: Rect2) -> bool:
	if StageDefScript.is_pair(part["type"]):
		for end: Vector2 in StageDefScript.pair_ends(part):
			if end.clamp(area.position, area.end).distance_to(end) <= StageDefScript.TELEPORTER_RADIUS:
				return true
		return false
	var box := PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])
	return not Geometry2D.intersect_polygons(_outline_of(part), box).is_empty()

## The box round a part, or round a marker's middle point.
static func _part_box(part: Dictionary) -> Rect2:
	if StageDefScript.is_pair(part["type"]):
		var ends: PackedVector2Array = StageDefScript.pair_ends(part)
		var ring := Vector2.ONE * StageDefScript.TELEPORTER_RADIUS
		return Rect2(ends[0] - ring, ring * 2.0).merge(Rect2(ends[1] - ring, ring * 2.0))
	return StageDefScript.outline_box(_outline_of(part))

func _item_box(kind: String, index: int) -> Rect2:
	if kind == "part":
		return _part_box(_parts()[index])
	return Rect2(_vec(_markers(kind)[index]), Vector2.ZERO)

## The lines drawn while the selection is dragged or nudged: one, as [from, to],
## for every edge or centre of it that is level with another item's.
func alignment_lines() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if _sel_kind == "" or not (_align_sec > 0.0 or bool(_drag.get("moved", false)) and _drag["mode"] in ["move", "group", "copy", "pair"]):
		return out
	var boxes: Array[Rect2] = []
	for item: Dictionary in selected_items():
		if item["kind"] == "part" and not _is_box(item["index"]):
			return out
		boxes.append(_item_box(item["kind"], item["index"]))
	var mine: Rect2 = _union(boxes)
	var others: Array[Rect2] = []
	for kind: String in ["part", "spawn", TOOL_WEAPON_SPAWN]:
		for i in (_parts() if kind == "part" else _markers(kind)).size():
			if _can_group(kind, i) and not _is_selected(kind, i):
				others.append(_item_box(kind, i))
	for other: Rect2 in others:
		for axis in 2:
			for pair: Array in [[mine.position, other.position], [mine.position, other.end], [mine.end, other.position],
					[mine.end, other.end], [mine.get_center(), other.get_center()]]:
				if absf((pair[0] as Vector2)[axis] - (pair[1] as Vector2)[axis]) > ALIGN_SLACK_PX:
					continue
				var from := Vector2.ZERO
				from[axis] = (pair[1] as Vector2)[axis]
				from[1 - axis] = minf(mine.position[1 - axis], other.position[1 - axis])
				var to: Vector2 = from
				to[1 - axis] = maxf(mine.end[1 - axis], other.end[1 - axis])
				var line := PackedVector2Array([from, to])
				if not out.has(line):
					out.append(line)
	return out

static func _short(v: Vector2) -> Vector2:
	return Vector2(snappedf(v.x, 0.001), snappedf(v.y, 0.001))

## A copy of `part` moved by `delta` and then turned `degrees` about `about`: a
## rigid move, its offsets (a path, a travel, a pair's exit) turning with it.
static func _moved(part: Dictionary, delta: Vector2, degrees: float, about: Vector2) -> Dictionary:
	var out: Dictionary = part.duplicate(true)
	var at: Vector2 = _vec(out["pos"]) + delta
	if degrees != 0.0:
		var turn: float = deg_to_rad(degrees)
		at = _short(about + (at - about).rotated(turn))
		var params: Dictionary = out.get("params", {})
		for key: String in ["exit", "travel"]:
			if params.has(key):
				params[key] = _arr(_short(_vec(params[key]).rotated(turn)))
		if params.has("points"):
			params["points"] = (params["points"] as Array).map(func(q: Array) -> Array: return _arr(_short(_vec(q).rotated(turn))))
		if _is_aimed(part):
			var aim: float = wrap_degrees(_aim_of(part) + degrees)
			params["direction"] = StageDefScript.level_aim(aim) if _is_level(part) else aim
		elif bool(StageDefScript.CATALOGUE[part["type"]]["rotatable"]):
			var rotation_now: float = wrap_degrees(snappedf(_degrees_of(part) + degrees, 0.001))
			if is_zero_approx(rotation_now):
				out.erase("rotation")
			else:
				out["rotation"] = rotation_now
	out["pos"] = _arr(at)
	return out

## The middle of `items`: the mean of their middles, which turning leaves put.
func _group_about(items: Array) -> Vector2:
	var sum := Vector2.ZERO
	for item: Dictionary in items:
		var i: int = item["index"]
		if item["kind"] != "part":
			sum += _vec(_markers(item["kind"])[i])
		elif StageDefScript.is_pair(_parts()[i]["type"]):
			sum += _vec(_parts()[i]["pos"]) + _vec(_parts()[i]["params"]["exit"]) * 0.5
		else:
			sum += _vec(_parts()[i]["pos"]) + StageDefScript.start_offset(_parts()[i])
	return sum / float(items.size())

## Puts the stage at `before` with `items` moved by `delta` and turned `degrees`
## about their middle. False (why shown, the stage left as it was) when any of
## them would then break a limit. No undo step of its own.
func _try_group(before: Dictionary, items: Array, delta: Vector2, degrees: float) -> bool:
	var was: Dictionary = _def
	_def = before.duplicate(true)
	if delta == Vector2.ZERO and degrees == 0.0:
		_clear_refusal()
		return true
	var about: Vector2 = _group_about(items)
	var followers: Dictionary = {}
	if _mirroring: # one of a pair of twins moves; the other then mirrors it
		var side: float = _side_of(_def[_list_of(items[0]["kind"])][items[0]["index"]])
		for list: String in LISTS:
			followers[list] = _followers(_def[list], _indices(items, list), side)
	var changed: Array[int] = []
	for item: Dictionary in items:
		var i: int = item["index"]
		if (followers.get(_list_of(item["kind"]), {}) as Dictionary).has(i):
			continue
		if item["kind"] != "part":
			var at: Vector2 = _vec(_markers(item["kind"])[i]) + delta
			if degrees != 0.0:
				at = _short(about + (at - about).rotated(deg_to_rad(degrees)))
			_markers(item["kind"])[i] = _arr(at)
		elif _is_box(i):
			_parts()[i] = _moved(_parts()[i], delta, degrees, about)
			changed.append(i)
		else: # the kill floor, alone, moves only up and down
			var pos: Vector2 = _vec(_parts()[i]["pos"])
			_parts()[i]["pos"] = _arr(Vector2(pos.x, clampf(pos.y + delta.y, -StageDefScript.BOUNDS_Y, StageDefScript.BOUNDS_Y)))
	var placed: Array = _parts().duplicate(true)
	for i in changed:
		_carry_patches(before, i)
	var why: String = ""
	for i in changed: # a platform held back for a patch that would leave the stage
		if PatchSnapScript.is_platform(_parts()[i]) and _parts()[i]["pos"] != placed[i]["pos"]:
			why = tr("STAGE_EDITOR_GROUP_OUT")
	if why == "":
		why = _group_fault(before, changed)
	if why != "":
		_def = was
		_refuse(why)
		return false
	_clear_refusal()
	_clear_too_steep()
	return true

## Why the stage as it now is, its parts `changed` (moved, turned or added)
## since `before`, may not be; "" when it may.
func _group_fault(before: Dictionary, changed: Array[int]) -> String:
	var parts: Array = _parts()
	var was: Array = before["parts"]
	if parts.size() > maxi(StageDefScript.MAX_PARTS, was.size()):
		return _trf("STAGE_EDITOR_TOO_MANY_PARTS", StageDefScript.MAX_PARTS)
	var cost: int = _cost_of(parts)
	var had: int = _cost_of(was)
	if cost > maxi(StageDefScript.MAX_CAPACITY, had):
		return _trf("STAGE_EDITOR_OVER_CAPACITY", [cost - had, maxi(StageDefScript.MAX_CAPACITY - had, 0)])
	if _corners_in(parts) > maxi(StageDefScript.MAX_STAGE_CORNERS, _corners_in(was)):
		return _trf("STAGE_EDITOR_SHAPE_STAGE_CORNERS", StageDefScript.MAX_STAGE_CORNERS)
	if _spawns().size() > StageDefScript.MAX_SPAWNS:
		return _trf("STAGE_EDITOR_TOO_MANY_SPAWNS", StageDefScript.MAX_SPAWNS)
	if _weapon_spawns().size() > StageDefScript.MAX_WEAPON_SPAWNS:
		return _trf("STAGE_EDITOR_TOO_MANY_WEAPON_SPAWNS", StageDefScript.MAX_WEAPON_SPAWNS)
	var crowded: String = StageDefScript.mode_fault(parts)
	if crowded != "" and crowded != StageDefScript.mode_fault(was):
		return _mode_fault_text(crowded)
	for point: Variant in _spawns() + _weapon_spawns():
		if _vec(point) != _clamp_point(_vec(point)):
			return tr("STAGE_EDITOR_GROUP_OUT")
	for i in changed:
		var part: Dictionary = parts[i]
		if bool((part.get("params", {}) as Dictionary).get("one_way", false)) and StageDefScript.one_way_too_steep(_degrees_of(part)):
			return _too_steep_text()
		if StageDefScript.mover_out_of_bounds(part):
			return tr("STAGE_EDITOR_SAW_OUT" if part["type"] == "Saw" else "STAGE_EDITOR_PATH_OUT")
		var params: Dictionary = part.get("params", {})
		if params.has("travel") and not bool(StageDefScript.check_param(StageDefScript.CATALOGUE[part["type"]]["params"]["travel"], params["travel"])["ok"]):
			return tr("STAGE_EDITOR_GROUP_TRAVEL") # turned past what the setting allows
		if StageDefScript.part_problem(part) != "" and (i >= was.size() or StageDefScript.part_problem(was[i]) == ""):
			return tr("STAGE_EDITOR_GROUP_OUT")
	var wind: String = StageDefScript.wind_fault(parts)
	if wind != "" and wind != StageDefScript.wind_fault(was):
		return _wind_fault_text(wind)
	if StageDefScript.pair_count(parts) > maxi(StageDefScript.MAX_TELEPORTER_PAIRS, StageDefScript.pair_count(was)):
		return _pair_fault_text("count")
	for i in changed:
		if not StageDefScript.is_pair(parts[i]["type"]):
			continue
		var ends: PackedVector2Array = StageDefScript.pair_ends(parts[i])
		for k in 2:
			var fault: String = StageDefScript.end_fault(parts, ends[k], _other_ends(i) + PackedVector2Array([ends[1 - k]]))
			if fault != "":
				return _pair_fault_text(fault)
	if StageDefScript.pair_fault(was).is_empty() and not StageDefScript.pair_fault(parts).is_empty():
		return _pair_fault_text(StageDefScript.pair_fault(parts)["fault"]) # terrain on to an end
	return ""

## Moves the whole selection by `delta`, one undo step. False when nothing is
## selected or the move is refused.
func move_selection(delta: Vector2) -> bool:
	if _sel_kind == "" or not delta.is_finite():
		return false
	_apply_pending_angle()
	_end_drag()
	var before: Dictionary = working_def()
	var done: bool = _try_group(before, selected_items(), delta, 0.0) and _push_undo(before)
	_refresh()
	return done

## An arrow key: moves the selection one grid step `way`, 1 px when `fine`. With
## `repeat` (the key held down) it joins the step the press made.
func nudge(way: Vector2, fine: bool = false, repeat: bool = false) -> bool:
	if _sel_kind == "":
		return false
	var delta: Vector2 = way * (1.0 if fine else GRID)
	var done: bool
	if repeat and _last_action == "nudge" and _drag.is_empty() and not _undo.is_empty():
		var prior: Dictionary = working_def()
		done = _try_group(prior, selected_items(), delta, 0.0) and not _mirror_refused(prior, _undo.back())
		if done:
			_untick_broken(prior)
			_dirty = true
		_refresh()
	else:
		done = move_selection(delta)
		if done:
			_last_action = "nudge"
	_align_sec = ALIGN_SHOW_SEC
	_refresh()
	return done

func _rotate_group(degrees: float) -> bool:
	if not is_finite(degrees):
		return false
	_end_drag()
	var before: Dictionary = working_def()
	var done: bool = _try_group(before, selected_items(), Vector2.ZERO, degrees) and _push_undo(before)
	_refresh()
	return done

func _delete_group() -> bool:
	var before: Dictionary = working_def()
	var items: Array[Dictionary] = selected_items()
	if _mirroring: # and each one's other side
		for item: Dictionary in selected_items():
			var list: String = _list_of(item["kind"])
			var other: int = StageMirrorScript.twin(before[list], item["index"], _indices(items, list))
			if other >= 0 and _can_group(item["kind"], other):
				items.append({"kind": item["kind"], "index": other})
	_path_for = -1
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["index"] > b["index"]) # last first
	for item: Dictionary in items:
		if item["kind"] == "part":
			_parts().remove_at(item["index"])
		else:
			_markers(item["kind"]).remove_at(item["index"])
	_record(before)
	_clear_selection()
	_refresh()
	return true

## The selection as {"parts", "spawns", "weapon_spawns"}, in stage order, and
## the "side" its primary item leads from (`_side_of()`); {} when there is
## nothing to copy. A platform brings the patches stuck to it.
func _clipping() -> Dictionary:
	var indices: Array[int] = _picked_parts()
	var out: Dictionary = {"parts": [], "spawns": [], "weapon_spawns": []}
	for i in indices:
		out["parts"].append((_parts()[i] as Dictionary).duplicate(true))
	for kind: String in ["spawn", TOOL_WEAPON_SPAWN]:
		for i in _markers(kind).size():
			if _is_selected(kind, i):
				out[kind + "s"].append((_markers(kind)[i] as Array).duplicate())
	if (out["parts"] + out["spawns"] + out["weapon_spawns"]).is_empty():
		return {}
	out["side"] = _side_of(_def[_list_of(_sel_kind)][_sel_index])
	return out

## The selected parts, with the patches stuck to the platforms among them, in
## stage order.
func _picked_parts() -> Array[int]:
	var indices: Array[int] = []
	for item: Dictionary in selected_items():
		if item["kind"] == "part" and _is_box(item["index"]):
			indices.append(item["index"])
	for i: int in indices.duplicate():
		if not PatchSnapScript.is_platform(_parts()[i]):
			continue
		for k in _parts().size():
			if not indices.has(k) and StageDefScript.is_patch(_parts()[k]["type"]) and _platform_under(_parts(), k) == i:
				indices.append(k)
	indices.sort()
	return indices

static func _clipping_centre(clip: Dictionary) -> Vector2:
	var boxes: Array[Rect2] = []
	for part: Dictionary in clip["parts"]:
		boxes.append(_part_box(part))
	for point: Array in clip["spawns"] + clip["weapon_spawns"]:
		boxes.append(Rect2(_vec(point), Vector2.ZERO))
	return _union(boxes).get_center()

## Appends `clip` moved by `delta` and selects it. False (why shown, nothing
## changed) when that breaks a limit. No undo step of its own. In mirror mode,
## of two twins in the clip one moves and the other's copy mirrors it.
func _add_clipping(clip: Dictionary, delta: Vector2) -> bool:
	var was: Dictionary = _def
	_def = was.duplicate(true)
	var changed: Array[int] = []
	var added: Array = []
	var followers: Dictionary = {}
	var copies: Dictionary = {} # per list, the index of each clip item's copy
	for list: String in LISTS:
		followers[list] = _followers(clip[list], range((clip[list] as Array).size()), clip["side"]) if _mirroring else {}
		copies[list] = {}
		for k in (clip[list] as Array).size():
			if (followers[list] as Dictionary).has(k):
				continue
			var what: Variant = clip[list][k]
			(_def[list] as Array).append(_moved(what, delta, 0.0, Vector2.ZERO) if list == "parts" else _arr(_vec(what) + delta))
			copies[list][k] = (_def[list] as Array).size() - 1
			added.append({"kind": list.trim_suffix("s"), "index": copies[list][k]})
			if list == "parts":
				changed.append(copies[list][k])
	var pending: Array = changed.duplicate()
	for i: int in changed: # a copied goal, base or flag takes a free team (#1410)
		_assign_team(i, pending)
		pending.erase(i)
	# Patches copied by themselves are laid on a platform, as when placed or
	# dragged; among other things they keep their places in the group.
	var patches_only: bool = (clip["spawns"] + clip["weapon_spawns"]).is_empty() \
			and (clip["parts"] as Array).all(func(part: Dictionary) -> bool: return StageDefScript.is_patch(part["type"]))
	for i: int in changed if patches_only else []:
		var part: Dictionary = _parts()[i]
		if StageDefScript.is_patch(part["type"]) and _platform_under(_parts(), i) < 0:
			var laid: Dictionary = _laid(part["type"], _vec(part["pos"]), _vec(part["size"]))
			if not laid.is_empty():
				_lay(i, laid)
	for list: String in LISTS:
		for k: int in followers[list]:
			var source: Variant = _def[list][copies[list][followers[list][k]]]
			var image: Variant = StageMirrorScript.item(source)
			if StageMirrorScript.same_footprint(source, image): # landed on the line
				continue
			(_def[list] as Array).append(image)
			added.append({"kind": list.trim_suffix("s"), "index": (_def[list] as Array).size() - 1})
			if list == "parts":
				changed.append((_def[list] as Array).size() - 1)
	var why: String = _group_fault(was, changed)
	if why == "":
		why = _mirror_trial(was)
	if why != "":
		_def = was
		_refuse(why)
		return false
	_clear_refusal()
	select_items(added)
	return true

## Adds `clip` a few grid steps off where it was copied from. A teleporter pair
## cannot be that close to its original, so a clip with one looks further.
func _add_beside(clip: Dictionary) -> bool:
	if _add_clipping(clip, COPY_OFFSET):
		return true
	if not (clip["parts"] as Array).any(func(part: Dictionary) -> bool: return StageDefScript.is_pair(part["type"])):
		return false
	var why: String = _refusal
	var reach: float = StageDefScript.TELEPORTER_MIN_GAP
	while reach <= COPY_REACH_PX:
		for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			if _add_clipping(clip, way * reach):
				return true
		reach += GRID * 8.0
	_refuse(why)
	return false

## Copies the selection (Ctrl+C). The stage does not change.
func copy_selected() -> bool:
	var clip: Dictionary = _clipping()
	if clip.is_empty():
		return false
	_clipboard = clip
	return true

## Pastes what was copied, its middle at world point `at` (kept on the grid), or
## with none a few grid steps off the original; one undo step. False when there
## is nothing copied or the whole paste is refused.
func paste(at: Variant = null) -> bool:
	if _clipboard.is_empty() or _drag.get("mode") in ["draw", "freehand"]:
		return false
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	var before: Dictionary = working_def()
	var done: bool = _add_beside(_clipboard) if at == null \
			else _add_clipping(_clipboard, snap((at as Vector2) - _clipping_centre(_clipboard)))
	if done:
		_message = ""
		done = _push_undo(before)
	_refresh()
	return done

## Where Ctrl+V pastes: the pointer, while it is over the canvas.
func _paste_point() -> Variant:
	return _hover if _hover_valid and get_viewport().gui_get_hovered_control() == null else null

## Copies the selection beside itself as one undo step (Ctrl+D), leaving the
## clipboard alone. A teleporter pair alone goes to the nearest free place.
func duplicate_selected() -> bool:
	# A part being dragged out or a stroke is not thrown away for a copy.
	if _drag.get("mode") in ["draw", "freehand"]:
		return false
	_apply_pending_angle()
	_end_drag()
	if _selected_pair() >= 0:
		return _duplicate_pair()
	var clip: Dictionary = _clipping()
	if clip.is_empty():
		return false
	_path_for = -1
	var before: Dictionary = working_def()
	var done: bool = _add_beside(clip)
	if done:
		_message = ""
		done = _push_undo(before)
	_refresh()
	return done

## Alt-drag: the selection as the press found it, and a copy of it under the
## pointer, or where it last could be.
func _drag_copy(p: Vector2, shift: bool) -> void:
	var current: Dictionary = _def
	var picked: Array[Dictionary] = selected_items()
	_def = (_drag["before"] as Dictionary).duplicate(true)
	select_items(_drag["items"])
	var press: Vector2 = _drag["press"]
	var delta: Vector2 = snap(p - press, shift)
	if press.distance_to(p) * _zoom < CLICK_PX or delta == Vector2.ZERO:
		_clear_refusal()
		return
	var clip: Dictionary = _clipping()
	if clip.is_empty() or not _add_clipping(clip, delta):
		_def = current
		select_items(picked)

## Draws the selected parts over the others (]) or under them ([), one undo step.
func bring_to_front() -> bool:
	return _reorder(true)

func send_to_back() -> bool:
	return _reorder(false)

func _reorder(front: bool) -> bool:
	if _preview: # the edit would not show on a running mover
		set_preview(false)
	_apply_pending_angle()
	_end_drag()
	var moved: Array[int] = []
	var rest: Array[int] = []
	for i in _parts().size():
		(moved if _is_box(i) and _is_selected("part", i) else rest).append(i)
	if moved.is_empty():
		return false
	var order: Array[int] = []
	order.append_array(rest if front else moved)
	order.append_array(moved if front else rest)
	var parts: Array = []
	for i in order:
		parts.append(_parts()[i])
	if parts == _parts():
		return false
	var before: Dictionary = working_def()
	var items: Array[Dictionary] = selected_items()
	for item: Dictionary in items:
		if item["kind"] == "part":
			item["index"] = order.find(item["index"])
	_def["parts"] = parts
	_mark(before, StepKind.REORDER)
	_record(before) # no patch follows a change of order
	select_items(items)
	return true

# --- Mirroring (#1408) ------------------------------------------------------------

func is_mirroring() -> bool:
	return _mirroring

## Switches mirror mode. The stage does not change.
func set_mirror(on: bool) -> void:
	_apply_pending_angle()
	_end_drag()
	_mirroring = on
	_refresh()

## In mirror mode, copies what was edited or added since `before` to the other
## side of x = 0, and gives what was edited and had no other side one. Returns
## why that side may not be, "" when it may; the stage is then part changed, for
## the caller to put back.
##
## Given `gone` (an edit being made, not a drag in progress), what would be left
## stacked on another item is taken out, and noted there for `_drop_selected()`.
##
## Nothing here has a name, so an edited item's twin is found by where it was:
## the item of `before` that is its mirror.
func _mirror(before: Dictionary, gone: Variant = null) -> String:
	if not _mirroring or before == _def:
		return ""
	var made: bool = false
	var twinned: Array[int] = []
	var stacked: Dictionary = {} # per list, {index: the index it is stacked on}
	for list: String in LISTS:
		var was: Array = before.get(list, [])
		var now: Array = _def.get(list, [])
		var on: Dictionary = {}
		stacked[list] = on
		var edited: Array[int] = []
		for i in mini(was.size(), now.size()):
			if now[i] != was[i] and not (list == "parts" and was[i]["type"] == StageDefScript.KILL_FLOOR):
				edited.append(i)
		var claimed: Array[int] = edited.duplicate() # both sides edited: left as they are
		var lone: Array[int] = []
		for i in edited:
			var j: int = StageMirrorScript.twin(was, i, claimed)
			if j < 0:
				if StageMirrorScript.twin(was, i, []) < 0:
					lone.append(i)
				continue
			claimed.append(j)
			now[j] = StageMirrorScript.item(now[i])
			made = true
			if list == "parts":
				twinned.append(j)
			if StageMirrorScript.same_footprint(now[i], now[j]): # on the line: one is enough
				on[j] = i
		var end: int = now.size()
		for i in range(was.size(), end):
			var first: int = StageMirrorScript.find(now, now[i])
			if first < i:
				on[i] = first
				made = true
			else:
				lone.append(i)
		for i in lone:
			if StageMirrorScript.stage_wide(now[i]):
				continue
			var image: Variant = StageMirrorScript.item(now[i])
			if not StageMirrorScript.same_footprint(now[i], image) and StageMirrorScript.find(now, image) < 0:
				# An edited goal, base or flag: the other team's is its other
				# side, wherever it stood (#1410). Both edited: left as they are.
				var other: int = _other_team(now, image) if list == "parts" and i < was.size() else -1
				if other >= 0:
					if not edited.has(other):
						now[other] = image
						twinned.append(other)
						made = true
					continue
				now.append(image)
				made = true
	if not made:
		return ""
	# Patches on a moved twin platform go with it; those just mirrored stay so.
	var mirrored: Array = _parts().duplicate(true)
	for j in twinned:
		_carry_patches(before, j)
	for j in twinned:
		_parts()[j] = mirrored[j]
	if gone != null:
		for list: String in LISTS:
			var out: Array = (stacked[list] as Dictionary).keys()
			out.sort()
			out.reverse() # last first
			for i: int in out:
				(_def[list] as Array).remove_at(i)
		(gone as Dictionary).merge(stacked)
	var changed: Array[int] = []
	for i in _parts().size():
		if not (before["parts"] as Array).has(_parts()[i]):
			changed.append(i)
	return _group_fault(before, changed)

## Keeps the selection on its items once those in `gone` (`_mirror()`) are out:
## one taken out hands over to the item it was stacked on.
func _drop_selected(gone: Dictionary) -> void:
	var items: Array[Dictionary] = selected_items()
	var kept: Array[Dictionary] = []
	for item: Dictionary in items:
		var on: Dictionary = gone.get(_list_of(item["kind"]), {})
		var k: int = item["index"]
		while on.has(k):
			k = on[k]
		var found: Dictionary = {"kind": item["kind"], "index": k - on.keys().filter(func(i: int) -> bool: return i < k).size()}
		if not kept.has(found):
			kept.append(found)
	if not (gone.get("parts", {}) as Dictionary).is_empty():
		_path_for = -1
	if kept != items:
		_sel_index = kept[0]["index"]
		_extra = kept.slice(1)

## Where the item `what`, just added at `i` of `list`, is now: mirror mode takes
## it out again when it repeats another.
func _placed_at(list: Array, i: int, what: Variant) -> int:
	return i if i < list.size() and list[i] == what else StageMirrorScript.find(list, what)

## Whether `_mirror()` would be refused, the stage left as it is.
func _mirror_trial(before: Dictionary) -> String:
	var plain: Dictionary = working_def()
	var why: String = _mirror(before, {})
	_def = plain
	return why

## `_mirror()`, taking the whole edit back to `before` when it is refused. `step`
## is the undo entry the edit belongs to.
func _mirror_refused(before: Dictionary, step: Dictionary = before) -> bool:
	var gone: Dictionary = {}
	var why: String = _mirror(before, gone)
	if why == "":
		_drop_selected(gone)
		if gone.values().any(func(on: Dictionary) -> bool: return not on.is_empty()):
			_mark(step, StepKind.REWRITE) # two merged: places shift
		return false
	_def = before.duplicate(true)
	_fix_selection()
	_refuse(why)
	return true

## Mirrors the selection in place, about the upright line through its middle.
## One undo step; false when nothing changes or a limit refuses it.
func flip_selection() -> bool:
	if _preview: # the edit would not show on a running mover
		set_preview(false)
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	if _sel_kind == "":
		return false
	var parts: Array[int] = _picked_parts()
	var markers: Array[Dictionary] = selected_items().filter(func(item: Dictionary) -> bool: return item["kind"] != "part")
	var boxes: Array[Rect2] = []
	for i in parts:
		boxes.append(_part_box(_parts()[i]))
	for item: Dictionary in markers:
		boxes.append(_item_box(item["kind"], item["index"]))
	if boxes.is_empty():
		return false
	var box: Rect2 = _union(boxes)
	var axis: float = snappedf(box.position.x + box.end.x, 0.001) * 0.5
	var before: Dictionary = working_def()
	for i in parts:
		_parts()[i] = StageMirrorScript.part(_parts()[i], axis)
	for item: Dictionary in markers:
		var list: Array = _markers(item["kind"])
		list[item["index"]] = StageMirrorScript.item(list[item["index"]], axis)
	# Items that only changed places leave the stage as it was.
	if LISTS.all(func(list: String) -> bool: return _same_items(_def[list], before[list])):
		_def = before
		return false
	var why: String = _group_fault(before, parts)
	if why != "":
		_def = before
		_refuse(why)
		_refresh()
		return false
	_clear_refusal()
	var done: bool = _record_mirrored(before)
	_refresh()
	return done

## Replaces what is right of x = 0 with the mirror of what is left of it; what
## is centred on the line, the kill floor and a stage-wide part stay. One undo step; false when
## the halves match already or a limit refuses it.
func copy_left_to_right() -> bool:
	if _preview: # the edit would not show on a running mover
		set_preview(false)
	_apply_pending_angle()
	_end_drag()
	_path_for = -1
	var before: Dictionary = working_def()
	var matched: bool = true
	var changed: Array[int] = []
	for list: String in LISTS:
		var kept: Array = []
		var copies: Array = []
		for what: Variant in _def[list]:
			var stays: bool = StageMirrorScript.stage_wide(what) \
					or (list == "parts" and what["type"] == StageDefScript.KILL_FLOOR)
			var x: float = 0.0 if stays else _x_of(what)
			if x > LINE_SLACK:
				continue
			kept.append(what)
			if x < -LINE_SLACK:
				copies.append(StageMirrorScript.item(what))
		if list == "parts":
			changed.assign(range(kept.size(), kept.size() + copies.size()))
		kept.append_array(copies)
		matched = matched and _same_items(kept, _def[list])
		_def[list] = kept
	if matched:
		_def = before
		return false
	var why: String = _group_fault(before, changed)
	if why != "":
		_def = before
		_refuse(why)
		_refresh()
		return false
	_clear_refusal()
	_clear_selection()
	_mark(before, StepKind.REWRITE)
	_record(before)
	_refresh()
	return true

## The part of `image`'s type and team in `parts`, or -1; -1 for a teamless one.
func _other_team(parts: Array, image: Dictionary) -> int:
	if not _has_team(image):
		return -1
	for k in parts.size():
		if parts[k]["type"] == image["type"] and StageDefScript.setting(parts[k], "team") == StageDefScript.setting(image, "team"):
			return k
	return -1

## Whether two lists hold the same things, in whatever order.
static func _same_items(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	var left: Array = b.duplicate()
	for what: Variant in a:
		var found: int = -1
		for k in left.size():
			if found < 0 and StageMirrorScript.same(what, left[k]):
				found = k
		if found < 0:
			return false
		left.remove_at(found)
	return true

## Every shortcut, one a line.
func show_keys() -> void:
	var column: VBoxContainer = _open_popup("Keys", 1240.0)
	column.add_child(ScreenKitScript.themed_label(tr("STAGE_EDITOR_KEYS"), 28, UiThemeScript.INK_HEADING_LABEL, HORIZONTAL_ALIGNMENT_CENTER, "Heading"))
	var grid := GridContainer.new()
	grid.name = "Shortcuts"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	column.add_child(grid)
	for line: String in (tr("STAGE_EDITOR_HELP") + " · " + tr("STAGE_EDITOR_KEYS_MORE")).split(" · "):
		var label: Label = ScreenKitScript.themed_label(line, TEXT_PX, UiThemeScript.INK_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "", TextServer.AUTOWRAP_WORD_SMART)
		label.custom_minimum_size.x = 590.0
		grid.add_child(label)
	var close: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_CLOSE"), UiThemeScript.YELLOW_BUTTON, "Close", true)
	close.pressed.connect(close_popup)
	column.add_child(close)

# --- File actions ---------------------------------------------------------------

## Saves to the store (`CustomStages.save()`), the result as it gives it; on a
## refusal its reason is shown.
func save_stage(overwrite: bool = false) -> Dictionary:
	_apply_pending_angle()
	# Saving the stage that is open over its own file needs no asking (#1047 review).
	var own: bool = _key != "" and CustomStagesScript.file_key(String(_def.get("name", ""))).to_lower() == _key.to_lower()
	var res: Dictionary = CustomStagesScript.save(_def, builtin_names(), overwrite or own)
	if bool(res.get("exists", false)):
		show_confirm(_trf("STAGE_EDITOR_REPLACE_CONFIRM", res["key"]), save_stage.bind(true))
		return res
	if bool(res["ok"]):
		_key = res["key"]
		_dirty = false
		_message = _trf("STAGE_EDITOR_SAVED", _key)
	else:
		_message = _trf("STAGE_EDITOR_NOT_SAVED", res["reason"])
	if not _pair_first.is_empty(): # its first end still waits (#1407)
		_refuse(_message + "\n" + tr("STAGE_EDITOR_PAIR_SECOND"))
	_refresh()
	return res

## Opens the saved stage `key` at once (`request_open()` asks first when there
## are unsaved changes).
func open_key(key: String) -> Dictionary:
	var res: Dictionary = CustomStagesScript.load_stage(key)
	if bool(res["ok"]):
		close_popup()
		_load_def(res["def"], key)
		frame_stage()
		_message = _trf("STAGE_EDITOR_OPENED", key)
	else:
		_message = _trf("STAGE_EDITOR_NOT_OPENED", res["reason"])
	_refresh()
	return res

## Imports the file at `path` into the store and opens it.
func import_path(path: String, overwrite: bool = false) -> Dictionary:
	var res: Dictionary = CustomStagesScript.import_file(path, builtin_names(), overwrite)
	if bool(res.get("exists", false)):
		show_confirm(_trf("STAGE_EDITOR_REPLACE_CONFIRM", res["key"]), import_path.bind(path, true))
		return res
	if bool(res["ok"]):
		open_key(res["key"])
		_message = _trf("STAGE_EDITOR_IMPORTED", res["key"])
	else:
		_message = _trf("STAGE_EDITOR_NOT_IMPORTED", res["reason"])
	_refresh()
	return res

## Exports the working definition to the file at `path`.
func export_path(path: String) -> Dictionary:
	_apply_pending_angle()
	var res: Dictionary = CustomStagesScript.export_file(_def, path)
	if bool(res["ok"]):
		_message = _trf("STAGE_EDITOR_EXPORTED", path)
	else:
		_message = _trf("STAGE_EDITOR_NOT_EXPORTED", res["reason"])
	_refresh()
	return res

## Test-plays the working definition, saved or not. "" when the game is
## starting, else why not (shown).
func test_play() -> String:
	_apply_pending_angle()
	_end_drag() # drops a freehand stroke; drawn corners are carried over
	_preview = false
	var reason: String = StageTestPlayScript.start(get_tree(), working_def(), editor_state(), test_mode())
	if reason != "":
		_message = _trf("STAGE_EDITOR_CANT_TEST", reason)
		_refresh()
	return reason

## New, asking first when there are unsaved changes.
func request_new() -> void:
	_guard_unsaved(new_stage)

## Opens the saved stage `key`, asking first when there are unsaved changes.
func request_open(key: String) -> void:
	_guard_unsaved(func() -> void: open_key(key))

## Back to the title screen, asking first when there are unsaved changes.
func request_back() -> void:
	_guard_unsaved(func() -> void: StageTestPlayScript.back_to_title(get_tree()))

func _guard_unsaved(action: Callable) -> void:
	_apply_pending_angle()
	if _dirty or _draft.size() >= 2: # or corners drawn and not yet closed
		show_confirm(tr("STAGE_EDITOR_DISCARD"), action)
	else:
		close_popup()
		action.call()

# --- Test-play hand-off -----------------------------------------------------------

## Everything needed to come back exactly as left after a test round.
func editor_state() -> Dictionary:
	return {"def": working_def(), "key": _key, "dirty": _dirty, "tool": _tool, "part": _picked,
		"view_center": _view_center, "zoom": _zoom, "selection": selection(), "extra": _extra.duplicate(true),
		"undo": _undo.duplicate(true), "redo": _redo.duplicate(true), "draft": _draft.duplicate(),
		# By place in the stack: the copies are not the entries `_marks` knows.
		"undo_kinds": _undo.map(_kind_of), "redo_kinds": _redo.map(_kind_of),
		"pair_first": _pair_first.duplicate(), "clipboard": _clipboard.duplicate(true), "mirror": _mirroring,
		"test_mode": _test_mode}

## Takes back what `editor_state()` gave.
func restore(state: Dictionary) -> void:
	_load_def(state.get("def", new_stage_def()), String(state.get("key", "")))
	_dirty = bool(state.get("dirty", false))
	var tool_name: String = String(state.get("tool", TOOL_SELECT))
	if tool_name == TOOL_PART or tool_name == TOOL_PLATFORM:
		pick_part(String(state.get("part", "Platform")))
	else:
		set_tool(tool_name)
	_clipboard = state.get("clipboard", {})
	_mirroring = bool(state.get("mirror", false))
	_test_mode = String(state.get("test_mode", ""))
	_draft = state.get("draft", PackedVector2Array())
	_pair_first = state.get("pair_first", PackedVector2Array())
	if not _pair_first.is_empty():
		_refuse(tr("STAGE_EDITOR_PAIR_SECOND"))
	for step: Variant in state.get("undo", []):
		_undo.append(step as Dictionary)
	for step: Variant in state.get("redo", []):
		_redo.append(step as Dictionary)
	var undo_kinds: Array = state.get("undo_kinds", [])
	for i in mini(_undo.size(), undo_kinds.size()):
		_mark(_undo[i], undo_kinds[i])
	var redo_kinds: Array = state.get("redo_kinds", [])
	for i in mini(_redo.size(), redo_kinds.size()):
		_mark(_redo[i], redo_kinds[i])
	var sel: Dictionary = state.get("selection", {})
	if not sel.is_empty():
		_sel_kind = String(sel.get("kind", ""))
		_sel_index = int(sel.get("index", -1))
		_extra.assign(state.get("extra", []))
		_fix_selection()
	set_view(state.get("view_center", Vector2.ZERO), float(state.get("zoom", 0.5)))
	_refresh()

# --- View -----------------------------------------------------------------------

## The part of the screen the canvas is centred in (left of the side panel,
## above the palette).
func _canvas_size() -> Vector2:
	var vp: Vector2 = get_viewport_rect().size
	return Vector2(maxf(vp.x - PANEL_WIDTH_PX, 1.0), maxf(vp.y - PALETTE_HEIGHT_PX, 1.0))

func _apply_view() -> void:
	if _world == null:
		return
	_world.scale = Vector2(_zoom, _zoom)
	_world.position = _canvas_size() * 0.5 - _view_center * _zoom
	_world.queue_redraw()
	_canvas.queue_redraw()

## A screen (viewport) point in world px.
func screen_to_world(p: Vector2) -> Vector2:
	return (p - (_canvas_size() * 0.5 - _view_center * _zoom)) / _zoom

## Zooms by `factor` keeping the world point under screen point `at` still.
func zoom_at(at: Vector2, factor: float) -> void:
	var before: Vector2 = screen_to_world(at)
	_zoom = clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	_view_center += before - screen_to_world(at)
	_apply_view()

## Frames the whole stage (Home): its parts, spawns, weapon spawns and kill floor.
func frame_stage() -> void:
	var box := Rect2()
	var first: bool = true
	var points: Array[Vector2] = []
	for part: Dictionary in _parts():
		if part.get("type") == StageDefScript.KILL_FLOOR:
			points.append(_vec(part["pos"]))
		elif StageDefScript.is_pair(part.get("type")):
			points.append_array(Array(StageDefScript.pair_ends(part)))
		elif StageDefScript.wind_kind(part.get("type")) == "fan": # its column and travel (#1403)
			points.append(_vec(part["pos"]))
			for area: PackedVector2Array in StageDefScript.wind_areas(part) + StageDefScript.wind_swept(part):
				points.append_array(area)
		elif StageDefScript.wind_kind(part.get("type")) == "gust": # it blows everywhere
			points.append(_vec(part["pos"]))
		elif StageDefScript.mover_reach(part).has_area(): # all it covers (#1404, a saw #1406)
			var reach: Rect2 = StageDefScript.mover_reach(part)
			points.append_array([reach.position, reach.end])
		else: # a flag, ball or hill spot has no outline (#1410): its box
			points.append_array(_outline_of(part))
	for s: Variant in _spawns() + _weapon_spawns():
		points.append(_vec(s))
	if _def.has("size"): # a Large screen outline, and its label clear of the toolbars
		points.append_array([-stage_view_size() * 0.5 - Vector2(0, 260), stage_view_size() * 0.5])
	for p: Vector2 in points:
		if first:
			box = Rect2(p, Vector2.ZERO)
			first = false
		else:
			box = box.expand(p)
	box = box.grow(80.0)
	var area: Vector2 = _canvas_size() * 0.9
	_zoom = clampf(minf(area.x / maxf(box.size.x, 1.0), area.y / maxf(box.size.y, 1.0)), ZOOM_MIN, 1.0)
	_view_center = box.get_center()
	_apply_view()

func _keyboard_pan(delta: float) -> void:
	_s_held_sec = _s_held_sec + delta if Input.is_physical_key_pressed(KEY_S) else 0.0
	# A focused field takes the arrow keys itself.
	if _overlay != null or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META) or get_viewport().gui_get_focus_owner() != null:
		return
	var dir := Vector2.ZERO
	var arrows: bool = _sel_kind == "" # with a selection the arrows move it (#1408)
	if Input.is_physical_key_pressed(KEY_A) or arrows and Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or arrows and Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or arrows and Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if arrows and Input.is_physical_key_pressed(KEY_DOWN) or _s_held_sec >= S_PAN_DELAY_SEC:
		dir.y += 1.0
	if dir != Vector2.ZERO:
		_view_center += dir.normalized() * PAN_SPEED_PX * delta / _zoom

# --- Input ----------------------------------------------------------------------

## A drag or pan in progress takes the mouse ahead of the GUI, so letting go
## over the side panel still ends it.
func _input(event: InputEvent) -> void:
	if _drag.is_empty() and not _panning:
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse_motion(motion)
		get_viewport().set_input_as_handled()
		return
	var click := event as InputEventMouseButton
	if click != null and not click.pressed:
		if click.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = false
		elif click.button_index == MOUSE_BUTTON_LEFT:
			world_release(screen_to_world(click.position), click.shift_pressed)
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null:
		if key.pressed and (not key.echo or ARROWS.has(key.keycode)) and _key_pressed(key):
			get_viewport().set_input_as_handled()
		return
	if _overlay != null:
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse_motion(motion)
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	match click.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			zoom_at(click.position, ZOOM_STEP)
		MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(click.position, 1.0 / ZOOM_STEP)
		MOUSE_BUTTON_MIDDLE:
			_panning = true
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			get_viewport().gui_release_focus()
			world_press(screen_to_world(click.position), click.button_index, click.shift_pressed, click.alt_pressed)
		_:
			return
	get_viewport().set_input_as_handled()

func _mouse_motion(motion: InputEventMouseMotion) -> void:
	if _panning:
		_view_center -= motion.relative / _zoom
		_apply_view()
		return
	world_drag(screen_to_world(motion.position), motion.shift_pressed)

## The editor's keys. True when the key was the editor's. Esc closes a popup,
## else drops what a drawing tool is drawing (or, with nothing drawn, its
## selection); it never reaches the settings menu: no accidental exit.
func _key_pressed(key: InputEventKey) -> bool:
	if key.keycode == KEY_ESCAPE:
		if _overlay != null:
			close_popup()
		elif _file_dialog != null and _file_dialog.visible:
			_file_dialog.hide()
		elif _preview:
			set_preview(false)
		elif is_drawing_path():
			set_path_drawing(false)
		elif not cancel_draft() and SHAPE_TOOLS.has(_tool):
			_end_drag()
			_clear_selection()
			_refresh()
		return true
	if _overlay != null:
		return false
	if _angle_edit != null and _angle_edit.has_focus():
		return true # typing an angle: no editor key reaches the canvas
	if key.ctrl_pressed or key.meta_pressed: # Ctrl everywhere, and Cmd on macOS too (#1047 review)
		match key.keycode:
			KEY_Z:
				if key.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y:
				redo()
			KEY_S:
				save_stage()
			KEY_D:
				duplicate_selected()
			KEY_C:
				copy_selected()
			KEY_V:
				if _preview:
					set_preview(false)
				paste(_paste_point())
			_:
				return false
		return true
	# Delete and the turn keys would act on the parts where they rest, not where
	# the preview shows them: they only end it.
	if _preview and (key.physical_keycode in [KEY_Q, KEY_E] or key.keycode in [KEY_DELETE, KEY_BACKSPACE]):
		set_preview(false)
		return true
	if ARROWS.has(key.keycode) and _sel_kind != "":
		if _preview:
			set_preview(false)
		else:
			nudge(ARROWS[key.keycode], key.shift_pressed, key.echo)
		return true
	for code: Key in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]: # by place, or by label
		if key.physical_keycode == code or key.keycode == code:
			_reorder(code == KEY_BRACKETRIGHT)
			return true
	# The turn keys go by place, as panning does: AZERTY labels pan-left Q.
	match key.physical_keycode:
		KEY_Q:
			rotate_selected(-TURN_STEP)
			return true
		KEY_E:
			rotate_selected(TURN_STEP)
			return true
	match key.keycode:
		KEY_V:
			set_tool(TOOL_SELECT)
		KEY_P:
			set_tool(TOOL_PLATFORM)
		KEY_S:
			# While drawing, S only pans: picking Spawn would drop the outline or path.
			if _draft.is_empty() and _pair_first.is_empty() and _drag.get("mode") != "freehand" and not is_drawing_path():
				set_tool(TOOL_SPAWN)
		KEY_G:
			set_tool(TOOL_POLYGON)
		KEY_F:
			set_tool(TOOL_FREEHAND)
		KEY_ENTER, KEY_KP_ENTER:
			if is_drawing_path():
				set_path_drawing(false)
			elif _draft.is_empty():
				return false
			else:
				close_polygon()
		KEY_O:
			toggle_one_way()
		KEY_HOME:
			frame_stage()
		KEY_X:
			set_mirror(not _mirroring)
		KEY_DELETE, KEY_BACKSPACE:
			# The hovered item only while the mouse is over the canvas, not the side panel.
			var over_canvas: bool = get_viewport().gui_get_hovered_control() == null
			if remove_draft_point() or _remove_drawn_path_point():
				pass # while drawing a polygon or path, its last corner or point
			elif over_canvas and _hover_valid and path_point_at(_hover) >= 0:
				delete_path_point(path_point_at(_hover))
			elif over_canvas and _hover_valid and _extra.is_empty() and not item_at(_hover).is_empty():
				delete_at(_hover)
			else:
				delete_selected()
		_:
			return false
	return true

# --- Drawing --------------------------------------------------------------------

## The world rect the canvas shows.
func _visible_world_rect() -> Rect2:
	var vp: Vector2 = get_viewport_rect().size
	var a: Vector2 = screen_to_world(Vector2.ZERO)
	return Rect2(a, vp / _zoom)

## The flat canvas, under the parts. With a chosen backdrop it covers only what
## lies outside its sky, where drifting clouds and ridge ends would show.
func _draw_canvas() -> void:
	var seen: Rect2 = _visible_world_rect()
	if _backdrop == null:
		_canvas.draw_rect(seen, CANVAS_COLOR)
		return
	var half: Vector2 = (StageBackgroundScript.VIEW_SIZE * 0.5 + Vector2.ONE * StageBackgroundScript.MARGIN) * _backdrop.scale.x
	var left: float = minf(seen.position.x, -half.x)
	var right: float = maxf(seen.end.x, half.x)
	var top: float = minf(seen.position.y, -half.y)
	var bottom: float = maxf(seen.end.y, half.y)
	for side: Rect2 in [Rect2(left, top, right - left, -half.y - top), Rect2(left, half.y, right - left, bottom - half.y),
			Rect2(left, -half.y, -half.x - left, half.y * 2.0), Rect2(half.x, -half.y, right - half.x, half.y * 2.0)]:
		if side.has_area():
			_canvas.draw_rect(side, CANVAS_COLOR)

func _draw_world() -> void:
	var view_rect: Rect2 = _visible_world_rect()
	var bounds := Rect2(-StageDefScript.BOUNDS_X, -StageDefScript.BOUNDS_Y, StageDefScript.BOUNDS_X * 2.0, StageDefScript.BOUNDS_Y * 2.0)
	_draw_grid(view_rect.intersection(bounds))
	_world.draw_rect(bounds, BOUNDS_COLOR, false, 2.0 / _zoom)
	var screen := Rect2(-stage_view_size() * 0.5, stage_view_size())
	_world.draw_rect(screen, Color(UiThemeScript.SKY, 0.8), false, 2.0 / _zoom)
	var label: String = tr("STAGE_EDITOR_SCREEN_LABEL") if not _def.has("size") else \
			tr("STAGE_EDITOR_LARGE_SCREEN_LABEL") % [int(screen.size.x), int(screen.size.y), large_min_players()]
	_draw_text(screen.position + Vector2(6, -8) / _zoom, label, 16, UiThemeScript.SKY)
	if _mirroring: # the centre line
		_world.draw_dashed_line(Vector2(0, -StageDefScript.BOUNDS_Y), Vector2(0, StageDefScript.BOUNDS_Y), MIRROR_COLOR, 2.0 / _zoom, 14.0 / _zoom)
	var hovered: Dictionary = item_at(_hover) if _hover_valid and _drag.is_empty() and _draft.is_empty() \
			and _pair_first.is_empty() and not _preview else {}
	var parts: Array = _parts()
	for i in parts.size():
		if _is_box(i) and StageDefScript.is_wind(parts[i]["type"]):
			_draw_wind(i, hovered)
	for i in parts.size():
		if _is_box(i) and StageDefScript.mover_kind(parts[i]["type"]) != "":
			_draw_motion(i)
		elif _is_box(i) and StageDefScript.hazard_kind(parts[i]["type"]) != "":
			_draw_reach(i)
	for i in parts.size():
		if not _is_box(i) or StageDefScript.is_mode_object(parts[i]["type"]):
			continue
		if StageDefScript.is_pair(parts[i]["type"]):
			_draw_pair(i, hovered)
		elif not StageDefScript.is_wind(parts[i]["type"]):
			_draw_part(i, hovered)
		elif StageDefScript.wind_kind(parts[i]["type"]) != "tunnel": # solid, in list order as the round builds it
			_draw_wind_marker(i, hovered)
	var hills: int = 0
	for i in parts.size(): # over the ground they may lie on (#1410)
		if StageDefScript.is_mode_object(parts[i]["type"]):
			hills += 1 if parts[i]["type"] == "HillSpot" else 0
			_draw_mode_object(i, hovered, hills)
	var kill: int = _kill_floor_index()
	if kill >= 0:
		_draw_kill_floor(kill, hovered)
	_draw_weapon_spawns(hovered)
	var spawns: Array = _spawns()
	for i in spawns.size():
		_draw_spawn(i, hovered)
	for i in parts.size():
		if crush_warning(i) != "" and not StageDefScript.is_pair(parts[i]["type"]): # `_draw_pair()` marks its ends
			var geometry: Dictionary = drawn_part(i)
			_draw_bang((geometry["corners"] as PackedVector2Array)[1])
		elif mode_warning(i) != "":
			_draw_bang(_vec(parts[i]["pos"]) + Vector2(24.0, -24.0))
	_draw_handles() # on top, as they are picked first
	for line: PackedVector2Array in alignment_lines():
		_world.draw_line(line[0], line[1], ALIGN_COLOR, 1.5 / _zoom)
	if _drag.get("mode") == "box":
		var box: Rect2 = Rect2(_drag["press"], (_drag["to"] as Vector2) - (_drag["press"] as Vector2)).abs()
		_world.draw_rect(box, Color(SELECT_COLOR, 0.12))
		_world.draw_rect(box, SELECT_COLOR, false, 1.5 / _zoom)
	_draw_ghost()
	_draw_draft()

## The polygon being clicked, with a line on to the cursor and a ring on the
## first corner once a click there would close it; or the freehand stroke.
func _draw_draft() -> void:
	if not _pair_first.is_empty(): # the end already placed
		var number: int = StageDefScript.pair_count(_parts()) + 1
		_draw_end(_pair_first[0], number, StageDefScript.pair_color(number))
	if _stroke.size() > 1:
		_world.draw_polyline(_stroke, SELECT_COLOR, 3.0 / _zoom)
	if _draft.is_empty():
		return
	var line: PackedVector2Array = _draft.duplicate()
	if _hover_valid and get_viewport().gui_get_hovered_control() == null:
		line.append(snap(_hover, _hover_free))
	if line.size() > 1:
		_world.draw_polyline(line, SELECT_COLOR, 2.0 / _zoom)
	for p: Vector2 in _draft:
		_draw_square_handle(p)
	if _draft.size() >= StageDefScript.MIN_CORNERS:
		_world.draw_arc(_draft[0], (HANDLE_PX + 6.0) / _zoom, 0.0, TAU, 24, HOVER_COLOR, 2.0 / _zoom)

func _draw_square_handle(at: Vector2) -> void:
	var half := Vector2.ONE * (HANDLE_PX / _zoom)
	_world.draw_rect(Rect2(at - half, half * 2.0), SELECT_COLOR)
	_world.draw_rect(Rect2(at - half, half * 2.0), UiThemeScript.INK, false, 1.5 / _zoom)

## The ghost of what a press would place, while the mouse is over the canvas.
func _draw_ghost() -> void:
	var shown: Dictionary = ghost()
	if shown.is_empty() or (_drag.is_empty() and get_viewport().gui_get_hovered_control() != null):
		return
	if shown["type"] == SPAWN_ITEM:
		_world.draw_circle(shown["pos"], SPAWN_RADIUS_PX / _zoom, Color(StagePreviewsScript.SPAWN, 0.45))
		return
	if StageDefScript.is_pair(shown["type"]):
		var color: Color = StageDefScript.pair_color(StageDefScript.pair_count(_parts()) + 1)
		if shown.has("from"):
			_world.draw_dashed_line(shown["from"], shown["pos"], color, 2.0 / _zoom, 10.0 / _zoom)
		_world.draw_circle(shown["pos"], StageDefScript.TELEPORTER_RADIUS, Color(color, 0.35))
		_world.draw_arc(shown["pos"], StageDefScript.TELEPORTER_RADIUS, 0.0, TAU, 32, SELECT_COLOR, 2.0 / _zoom)
		return
	if shown["type"] == WEAPON_SPAWN_ITEM:
		_draw_crate(shown["pos"], 0.45, Color(SELECT_COLOR, 0.8), 2.0)
		return
	var ghosted: Dictionary = {"type": shown["type"], "pos": shown["pos"], "size": shown["size"], "rotation": rad_to_deg(shown["angle"])}
	var corners: PackedVector2Array = StageDefScript.geometry_corners(StageDefScript.part_geometry(ghosted)) \
			if StageDefScript.is_wind(shown["type"]) else StageDefScript.world_outline(ghosted)
	if corners.is_empty(): # a flag, ball or hill spot (#1410)
		corners = StageDefScript.geometry_corners(StageDefScript.part_geometry(ghosted))
	_world.draw_colored_polygon(corners, Color(StageDefScript.CATALOGUE[shown["type"]]["color"], 0.4))
	corners.append(corners[0])
	_world.draw_polyline(corners, SELECT_COLOR, 2.0 / _zoom)

## The grid: 8 px lines when they are far enough apart, else 64 or 256; every
## 64th and 256th px line a little stronger.
func _draw_grid(area: Rect2) -> void:
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	var step: float = GRID
	while step * _zoom < 6.0 and step < 256.0:
		step = 64.0 if step < 64.0 else 256.0
	var lines: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
	var x: float = ceilf(area.position.x / step) * step
	while x <= area.end.x:
		var level: int = 2 if fmod(absf(x), 256.0) == 0.0 else (1 if fmod(absf(x), 64.0) == 0.0 else 0)
		lines[level].append_array([Vector2(x, area.position.y), Vector2(x, area.end.y)])
		x += step
	var y: float = ceilf(area.position.y / step) * step
	while y <= area.end.y:
		var level: int = 2 if fmod(absf(y), 256.0) == 0.0 else (1 if fmod(absf(y), 64.0) == 0.0 else 0)
		lines[level].append_array([Vector2(area.position.x, y), Vector2(area.end.x, y)])
		y += step
	var alphas: Array[float] = [0.05, 0.1, 0.18]
	for level in 3:
		if lines[level].size() >= 2:
			_world.draw_multiline(lines[level], Color(1.0, 1.0, 1.0, alphas[level]), -1.0)

## A goal, base, flag, ball or hill spot (#1410): zones tinted as `ModeZone`
## tints them, the hill as the round draws it (hill spots numbered in order).
## Team letters, flags and the ball are nodes (`_refresh_mode_marks()`).
func _draw_mode_object(i: int, hovered: Dictionary, hill_number: int) -> void:
	var part: Dictionary = _parts()[i]
	var selected: bool = _is_selected("part", i)
	var hot: bool = hovered.get("kind") == "part" and hovered.get("index") == i
	var outline: Color = SELECT_COLOR if selected else (HOVER_COLOR if hot else UiThemeScript.INK)
	var width: float = (3.0 if selected else 1.5) / _zoom
	var at: Vector2 = _vec(part["pos"])
	match String(part["type"]):
		"Goal", "Base":
			var corners: PackedVector2Array = drawn_part(i)["corners"]
			var tint: Color = ModeZoneScript.TINTS[_team_of(part)]
			tint.a = 0.28 if part["type"] == "Goal" else 0.2
			_world.draw_colored_polygon(corners, tint)
			corners.append(corners[0])
			_world.draw_polyline(corners, outline if selected or hot else Color(tint, 1.0), width)
			return
		"HillSpot":
			KingOfTheHillScript.draw_hill(_world, at, hill_radius(), &"empty", Color.WHITE, 0.0, false, Vector2.ZERO, 0)
			_draw_text(at + Vector2(-4.0, -30.0), str(hill_number), 20, UiThemeScript.INK)
	var half := Vector2.ONE * 24.0
	_world.draw_rect(Rect2(at - half, half * 2.0), outline, false, width)

## 0 for red, 1 for blue, as the round counts teams.
static func _team_of(part: Dictionary) -> int:
	return maxi((StageDefScript.CATALOGUE[part["type"]]["params"]["team"]["options"] as Array).find(
		StageDefScript.setting(part, "team")), 0)

## Rebuilds the nodes over the mode objects (#1410), made by the round's own
## code: each zone's team letter as `Stage` places it, flags and the ball.
func _refresh_mode_marks() -> void:
	if _world == null:
		return
	if _mode_marks == null:
		_mode_marks = Node2D.new()
		_mode_marks.name = "ModeMarks"
		_world.add_child(_mode_marks)
	for child: Node in _mode_marks.get_children():
		_mode_marks.remove_child(child)
		child.queue_free()
	for i in _parts().size():
		var part: Dictionary = _parts()[i]
		var type: String = part["type"]
		var mark: Node = null
		match type:
			"Goal", "Base":
				var badge: Control = TeamBadgeScript.new(_team_of(part), StageScript.ZONE_BADGE_PX)
				badge.position = _vec(part["pos"]) - Vector2.ONE * StageScript.ZONE_BADGE_PX * 0.5
				mark = badge
			"Flag":
				var flag: Node2D = CaptureTheFlagScript.build_flag(_team_of(part))
				flag.position = _vec(part["pos"])
				mark = flag
			"BallSpawn":
				var ball := Node2D.new()
				SoccerScript.build_ball_visuals(ball)
				ball.position = _vec(part["pos"])
				mark = ball
		if mark != null:
			mark.name = "%s%d" % [type, i]
			_mode_marks.add_child(mark)
			_ignore_mouse(mark)

static func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_ignore_mouse(child)

func _draw_part(i: int, hovered: Dictionary) -> void:
	var part: Dictionary = _parts()[i]
	var drawn: Dictionary = drawn_part(i)
	var corners: PackedVector2Array = drawn.get("art", drawn["corners"])
	var selected: bool = _is_selected("part", i)
	if bool((part.get("params", {}) as Dictionary).get("one_way", false)):
		_world.draw_colored_polygon(corners, Color(StagePreviewsScript.ONE_WAY, 0.55))
		_world.draw_dashed_line(corners[0], corners[1], StagePreviewsScript.ONE_WAY, 4.0 / _zoom, 12.0 / _zoom)
	elif not Geometry2D.triangulate_polygon(corners).is_empty(): # else its rim only, not an engine error
		_world.draw_colored_polygon(corners, StageDefScript.CATALOGUE[part["type"]]["color"])
	var outline: Color = SELECT_COLOR if selected else (HOVER_COLOR if hovered.get("kind") == "part" and hovered.get("index") == i else UiThemeScript.INK)
	corners.append(corners[0])
	_world.draw_polyline(corners, outline, (3.0 if selected else 1.5) / _zoom)
	for arrow: PackedVector2Array in belt_arrows(i):
		_world.draw_polyline(arrow, ConveyorScript.CHEVRON_COLOR, ConveyorScript.CHEVRON_WIDTH)
	if part["type"] == "CollapsingFloor": # its sections, as the round draws them
		var frame := Transform2D(0.0, drawn["pos"] as Vector2)
		for seam: PackedVector2Array in CollapsingFloorScript.seam_lines(drawn["size"]):
			_world.draw_polyline(frame * seam, CollapsingFloorScript.SEAM_COLOR, CollapsingFloorScript.SEAM_WIDTH)
	var chevron: PackedVector2Array = drawn["chevron"]
	if not chevron.is_empty():
		_world.draw_polyline(chevron, UiThemeScript.INK, 7.0 / _zoom)
		_world.draw_polyline(chevron, StageDefScript.CATALOGUE[part["type"]]["color"], 3.0 / _zoom)
	if StageDefScript.mover_kind(part["type"]) == "turn": # the hub, as the round draws it
		var hub: float = RotatingPlatformScript.hub_radius(StageDefScript.part_geometry(part)["size"])
		_world.draw_circle(_vec(part["pos"]), hub, RotatingPlatformScript.HUB_COLOR)

## A conveyor's arrows in the world, moving as the round's do; none for any other
## part.
func belt_arrows(i: int) -> Array[PackedVector2Array]:
	var part: Dictionary = _parts()[i]
	var out: Array[PackedVector2Array] = []
	if part["type"] != "Conveyor":
		return out
	var speed: float = float(StageDefScript.setting(part, "speed")) * (-1.0 if StageDefScript.setting(part, "direction") == "left" else 1.0)
	var geometry: Dictionary = StageDefScript.part_geometry(part)
	var at: Transform2D = Transform2D(float(geometry["angle"]), geometry["pos"] as Vector2) \
			* ConveyorScript.chevron_frame(speed, ConveyorScript.scrolled(0.0, speed, _belt_sec))
	for points: PackedVector2Array in ConveyorScript.chevron_lines(geometry["size"]):
		out.append(at * points)
	return out

## Where a saw travels, or the column a rock falls down to its landing (#1406),
## under the parts.
func _draw_reach(i: int) -> void:
	var part: Dictionary = _parts()[i]
	var drawn: Dictionary = drawn_part(i)
	var selected: bool = _is_selected("part", i)
	var pos: Vector2 = drawn["pos"]
	var radius: float = (drawn["size"] as Vector2).x * 0.5
	var tint: Color = SELECT_COLOR if selected else FallingRockScript.MARKER_COLOR
	var line := Color(tint, 0.9 if selected else 0.6)
	match StageDefScript.hazard_kind(part["type"]):
		"saw":
			var travel: Vector2 = _vec(StageDefScript.setting(part, "travel"))
			if travel == Vector2.ZERO:
				return
			_world.draw_colored_polygon(StageDefScript.hazard_area(_parts(), i, 0.0), Color(tint, 0.12))
			_world.draw_dashed_line(pos, pos + travel, line, 2.0 / _zoom, 10.0 / _zoom)
			_world.draw_arc(pos + travel, radius, 0.0, TAU, 32, line, 1.5 / _zoom)
		"rock":
			var landing: float = drawn["landing"]
			var kill: int = _kill_floor_index()
			var end: float = landing
			if is_nan(end):
				end = maxf(pos.y, _vec(_parts()[kill]["pos"]).y if kill >= 0 else StageDefScript.BOUNDS_Y)
			_world.draw_rect(Rect2(pos.x - radius, pos.y, radius * 2.0, end - pos.y), Color(tint, 0.12))
			for side: float in [-radius, radius]:
				_world.draw_dashed_line(Vector2(pos.x + side, pos.y), Vector2(pos.x + side, end), line, 1.5 / _zoom, 10.0 / _zoom)
			if not is_nan(landing): # the round's landing cross
				for stroke: PackedVector2Array in FallingRockScript.cross_segments(radius):
					_world.draw_polyline(Transform2D(0.0, Vector2(pos.x, landing)) * stroke, line, FallingRockScript.CROSS_WIDTH)

## Where a mover (#1404) goes, under the parts: a path mover's path, a dot at
## each point and its box there; a turning one's circle, or how far it tips.
func _draw_motion(i: int) -> void:
	var part: Dictionary = _parts()[i]
	var selected: bool = _is_selected("part", i)
	var tint: Color = SELECT_COLOR if selected else StageDefScript.CATALOGUE[part["type"]]["color"]
	var line := Color(tint, 0.9 if selected else 0.55)
	var pos: Vector2 = _vec(part["pos"])
	var size: Vector2 = StageDefScript.part_geometry(part)["size"]
	if StageDefScript.mover_kind(part["type"]) == "path":
		var vertices: PackedVector2Array = Transform2D(0.0, pos) * MovingPlatformScript.path_vertices(
			StageDefScript.path_points(part), StageDefScript.setting(part, "motion") == MovingPlatformScript.MOTION_LOOP)
		for k in vertices.size():
			_world.draw_rect(Rect2(vertices[k] - size * 0.5, size), Color(tint, 0.3), false, 1.0 / _zoom)
			if k + 1 < vertices.size():
				_world.draw_dashed_line(vertices[k], vertices[k + 1], line, 2.0 / _zoom, 10.0 / _zoom)
			_world.draw_circle(vertices[k], (6.0 if k == 0 else 4.0) / _zoom, line)
	elif StageDefScript.setting(part, "mode") == "spin":
		_world.draw_arc(pos, size.length() * 0.5, 0.0, TAU, 64, Color(tint, 0.35), 1.5 / _zoom)
	else:
		for way: float in [-1.0, 1.0]:
			var at: Dictionary = {"pos": pos, "size": size,
				"angle": deg_to_rad(_degrees_of(part) + way * float(StageDefScript.setting(part, "max_tilt")))}
			var tipped: PackedVector2Array = StageDefScript.geometry_corners(at)
			tipped.append(tipped[0])
			_world.draw_polyline(tipped, Color(tint, 0.35), 1.5 / _zoom)

## A wind part (#1403): the area it pushes (StageDef.wind_areas(), a fan's sweep
## limits and travel end outlined, all it sweeps and travels over filled
## faintly) and arrows the way it pushes.
func _draw_wind(i: int, hovered: Dictionary) -> void:
	var part: Dictionary = _parts()[i]
	var selected: bool = _is_selected("part", i)
	var lit: bool = hovered.get("kind") == "part" and hovered.get("index") == i
	var air: Color = WindZoneScript.WIND_COLOR
	var rim: Color = SELECT_COLOR if selected else (HOVER_COLOR if lit else Color(air, 0.6))
	var drawn: Dictionary = drawn_part(i)
	var areas: Array[PackedVector2Array] = drawn["areas"]
	for swept: PackedVector2Array in drawn["swept"]:
		_world.draw_colored_polygon(swept, Color(air, 0.14))
		swept.append(swept[0])
		_world.draw_polyline(swept, Color(air, 0.4), 1.0 / _zoom)
	for k in areas.size():
		var area: PackedVector2Array = areas[k]
		if k == 0:
			_world.draw_colored_polygon(area, Color(air, 0.06 if part["type"] == "StageGust" else 0.18))
		area.append(area[0])
		if k == 0:
			_world.draw_polyline(area, rim, (3.0 if selected else 1.5) / _zoom)
		else:
			for c in 4:
				_world.draw_dashed_line(area[c], area[c + 1], Color(air, 0.55), 1.5 / _zoom, 8.0 / _zoom)
	var aim: Vector2 = Vector2.from_angle(deg_to_rad(_aim_of(part)))
	var at: Vector2 = _vec(part["pos"])
	var box: Rect2 = StageDefScript.outline_box(areas[0])
	var gap: float = WIND_ARROW_GAP * (2.5 if part["type"] == "StageGust" else 1.0)
	if part["type"] == "Fan":
		var length: float = float(StageDefScript.setting(part, "column_length"))
		var count: int = maxi(1, int(length / 100.0))
		for k in count:
			_draw_arrow(at + aim * (StageDefScript.FAN_NOZZLE_PX + (k + 0.5) * length / count), aim, Color(air, 0.9))
		var travel: Vector2 = _vec(StageDefScript.setting(part, "travel"))
		if travel != Vector2.ZERO:
			_world.draw_dashed_line(at, at + travel, rim, 2.0 / _zoom, 10.0 / _zoom)
			_world.draw_arc(at + travel, 18.0, 0.0, TAU, 24, rim, 2.0 / _zoom)
	else:
		var columns: int = maxi(1, int(box.size.x / gap))
		var rows: int = maxi(1, int(box.size.y / gap))
		for c in columns:
			for r in rows:
				_draw_arrow(box.position + box.size * Vector2((c + 0.5) / columns, (r + 0.5) / rows), aim,
					Color(air, 0.45 if part["type"] == "StageGust" else 0.9))

## A fan's housing or a gust's marker: what is picked and dragged.
func _draw_wind_marker(i: int, hovered: Dictionary) -> void:
	var part: Dictionary = _parts()[i]
	var lit: bool = hovered.get("kind") == "part" and hovered.get("index") == i
	var rim: Color = SELECT_COLOR if _is_selected("part", i) \
			else (HOVER_COLOR if lit else Color(WindZoneScript.WIND_COLOR, 0.6))
	var at: Vector2 = _vec(part["pos"])
	var half: Vector2 = (StageDefScript.part_geometry(part)["size"] as Vector2) * 0.5
	_world.draw_rect(Rect2(at - half, half * 2.0), Color(UiThemeScript.INK, 0.85))
	_world.draw_rect(Rect2(at - half, half * 2.0), rim, false, 2.0 / _zoom)
	_draw_arrow(at, Vector2.from_angle(deg_to_rad(_aim_of(part))), Color.WHITE)

## An arrow WIND_ARROW_PX long on screen, centred on `at`, pointing along `way`.
func _draw_arrow(at: Vector2, way: Vector2, color: Color) -> void:
	var half: Vector2 = way * (WIND_ARROW_PX * 0.5 / _zoom)
	var tip: Vector2 = at + half
	var back: Vector2 = way * (9.0 / _zoom)
	var side: Vector2 = way.orthogonal() * (7.0 / _zoom)
	_world.draw_line(at - half, tip, color, 3.0 / _zoom)
	_world.draw_polyline(PackedVector2Array([tip - back + side, tip, tip - back - side]), color, 3.0 / _zoom)

## The red "!" on something warned of, at world point `at`.
func _draw_bang(at: Vector2) -> void:
	_world.draw_circle(at, 8.0 / _zoom, StagePreviewsScript.KILL)
	_draw_text(at + Vector2(-2.5, 5.0) / _zoom, "!", 14, Color.WHITE)

## The selected platform's path points and the dots that add one.
func _draw_path_handles() -> void:
	var i: int = _selected_path()
	if i < 0:
		return
	if not is_drawing_path():
		for leg in _path_vertices_of(i).size() - 1:
			var dot: Variant = _leg_dot(leg)
			if dot != null:
				_world.draw_circle(dot, MIDPOINT_PX / _zoom, Color.WHITE)
				_world.draw_arc(dot, MIDPOINT_PX / _zoom, 0.0, TAU, 16, UiThemeScript.INK, 1.5 / _zoom)
	for k in StageDefScript.path_points(_parts()[i]).size():
		_draw_square_handle(path_point(k))
	if is_drawing_path() and _hover_valid and not _path_fresh and get_viewport().gui_get_hovered_control() == null:
		var last: Vector2 = path_point(StageDefScript.path_points(_parts()[i]).size() - 1)
		_world.draw_dashed_line(last, snap(_hover, _hover_free), SELECT_COLOR, 2.0 / _zoom, 10.0 / _zoom)

## The selected part's resize handles, or an edited polygon's corners and the
## dots that add one, and, where it turns, the round turn handle on a stalk from
## its top.
func _draw_handles() -> void:
	if _sel_kind != "part" or not _draft.is_empty() or _preview:
		return
	if _is_rotatable(_sel_index) and _is_aimed(_parts()[_sel_index]):
		var tip: Vector2 = rotate_handle_point()
		var way: Vector2 = Vector2.from_angle(deg_to_rad(_aim_of(_parts()[_sel_index])))
		var head: float = (ROTATE_RADIUS_PX + 4.0) / _zoom
		var points := PackedVector2Array([tip + way * head, tip - way * head * 0.6 + way.orthogonal() * head,
			tip - way * head * 0.6 - way.orthogonal() * head])
		_world.draw_line(_vec(_parts()[_sel_index]["pos"]), tip, SELECT_COLOR, 4.0 / _zoom)
		_world.draw_colored_polygon(points, SELECT_COLOR)
		points.append(points[0])
		_world.draw_polyline(points, UiThemeScript.INK, 1.5 / _zoom)
	elif _is_rotatable(_sel_index):
		var knob: Vector2 = rotate_handle_point()
		var radius: float = ROTATE_RADIUS_PX / _zoom
		var down: Vector2 = Vector2.DOWN.rotated(deg_to_rad(_degrees_of(_parts()[_sel_index])))
		_world.draw_line(knob + down * (ROTATE_GAP_PX / _zoom), knob, SELECT_COLOR, 2.0 / _zoom)
		_world.draw_circle(knob, radius, SELECT_COLOR)
		_world.draw_arc(knob, radius, 0.0, TAU, 24, UiThemeScript.INK, 1.5 / _zoom)
	_draw_path_handles() # under the resize handles, which are picked first
	if _extra.is_empty() and _has_handles(_sel_index):
		for h: Vector2 in _handle_points(_parts()[_sel_index]):
			_draw_square_handle(h)
	elif _edited_polygon() >= 0:
		var outline: PackedVector2Array = StageDefScript.world_outline(_parts()[_sel_index])
		for k in outline.size():
			var dot: Vector2 = midpoint_point(k)
			if dot != Vector2.ZERO:
				_world.draw_circle(dot, MIDPOINT_PX / _zoom, Color.WHITE)
				_world.draw_arc(dot, MIDPOINT_PX / _zoom, 0.0, TAU, 16, UiThemeScript.INK, 1.5 / _zoom)
		for p: Vector2 in outline:
			_draw_square_handle(p)

func _draw_kill_floor(i: int, hovered: Dictionary) -> void:
	var pos: Vector2 = _vec(_parts()[i]["pos"])
	var selected: bool = _is_selected("part", i)
	var lit: bool = selected or (hovered.get("kind") == "part" and hovered.get("index") == i)
	_world.draw_line(Vector2(-StageDefScript.BOUNDS_X, pos.y), Vector2(StageDefScript.BOUNDS_X, pos.y),
		StagePreviewsScript.KILL, (4.0 if lit else 2.5) / _zoom)
	var half: float = (HANDLE_PX + 2.0) / _zoom
	var handle := Rect2(pos - Vector2(half, half), Vector2(half, half) * 2.0)
	_world.draw_rect(handle, SELECT_COLOR if selected else StagePreviewsScript.KILL)
	_world.draw_rect(handle, UiThemeScript.INK, false, 1.5 / _zoom)
	_draw_text(pos + Vector2(14, -6) / _zoom, tr("STAGE_EDITOR_KILL_FLOOR"), 16, StagePreviewsScript.KILL)

func _draw_spawn(i: int, hovered: Dictionary) -> void:
	var p: Vector2 = _vec(_spawns()[i])
	var selected: bool = _is_selected("spawn", i)
	var lit: bool = selected or (hovered.get("kind") == "spawn" and hovered.get("index") == i)
	_world.draw_set_transform(p, 0.0, Vector2.ONE / _zoom)
	_world.draw_circle(Vector2.ZERO, SPAWN_RADIUS_PX, StagePreviewsScript.SPAWN)
	_world.draw_arc(Vector2.ZERO, SPAWN_RADIUS_PX, 0.0, TAU, 24, Color.WHITE if lit else UiThemeScript.INK, 3.0 if lit else 1.5)
	var font: Font = ThemeDB.fallback_font
	var label: String = str(i + 1)
	var size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	_world.draw_string(font, Vector2(-size.x * 0.5, font.get_ascent(16) * 0.5 - 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiThemeScript.INK)
	_world.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## The weapon spawns: a crate each, never a numbered disc, with a red "!" on one
## that is warned of.
func _draw_weapon_spawns(hovered: Dictionary) -> void:
	var crates: Array = _weapon_spawns()
	for i in crates.size():
		var p: Vector2 = _vec(crates[i])
		var selected: bool = _is_selected("weapon_spawn", i)
		var lit: bool = selected or (hovered.get("kind") == "weapon_spawn" and hovered.get("index") == i)
		var rim: Color = SELECT_COLOR if selected else (Color.WHITE if lit else UiThemeScript.INK)
		_draw_crate(p, 1.0, rim, 3.0 if lit else 2.0)
		if weapon_spawn_warning(i) != "":
			_draw_bang(p + Vector2(CRATE_HALF_PX, -CRATE_HALF_PX) / _zoom)

## A crate centred on world point `at`, the same screen size at every zoom.
func _draw_crate(at: Vector2, alpha: float, rim: Color, rim_px: float) -> void:
	_world.draw_set_transform(at, 0.0, Vector2.ONE / _zoom)
	var box := Rect2(-Vector2.ONE * CRATE_HALF_PX, Vector2.ONE * CRATE_HALF_PX * 2.0)
	var inner: Rect2 = box.grow(-4.0)
	var line := Color(UiThemeScript.INK, alpha)
	_world.draw_rect(box, Color(CRATE_COLOR, alpha))
	_world.draw_line(inner.position, inner.end, line, 2.0)
	_world.draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), line, 2.0)
	_world.draw_rect(inner, line, false, 1.5)
	_world.draw_rect(box, rim, false, rim_px)
	_world.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Text at world point `at`, `px` screen px tall whatever the zoom.
func _draw_text(at: Vector2, text: String, px: int, color: Color) -> void:
	_world.draw_set_transform(at, 0.0, Vector2.ONE / _zoom)
	_world.draw_string(ThemeDB.fallback_font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
	_world.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# --- UI -------------------------------------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "UI"
	add_child(_ui)
	_ui_root = Control.new()
	_ui_root.name = "Root"
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_ui_root)
	_build_toolbar()
	_build_panel()
	_build_palette()
	_build_settings_card()

## A toolbar panel holding one row of buttons, for the caller to place and add.
func _new_bar(bar_name: String) -> PanelContainer:
	var bar := PanelContainer.new()
	bar.name = bar_name
	bar.theme_type_variation = UiThemeScript.CREAM_PANEL
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_force_pass_scroll_events = false # the wheel over a panel does not zoom
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)
	return bar

## A button at the end of `bar`'s row; pressed, `action` (when given) runs with
## the keyboard focus let go.
func _bar_button(bar: PanelContainer, button_name: String, key: String, action: Callable = Callable()) -> Button:
	var button: Button = ScreenKitScript.themed_button(tr(key), UiThemeScript.SEG_BUTTON, button_name)
	button.add_theme_font_size_override("font_size", 20)
	if action.is_valid():
		button.pressed.connect(func() -> void:
			get_viewport().gui_release_focus()
			action.call())
	bar.get_child(0).add_child(button)
	return button

func _build_toolbar() -> void:
	var bar: PanelContainer = _new_bar("Toolbar")
	bar.position = Vector2(16, 16)
	_ui_root.add_child(bar)
	var labels: Dictionary = {TOOL_SELECT: "STAGE_EDITOR_TOOL_SELECT", TOOL_PLATFORM: "STAGE_EDITOR_TOOL_PLATFORM", TOOL_SPAWN: "STAGE_EDITOR_TOOL_SPAWN"}
	for tool_name: String in TOOLS:
		_tool_buttons[tool_name] = _bar_button(bar, "Tool_" + tool_name, labels[tool_name])
		_tool_buttons[tool_name].pressed.connect(set_tool.bind(tool_name))
	_preview_button = _bar_button(bar, "Preview", "STAGE_EDITOR_PREVIEW", func() -> void: set_preview(not _preview))
	# A second, short bar (#1408): one long row would cover the middle of the canvas.
	var under: PanelContainer = _new_bar("ToolbarUnder")
	under.position = Vector2(16, TOOLBAR_UNDER_Y)
	_ui_root.add_child(under)
	_bar_button(under, "BringFront", "STAGE_EDITOR_FRONT", bring_to_front)
	_bar_button(under, "SendBack", "STAGE_EDITOR_TO_BACK", send_to_back)
	_bar_button(under, "Keys", "STAGE_EDITOR_KEYS", show_keys)
	_build_mirror_bar()

## The mirroring buttons (#1408), top right of the canvas: a longer row on the
## left would cover its middle.
func _build_mirror_bar() -> void:
	var bar: PanelContainer = _new_bar("ToolbarMirror")
	bar.anchor_left = 1.0
	bar.anchor_right = 1.0
	bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bar.offset_left = -PANEL_WIDTH_PX - 8.0
	bar.offset_right = -PANEL_WIDTH_PX - 8.0
	bar.offset_top = 16.0
	_ui_root.add_child(bar)
	_mirror_button = _bar_button(bar, "Mirror", "STAGE_EDITOR_MIRROR", func() -> void: set_mirror(not _mirroring))
	_bar_button(bar, "FlipSelection", "STAGE_EDITOR_FLIP", flip_selection)
	_bar_button(bar, "CopyLeft", "STAGE_EDITOR_COPY_LEFT", copy_left_to_right)

func _build_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.theme_type_variation = UiThemeScript.CARD_PANEL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_force_pass_scroll_events = false
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -PANEL_WIDTH_PX + 8.0
	panel.offset_right = -12.0
	panel.offset_top = 12.0
	panel.offset_bottom = -12.0
	_ui_root.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	column.add_child(ScreenKitScript.themed_label(tr("STAGE_EDITOR_TITLE"), 34, UiThemeScript.INK_HEADING_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Title"))
	# Stage setup (#1409) shares the name's heading row: in a long language the
	# panel has no width to spare beside its other buttons, nor height for a row.
	var named := HBoxContainer.new()
	column.add_child(named)
	var name_label: Label = ScreenKitScript.themed_label(tr("STAGE_EDITOR_NAME"), TEXT_PX, UiThemeScript.INK_BOLD_LABEL)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	named.add_child(name_label)
	var setup: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_SETUP"), UiThemeScript.ACTION_BUTTON, "Setup")
	setup.add_theme_font_size_override("font_size", 16)
	setup.pressed.connect(func() -> void:
		_apply_pending_angle()
		get_viewport().gui_release_focus()
		show_setup())
	named.add_child(setup)
	_name_edit = LineEdit.new()
	_name_edit.name = "Name"
	_name_edit.max_length = StageDefScript.MAX_NAME_LENGTH
	_name_edit.add_theme_font_size_override("font_size", 20)
	_name_edit.text_changed.connect(set_stage_name)
	_name_edit.text_submitted.connect(func(_text: String) -> void: _name_edit.release_focus())
	column.add_child(_name_edit)
	_status_label = ScreenKitScript.themed_label("", 20, UiThemeScript.INK_BOLD_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Status", TextServer.AUTOWRAP_WORD_SMART)
	column.add_child(_status_label)
	_counts_label = ScreenKitScript.themed_label("", TEXT_PX, UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Counts", TextServer.AUTOWRAP_WORD_SMART)
	column.add_child(_counts_label)
	_warning_label = ScreenKitScript.themed_label("", TEXT_PX, UiThemeScript.INK_BOLD_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Warning", TextServer.AUTOWRAP_WORD_SMART)
	_warning_label.add_theme_color_override("font_color", StagePreviewsScript.KILL)
	_warning_label.visible = false
	column.add_child(_warning_label)
	_message_label = ScreenKitScript.themed_label("", TEXT_PX, UiThemeScript.INK_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Message", TextServer.AUTOWRAP_WORD_SMART)
	column.add_child(_message_label)
	var grid := GridContainer.new()
	grid.name = "Buttons"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	var actions: Array = [
		["New", "STAGE_EDITOR_NEW", UiThemeScript.ACTION_BUTTON, request_new],
		["Open", "STAGE_EDITOR_OPEN", UiThemeScript.ACTION_BUTTON, show_open_list],
		["Save", "STAGE_EDITOR_SAVE", UiThemeScript.ACTION_BUTTON, save_stage.bind(false)],
		["Test", "STAGE_EDITOR_TEST", UiThemeScript.YELLOW_BUTTON, test_play],
		["Import", "STAGE_EDITOR_IMPORT", UiThemeScript.ACTION_BUTTON, func() -> void: _guard_unsaved(_show_file_dialog.bind(true))],
		["Export", "STAGE_EDITOR_EXPORT", UiThemeScript.ACTION_BUTTON, _show_file_dialog.bind(false)],
	]
	for action: Array in actions:
		var button: Button = ScreenKitScript.themed_button(tr(action[1]), action[2], action[0])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var call: Callable = action[3]
		button.pressed.connect(func() -> void:
			_apply_pending_angle()
			call.call())
		grid.add_child(button)
	var back: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_BACK"), UiThemeScript.PINK_BUTTON, "Back")
	back.pressed.connect(request_back)
	column.add_child(back)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(spacer)
	_help_label = ScreenKitScript.themed_label(tr("STAGE_EDITOR_HELP"), 16, UiThemeScript.HINT_LABEL,
		HORIZONTAL_ALIGNMENT_LEFT, "Help", TextServer.AUTOWRAP_WORD_SMART)
	column.add_child(_help_label)
	var foot := Control.new() # keeps the help clear of the Settings button below it
	foot.custom_minimum_size.y = HELP_FOOT_PX
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(foot)

func _refresh() -> void:
	_landings.clear()
	_warnings = _weapon_warnings()
	_crush = _crush_warnings()
	_mode_warns = _mode_warnings()
	_refresh_mode_marks()
	if _preview_button != null:
		_preview_button.theme_type_variation = UiThemeScript.SEG_BUTTON_ON if _preview else UiThemeScript.SEG_BUTTON
	if _mirror_button != null:
		_mirror_button.theme_type_variation = UiThemeScript.SEG_BUTTON_ON if _mirroring else UiThemeScript.SEG_BUTTON
	if _status_label != null:
		_status_label.text = _status_line()
		_counts_label.text = _counts_line()
		_warning_label.text = _warning_text()
		_warning_label.visible = _warning_label.text != ""
		# The panel has no room for both in every language (#1402).
		_help_label.visible = not _warning_label.visible
		_message_label.text = _message
	_sync_setup()
	_sync_backdrop()
	for tool_name: String in _tool_buttons:
		(_tool_buttons[tool_name] as Button).theme_type_variation = UiThemeScript.SEG_BUTTON_ON if tool_name == _tool else UiThemeScript.SEG_BUTTON
	_refresh_palette()
	_refresh_settings()
	if _world != null:
		_world.queue_redraw()

## The palette strip along the bottom of the canvas: the tabs and the capacity
## meter, then the open tab's parts.
func _build_palette() -> void:
	var bar := PanelContainer.new()
	bar.name = "Palette"
	bar.theme_type_variation = UiThemeScript.CARD_PANEL
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_force_pass_scroll_events = false
	bar.anchor_top = 1.0
	bar.anchor_right = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = 16.0
	bar.offset_right = -PANEL_WIDTH_PX - 8.0
	bar.offset_top = -PALETTE_HEIGHT_PX + 8.0
	bar.offset_bottom = -12.0
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ui_root.add_child(bar)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	bar.add_child(column)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	column.add_child(head)
	for category: String in palette_tabs():
		var tab: Button = ScreenKitScript.themed_button(tr(TAB_KEYS[category]), UiThemeScript.SEG_BUTTON, "Tab_" + category)
		tab.add_theme_font_size_override("font_size", 18)
		tab.pressed.connect(show_tab.bind(category))
		_tab_buttons[category] = tab
		head.add_child(tab)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)
	_capacity_label = ScreenKitScript.themed_label("", TEXT_PX, UiThemeScript.INK_BOLD_LABEL, HORIZONTAL_ALIGNMENT_RIGHT, "CapacityText")
	head.add_child(_capacity_label)
	_capacity_bar = ProgressBar.new()
	_capacity_bar.name = "Capacity"
	_capacity_bar.show_percentage = false
	_capacity_bar.max_value = StageDefScript.MAX_CAPACITY
	_capacity_bar.custom_minimum_size = Vector2(220, 20)
	_capacity_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_capacity_bar.add_theme_stylebox_override("background", UiThemeScript.box(Color.WHITE, 8, 3))
	head.add_child(_capacity_bar)
	var items := HBoxContainer.new()
	items.name = "Items"
	items.add_theme_constant_override("separation", 8)
	column.add_child(items)
	for category: String in palette_tabs():
		for item: String in palette_items(category):
			items.add_child(_palette_button(item))

func _palette_button(item: String) -> Button:
	var drawn: Dictionary = {POLYGON_ITEM: "STAGE_PART_POLYGON", FREEHAND_ITEM: "STAGE_EDITOR_TOOL_FREEHAND",
		WEAPON_SPAWN_ITEM: "STAGE_PART_WEAPON_SPAWN"}
	var entry: Dictionary = StageDefScript.CATALOGUE.get(item, {})
	var label: String = tr(String(entry.get("label", drawn.get(item, "STAGE_PART_SPAWN"))))
	var button: Button = ScreenKitScript.themed_button(label, UiThemeScript.PICK_BUTTON, "Item_" + item)
	button.icon = item_icon(item)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", 40)
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(132, 76)
	button.pressed.connect(func() -> void:
		get_viewport().gui_release_focus()
		pick_item(item))
	_item_buttons[item] = button
	return button

## A palette item's icon, null when it has none that loads.
static func item_icon(item: String) -> Texture2D:
	var drawn: Dictionary = {POLYGON_ITEM: StageDefScript.CATALOGUE[DRAWN_PART]["icon"], FREEHAND_ITEM: FREEHAND_ICON,
		WEAPON_SPAWN_ITEM: WEAPON_SPAWN_ICON}
	var path: String = String((StageDefScript.CATALOGUE.get(item, {}) as Dictionary).get("icon", drawn.get(item, SPAWN_ICON)))
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

func _refresh_palette() -> void:
	if _capacity_bar == null:
		return
	for category: String in _tab_buttons:
		(_tab_buttons[category] as Button).theme_type_variation = UiThemeScript.SEG_BUTTON_ON if category == _tab else UiThemeScript.SEG_BUTTON
	for category: String in palette_tabs():
		for item: String in palette_items(category):
			var button: Button = _item_buttons[item]
			button.visible = category == _tab
			var by_tool: String = {TOOL_SPAWN: SPAWN_ITEM, TOOL_WEAPON_SPAWN: WEAPON_SPAWN_ITEM, TOOL_POLYGON: POLYGON_ITEM, TOOL_FREEHAND: FREEHAND_ITEM}.get(_tool, "")
			button.set_pressed_no_signal(item == _picked or item == by_tool)
	var used: int = capacity_used()
	_capacity_label.text = _trf("STAGE_EDITOR_CAPACITY", [used, StageDefScript.MAX_CAPACITY])
	_capacity_bar.value = used
	var full: bool = used >= StageDefScript.MAX_CAPACITY
	_capacity_bar.add_theme_stylebox_override("fill", UiThemeScript.box(UiThemeScript.PINK if full else UiThemeScript.SKY, 8, 3))

# --- Settings card --------------------------------------------------------------

## The card holding the selected part's settings, top right of the canvas.
func _build_settings_card() -> void:
	_settings_card = PanelContainer.new()
	_settings_card.name = "Settings"
	_settings_card.theme_type_variation = UiThemeScript.CARD_PANEL
	_settings_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_card.mouse_force_pass_scroll_events = false
	_settings_card.anchor_left = 1.0
	_settings_card.anchor_right = 1.0
	_settings_card.offset_left = -PANEL_WIDTH_PX - 8.0 - SETTINGS_WIDTH_PX
	_settings_card.offset_right = -PANEL_WIDTH_PX - 8.0
	_settings_card.offset_top = 96.0
	_settings_card.visible = false
	_ui_root.add_child(_settings_card)
	_settings_rows = VBoxContainer.new()
	_settings_rows.add_theme_constant_override("separation", 8)
	_settings_card.add_child(_settings_rows)

## The settings card, or null when the selection has no settings.
func settings_panel() -> Control:
	return _settings_card if _settings_for != "" else null

## Rebuilds the card only when another part is selected (never under a slider
## being dragged), then shows the definition's values in it.
func _refresh_settings() -> void:
	if _settings_card == null:
		return
	var wanted: String = ""
	if _sel_kind == "part" and _sel_index < _parts().size():
		var type: String = _parts()[_sel_index]["type"]
		if not (StageDefScript.CATALOGUE[type]["params"] as Dictionary).is_empty() or _is_rotatable(_sel_index):
			wanted = "%d|%s" % [_sel_index, type]
	if wanted != _settings_for:
		end_param_run()
		_settings_for = wanted
		_angle_edit = null
		for child: Node in _settings_rows.get_children():
			_settings_rows.remove_child(child)
			child.queue_free()
		_settings_card.visible = wanted != ""
		if wanted != "":
			_build_settings(StageDefScript.CATALOGUE[_parts()[_sel_index]["type"]])
			_settings_card.size = Vector2(SETTINGS_WIDTH_PX, 0.0) # as tall as its rows
	if wanted == "":
		return
	if _angle_edit != null and not _angle_edit.has_focus(): # never over what is being typed
		_angle_edit.text = _angle_text()
	_show_wind_note()
	var params: Dictionary = _parts()[_sel_index].get("params", {})
	var specs: Dictionary = StageDefScript.CATALOGUE[_parts()[_sel_index]["type"]]["params"]
	for key: String in specs:
		if String(specs[key]["type"]) == "point" and params.has(key):
			for axis in 2:
				var part_key: String = key + ["_x", "_y"][axis]
				var slider: Node = _settings_rows.find_child("Param_" + part_key, true, false)
				if slider != null:
					_show_number(slider as Range, part_key, float(params[key][axis]))
			continue
		var control: Control = _settings_rows.find_child("Param_" + key, true, false)
		if control == null or not params.has(key) or bool((specs[key] as Dictionary).get("aim", false)):
			continue
		match String(specs[key]["type"]):
			"bool":
				(control as BaseButton).set_pressed_no_signal(bool(params[key]))
			"number":
				_show_number(control as Range, key, float(params[key]))
			"choice":
				(control as OptionButton).select((specs[key]["options"] as Array).find(params[key]))
				var badge: Node = _settings_rows.find_child("ParamTeamBadge", true, false)
				if key == "team" and badge != null:
					badge.set_team((specs[key]["options"] as Array).find(params[key]))
			"points":
				(control as Button).text = tr("STAGE_EDITOR_PATH_DONE" if is_drawing_path() else "STAGE_EDITOR_PATH_DRAW")
		_grey_out(control, key, specs[key], params)

## Greys a setting that is without effect: its "unless" switch is on, or its
## "only" choice is another.
func _grey_out(control: Control, key: String, spec: Dictionary, params: Dictionary) -> void:
	if not spec.has("unless") and not spec.has("only"):
		return
	var off: bool = bool(params.get(spec.get("unless"), false))
	if spec.has("only"):
		off = params.get(spec["only"][0]) != spec["only"][1]
	if control is Slider:
		(control as Slider).editable = not off
	elif control is BaseButton:
		(control as BaseButton).disabled = off
	control.modulate.a = 0.4 if off else 1.0
	var head: Control = _settings_rows.find_child("Head_" + key, true, false) as Control
	if head != null:
		head.modulate.a = control.modulate.a

## The wind card's note of what the selected part really pushes with (#1403).
func _show_wind_note() -> void:
	var note: Label = _settings_rows.find_child("WindNote", true, false) as Label
	if note == null:
		return
	var held: Dictionary = StageDefScript.wind_held(_parts()[_sel_index])
	var text: String = ""
	if not held.is_empty():
		var key: String = "STAGE_EDITOR_WIND_HELD_SWEEP" if held["sweep"] else "STAGE_EDITOR_WIND_HELD_%s" % String(held["way"]).to_upper()
		text = _trf(key, roundi(held["push"]))
	if note.text == text and note.visible == (text != ""):
		return
	note.text = text
	note.visible = text != ""
	_settings_card.set_deferred("size", Vector2(SETTINGS_WIDTH_PX, 0.0))

## The slider rounds to its step; the label shows the stage's own value.
func _show_number(slider: Range, key: String, value: float) -> void:
	slider.set_value_no_signal(value)
	(_settings_rows.find_child("Value_" + key, true, false) as Label).text = String.num(value, 1).trim_suffix(".0")

## A labelled slider "Param_`key`" with its value label "Value_`key`" in a row
## "Head_`key`" above it, showing `value`. A card of many settings is compact.
func _slider_row(key: String, label: String, limits: Array, value: float, compact: bool) -> HSlider:
	var px: int = 15 if compact else TEXT_PX
	var head := HBoxContainer.new()
	head.name = "Head_" + key
	_settings_rows.add_child(head)
	var name_label: Label = ScreenKitScript.themed_label(label, px, UiThemeScript.INK_BOLD_LABEL)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(ScreenKitScript.themed_label("", px, UiThemeScript.INK_BOLD_LABEL, HORIZONTAL_ALIGNMENT_RIGHT, "Value_" + key))
	var slider := HSlider.new()
	slider.name = "Param_" + key
	slider.min_value = float(limits[0])
	slider.max_value = float(limits[1])
	slider.step = float(limits[2])
	slider.custom_minimum_size = Vector2(0, 16 if compact else 24)
	slider.focus_mode = Control.FOCUS_NONE # the canvas keeps Home and WASD
	slider.scrollable = false
	_style_slider(slider)
	slider.set_value_no_signal(value)
	slider.drag_ended.connect(func(_changed: bool) -> void: end_param_run())
	return slider

## One control per setting of catalogue `entry` (a direction has the angle
## field; a point has a slider each way).
func _build_settings(entry: Dictionary) -> void:
	_settings_rows.add_child(ScreenKitScript.themed_label(tr(entry["label"]), 24, UiThemeScript.INK_HEADING_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "PartName"))
	var specs: Dictionary = entry["params"]
	var compact: bool = specs.size() > 3
	_settings_rows.add_theme_constant_override("separation", 2 if compact else 8)
	for key: String in specs:
		var spec: Dictionary = specs[key]
		var label: String = tr(String(spec["label"]))
		var control: Control = null
		if bool(spec.get("canvas", false)): # set on the canvas
			continue
		match String(spec["type"]):
			"bool":
				var check := CheckButton.new()
				check.text = label
				for color: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
					check.add_theme_color_override(color, UiThemeScript.INK)
				check.focus_mode = Control.FOCUS_NONE
				check.toggled.connect(func(on: bool) -> void: set_param(key, on))
				control = check
			"number":
				if not bool(spec.get("aim", false)):
					var slider: HSlider = _slider_row(key, label, [spec["min"], spec["max"], spec.get("step", 1.0)],
						float(_parts()[_sel_index].get("params", {}).get(key, spec["default"])), compact)
					slider.value_changed.connect(func(v: float) -> void: set_param(key, v, true))
					control = slider
			"point":
				var at: Array = _parts()[_sel_index].get("params", {}).get(key, _arr(spec["default"]))
				var group := VBoxContainer.new()
				group.name = "Param_" + key
				group.add_theme_constant_override("separation", 2)
				_settings_rows.add_child(group)
				for axis in 2:
					var slider: HSlider = _slider_row(key + ["_x", "_y"][axis], tr(String(spec[["label", "label_y"][axis]])),
						[spec["min"][axis], spec["max"][axis], spec["step"]], float(at[axis]), compact)
					slider.value_changed.connect(_set_point_axis.bind(key, axis))
					_settings_rows.add_child(slider)
					var head: Node = _settings_rows.find_child("Head_" + key + ["_x", "_y"][axis], false, false)
					head.reparent(group)
					slider.reparent(group)
			"choice":
				_settings_rows.add_child(ScreenKitScript.themed_label(label, TEXT_PX, UiThemeScript.INK_BOLD_LABEL))
				var picker := OptionButton.new()
				var options: Array = spec["options"]
				for option: String in spec.get("option_labels", options):
					picker.add_item(tr(option))
				picker.focus_mode = Control.FOCUS_NONE
				picker.item_selected.connect(func(at: int) -> void: set_param(key, options[at]))
				control = picker
				if key == "team": # its letter, as the round badges it (#1410)
					var badge: Control = TeamBadgeScript.new(options.find(StageDefScript.setting(_parts()[_sel_index], key)), 30)
					badge.name = "ParamTeamBadge"
					badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
					_settings_rows.add_child(badge)
			"points": # drawn and edited on the canvas (#1404)
				var draw: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_PATH_DRAW"), UiThemeScript.ACTION_BUTTON, "Param_" + key)
				draw.focus_mode = Control.FOCUS_NONE
				draw.add_theme_font_size_override("font_size", 18)
				draw.pressed.connect(func() -> void: set_path_drawing(not is_drawing_path()))
				control = draw
		if control != null:
			control.name = "Param_" + key
			_settings_rows.add_child(control)
	if bool(entry.get("pair", false)): # #1407
		var copy: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_PAIR_COPY"), UiThemeScript.ACTION_BUTTON, "CopyPair")
		copy.focus_mode = Control.FOCUS_NONE
		copy.add_theme_font_size_override("font_size", 18)
		copy.pressed.connect(func() -> void: duplicate_selected())
		_settings_rows.add_child(copy)
		_build_hint("STAGE_EDITOR_PAIR_HINT")
	if String(entry.get("mover", "")) == "path": # how its path is edited
		_build_hint("STAGE_EDITOR_PATH_HINT")
	if bool(entry["rotatable"]) or entry.has("wind"):
		_build_angle_field("STAGE_PARAM_DIRECTION" if entry.has("wind") else "STAGE_PARAM_ANGLE")
	if entry.has("wind"): # says when the push is held below the strength (#1403)
		var note: Label = ScreenKitScript.themed_label("", 15, UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "WindNote", TextServer.AUTOWRAP_WORD_SMART)
		note.custom_minimum_size.x = SETTINGS_WIDTH_PX - 48.0
		note.size.x = note.custom_minimum_size.x
		_settings_rows.add_child(note)
	if String(entry.get("shape", "")) == "polygon": # how its corners are edited
		_build_hint("STAGE_EDITOR_POLYGON_HINT")

## A card's wrapped note on how its part is edited.
func _build_hint(key: String) -> void:
	var hint: Label = ScreenKitScript.themed_label(tr(key), 16, UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Hint", TextServer.AUTOWRAP_WORD_SMART)
	# A wrapping label asks for the height of the width it has: with none it
	# would ask for a line a word, and the card would cover the palette.
	hint.custom_minimum_size.x = SETTINGS_WIDTH_PX - 48.0
	hint.size.x = hint.custom_minimum_size.x
	_settings_rows.add_child(hint)

## The exact angle field (#1400), the card's one control that takes the
## keyboard: Enter or leaving it commits, Esc cancels, and it lets go after.
func _build_angle_field(title: String) -> void:
	var row := HBoxContainer.new()
	_settings_rows.add_child(row)
	var label: Label = ScreenKitScript.themed_label(tr(title), TEXT_PX, UiThemeScript.INK_BOLD_LABEL)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var edit := LineEdit.new()
	edit.name = "Angle"
	edit.max_length = 8
	edit.custom_minimum_size = Vector2(110, 0)
	edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	edit.add_theme_font_size_override("font_size", 20)
	edit.text = _angle_text()
	var built_for: String = _settings_for
	edit.text_submitted.connect(func(_text: String) -> void: edit.release_focus())
	edit.focus_exited.connect(func() -> void: _commit_angle(edit, built_for))
	edit.gui_input.connect(func(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key != null and key.pressed and key.keycode == KEY_ESCAPE:
			edit.text = _angle_text()
			edit.release_focus()
			edit.accept_event())
	_angle_edit = edit
	row.add_child(edit)
	if title == "STAGE_PARAM_DIRECTION": # the "direction" setting's control
		edit.name = "Param_direction"

## The selected part's angle as the field shows it.
func _angle_text() -> String:
	return String.num(_aim_of(_parts()[_sel_index]), 2).trim_suffix(".0")

## Applies an angle typed but not yet entered, before anything else acts on the
## stage: the buttons take no focus, so pressing one would not leave the field.
func _apply_pending_angle() -> void:
	if _angle_edit != null and _angle_edit.has_focus():
		_angle_edit.release_focus() # focus_exited commits it

## The field was left: what was typed turns the part it was typed about.
func _commit_angle(edit: LineEdit, built_for: String) -> void:
	if built_for != _settings_for or _sel_kind != "part":
		return
	var typed: String = edit.text.strip_edges().trim_suffix("°").replace(",", ".")
	if typed != _angle_text() and typed.is_valid_float():
		set_angle(float(typed))
	edit.text = _angle_text()

## The default slider all but vanishes on cream: an inked track and grabber.
static func _style_slider(slider: HSlider) -> void:
	var margin := Vector4(0, 5, 0, 5)
	slider.add_theme_stylebox_override("slider", UiThemeScript.box(Color.WHITE, 6, 3, Vector2.ZERO, margin))
	for area: String in ["grabber_area", "grabber_area_highlight"]:
		slider.add_theme_stylebox_override(area, UiThemeScript.box(UiThemeScript.SKY, 6, 3, Vector2.ZERO, margin))
	var dot := GradientTexture2D.new()
	dot.width = 22
	dot.height = 22
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	dot.gradient = Gradient.new()
	dot.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	dot.gradient.offsets = PackedFloat32Array([0.0, 0.92])
	dot.gradient.colors = PackedColorArray([UiThemeScript.INK, Color(UiThemeScript.INK, 0.0)])
	for icon: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		slider.add_theme_icon_override(icon, dot)

# --- Popups ---------------------------------------------------------------------

## The open popup (the stage list or a confirm), or null.
func popup() -> Control:
	return _overlay

func close_popup() -> void:
	if _overlay != null:
		_overlay.hide()
		_overlay.queue_free()
		_overlay = null
	var cancel: Callable = _confirm_cancel
	_confirm_action = Callable()
	_confirm_cancel = Callable()
	if cancel.is_valid():
		cancel.call()

## A dimmed full-screen overlay with a card, returning the card's column.
func _open_popup(node_name: String, width: float) -> VBoxContainer:
	close_popup()
	_overlay = Control.new()
	_overlay.name = node_name
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)
	var card := PanelContainer.new()
	card.name = "Card"
	card.theme_type_variation = UiThemeScript.DIALOG_CARD
	card.custom_minimum_size.x = width
	center.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	card.add_child(column)
	return column

## Asks `text`; Yes runs `on_yes`, No or Esc runs `on_no` (when given).
func show_confirm(text: String, on_yes: Callable, on_no: Callable = Callable()) -> void:
	var column: VBoxContainer = _open_popup("Confirm", 560.0)
	var label: Label = ScreenKitScript.themed_label(text, 24, UiThemeScript.INK_HEADING_LABEL, HORIZONTAL_ALIGNMENT_CENTER, "Question", TextServer.AUTOWRAP_WORD_SMART)
	column.add_child(label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	column.add_child(row)
	var yes: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_YES"), UiThemeScript.YELLOW_BUTTON, "Yes", true)
	yes.pressed.connect(confirm_yes)
	row.add_child(yes)
	var no: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_NO"), UiThemeScript.ACTION_BUTTON, "No", true)
	no.pressed.connect(close_popup)
	row.add_child(no)
	_confirm_action = on_yes
	_confirm_cancel = on_no

func is_confirm_open() -> bool:
	return _overlay != null and _overlay.name == "Confirm"

## Answers the open confirm with Yes.
func confirm_yes() -> void:
	var action: Callable = _confirm_action
	_confirm_cancel = Callable()
	close_popup()
	if action.is_valid():
		action.call()

## The Open popup: every saved stage, an invalid one greyed with its reason;
## a stage's name opens it, Delete removes it (after a confirm).
func show_open_list() -> void:
	var column: VBoxContainer = _open_popup("OpenList", 760.0)
	ScreenKitScript.popup_head(column, tr("STAGE_EDITOR_OPEN_TITLE"), 34, close_popup)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)
	var entries: Array[Dictionary] = CustomStagesScript.list()
	# #1253, #1255: what recovering an unfinished save did, at the top of the list.
	var notes: PackedStringArray = PackedStringArray()
	if not CustomStagesScript.recovery_problems.is_empty():
		notes.append(_trf("STAGE_EDITOR_RECOVERY_FAILED", ", ".join(CustomStagesScript.recovery_problems)))
	var copies: PackedStringArray = CustomStagesScript.take_recovery_notes()
	if not copies.is_empty():
		notes.append(_trf("STAGE_EDITOR_RECOVERED_COPY", ", ".join(copies)))
	if not notes.is_empty():
		var note: Label = ScreenKitScript.themed_label("\n".join(notes), 18, UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "RecoveryNote", TextServer.AUTOWRAP_WORD_SMART)
		rows.add_child(note)
	if entries.is_empty():
		rows.add_child(ScreenKitScript.themed_label(tr("STAGE_EDITOR_OPEN_EMPTY"), 20, UiThemeScript.HINT_LABEL))
	for entry: Dictionary in entries:
		var key: String = entry["key"]
		var row := HBoxContainer.new()
		row.name = "Row_" + key.validate_node_name()
		row.add_theme_constant_override("separation", 10)
		rows.add_child(row)
		var open: Button = ScreenKitScript.themed_button(key, UiThemeScript.ACTION_BUTTON, "Open", true)
		open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open.alignment = HORIZONTAL_ALIGNMENT_LEFT
		open.disabled = not bool(entry["ok"])
		open.pressed.connect(request_open.bind(key))
		row.add_child(open)
		if not bool(entry["ok"]):
			row.modulate = Color(1, 1, 1, 0.55)
			open.tooltip_text = entry["reason"]
			var why: Label = ScreenKitScript.themed_label(entry["reason"], 16, UiThemeScript.HINT_LABEL, HORIZONTAL_ALIGNMENT_LEFT, "Reason", TextServer.AUTOWRAP_WORD_SMART)
			why.custom_minimum_size.x = 260.0
			row.add_child(why)
		var delete: Button = ScreenKitScript.themed_button(tr("STAGE_EDITOR_DELETE"), UiThemeScript.PINK_BUTTON, "Delete", true)
		delete.pressed.connect(request_delete.bind(key))
		row.add_child(delete)

## Asks, then deletes the saved stage `key` and shows the list again.
func request_delete(key: String) -> void:
	show_confirm(_trf("STAGE_EDITOR_DELETE_CONFIRM", key), _delete_and_list.bind(key), show_open_list)

func _delete_and_list(key: String) -> void:
	delete_key(key)
	show_open_list()

## Deletes the saved stage `key` at once. The open stage stays open, unsaved.
func delete_key(key: String) -> bool:
	var gone: bool = CustomStagesScript.delete(key)
	if gone:
		_message = _trf("STAGE_EDITOR_DELETED", key)
		if key == _key:
			_key = ""
			_dirty = true
		_refresh()
	return gone

## Import (`opening` true) or Export: the OS file dialog, for `*.json`.
func _show_file_dialog(opening: bool) -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.name = "FileDialog"
		_file_dialog.use_native_dialog = true
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(["*.json"])
		_file_dialog.file_selected.connect(_on_file_selected)
		_ui_root.add_child(_file_dialog)
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if opening else FileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.title = tr("STAGE_EDITOR_IMPORT_TITLE") if opening else tr("STAGE_EDITOR_EXPORT_TITLE")
	_file_dialog.set_meta("opening", opening)
	if not opening:
		var key: String = CustomStagesScript.file_key(String(_def.get("name", "")))
		_file_dialog.current_file = "%s.json" % (key if key != "" else "stage")
	_file_dialog.popup_centered(Vector2i(900, 600))

func _on_file_selected(path: String) -> void:
	if bool(_file_dialog.get_meta("opening", false)):
		import_path(path)
	else:
		export_path(path)
