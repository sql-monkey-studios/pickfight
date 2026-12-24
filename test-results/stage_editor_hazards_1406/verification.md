# Verification: custom-stage hazards and breakable floors (#1406)

Code verified at 147d6bea (base 2d1ccb54). Windows 11, Godot 4.6.2, headless, `--fixed-fps 60`.

## Full suite, four fresh clones (`tools/list_scenarios.sh <i> 4`)

| Shard | Result |
|---|---|
| 0 | 367 passed, 1 failed |
| 1 | 368 passed, 0 failed |
| 2 | 367 passed, 1 failed |
| 3 | 362 passed, 6 failed |

The 8 failures:
- `flail_ball_does_not_clip_head`, `career_phone_page_shows_compact_line_and_expands_503`: fail with the same message on the base commit.
- Six `dev_call_record_*_1412`: this PC has no `unzip`, so the call recorder cannot install.

## Criteria

| Done when | Verdict | Evidence |
|---|---|---|
| Placed, tuned, saved, test-played | PASS | `stage_editor_hazards_1406`; screenshots here |
| Played Online, breaking and returning in step | PASS | `hazards_online_1406` (joiner fed the host's state; no two-machine play) |
| Each part's effect, the reset, the spawn warning | PASS | `custom_hazards_act_on_fighter_1406`, `custom_breakables_break_and_return_1406`, `custom_hazards_reset_each_round_1406`, `stage_editor_hazard_warnings_1406` |
| Stage file is data; schema 1 still opens | PASS | `stage_def_hazards_1406` and the existing stage file scenarios |

`turned_hazards_avoided_1406`, `custom_ledge_waits_for_room_1406`, `custom_rock_width_landing_1406`,
`stage_editor_rock_landings_1406` cover the review findings.
