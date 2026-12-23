# 1401: platform shapes in the stage creator

Contract: issue #1401 (`gh issue view 1401 -R sql-monkey-studios/pickfight --json title,body,comments`).
Fixed comparison SHA: ef05e420 (origin/main). Branch: `feat/issue-1401-shape-parts`.

## Decisions

- **Parts.** Five sized preset parts (`Ramp`, `Triangle`, `Circle`, `HalfCircle`,
  `RoundedSlab`), placed, resized and turned like a platform; their outline is
  computed from `size`. One unsized part `Polygon` with a `corners` setting:
  local `[x, y]` points around `pos`, rotatable. Polygon and freehand tools both
  make a `Polygon`. `Ramp` has a `flipped` bool so it can rise either way.
  Shapes are solid (no one-way).
- **One outline.** `StageDef` gives a part's local outline; validator, builder,
  editor canvas and picking, and previews all read it.
- **Limits** (constants in `StageDef.gd`): 3 to 32 corners a polygon; 256 corners
  over all shape parts in a stage; area at least 256 px²; edges at least 4 px;
  no self-crossing or self-touching outline; the outline's box within
  `MAX_PART_WIDTH` x `MAX_PART_HEIGHT`; every turned corner within bounds; the
  outline must split into convex pieces. Each refusal has its own reason.
- **Building.** One `StaticBody2D` script: one `ConvexPolygonShape2D` child per
  convex piece and one `Polygon2D` visual, same colour, mood tint and rim as
  `Platform.gd`.
- **Format.** Schema stays 2 (new part types, as #1400 kept it). Online protocol
  6 to 7, so a joiner that would refuse a shape is refused at join.
- **Bots.** Every outline edge facing up within `MAX_WALK_SLOPE` is a surface.
- **Editor.** Presets and the polygon and freehand tools in the Terrain tab.
  Polygon: click corners; click the first corner or press Enter to close, Escape
  cancels. A selected polygon: drag a corner, click an edge's midpoint handle to
  add one, right-click a corner to delete (never below 3). Freehand: on release,
  close and simplify (Ramer-Douglas-Peucker) under the corner cap. Each edit is
  one undo step through `world_press()` / `world_drag()` / `world_release()`. A
  refused shape says why and is not placed or changed.

## Deliverables

1. **D1 data and play:** `StageDef`, `StageBuilder`, shape part, previews,
   `BotRoutes`, protocol, ADR-0026 amendment, scenarios.
2. **D2 editor:** tools, corner editing, drawing, translations, FEATURES.md,
   scenarios. Depends on D1. Sequential: both touch `StageDef` and the runner.

## Verification map

| Criterion | Command | Evidence |
|---|---|---|
| A1 each preset, polygon, freehand: place, edit, rotate, save, test-play | editor scenarios `*_1401` | `test-results/1401/scenarios.txt` |
| A2 played Online | scenario: host stage_def rebuilt by a client | same |
| A3 fighter stands on and walks across each, no snag or fall | scenario per shape | same |
| A4 self-crossing and oversized refused | validation scenario | same |
| A5 bot crosses a stage built from shapes | bot scenario | same |
| H1 schema 1 files still load and save | existing stage scenarios | full suite |
| H2 editor draws what the round builds | scenario comparing outlines; screenshot | `test-results/1401/*.png` |
| H3 translations, FEATURES.md, CJK fonts | `bash tools/game/pf-cjk-refresh.sh` | diff |
| Gate | boot check, full suite, CI | PR checks |

## Closeout

- Built as D1 (data and play) and D2 (editor), one Sonnet worker each, then one
  fix worker for the review findings.
- Review (spec/standards reviewer and an adversarial one) found: accepted
  polygons building with no collision at some turns, concave pieces, a loose
  coverage slack, a slow bot route search on many shapes, drawn corners lost to
  Ctrl+Z or leaving, and a slow freehand simplify. All fixed with scenarios.
  The slack and the triangulation refusal have no failing case to test.
- Deviation: `test-results/` was not cleared; it holds earlier tickets'
  evidence.
- Evidence: `test-results/1401/`.
