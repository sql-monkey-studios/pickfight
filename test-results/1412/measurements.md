# What recording costs a dev call (#1412)

Measured with `tools/record_probe.gd`: one host and two Online PC joiners (8 fighters, Battlefield) on one Intel i7
MacBook Pro (AMD 5300M, ANGLE), through a local relay and a local copy of the hive hub. Each run times a phase with the
box unticked, then one with it ticked.

**Read these as inconclusive.** The machine was busy and slow without the recorder, "on" was often faster than "off",
and a control run with the box never ticked moved from 25 to 38 ms by itself. The upload went over loopback, so nothing
here says what it does to a real uplink.

## Summary

| Run | Box | Frame ms mean / p95 | Frames recording | Joiner delay_ms mean (each) |
|---|---|---|---|---|
| battery, maximized 3584x1958 | off | 142.6 / 245.1 | 0 | 115, 115 |
| battery, maximized | on | 184.7 / 287.8 | 7 (gave up: too slow) | 135, 133 |
| battery, 1280x720 | off | 83.7 / 198.0 | 0 | 87, 88 |
| battery, 1280x720 | on | 53.9 / 108.2 | 1705 (gave up) | 68, 68 |
| battery, 640x360 | off | 83.0 / 183.5 | 0 | 84, 84 |
| battery, 640x360 | on | 34.6 / 58.7 | 4421 (whole phase) | 68, 67 |
| mains, 1280x720 | off | 136.9 / 231.0 | 0 | 101, 102 |
| mains, 1280x720 | on | 114.9 / 211.4 | 114 (gave up) | 102, 102 |
| mains, 640x360 | off | 117.4 / 211.0 | 0 | 111, 108 |
| mains, 640x360 | on | 93.4 / 169.7 | 20 (gave up) | 98, 97 |

The recorder's "too slow" stop is claude-hive#659.

## battery: maximized

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (3584, 1958), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
PROBE: 179 s: the recorder says: screen recording stopped: this computer is too slow
[CallRecorder] seq=0 at=1798039457310 status=200 action=ok
PROBE: the encoder's own counts, last seen: { "running": true, "finished": false, "reason": "", "captured": 55, "dropped": 0, "encoded": 54, "main_us": 168222, "main_worst_us": 8541, "gpu_us": 0, "gpu_timed": 0, "encoder_cpu_us": 60080, "process_cpu_us": 136980351, "encoder": "hardware allowed", "width": 854, "height": 480 }
PROBE: uploads still pending after the call: 0
PHASE box unticked: 129 s, 905 frames, host frame ms mean 142.55 p50 147.83 p95 245.10 p99 277.26 max 313.34, recording on 0 of them, 2 new rounds, host's worst joiner delay_ms 255
  Joiner1: delay_ms mean 114.6 max 196 (124 samples), stalls 39, 7.0 snapshots/s, in the call true
  Joiner2: delay_ms mean 114.9 max 196 (124 samples), stalls 40, 7.0 snapshots/s, in the call true
PHASE box ticked: 131 s, 709 frames, host frame ms mean 184.71 p50 159.75 p95 287.81 p99 316.36 max 382.26, recording on 7 of them, 1 new rounds, host's worst joiner delay_ms 246
  Joiner1: delay_ms mean 134.6 max 246 (125 samples), stalls 124, 5.4 snapshots/s, in the call true
  Joiner2: delay_ms mean 132.8 max 246 (125 samples), stalls 125, 5.4 snapshots/s, in the call true
events: [{"player":"Host·7f7f","start":169959,"kind":"recording"},{"player":"Host·7f7f","start":179765,"kind":"stopped"}]
segment {"id":"2ec2c57829400544a31e93715cd82e4c","seq":0,"call_at":169959,"dur":9806,"bytes":577117,"type":"video/mp4"}
```

## battery: w1280

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (1280, 720), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
PROBE: 266 s: the recorder says: screen recording stopped: this computer is too slow
[CallRecorder] seq=0 at=1798039784009 status=200 action=ok
PROBE: the encoder's own counts, last seen: { "running": true, "finished": false, "reason": "", "captured": 668, "dropped": 0, "encoded": 667, "main_us": 1099460, "main_worst_us": 9447, "gpu_us": 0, "gpu_timed": 0, "encoder_cpu_us": 523703, "process_cpu_us": 210386524, "encoder": "hardware allowed", "width": 854, "height": 480 }
[CallRecorder] seq=1 at=1798039844074 status=200 action=ok
PROBE: uploads still pending after the call: 0
PHASE box unticked: 127 s, 1522 frames, host frame ms mean 83.70 p50 52.82 p95 197.96 p99 238.75 max 348.42, recording on 0 of them, 2 new rounds, host's worst joiner delay_ms 253
  Joiner1: delay_ms mean 87.4 max 253 (123 samples), stalls 21, 11.9 snapshots/s, in the call true
  Joiner2: delay_ms mean 88.1 max 253 (123 samples), stalls 22, 11.9 snapshots/s, in the call true
PHASE box ticked: 124 s, 2301 frames, host frame ms mean 53.89 p50 46.16 p95 108.21 p99 148.15 max 202.92, recording on 1705 of them, 1 new rounds, host's worst joiner delay_ms 151
  Joiner1: delay_ms mean 67.8 max 192 (121 samples), stalls 1, 18.5 snapshots/s, in the call true
  Joiner2: delay_ms mean 67.5 max 179 (121 samples), stalls 1, 18.6 snapshots/s, in the call true
events: [{"player":"Host·2e99","start":177257,"kind":"recording"},{"player":"Host·2e99","start":267860,"kind":"stopped"}]
segment {"id":"30a5ccc094ef1719b22e027720039f61","seq":0,"call_at":177257,"dur":59961,"bytes":3757962,"type":"video/mp4"}
segment {"id":"1268fb4679b9d2ad92a722c7c63b6384","seq":1,"call_at":237333,"dur":30527,"bytes":1822159,"type":"video/mp4"}
```

## battery: w640

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (640, 360), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
[CallRecorder] seq=0 at=1798040157613 status=200 action=ok
PROBE: the encoder's own counts, last seen: { "running": true, "finished": false, "reason": "", "captured": 2368, "dropped": 0, "encoded": 2367, "main_us": 2173200, "main_worst_us": 38521, "gpu_us": 0, "gpu_timed": 0, "encoder_cpu_us": 1232839, "process_cpu_us": 267023854, "encoder": "hardware allowed", "width": 640, "height": 360 }
[CallRecorder] seq=1 at=1798040217573 status=200 action=ok
[CallRecorder] seq=2 at=1798040277636 status=200 action=ok
PROBE: uploads still pending after the call: 0
PHASE box unticked: 158 s, 1907 frames, host frame ms mean 83.04 p50 58.08 p95 183.48 p99 210.03 max 344.28, recording on 0 of them, 2 new rounds, host's worst joiner delay_ms 176
  Joiner1: delay_ms mean 84.1 max 153 (151 samples), stalls 17, 12.1 snapshots/s, in the call true
  Joiner2: delay_ms mean 83.6 max 176 (153 samples), stalls 20, 12.1 snapshots/s, in the call true
PHASE box ticked: 153 s, 4421 frames, host frame ms mean 34.59 p50 32.10 p95 58.74 p99 94.41 max 147.29, recording on 4421 of them, 2 new rounds, host's worst joiner delay_ms 163
  Joiner1: delay_ms mean 68.1 max 163 (150 samples), stalls 0, 29.0 snapshots/s, in the call true
  Joiner2: delay_ms mean 66.8 max 163 (149 samples), stalls 0, 29.1 snapshots/s, in the call true
events: [{"player":"Host·38ac","start":209602,"kind":"recording"},{"player":"Host·38ac","start":371347,"kind":"stopped"}]
segment {"id":"d7dbb72c860115ce8afaaed6ae52daf1","seq":0,"call_at":209602,"dur":60013,"bytes":2840806,"type":"video/mp4"}
segment {"id":"2d68055f055ea0c5c0d37f18fb2ba3b0","seq":1,"call_at":269569,"dur":60060,"bytes":3528651,"type":"video/mp4"}
segment {"id":"d07fca25729a50979747a799899000f5","seq":2,"call_at":329637,"dur":41710,"bytes":2634113,"type":"video/mp4"}
```

## battery: w640-norec

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (640, 360), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
PROBE: the encoder's own counts, last seen: {  }
PROBE: uploads still pending after the call: 0
PHASE box unticked: 153 s, 6100 frames, host frame ms mean 25.15 p50 21.28 p95 55.45 p99 121.04 max 199.61, recording on 0 of them, 2 new rounds, host's worst joiner delay_ms 179
  Joiner1: delay_ms mean 89.8 max 179 (147 samples), stalls 0, 35.2 snapshots/s, in the call true
  Joiner2: delay_ms mean 54.5 max 135 (151 samples), stalls 1, 35.2 snapshots/s, in the call true
PHASE box unticked again: 155 s, 4113 frames, host frame ms mean 37.67 p50 34.23 p95 100.92 p99 150.63 max 412.19, recording on 0 of them, 3 new rounds, host's worst joiner delay_ms 255
  Joiner1: delay_ms mean 93.9 max 255 (147 samples), stalls 6, 24.6 snapshots/s, in the call true
  Joiner2: delay_ms mean 54.9 max 104 (152 samples), stalls 5, 24.6 snapshots/s, in the call true
events: []
```

## mains: w1280

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (1280, 720), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
PROBE: 152 s: the recorder says: screen recording stopped: this computer is too slow
[CallRecorder] seq=0 at=1798042027135 status=200 action=ok
PROBE: the encoder's own counts, last seen: { "running": true, "finished": false, "reason": "", "captured": 179, "dropped": 0, "encoded": 179, "main_us": 338947, "main_worst_us": 12306, "gpu_us": 0, "gpu_timed": 0, "encoder_cpu_us": 171462, "process_cpu_us": 95713134, "encoder": "hardware allowed", "width": 854, "height": 480 }
PROBE: uploads still pending after the call: 0
PHASE box unticked: 86 s, 631 frames, host frame ms mean 136.89 p50 120.24 p95 231.01 p99 262.17 max 406.81, recording on 0 of them, 1 new rounds, host's worst joiner delay_ms 194
  Joiner1: delay_ms mean 101.1 max 194 (82 samples), stalls 55, 7.3 snapshots/s, in the call true
  Joiner2: delay_ms mean 102.4 max 187 (81 samples), stalls 58, 7.2 snapshots/s, in the call true
PHASE box ticked: 86 s, 744 frames, host frame ms mean 114.94 p50 101.24 p95 211.39 p99 243.99 max 304.91, recording on 114 of them, 2 new rounds, host's worst joiner delay_ms 229
  Joiner1: delay_ms mean 102.0 max 183 (82 samples), stalls 42, 8.7 snapshots/s, in the call true
  Joiner2: delay_ms mean 102.2 max 229 (81 samples), stalls 42, 8.7 snapshots/s, in the call true
events: [{"player":"Host·84f0","start":138170,"kind":"recording"},{"player":"Host·84f0","start":153154,"kind":"stopped"}]
segment {"id":"52533f929f82021a2dcec139de92c94c","seq":0,"call_at":138170,"dur":14984,"bytes":898979,"type":"video/mp4"}
```

## mains: w640

```
PROBE: macOS, ANGLE (AMD, ANGLE Metal Renderer: AMD Radeon Pro 5300M, Version 26.7.5 (Build 25G450)), window (640, 360), screen 60 Hz, vsync mode 1, 8 fighters on Battlefield.tscn, recorder available true
PROBE: match kind online
PROBE: 145 s: the recorder says: screen recording stopped: this computer is too slow
[CallRecorder] seq=0 at=1798042267994 status=200 action=ok
PROBE: the encoder's own counts, last seen: {  }
PROBE: uploads still pending after the call: 0
PHASE box unticked: 86 s, 730 frames, host frame ms mean 117.43 p50 100.04 p95 211.02 p99 248.36 max 447.82, recording on 0 of them, 1 new rounds, host's worst joiner delay_ms 287
  Joiner1: delay_ms mean 111.1 max 240 (81 samples), stalls 32, 8.5 snapshots/s, in the call true
  Joiner2: delay_ms mean 108.1 max 287 (81 samples), stalls 31, 8.5 snapshots/s, in the call true
PHASE box ticked: 85 s, 905 frames, host frame ms mean 93.43 p50 93.65 p95 169.69 p99 205.60 max 252.63, recording on 20 of them, 1 new rounds, host's worst joiner delay_ms 194
  Joiner1: delay_ms mean 97.9 max 194 (81 samples), stalls 9, 10.7 snapshots/s, in the call true
  Joiner2: delay_ms mean 97.2 max 194 (82 samples), stalls 8, 10.7 snapshots/s, in the call true
events: [{"player":"Host·6d55","start":136370,"kind":"recording"},{"player":"Host·6d55","start":146353,"kind":"stopped"}]
segment {"id":"e68608446e98f60bc6195903e64ecdcc","seq":0,"call_at":136370,"dur":9983,"bytes":393700,"type":"video/mp4"}
```
