Runs in latency/excluded-loaded/ met a load burst (1-min load up to 73) and are left out: M1/A run 4, M1/B run 4 and its retry.

| Case | Topo | Runs (discarded) | Creator p50 (per run) | n | >700 ms | Joiners p50 (per run) | n | >700 ms | Joiner gap p95 |
|---|---|---|---|---|---|---|---|---|---|
| check | B | 2 (0) | - | - | - | 199 (199, 199) | 194 | 8.2% | 17.0 |
| M1 | A | 4 (0) | 33 (34, 33, 33, 33) | 163 | 12.3% | 198 (199, 198, 198, 198) | 364 | 8.5% | 17.0 |
| M1 | B | 4 (0) | 148 (148, 148, 148, 132) | 154 | 5.2% | 149 (164, 149, 148, 148) | 360 | 5.3% | 17.0 |
| M1 | C | 2 (0) | 182 (182, 182) | 91 | 4.4% | 165 (165, 165) | 156 | 8.3% | 17.0 |
| M2 | A | 4 (0) | 50 (50, 50, 50, 50) | 160 | 8.8% | 265 (265, 265, 248, 264) | 359 | 4.7% | 50.0 |
| M2 | B | 4 (0) | 198 (199, 198, 181, 198) | 203 | 6.9% | 149 (149, 148, 149, 148) | 338 | 8.6% | 17.0 |
| M3 | A | 2 (0) | 33 (33, 33) | 83 | 9.6% | 199 (199, 199) | 189 | 9.0% | 17.0 |
| M3 | B | 2 (0) | 149 (149, 149) | 72 | 5.6% | 149 (149, 148) | 198 | 3.0% | 17.0 |

check/B lag: host_fps=60 host_frame_max=19 host_leg=53 relay_stall=5 | slot 0 ping=117 felt=320 fps=60 snapshot_gap=33 quiet=500 | slot 1 ping=117 felt=287 fps=60 snapshot_gap=33 quiet=500
M1/A lag: host_fps=60 host_frame_max=98 host_leg=67 relay_stall=26 | slot 1 ping=120 felt=252 fps=60 snapshot_gap=83 quiet=447 | slot 2 ping=117 felt=304 fps=60 snapshot_gap=87 quiet=450
M1/B lag: host_fps=60 host_frame_max=18 host_leg=4 relay_stall=5 | slot 0 ping=66 felt=211 fps=60 snapshot_gap=17 quiet=667 | slot 1 ping=66 felt=201 fps=60 snapshot_gap=17 quiet=667 | slot 2 ping=66 felt=199 fps=59 snapshot_gap=17 quiet=667
M1/C lag: host_fps=60 host_frame_max=25 host_leg=17 relay_stall=23 | slot 0 ping=83 felt=237 fps=60 snapshot_gap=31 quiet=750 | slot 1 ping=83 felt=249 fps=60 snapshot_gap=19 quiet=750 | slot 2 ping=83 felt=293 fps=60 snapshot_gap=27 quiet=617
M2/A lag: host_fps=20 host_frame_max=50 host_leg=54 relay_stall=5 | slot 1 ping=106 felt=319 fps=60 snapshot_gap=67 quiet=444 | slot 2 ping=150 felt=326 fps=60 snapshot_gap=67 quiet=400
M2/B lag: host_fps=60 host_frame_max=22 host_leg=4 relay_stall=5 | slot 0 ping=66 felt=233 fps=61 snapshot_gap=17 quiet=634 | slot 1 ping=66 felt=248 fps=60 snapshot_gap=33 quiet=634 | slot 2 ping=83 felt=240 fps=20 snapshot_gap=50 quiet=584
M3/A lag: host_fps=60 host_frame_max=24 host_leg=54 relay_stall=7 | slot 1 ping=233 felt=305 fps=60 snapshot_gap=167 quiet=384 | slot 2 ping=224 felt=269 fps=60 snapshot_gap=167 quiet=393
M3/B lag: host_fps=60 host_frame_max=18 host_leg=17 relay_stall=5 | slot 0 ping=66 felt=207 fps=60 snapshot_gap=33 quiet=716 | slot 1 ping=67 felt=264 fps=60 snapshot_gap=167 quiet=716 | slot 2 ping=67 felt=189 fps=60 snapshot_gap=18 quiet=716
