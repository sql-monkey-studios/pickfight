# 27. Online matches on a dedicated server

- Status: Proposed
- Date: 2026-12-23
- Would amend [ADR-0019](0019-remote-pc-seats-over-a-relay.md) (the host is a player's PC) and
  [ADR-0021](0021-local-or-online-matches.md) (the host's own seat is always on in an Online match).
  It becomes Accepted only on a member's yes.

## Context

In an Online match one player's PC simulates the game. A joiner's input and picture cross two legs (joiner
to relay, relay to host), and a slow host PC or host connection slows everybody. The player who created the
room has no network delay at all. Issue #1427 asks whether a headless copy of the game on a hosted machine
should simulate Online matches instead.

The cause of the bad playtest (#1422) is still unknown. **If it was a slow joiner PC or a slow joiner
connection, a dedicated server does not fix it.**

Measurements, the recommendation and the cost are in
[the plan, Part 2](../plans/1427-dedicated-server.md#part-2-results-build-plan-and-cost). This ADR records
the design that would be built if a member says yes. So far only delay is measured: how big a server must be,
and so what it costs, is not. No server was rented: the measured "server" is a process on one Mac, standing in
for a rented one.

## Decision (proposed)

An Online match may be simulated by a **dedicated server**: a headless copy of the game with no player of its
own, on a hosted machine in the same region as the relay. Everybody in the room, the creator included, is an
ordinary remote seat. Local and Solo matches are unchanged, and phones stay refused Online.

| Question | Proposed answer |
|---|---|
| Room creation | The creator asks for a room and gets a code; joining by code is unchanged. A small supervisor on the server machine starts one server process per request. The process opens its own room on the relay with `{"t":"host"}` and hands its code back to the creator. |
| Processes | One process per match. Settings, sound, music and pause are shared across a whole process. |
| Who controls menus and settings | A new **room owner** seat: the creator, proven by a token the supervisor issued, and passed to the earliest joiner if the owner leaves. Today remote seats never have host powers (#578, `host_slot()`) and settings come from the host PC's own file, so the owner's choices are sent to the server, which holds them for that room only. |
| Custom stages | The owner uploads the definition; the server checks it with `StageDef` and keeps it in memory only. The relay drops client frames over 4,096 bytes, so the upload is sent in numbered chunks under that size (no relay change), with a total size limit. |
| Version matching | Exact `PROTOCOL_VERSION` match. Every change on `main` is released automatically and mismatches are refused, so the previous server version keeps running until its rooms end. |
| Demo and full game | One server build with a flag for each process, set by the supervisor from the creator's build. Demo and full builds keep refusing each other (#447). |
| Deploys | Stop giving out new rooms, let running matches finish (up to the room lifetime cap), then replace. Rooms live only in the relay's memory. |
| Idle shutdown | A server closes its room and exits after 5 minutes with no connected human, and every room has a lifetime cap (proposed 3 hours). The relay's 600 s idle timeout never fires while a host is sending. |
| Abuse limits | A fixed cap on rooms at once, which is also the cost ceiling, plus a cap per IP at the supervisor. Per-IP caps need the real client IP, which is off by default on Fly (`docs/deploy.md`). |
| Player hosting as a fallback | Kept: for server outages, a full server and players who prefer it. It works today and costs nothing more. |

New terms, which reach `CONTEXT.md` with the build: **Dedicated server**, **Room owner**, **Supervisor**.

### Side effects

- **Steam invites and presence** are off when headless. The creator's own game has to set them from the code
  the supervisor returns.
- **Match statistics** consent belongs to a host PC today. A server needs the room owner's (or each player's)
  consent passed to it, and must send nothing without it.
- **Crash reports** are off when headless. A server needs its own log collection.
- **Instant replay** capture is off when headless; each client's own replay (#976) is unaffected.
- **Privacy policy** must say that match data, player names and custom stages now pass through and are
  processed on a server the studio runs.
- **Online joiners see what the host sees** still holds: the server simulates and every player is a client.
  Screens that only the host PC draws today must exist on the client, and the client must get the owner's menus.

## Consequences

- Joiners lose one network leg. The creator gains the full network delay they do not have today.
- A slow PC or a bad connection at the creator's end stops slowing everybody else.
- The studio pays for machines and egress per match, and runs a service that can be down, full or abused.
- Which company hosts the match servers is open. The estimate has DigitalOcean cheaper than Fly (where the relay
  runs) at launch volumes, on price arithmetic alone.
- Game releases must deploy the server as well as the client.

## Alternatives considered

- **Stay player-hosted.** Costs only the relay. Keeps the host as a single point of slowness.
- **Embed the relay in the server process** (clients connect straight to the server). One hop fewer and one
  service fewer, but it changes how room codes are found when there is more than one machine. Its delay was
  only measured in the healthy case, so it is not proposed.
- **Client-side prediction.** Would hide delay for everyone, but Godot's physics does not replay identically
  across machines (ADR-0019), and it is a far larger change.
