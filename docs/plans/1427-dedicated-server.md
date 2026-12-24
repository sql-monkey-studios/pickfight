# Plan: run Online matches on a dedicated server (#1427)

- Contract: [#1427](https://github.com/sql-monkey-studios/pickfight/issues/1427), **steps 1 to 3 only** (not duplicated here).
- Status: approved for implementation by the triagemaster (tkneeland) on 2026-12-23, after three independent reviews and one last
  text fix to section 5 (a hive call inside the ticket's scope; no member has approved it). Planned against `main` @ `f86dcd7b`.
- Run surface: local only. Nothing is deployed, and nothing paid is created.
- **Part 1** is the execution plan for this ticket. **Part 2** is what the ticket delivers (results, build
  plan, cost); its headings are fixed here and filled in from the measurements.

# Part 1: execution plan

## 1. Intent

Find out whether simulating an Online match on a hosted headless copy of the game is worth building, and
at what cost. The outputs are measurements, a build plan, a proposed ADR and a cost estimate that a member
approves or declines. No player-facing behaviour changes.

**Reduced scope of step 1.** The ticket asks for a small cloud machine and real remote clients. This work
package measures locally with emulated network legs and an emulated CPU limit. The cloud run costs money, so
it waits for the approval in step 3 (H1). The PR says `Refs #1427`, not `Closes`.

## 2. What is already known

| Fact | Source | Why it matters |
|---|---|---|
| A headless host with no player of its own already runs: `ControllerServer.go_online(url)` with match kind `""`, and the match starts when every remote seat is Ready. | The #1417/#1422 harness (`host.gd`); `ControllerServer._online_host_must_start` | The spike needs **no change to `scripts/`**. |
| Match kind `"online"` always seats the host PC and waits for its Start. | `set_match_kind`, `_online_host_must_start` | A real server needs a new seatless Online mode (build ticket). |
| A joiner's traffic crosses two legs: joiner to relay, and relay to host. | ADR-0019 | A server beside the relay removes the second leg for joiners. |
| **The room's creator has no network delay today.** As a client they get the full delay. | ADR-0019, ADR-0021 | The main trade-off. It must be measured, not only the joiners' gain. |
| Healthy local run, 25 ms each way per leg: felt delay median 199 ms, ping about 130 ms, host leg about 55-65 ms. About 10% of samples exceed 700 ms in every row. | #1422 comment and its logs | The baseline to reproduce. |
| The stream was 17,695 B/s per seat in the bandwidth scenario. | `test-results/issue-1195/pr-b/README.md` | First input for egress cost. |
| The relay averaged 7.1% and 8.4% of a core with two clients; its process used about 217-222 MB on macOS. | #1422 comment; `/private/tmp/pf1396/*.cpu` | It is already above Fly's 6.25% shared baseline and close to its 256 MB machine. |
| Fly shared vCPU: 5 ms per 80 ms (6.25%), and a new machine starts with only 5 s of burst. Performance vCPU: 100%. | [Fly CPU docs](https://docs.fly.io/machines/cpu-performance), read 2026-12-23 | A match started on demand on a shared machine would be throttled almost at once. |

**Unknown:** the cause of the bad playtest (#1422). If it was a slow joiner PC or joiner connection, a
dedicated server does not fix it. The ADR, the estimate and the decision block must all say so.

## 3. Scope

**In:** `tools/dedicated_spike.gd` (+ `.uid`), `tools/dedicated_spike.py`, `tools/dedicated_spike.Dockerfile`
(all new), `docs/adr/0027-online-matches-on-a-dedicated-server.md` (new; next free number when the PR opens),
this file, and `test-results/issue-1427/` (new).

**Out:** `scripts/`, `relay/`, `scenes/`, `controller/`, `project.godot`, `tools/scenario_runner.gd`, workflows,
`CONTEXT.md` and `docs/FEATURES.md` (nothing player-facing ships; new terms go in the ADR and reach `CONTEXT.md`
with the build), child tickets, any Fly command that creates or changes something, `fly ssh`, and traffic to the
hosted relay. If the spike seems to need a `scripts/` or `relay/` change, stop and record a `[SCOPE CHANGE]`.

Existing `test-results/` folders stay: `testing.md` says to clear the root, but the repository keeps one
folder per issue, and deleting other tickets' evidence is not this ticket's job.

## 4. Steps

**S1. Measuring tool** (first; everything depends on it)

`tools/dedicated_spike.gd` is one `extends SceneTree` script with `--role=`:
- `relay`: runs `relay/Relay.gd` unmodified, with the shortened idle sleep #1422 used on macOS.
- `host`: today's shape. Match kind `online`, the host seat on, and Start pressed through
  `apply_host_command("start")` once the expected clients are seated.
  **Choosing kind `online` connects at once**, to `--relay=` if given and otherwise to the live relay in
  `project.godot`. So this role takes its relay only from `--relay=`, never calls `go_online` itself, and quits
  before setting the match kind unless `ControllerServer.resolve_relay_url(OS.get_cmdline_user_args())` is loopback.
- `server`: the seatless host. `--embed-relay` also runs `Relay.gd` inside the same process, which stands in for
  clients connecting straight to the server without changing game code.
- `client`: the #1422 client: the real `RemoteClient.tscn`, four directions, one flip every 700 ms.
- `load`: a cheap client for the capacity runs. It joins, readies up, sends the same input at the normal rate, and
  counts snapshots, their gaps and bytes. It has no scene and no felt-delay probe.

Carry over the #1422 settings (Flatlands only, modifier rolls off, 60 fps pacing, 5 s warm-up, 60 s sample) for
latency runs. The old scripts are only in `/private/tmp/pf1422-h`, so commit what is reused. Preload by path, never
by `class_name`. Set `http_port` and `ws_port` to 0. Every role refuses a relay URL that is not `ws://127.0.0.1:<port>`.
Point `RoundManager.balance_log_path` at a temporary file, or the runs are added to the owner's real match statistics.

**Pacing.** The #1422 scripts wait for the next frame in a busy loop, which uses a whole core whatever the match
costs. Keep that only for `host`, `client` and S2's `server`, where timing matters and CPU is not reported (in S4 the two
`client`s run outside the container, so their loops do not touch its limit). In S3 and S4 the
server, relay, load clients and delay proxy must all **sleep** between frames. Check it first: an idle server must
hold 58 fps or more and use under 10% of a core. If macOS cannot do both, take the capacity figures from the
unlimited Linux run in S4 and say so.

The host seat needs its own felt-delay probe, with `RemoteClient`'s rules (at least 300 ms at rest, then the drawn
arm turning more than 0.05 rad, 2 s timeout). Without it the creator's change cannot be stated.

`tools/dedicated_spike.py` (standard library only) starts the processes, gives **each PC its own delay leg**, applies
the optional CPU limit, samples each process's CPU time and memory, counts bytes, stops everything on exit or error,
and writes one JSON file per run plus a summary table.

**S2. Latency runs.** Three players in every run, with the order mirrored. Four runs each for M1 and M2 in A
and B, two for every other cell:

| Case | A: today (player hosts, via relay) | B: server beside the relay | C: server with embedded relay |
|---|---|---|---|
| M1 healthy: 25 ms each way per PC | yes | yes | yes |
| M2 creator's PC at 20 fps | yes | yes | |
| M3 creator's connection: held for 150 ms once a second, **both directions** | yes | yes | |

The old `proxy.py` holds only traffic towards the PC, which would miss a host's late snapshots, so the new proxy
holds both ways. Use that one delay proxy for every leg, and discard and repeat a run where the server or the proxy
falls behind.

Report the **creator** and the **joiners** separately: median felt delay per run, sample count, share over 700 ms,
snapshot gap p95, and the `lag:` line.

**Check the tool first** with #1422's exact shape: a seatless `server` behind a 25 ms leg and two clients. Its median
must land within 25 ms of #1422's 199 ms, or stop and find out why. M1/A adds a host seat and a third fighter, so it
is compared with this run, not with #1422.

**S3. Capacity runs** for topologies B and C: eight fighters, the normal stage rotation, modifiers on, target 99,
five minutes, no delay legs. Two mixes: 2 load clients + 6 bots, and 8 load clients. Report CPU time per second of
play, frame time p50, p95 and max, peak memory, and bytes per seat per second. In B, report the **server and the relay
separately**, and also run the relay with no room open, so its fixed cost and its cost per room can be told apart. Seat the bots with `set_bot_count(6)` after the clients join and before they press Ready. Check every client's
health (seated, receiving snapshots) in the capacity runs. Bots
add thinking time that real players would not.

**S4. Small-machine runs on Linux.** If macOS cannot measure CPU properly in S3, add S3's capacity runs on Linux here.
 Commit the spike files first: the image is built from `git archive HEAD`, which
holds only committed files. The asset import happens in the build.

- **Shape:** topology C. The server and its embedded relay share one container, and the server reaches the relay on the
  container's own loopback. Clients run on the Mac and join through a port published on `127.0.0.1` only.
- **Load:** 2 probe `client`s (25 ms legs, sleeping proxy) + 6 bots, with S3's stages and modifiers, five minutes.
- **Limits**, as an 80 ms CPU period: none (control), 5 ms (shared 1x), 10 ms (shared 2x) and 80 ms (one full core).
  Memory is capped at 512 MB, then 1 GB if that fails.
  The CPU limit applies from process start, so start-up time is measured under it too.
- **Fit test** for one match: snapshot gap p95 no more than 17 ms (one frame) above the control's, the server holds
  58 fps or more, and, where probe clients run, the felt-delay median is within 25 ms of the control's.
- **Matches per core:** 1, 2, 3, 4, 6, 8, then 10 containers pinned to one core, each with 2 `load` clients + 6 bots.
  Stop when any container fails the fit test. The result is the last count where **all** passed. It applies only to
  machines with a full core. A shared size runs one match or none, according to its own limit above.
- **Relay alone:** `Relay.gd` in its own container with no limit, with 1 and then 4 rooms, for S5's relay cost.

Record image size and the time from process start to room code. Docker Desktop is installed but not running, so start
it first. If it cannot run, record the attempt as `BLOCKED` and use #1422's pause-the-process method, labelled as
emulation.

**S5. Cost estimate** (after S3 and S4). Re-read provider prices on the day and cite them. Show the formula and
every assumption:

- monthly cost = match machines + **relay machines** + data out + stopped-machine storage
- relay machines come from the measured fixed and per-room CPU and memory. The $2.19 relay we pay for now already runs
  above its shared CPU baseline with one two-client room, so it is not assumed to carry launch traffic.
- cost **three setups** side by side: staying player-hosted (relay only, the baseline), B and C. The figure that
  matters for the decision is the increase over the baseline.
- size machines for **peak** rooms and bill on-demand time at **average** rooms. Show both.
- data out = seats x bytes per second x seconds, plus a stated allowance for WebSocket, TLS and TCP overhead. The
  earlier 17,695 B/s counted payload only, over 3 s with 8 fighters; replace it with S3's figure. At that rate it is about 64 MB per seat-hour, or roughly
  half a cent per hour for four seats at $0.02/GB.
- machine time on a full-core machine depends mostly on **matches per core**, so give the cost at the measured value and at half of it,
  because our test core is probably faster than a hosted one.

Give two volumes, each with always-on and on-demand machines: today's playtests (assume 10 room-hours a month) and
a Steam launch (assume peaks of 100, 1,000 and 5,000 players online, average one third of peak, half playing
Online, four to a room). These are **assumptions**, not data; the owner can correct them. Include one non-Fly
provider for comparison. Fly prices read on 2026-12-23 for `iad`: shared 1x 256 MB $2.19, shared 2x 2 GB $13.39,
performance 1x 2 GB $33.00 a month or $0.0458 an hour. Compare with the launch budget (tentatively $1,000 in total,
`docs/launch/owner-decisions.md`). Region: start in `iad`, where the relay is, and say what a second would add.

**S6. ADR 0027 and Part 2** (after S5). Status **Proposed**; it says it would amend ADR-0019 (the host is a
player's PC) and ADR-0021 (the host's own seat is always on). It becomes Accepted only on a member's yes. It answers
every question below. The starting positions may change if the numbers disagree:

| Question | Starting position | Constraint found in the code |
|---|---|---|
| Room creation | The creator asks for a room and gets a code. Joining by code is unchanged. | A server process opens its own room with `{"t":"host"}`. Something must start or hand out that process. |
| Processes | One process per match. | Settings, sound, music and pause are shared across a whole process. |
| Who controls menus and settings | A "room owner" seat, passed to the earliest joiner if the owner leaves. | Remote seats never have host powers (#578, `host_slot()`), and settings are read from the host PC's own file. |
| Custom stages | The owner uploads the definition; the server checks it with `StageDef` and keeps it in memory only. | The relay drops client frames over 4,096 bytes, so uploads need another path or chunks. |
| Version matching | Exact protocol match. Keep the previous server version running until its rooms end. | Every game change on `main` is released automatically, and `PROTOCOL_VERSION` mismatches are refused. |
| Demo and full game | Separate servers, or a flag for each process. | Demo and full builds refuse each other (#447). |
| Deploys | Stop taking new rooms, let matches finish, then replace. | Rooms live only in the relay's memory. |
| Idle shutdown | Close a room with no connected human after a few minutes; cap a room's lifetime. | The relay's 600 s idle timeout never fires while a host is sending. |
| Abuse limits | A fixed cap on rooms at once, which is also the cost ceiling, plus a cap per IP. | Per-IP caps need the real IP, which is off by default on Fly (`docs/deploy.md`). |
| Player hosting as a fallback | Keep it, for outages, a full server and players who prefer it. | It works today and costs nothing more. |
| Side effects | List them: Steam invites, match statistics consent, crash reports, instant replay, privacy policy. | Steam, crash reports and replay capture are off when headless; statistics consent belongs to a host PC. |

Part 2 also lists the later build tickets in order, each with its dependency. They are **not** filed here.

**S7. PR and decision.** Open the PR with `Refs #1427`, then post the decision block (section 7) on the ticket.

## 5. How the result is judged

The measurements settle two technical questions. The other two are the owner's choice, so they are reported with
numbers and asked in the decision block, not turned into a pass mark.

**Technical conditions, fixed before measuring** (the planner's proposals). "Extra delay" is a cell's joiner median
minus the healthy (M1) joiner median **of the same topology**, so B gets no credit for its shorter path.

1. **There is a problem to fix, and B avoids it.** Judge M2 and M3 separately; the overlap test applies to A only.
   - **No problem:** A's extra delay is under 40 ms.
   - **Inconclusive:** it is 40 ms or more, but A's impaired and healthy runs overlap.
   - **Pass:** it is 40 ms or more without overlap, and B's extra delay is at most half of A's.
   - **Fail:** it is 40 ms or more without overlap, and B's is more than half.

   The condition fails if either case fails, or if both show no problem. Otherwise it passes if either case passes,
   and is inconclusive if neither does. A pass shows that a slow host or a bad host connection *would* hurt, not that
   one did: #1417 already measured about 250-265 ms for a host at 20 fps.
2. **A named machine can run a match.** Name the cheapest hosted machine, from any provider priced in S5, whose matching
   S4 limit passes S4's fit test. If the unlimited control has a snapshot gap p95 above 50 ms, the Docker setup is at
   fault and S4 is inconclusive.

Across the two conditions, fail outranks inconclusive, which outranks pass. A fail means recommending "do not build";
inconclusive means recommending waiting for #1422. If both pass, the
recommendation is to pay only for the H1 test machine, never to approve the launch cost.

**For the owner to weigh:**
- **The creator's loss:** their M1 median under B minus their M1 median under A. They have no network delay today, so
  this will be a loss. The joiners' M1 gain is shown beside it, with the note that about 50 ms of it is by design.
- **The monthly cost**, as the increase over staying player-hosted.

**What the cost is likely to look like, so nobody is surprised.** At 1,000 players online at peak, S5's assumptions give
about 42 rooms on average, or 30,000 room-hours a month. On `performance-1x` at $0.0458 an hour, billed on demand and
fully packed, machine time alone is about **$1,370 a month at one match per core, $690 at two and $340 at four**. Earlier
evidence (`test-results/issue-1195/pr-b/capture-cost.txt`, about 1.6 ms per snapshot with 8 players, 60 times a second)
puts the ceiling near ten matches per core on this Mac before any physics. At playtest volume, on-demand time costs well
under $1 a month, while one always-on machine costs $33.

This work covers topology **B** for delay. S4 measures **C**, whose process also carries the relay, so it is a cautious
stand-in for B's server. C's own delay is only measured in M1, so C is not recommended without M2 and M3 runs.

## 6. Verification

Evidence goes in `test-results/issue-1427/`, with machine, load, commit and command in each file. A change to
`scripts/`, `relay/`, the engine version or the spike files invalidates V1 to V5; a provider price change
invalidates V6.

| # | Requirement | Check | Expected | Earliest |
|---|---|---|---|---|
| V1 | Step 1: a headless match with no host player and real clients | `python3 -I tools/dedicated_spike.py smoke` (real relay, server and two `RemoteClient`s) | A round starts, both clients receive snapshots and record felt samples, no `SCRIPT ERROR`, no process left running. The `host` role started **without** `--relay=`, and with a non-loopback one, quits before connecting | S1 |
| V2 | Step 1: felt delay against today's path, same method | `... latency` | The tool check lands within 25 ms of #1422; all seven S2 cells, with the run counts in S2 | S2 |
| V3 | Step 1: CPU and memory per match | `... capacity` | The idle-server check passes; both mixes for B and C; server and relay reported separately | S3 |
| V4 | Step 1: small-machine behaviour | `... limits` | Every limit reported, or `BLOCKED` with the raw error and labelled emulation | S4 |
| V5 | Step 2: plan and ADR | Read ADR 0027 and Part 2 against the S6 table | Every ticket question answered; status Proposed; ADR-0019 and ADR-0021 named | S6 |
| V6 | Step 3: monthly cost and regions | Recompute the table from its formulas; open each price link | Figures match; baseline, B and C at both volumes, with relay machines, and the region are covered; assumptions labelled | S5 |
| V7 | Nothing paid, no game change | `git diff --stat origin/main...HEAD` and the command log | Only section 3 files; no Fly create, deploy, scale or ssh | PR |
| V8 | The repository still loads | Fresh-clone boot check from `CLAUDE.md`, plus `--check-only` on the spike script | No output from the grep | PR |

The full scenario suite is left to CI (`team-memory.md`: "No local test suite before a ship, on purpose"), although
`testing.md` lists it before a PR. This change adds only standalone tools and documents. Clean up afterwards: remove the Docker image and containers, and stop every
process the spike started. No accounts, secrets or player data are used.

**Human-gated, after this work package:**
- **H1, cloud run.** Prerequisite: a member approves the estimate. Action: approve one small test machine and a
  spending cap, and play with real remote players. Expected: felt delay and CPU agree with the local results.
  Afterwards: compare them, then delete the machine and confirm it is gone.
- **H2, #1422 playtest.** Its `lag:` lines show whether the host was the problem at all.

## 7. Decision block to post on #1427 (S7, numbers filled in)

> **Question:** Should we pay for a server that runs Online matches, starting with one small test machine?
> **Context:** what joiners gain and the creator loses, in milliseconds; the monthly increase at today's volume and at
> launch, and whether that loss and that cost are acceptable; that the results are local; and that the cause of the bad playtest is still unproven.
> **Options:** approve a test machine up to a stated monthly amount / wait for the #1422 playtest / do not build it
> **Recommended:** the option that section 5 supports.

## 8. Risks

- **The test PC runs everything at once.** Record load, mirror the order, compare medians, and discard and repeat an
  S2 run whose clients fall below 55 fps (except the slow PC in M2). After two repeats, report the cell as unreliable.
- **Emulated legs have no packet loss, and our core is not a hosted core.** Both are stated in Part 2; H1 tests them.
- **A server beside the relay does not shorten anyone's path to `iad`.** Players far from it keep that delay.

# Part 2: results, build plan and cost

Measured on 2026-12-23 on one Mac (Intel i7-9750H, 6 cores / 12 threads, 16 GB, macOS 15.8.3, Godot 4.6.2),
everything local. Raw files are in `test-results/issue-1427/`.

**No server was rented.** Wherever this part says "server", it means a server process on that one Mac, standing
in for a rented one. Nothing was created on any hosting company.

**This spike is only partly finished.** Delay (S2) is measured. Server size (S3 and S4) is **not**, so the
monthly cost below is an estimate from assumed inputs. The runs were made on `main` @ `f86dcd7b`, before the
relay connection-retry changes of #1428, which do not touch how a running match is streamed.
The spike's own files changed after the delay runs (the address its relay listens on, and fixes to the runs not
yet made). The smoke check was run again; the delay runs were not.

## Results

### Delay (S2)

Felt delay is the time from a changed input to the drawn arm turning, median in milliseconds. "A" is today
(a player hosts), "B" a server beside the relay, "C" a server with the relay inside it. Every client had
25 ms of added delay each way.

| Case | A creator | A joiners | B creator | B joiners | C creator | C joiners |
|---|---|---|---|---|---|---|
| M1 healthy | 33 | 198 | 148 | 149 | 182 | 165 |
| M2 creator's PC at 20 fps | 50 | 265 | 198 | 149 | | |
| M3 creator's connection held 150 ms each second | 33 | 199 | 149 | 149 | | |

- Four runs for each M1 and M2 cell in A and B, two for every other, 40 s of samples each (the plan said 60 s),
  72 to 364 samples per figure. Full table with run medians, counts, shares over 700 ms and snapshot gaps:
  `latency-summary.md`.
- **Tool check:** #1422's shape gave 199 ms against #1422's 199 ms.
- **Load:** the Mac was not idle. The 1-minute load was mostly about 6 to 11 (18 at the start of the last tool
  check), and another game's test suite ran during much of the hour. A burst of load (up to 73) came during three
  runs, kept in `latency/excluded-loaded/`, and the two cells were run again. Every kept run has all processes at
  full frame rate (apart from the deliberately slow creator in M2) and the delay proxy on time. `load-log.txt` has
  the load every 15 s.
- **Two runs were excluded by judgement.** Of those three, only one (M1/B run 4) broke the written rule (server
  below 58 fps, proxy late). The other two (M1/A run 4 and the first repeat of M1/B run 4) passed it and were left
  out because the 1-minute load was as high as 37 while they ran. Counting them changes no median in the table by
  more than 1 ms.
- **M3 barely shows in a median.** A 150 ms hold once a second touches a minority of inputs. It does show in the
  tail: in A the joiners' 90th percentile rose from 266 to 332 ms and their typical longest snapshot gap (median
  over players and runs) from 34 to 167 ms, while in B they were 165 ms and 36 ms. The pass rule in section 5
  uses medians, so these do not count.
- C came out 16 to 34 ms slower than B. The relay inside the server is read only once a frame there, which the
  separate relay is not.
### Capacity (S3)

**Not measured.** Only the two small checks that open the run finished. Neither full-match mix (2 load clients
+ 6 bots, or 8 load clients) wrote a result.

| Check | Loaded Mac (load 7 to 11) | Quiet Mac (load 1.8, the committed files) |
|---|---|---|
| Idle server, no room traffic: share of one core | 34% | 32% |
| Relay with no room open: share of one core, peak memory | 10%, 215 MB | 7%, 214 MB |

The idle server held 60 fps with 253 to 258 MB peak memory, but **failed** S1's check of under 10% of a core,
sleeping pacing included. Under S1's rule the capacity figures must therefore come from the unlimited Linux run
in S4. The loaded-Mac numbers are in commit `8b57e5e2`.

### Small machines on Linux (S4)

**Not run.** The container image builds (294 MB), but there is no result for any CPU limit, for matches per core
or for the relay with rooms open, and no time from process start to room code. Both remaining runs are local and
free: `python3 -I tools/dedicated_spike.py capacity --secs=300` and `... limits --secs=300`. Rebuild the image from
the committed files first.

- `cost.py` reads `capacity-B-8load-0bot.json` from the first and `relay-4room.json` and `matches-per-core.json`
  from the second. `python3 -I test-results/issue-1427/cost_check.py` checks that it picks them up, using made-up
  results in a temporary folder.
- Three faults found in review are fixed in the tool, and no full run has been made since: the relay run now opens
  every room before players join, and fails if a player leaves during the sample (tried briefly with two rooms, no
  figures kept); a failed unlimited control run now stops the CPU limits being judged, where a limited run used to
  take its place; and `limits` now writes `matches-per-core.json`.

## Recommendation

**Wait for the #1422 playtest. Do not build yet, and pay for nothing.** By section 5:

| Condition | Result |
|---|---|
| 1. There is a problem to fix, and B avoids it | **Pass.** M2: A's joiners get 67 ms slower (198 to 265, runs not overlapping) and B's do not (149 to 149). M3: no problem in medians (1 ms). |
| 2. A named machine can run a match | **Inconclusive.** S4 was not run. |

Inconclusive outranks pass, so the outcome is to wait. For the owner to weigh:

- **The creator loses** 115 ms on a healthy network (median felt delay 33 to 148 ms). **Joiners gain** 49 ms
  (198 to 149 ms), and about 50 ms of that is by design: one 25 ms leg less, each way.
- **With the creator's PC at 20 fps**, joiners go from 265 to 149 ms and the creator from 50 to 198 ms.
- **Monthly cost** over staying player-hosted: see below. It is an estimate.

## Build tickets, in order

Not filed here. Each waits for a member's yes except the first, which player hosting needs as well. Before
ticket 2, finish the local S3 and S4 runs above; they cost nothing.

| # | Ticket | Depends on |
|---|---|---|
| 1 | Relay capacity for launch: more than one relay, or a bigger one, with room codes that find the right relay. | Nothing. |
| 2 | H1: put one server on a test machine, play with real remote players, compare with this spike, delete it. | A member's approval of the cost. |
| 3 | Seatless Online match in the game: a server entry point that opens a room and starts when every seat is Ready. | 2. |
| 4 | Server CPU per match: profile it and cut it, since it sets most of the bill. | 3. |
| 5 | Room owner seat: owner token, the host's menus and settings on the client, passed on when the owner leaves. | 3. |
| 6 | Supervisor: one process per request, returns the code; room cap, per-IP cap, idle and lifetime limits, health checks. | 3. |
| 7 | Client: "Host a match" asks the supervisor, sets Steam invites from the code, falls back to player hosting. | 5, 6. |
| 8 | Custom stage upload in chunks, checked with `StageDef`. | 5. |
| 9 | Deploys: build and ship the server with each release, drain the old one, demo and full flag. | 6. |
| 10 | Match statistics consent, server logs and crash collection, privacy policy. | 5, 6. |

## Monthly cost and regions

**An estimate, not a measurement.** `python3 -I test-results/issue-1427/cost.py` prints every table (saved in
`cost.md`). It takes each input from the file the runs above write and assumes any that is missing. All but the
relay's fixed part are still assumed:

| Input | Value used | Basis |
|---|---|---|
| Matches per full core | 2, and 1 as the cautious case | Assumed. The idle server alone used a third of a Mac core. |
| Picture sent to one player | 23,695 B/s | Payload from `test-results/issue-1195/pr-b/README.md` plus 100 B for each of 60 messages (assumed). |
| Input sent by one player | 8,000 B/s | Assumed. |
| Relay, fixed and per four-player room | 7% and 5% of a core, 70% used at peak | Fixed part measured; per room assumed (#1422 saw 7 to 8% in all with two players). |
| Stopped-machine image | 0.35 GB | Assumed. |
| One DigitalOcean vCPU | the same as one Fly performance core | Assumed. |
| Volumes | playtests 10 room-hours a month; launch peaks of 100, 1,000 and 5,000 online, average a third of peak, half Online, four to a room | Assumed. |
| On demand | matches packed together; with one room at a time (playtests) its machine runs all 10 hours | Assumed. |

Prices read on 2026-12-23, `iad`: [Fly](https://fly.io/docs/about/pricing/) shared-cpu-1x 256 MB $2.19 a month,
performance-1x 2 GB $33.00 a month ($0.0458 an hour), egress $0.02/GB, stopped rootfs $0.15/GB a month;
[DigitalOcean](https://www.digitalocean.com/pricing/droplets) CPU-Optimized 2 vCPU $42 a month ($0.0625 an
hour). Shared Fly sizes are assumed unable to run a match ([CPU limits](https://fly.io/docs/machines/cpu-performance));
S4 was to test that.

Monthly total for staying player-hosted, and the **increase** for B. "On demand" runs a machine only while a
match is on; "always on" keeps enough machines for the peak. The pairs are at 2 and 1 matches per core.

| Volume | Player-hosted (relay only) | B on demand, increase | B always on, increase |
|---|---|---|---|
| Playtests, 10 room-hours | $2.26 | $0.51 | $33 |
| Launch, 100 peak | $87 | $69 to $138 | $231 to $429 |
| Launch, 1,000 peak | $568 | $690 to $1,381 | $2,078 to $4,124 |
| Launch, 5,000 peak | $2,776 | $3,451 to $6,905 | $10,326 to $20,622 |

The same increases with the match servers on DigitalOcean and the relay still on Fly. Its machines have two
vCPUs, so each holds twice as many matches as a Fly one:

| Volume | B on demand, increase | B always on, increase |
|---|---|---|
| Playtests, 10 room-hours | $0.65 | $42 |
| Launch, 100 peak | $54 to $101 | $175 to $301 |
| Launch, 1,000 peak | $537 to $1,006 | $1,412 to $2,714 |
| Launch, 5,000 peak | $2,686 to $5,030 | $6,936 to $13,488 |

- The launch budget is tentatively $1,000 **in total** (`docs/launch/owner-decisions.md`). At 1,000 players at
  peak and one match per core, one month of B on demand adds more than that on either company ($1,381 on Fly,
  $1,006 on DigitalOcean); at two per core it does not ($690 and $537).
- The increase hardly depends on the relay assumptions, since both setups carry them. It depends almost wholly on
  matches per core, which is the number still missing.
- C saves the launch relay machines but is not proposed (its delay was only measured when healthy).
- **DigitalOcean is likely cheaper than Fly for the match servers at launch volumes:** the increase is about a
  quarter lower on demand and a quarter to a third lower always on. At playtest volume Fly is cheaper. This is price
  arithmetic only. It assumes a DigitalOcean vCPU is as fast as a Fly core; neither was tried. DigitalOcean also
  bills a machine that is powered off, so "on demand" there means creating and deleting machines, which is more
  work for the supervisor, and the time a new machine takes to start is not counted. The extra distance between
  the two companies' data centres was not measured.
- **A test machine** (H1) is one performance-1x: $0.0458 an hour, $33 if left on for a whole month.
- **Regions:** start in `iad`, beside the relay. Fly's `fra` costs about 15% more per machine and `sin` about 27%
  more, and each region needs its own relay and at least one machine of its own.

## What this does not show

- **How big a server must be, and so what it costs.** S3 and S4 are unfinished.
- **The cause of the bad playtest (#1422).** A dedicated server helps when the host's PC or connection is slow.
  It does nothing for a slow joiner PC or a slow joiner connection.
- **Real networks.** The added delay has no packet loss, jitter or bandwidth limit, and the creator, the joiners
  and the server were all on one Mac.
- **A hosted machine.** No server was rented. Every measurement comes from this Mac, and a hosted core is probably
  slower.
- **Players far from the server.** A server beside the relay shortens nobody's path to `iad`.
- **C's delay** beyond the healthy case, so C is not proposed.
- **Real players.** The load clients and bots send input at the normal rate but do not play like people.
