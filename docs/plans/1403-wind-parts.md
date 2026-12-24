# Plan: #1403 stage creator wind tunnels, fans and gusts

One deliverable (one vertical slice, one worker), branch `feat/issue-1403-wind-parts`, base `main` @ f86dcd7b.

**Catalogue (`StageDef.gd`), tab "Launch & wind", schema stays 2, Online protocol 7 -> 8**
- `WindZone` "Wind tunnel": sized box (never turned), `direction` degrees (default -90, up), `strength`, `steady` (default on), `calm_sec` / `warning_sec` / `gust_sec`. Default size tall, so an upward tunnel is one click.
- `Fan`: unsized housing, `direction`, `column_length`, `column_width`, `strength`, `sweep_deg` (0 = off), `sweep_sec`, `travel` (offset, 0 = off; both ends inside the stage bounds), `travel_sec`.
- `StageGust`: unsized marker, at most one per stage, `direction`, `strength`, calm / warning / gust times. It is built over the stage's view (x1.5, as the Gale modifier does) about the origin, wherever its marker sits.
- Every value has min and max and is checked by `validate()`, on the host and on each joiner.
- Cost limits against a hostile or careless file: at most 8 tunnels and fans together, and a total wind area of 4,000,000 px² (streak count grows with area).

**Limits, as built**: strength 400 to 3000, step 100. What is pushed is limited by direction: up to 3000 upward, sideways or down up to 700 (steady) or 1800 (gusting). Calm 2 to 20 s, warning 1 to 5 s, gust 0.5 to 2 s. The stage gust blows level only (left or right). Sweep 0 to 90 degrees over 2 to 12 s. Fan column 100 to 800 long, 40 to 400 wide. Travel up to 800 across and 600 up or down, over 3 to 20 s. Tunnel 64x64 to 2000x1000. The wind area budget counts tunnels and fan columns; the stage gust (one per stage, fixed size) is not counted.

**Playable strength, measured not guessed**
- Fighter with the pickaxe (no umbrella) on a flat platform, the same swing rhythms as the #1400 walk test, best rhythm counts. Level wind passes when the fighter ends at least 200 px upwind (steady after 6 s, gusting after 10 s). Updraft passes when a fighter standing in a 192x384 tunnel gets out sideways and is back on the floor within 8 s. The table is in ADR-0026.
- **Cap scope:** only wind from custom-stage parts is capped. Where parts overlap, their sum on one body in one tick is held to the same limits and to a length of 3000, before the umbrella multiplier. Built-in stages and the Gale modifier's gust take the unchanged code path and are never capped.

**Editor (`StageEditor.gd`)**
- Arrows show the direction, and the drawn area is the pushed area (tunnel box, fan column plus its sweep limits and travel end, gust coverage).
- The turn handle, Q / E and the angle field set `direction` for these parts: 15 degree steps, Shift free, one drag one undo step. For the stage gust they only give left or right.
- Wind parts are not terrain: left out of weapon spawn warnings, and drawn faintly in the stage preview.
- Every edit that could break a wind limit (place, move, resize, turn, slider, travel) is refused with the reason and leaves the stage as it was, so the editor never holds a stage it cannot save.
- One geometry function in `StageDef` gives each wind part's pushed areas; the editor draws from it. The builder maps degrees to the nodes' direction vectors (`direction`, `facing`) and warning time to `tell_sec`.

**Verification**
- `stage_def_wind_1403`: limits, at most one gust, wind budget, schema 1 and saved schema 2 files unchanged, round trip.
- `wind_pushes_along_arrow_1403`: for each part, the arrow and area are read from the **editor**, and the built stage's fighter inside is pushed that way while one a body's radius outside is not.
- `wind_strength_limit_1403`: the playability probe, the overlap cap, built-in zones (Gale stage in a Gale round, umbrella) unchanged.
- `stage_editor_wind_parts_1403`: place, aim, tune, undo, save, reopen, test play.
- `wind_parts_online_1403`: the joiner builds the same parts and follows the host's state; hostile definitions refused.
- Full scenario suite, boot check, fresh-clone boot check, editor screenshot in `test-results`.

**Done in the same change:** translations (all nine languages, `pf-cjk-refresh.sh`), `docs/FEATURES.md`, ADR-0026 amendment.

**Not in scope (for the triagemaster to file):** bots do not react to any `StageGust` today (`Bot.gd` looks for `gust_direction()`, the part has `push_direction()`); built-in behaviour is left alone and noted on the PR.
