ESTIMATE. Assumed, not measured: bytes per player (capacity-B-8load-0bot.json); relay cost per room (relay-4room.json); matches per core (matches-per-core.json).

Inputs: down_bytes_per_seat_sec=23695, up_bytes_per_seat_sec=8000, relay_fixed_cores=0.066, relay_cores_per_room=0.05, rooms_per_relay_core=12, matches_per_core=2

Matches per core: 2

| Volume | Peak / average rooms | Player-hosted (baseline) | B always-on | B on-demand | C always-on | C on-demand |
|---|---|---|---|---|---|---|
| Playtests, 10 room-hours | 1 / 0.014 | $2.26 | $35.26 (+$33.00) | $2.77 (+$0.51) | $35.26 (+$33.00) | $2.77 (+$0.51) |
| Launch, 100 peak | 13 / 4.17 | $86.54 | $317 (+$231) | $156 (+$69.05) | $254 (+$167) | $91.78 (+$5.24) |
| Launch, 1,000 peak | 125 / 41.7 | $568 | $2,647 (+$2,078) | $1,259 (+$690) | $2,286 (+$1,718) | $898 (+$329) |
| Launch, 5,000 peak | 625 / 208 | $2,776 | $13,102 (+$10,326) | $6,227 (+$3,451) | $11,355 (+$8,579) | $4,480 (+$1,704) |

Matches per core: 1

| Volume | Peak / average rooms | Player-hosted (baseline) | B always-on | B on-demand | C always-on | C on-demand |
|---|---|---|---|---|---|---|
| Playtests, 10 room-hours | 1 / 0.014 | $2.26 | $35.26 (+$33.00) | $2.77 (+$0.51) | $35.26 (+$33.00) | $2.77 (+$0.51) |
| Launch, 100 peak | 13 / 4.17 | $86.54 | $515 (+$429) | $225 (+$138) | $452 (+$365) | $161 (+$74.31) |
| Launch, 1,000 peak | 125 / 41.7 | $568 | $4,693 (+$4,124) | $1,949 (+$1,381) | $4,332 (+$3,764) | $1,588 (+$1,020) |
| Launch, 5,000 peak | 625 / 208 | $2,776 | $23,398 (+$20,622) | $9,680 (+$6,905) | $21,651 (+$18,875) | $7,934 (+$5,158) |

Machines and data at 2 per core:

| Volume | Match machines (peak) | Relay machines | Data out in B, GB a month |
|---|---|---|---|
| Playtests, 10 room-hours | 1 | 1 | 3.4 |
| Launch, 100 peak | 7 | 2 | 1,023.6 |
| Launch, 1,000 peak | 63 | 11 | 10,236.2 |
| Launch, 5,000 peak | 313 | 53 | 51,181.2 |

B with match servers on DigitalOcean (2 vCPU each). Matches per core: 2, per machine: 4

| Volume | Match machines (peak) | B always-on | B on-demand |
|---|---|---|---|
| Playtests, 10 room-hours | 1 | $44.28 (+$42.02) | $2.91 (+$0.65) |
| Launch, 100 peak | 4 | $261 (+$175) | $140 (+$53.72) |
| Launch, 1,000 peak | 32 | $1,981 (+$1,412) | $1,106 (+$537) |
| Launch, 5,000 peak | 157 | $9,712 (+$6,936) | $5,462 (+$2,686) |

B with match servers on DigitalOcean (2 vCPU each). Matches per core: 1, per machine: 2

| Volume | Match machines (peak) | B always-on | B on-demand |
|---|---|---|---|
| Playtests, 10 room-hours | 1 | $44.28 (+$42.02) | $2.91 (+$0.65) |
| Launch, 100 peak | 7 | $387 (+$301) | $187 (+$101) |
| Launch, 1,000 peak | 63 | $3,283 (+$2,714) | $1,574 (+$1,006) |
| Launch, 5,000 peak | 313 | $16,264 (+$13,488) | $7,806 (+$5,030) |
