# 1410: hills, goals and flags in the stage creator

Status: **approved** by the triagemaster (tkneeland, 2026-12-24) under the hive's decide-alone rule: every open choice is inside the ticket's scope.
Contract: issue #1410 (`gh issue view 1410 -R sql-monkey-studios/pickfight --json title,body,comments`). The issue wins over this plan.
Fixed comparison SHA: 592e297e (origin/main). Branch: `feat/issue-1410-stage-mode-objects`.

## Decisions

- **Mode objects are catalogue parts in the Markers tab.** `Goal` and `Base` are sized, not
  rotatable, minimum 96 x 96, default 182 x 170 and 308 x 180. `Flag`, `BallSpawn` and
  `HillSpot` are points. `Goal`, `Base` and `Flag` have a required `team` choice (`red`, `blue`).
  Cost 0, but they count towards `MAX_PARTS`. Selection, resize, undo, clipboard, mirror,
  validation and Online then come from the existing part code.
- **Format.** Schema stays 2. One new optional top-level bool, `hill_moves`, written only when
  true and ignored in a schema 1 file. `ControllerServer.PROTOCOL_VERSION` goes 14 to 15: an older
  joiner refuses unknown part types, so it must be refused at join.
- **Limits.** One `StageDef.mode_fault(parts)`: one Goal, Flag and Base per team, one BallSpawn,
  8 hill spots. Used by `validate()`, placing, paste, duplicate, mirror and `set_param()`. Each has
  its own reason text.
- **What a mode needs.** One `StageDef.mode_missing(def, mode_id)` returns reason keys; the editor
  and the builder both read it.
  - King of the Hill: 1 hill spot, or 2 when the hill moves.
  - Soccer: both goals and the ball; Red's goal left of the ball and Blue's right; a player spawn
    on each side of the ball.
  - Capture the Flag: both flags and both bases; Red's flag and base left of Blue's; a player
    spawn on each side of the flags' midpoint.
  - The side rules come from `ModeKit.place_teams()`: team 0 always starts on the left, and a side
    with no spawn puts players at a fixed point that may have no floor. Use its own test (a spawn
    exactly on the centre counts as right). In Soccer a spawn inside either goal does not count,
    as `Soccer.gd` discards it.
  - No instant scores: the ball must be outside both goals, and each flag more than
    `CaptureTheFlag.TOUCH_RADIUS` from the enemy base.
  - Every object the mode needs must be inside the stage's view: the ball and dropped flags reset
    beyond it, so a goal out there could never be scored in.
- **Ticking.** `offered_modes()` gains Soccer and Capture the Flag (Stock stays out). `set_mode()`
  refuses to tick a mode with anything missing; Setup shows its button disabled with the missing
  list beneath. A ticked mode's button always works, so an unmet tag can be taken off. If an edit
  (delete, move, a spawn removed, `hill_moves` on, Large to Normal) breaks a mode that was ticked and complete, it is
  unticked in the same undo step and the editor says so. One helper does this, called from
  `_record()` and from the two joined-edit paths that skip it (held arrow keys, slider runs).
- **Files whose tag is already unmet** (hand-written, or King of the Hill stages from #1409) still
  validate, open, play and save, and keep the tag. The builder leaves an unmet Soccer or CTF tag
  out of `mode_weights`, so such a stage is never dealt in that mode; with no usable tag left it
  leaves `mode_weights` empty, so the stage is not made rarer elsewhere. King of the Hill keeps its
  existing fallback hill.
- **Building.** Nodes are named `Goal0/1`, `Base0/1`, `Flag0/1`, `BallSpawn`, `HillSpot0..7` (list
  order; the first is where the hill starts), which `Stage.gd` already reads. Goals and bases are
  `Area2D` with their own `RectangleShape2D` per instance and the built-in stages' tints; the
  others are `Marker2D`. `Stage._mark_team_zones()` adds the letters.
- **Only the mode being played shows its objects.** For a custom stage, `RoundManager._swap_stage()`
  builds the round's stage from `StageDef.for_mode(def, game_mode)`, which leaves out the other
  modes' objects, and shares that same definition. Host and joiner must build from the identical
  list: parts are named `Part%d` by their place in it, and Online part ids are hashes of those
  names. Never remove nodes after building. The rotation keeps the full packed scene.
- **Hills need floor.** `KingOfTheHill._keep_hill_off_pits()` moves or drops a spot without enough
  floor. The editor warns about such a spot using the same rule (`is_standable()`: 3 of 5 samples, the centre
  among them, within 200 px);
  it does not block the tick. It warns the same way about a ball or flag inside solid ground.
- **Mode objects are never ground.** One `StageDef.is_mode_object(type)` keeps them out of
  `_solid_outline()`, weapon and crush warnings, rock and teleporter checks, bot surfaces and
  mirror terrain rules. Canvas picking takes them after solid parts.
- **Teams while editing.** A new Goal, Flag or Base takes the team for its side of x = 0, else the
  other; with both placed it is refused with a reason. Duplicate and paste do the same.
  Changing one object's team swaps its counterpart's in the same undo step, so the choice always works. A mirrored or
  flipped object swaps team only when it lands on the other side of x = 0: a goal flipped in place
  keeps its team, and a red and blue pair flipped about the centre swap places and keep their left
  and right teams. The one ball is never copied and gets no mirror image (as a gust), but can be
  flipped. Canvas and side panel show the team letter
  through `TeamBadge.gd`, the flag through `CaptureTheFlag.build_flag()`, the hill through
  `KingOfTheHill.draw_hill()` at `radius_for_view()`.
- **Stage lists.** `HostSettings` gets `custom_mode_stages` (mode id to stage names), filled by the
  `StageRotation.scenes` setter from `Stage.names_mode()`. `stages_for_mode()` and
  `_mode_has_stage()` add those for Soccer and CTF. Customs stay in the general lists too, and stay
  off until the host switches them on; `fallback_stages_for()` is unchanged.
- **Hill at the centre.** `KingOfTheHill.gd` uses `Vector2.ZERO` as "no hill yet", so a first spot
  at (0, 0) is ignored. Replace the sentinel with a bool.
- **Test play in a mode.** `StageTestPlay.start(tree, stage, state, mode = "")` with a static
  `mode`; an incomplete mode is refused. Setup has a "Test in" row: Classic plus the ticked modes,
  kept in editor state, never in the file. `mode` is cleared wherever `def` is. In a test play
  only, `RoundManager._latch_game_mode()` takes that mode, `_requested_team_mode()` is true when it is `teams_only`, and
  `_requested_team_count()` is 2. It never uses the server's `gamemode` or `mode` commands, which
  can save over the host's own choices.

## Decisions the issue does not settle, for the approver

1. Ticking asks for more than presence: Red's side on the left, a usable spawn on each side, no
   instant scores, everything in view.
2. An edit that breaks a ticked mode unticks it.
3. Other modes' objects are left out of a round.
4. Stages with an unmet tag keep it; an unmet Soccer or CTF tag is never listed or dealt.
5. A hill without floor, or a buried ball or flag, only warns.
6. A complete Soccer or CTF stage can still be switched on for the general modes too.
7. At most 8 hill spots, and the files outside the ticket's Touches below.

## Files

In the ticket's Touches: `StageEditor.gd`, `StageDef.gd`, `StageBuilder.gd`, `StageRotation.gd`,
`HostSettings.gd`, `StageTestPlay.gd`, `docs/FEATURES.md`.

Needed but **not in Touches**: `RoundManager.gd` (test-play mode, building the round's stage for its mode),
`KingOfTheHill.gd` (centre hill), `StageMirror.gd` (team swap), `StagePreviews.gd`,
`BotRoutes.gd` (only if it reads parts by type), `ControllerServer.gd` (protocol number), new
`scenes/parts/` scenes with one script, `art/stage_parts/*.svg`, `translations/strings.csv` and the
CJK font subsets, `tools/scenario_runner.gd`, `CONTEXT.md`, ADR-0026 (amendment: customs are offered
in Soccer and CTF once complete). Check open issues' Touches for these before starting.

Out of scope: Stock, Hot Potato, more than two teams, new mode rules, changes to built-in stages,
sharing stages.

## Deliverables

Sequential: both touch `StageDef.gd` and the runner.

1. **D1 data and play.**
   1. `StageDef`: catalogue (new types `placeable: false` until D2, so D1 passes the palette
      scenarios), `hill_moves`, `mode_fault`, `mode_missing`, `is_mode_object`, `for_mode`.
   2. Part scenes, `StageBuilder`, `StagePreviews`, the `KingOfTheHill` fix, protocol 15.
   3. `HostSettings`, `StageRotation`, `RoundManager`, `StageTestPlay`.
   4. ADR-0026 and `CONTEXT.md`; D1 scenarios.
2. **D2 editor.** Needs D1.
   1. Make the types placeable, with icons and labels. Placing, drawing, picking, team choice, limits on every edit path, mirror.
   2. Setup: mode buttons, missing list, moving hill, "Test in"; untick on break.
   3. Remaining translations, nine languages; `docs/FEATURES.md`; fix the stale header comment.
   4. D2 scenarios and screenshots.

Existing scenarios to update; do not weaken them:

- **In D1:** `stage_editor_mirror_once_1408` places every type without checking `placeable`; make it
  skip types that are not placeable, except `Polygon`, which it builds itself. Keep its count floor.
- **In D2:** `stage_editor_modes_1409` (offered modes, Soccer refused, King of the Hill ticked with
  no hill); the two `palette_items("Markers")` checks, one in `stage_editor_weapon_spawns_1402`; and
  the loops over every placeable part (`stage_editor_every_placeable_part_1398`,
  `stage_editor_multiselect_1408`, `stage_editor_mirror_once_1408`), which now cover the mode
  objects and need the one-per-team and one-ball results spelled out.

## Verification map

Run surface is the local Godot 4.6.2 runner with real physics, the real builder and a real
`RemoteClient`; no external services. Command for a scenario row:
`godot --headless --fixed-fps 60 --path . -s tools/scenario_runner.gd -- --scenarios=<names>`.
Output goes to `test-results/1410/scenarios.txt`. New names end in `_1410`.

| Criterion | Scenario or check, and expected result | Earliest | Rerun after a change to |
|---|---|---|---|
| D1a each mode built, saved, switched on, won offline | `custom_{koth,soccer,ctf}_stage_won_1410`: build through the editor's seams, save, reload, switch on, play to a win. The win comes from play (the ball entering the built goal, a flag touched and carried into the built base, a player standing on the placed hill), never from calling `score_goal()`, `take_flag()` or `capture()` | D2 (D1 with a hand-written file) | def, builder, settings, rotation, mode scripts |
| D1b the same Online | `custom_{koth,soccer,ctf}_stage_online_1410`: host plays to a win; the client's rebuilt stage has the same objects, letters and hill. Soccer also goes custom, built-in, custom before the win. Same rule for how the win comes | D1 | def, builder, `RoundManager`, protocol |
| D2 the missing list | `stage_editor_mode_missing_1410`: each missing item listed alone and together, including a spawn only inside a goal, ball in a goal, flag in or just outside the enemy base, a goal outside the view, Large to Normal; tick refused, then allowed; an unmet tag can be unticked | D2 | `mode_missing`, Setup |
| Listed but off | `custom_mode_stage_lists_1410`: in its mode's list, off by default; an unmet Soccer or CTF tag is not listed (King of the Hill lists every custom, as now) | D1 | settings, rotation |
| Test play in a mode | `stage_test_play_mode_1410`: each mode starts, two teams with players on both when needed, host's saved mode and team settings unchanged; Classic after Soccer is Classic | D1 | `StageTestPlay`, `RoundManager` |
| Limits on both sides | `stage_def_mode_objects_1410`: each bad case refused with its reason, by `validate()` and by the client's `stage_def` handler; `PROTOCOL_VERSION >= 15` | D1 | `StageDef` |
| Only the played mode's objects show | `mode_objects_hidden_elsewhere_1410`: Classic round, host and client | D1 | `for_mode`, `RoundManager` |
| Online parts stay in step | `mode_objects_part_ids_online_1410`: a moving part listed after two goals, played in Classic; same part id and position on host and client | D1 | builder, `for_mode`, `RoundManager` |
| Hill at (0, 0) | `koth_hill_at_centre_1410` | D1 | `KingOfTheHill` |
| Unmet tags survive | `stage_editor_unmet_tag_kept_1410`: a King of the Hill stage with no hill and a Soccer stage with no goals: an unrelated edit, undo, redo, save and reload keep the tag; the first plays its fallback hill, the second is not dealt in Soccer | D2 | untick helper, builder |
| Schema 1 opens, plays, saves | existing schema 1 stage scenarios; one with `hill_moves` ignores it | D1 | `StageDef` |
| One undo step per edit, including untick | `stage_editor_mode_objects_1410`: place, move, resize, team, delete, paste, mirror; undo and redo each; a held-key nudge that breaks Soccer; a team swap with mirror on and off; ball with copy-half and mirror mode; a flipped goal pair | D2 | editor |
| Editor matches the round | `stage_editor_mode_objects_match_1410`: size, place and team against the built stage, and the hill against `hill_position` in a running round, plus the warning for a spot over a central gap; screenshots of the three modes in editor and round | D2 | editor drawing, part scenes |
| Text and docs | nine languages, side panel fits 876 px, `bash tools/game/pf-cjk-refresh.sh`; FEATURES.md in the diff | D2 | strings |
| Gate | `--import` then boot check; runner parse check; fresh-clone check; every `stage_`, `custom_`, `koth_`, `soccer_`, `ctf_` and `online_` scenario locally; full suite in CI | each deliverable | anything |

`testing.md` asks for a local full suite before a PR; `team-memory.md` says CI is the gate on
purpose. This plan follows team memory.

**Human check:** a real Online match on two computers for one custom stage per mode, if the owner
wants it; the scenarios use a real client but one machine. Otherwise no criterion needs a person.

**Fixtures and cleanup.** Scenarios save stages under a temporary folder and point settings at a
temp file, never the real `user://`. Reset `StageTestPlay` statics after use. Clearing
`test-results/` is skipped, as in #1401: it holds other tickets' evidence. Record the deviation.

**Baseline seen while planning** (592e297e, after `--import`; candidate only, D1 and D2 invalidate
it): boot check clean; 10 of 10 nearby scenarios passed, including `stage_editor_modes_1409`,
`stage_test_play_round_trip_1047` and `online_ctf_flags_drawn_like_host_976`.

## Repository rules for workers

Preload by path, never by `class_name`. The runner is append-only: names at the end of
`SCENARIO_NAMES`, cases before the last `_:` arm, functions at the end. Run `--import` first in a
fresh worktree. The PR is `conflict-risk`, so the triagemaster merges it.
