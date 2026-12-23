# Plan: record the game screen for a recorded dev call (#1412)

Contract: sql-monkey-studios/pickfight#1412. Recorder: claude-hive `call-recorder-v1.0.0` (`game-recorder/README.md`).
One deliverable, one Sonnet worker, sequential.

## Decisions
- **Pinned fetch.** `tools/fetch_call_recorder.sh` installs the release (sha256 `91f05423…e2b2`) into the git-ignored
  `addons/call_recorder/`. `tools/fetch_sentry.sh` calls it, so `release.yml` installs it before export without a
  workflow edit (this account's token has no `workflow` scope).
- **No autoload.** `project.godot` cannot name a script that CI and fresh clones do not have. `DevCall` (which lives
  under the `Sfx` autoload for the whole run) adds the recorder as its child when the addon is there and the run is not
  a `-s` script.
- **Consent box** is the addon's own, with its exact label, in the Dev call section. The code field turns secret while
  joined, so the code is not in the video.
- **Call state:** confirmed → `call_confirmed(code, name)`; left or ended → `call_ended()`.
- **Online first:** `hold_uploads(true)` while an Online match is in countdown, playing or round end (host and joiner);
  a 2 s round end is too short to upload in. The addon's own limits on a hold are listed in FEATURES.
- **Pointer ring** is made transparent while the mouse is captured, or it would sit mid-screen during play.
- `CallLink.gd` needs no change. macOS minimum stays 10.12 for x86_64: an older Mac runs the game without the recorder.

## Verification map
| Criterion (Done when) | How | Evidence |
|---|---|---|
| macOS and Windows builds each record a match watchable from the notes at the right moment | Exported macOS build records to claude-hive's local call hub; Windows export ships the DLL. The real-call check is at the next dev call (`tkneeland/claude-hive:D4`) | `test-results/1412/` |
| Frame time and online delay with and without recording are in the PR | `tools/record_probe.gd`: a host and two joiners on this Mac, recording off then on | `test-results/1412/`, PR body |
| Scenarios cover unticked default, Stop, a call that ends, a full hub | `dev_call_record_*_1412` in `tools/scenario_runner.gd` (real addon scripts, fake encoder and transport) | CI `scenarios` |

Deviation from `docs/agents/testing.md`: `test-results/` is not cleared first; it holds other tickets' committed evidence.
