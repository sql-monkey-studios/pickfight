#!/usr/bin/env python3
"""Issue #1427, step S5: the monthly cost tables in the plan's Part 2.

  python3 -I test-results/issue-1427/cost.py [--write]

Inputs are read from the capacity, relay and matches-per-core JSON files beside this
script. While any of those is missing (the S3 and S4 runs were not finished), the
ASSUMED values below are used instead and the output says so. Prices were read on
2026-12-23 (links in Part 2). Volumes and overheads are assumptions.
"""
import json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))

# --- prices, US dollars, per 30 days = 720 h ----------------------------------
HOURS = 720
PERF1X = 33.00          # Fly performance-1x, 2 GB, iad ($0.0458 an hour)
SHARED1X = 2.19         # Fly shared-cpu-1x, 256 MB (the relay paid for today)
ROOTFS_GB = 0.15        # Fly stopped-machine root file system, per GB-month
EGRESS = 0.02           # Fly, per GB, North America and Europe
DO_MONTH, DO_HOUR = 42.00, 0.0625   # DigitalOcean CPU-Optimized 2 vCPU / 4 GiB
DO_INCLUDED_GIB, DO_OVER = 4000, 0.01
MARKUP = {"iad": 1.0, "fra": 1.153846154, "sin": 1.269230769}

# --- assumptions --------------------------------------------------------------
OVERHEAD = 100          # bytes per WebSocket message for WebSocket, TLS, TCP/IP
IMAGE_GB = 0.35         # rootfs of one stopped match machine
HEADROOM = 0.70         # share of a relay core used at peak
VOLUMES = [             # name, peak rooms, average rooms
    ("Playtests, 10 room-hours", 1, 10.0 / HOURS),
    ("Launch, 100 peak", math.ceil(100 * 0.5 / 4), 100 / 3 * 0.5 / 4),
    ("Launch, 1,000 peak", math.ceil(1000 * 0.5 / 4), 1000 / 3 * 0.5 / 4),
    ("Launch, 5,000 peak", math.ceil(5000 * 0.5 / 4), 5000 / 3 * 0.5 / 4),
]


def load(name):
    with open(os.path.join(HERE, name)) as f:
        return json.load(f)


# Stand-ins for the runs that do not exist. None of these is a measurement of this work.
ASSUMED = {
    "down": 17695 + 60 * OVERHEAD,   # payload from test-results/issue-1195/pr-b/README.md
    "up": 2000 + 60 * OVERHEAD,      # guessed input payload
    "cores_per_room": 0.05,          # four players; #1422 saw 7-8% of a core in all with two
    "matches_per_core": 2,           # the idle server alone used about a third of a Mac core
}
MEASURED_FILES = ("capacity-B-8load-0bot.json", "relay-4room.json", "matches-per-core.json")


def assumed_inputs():
    fixed = load("capacity-relay-no-room.json")["relay_no_room"]["cpu_sec_per_sec"]
    per_room = ASSUMED["cores_per_room"]
    return {"down_bytes_per_seat_sec": ASSUMED["down"], "up_bytes_per_seat_sec": ASSUMED["up"],
            "relay_fixed_cores": fixed, "relay_cores_per_room": per_room,
            "rooms_per_relay_core": max(1, int((HEADROOM - fixed) / per_room)),
            "matches_per_core": ASSUMED["matches_per_core"]}


def measured():
    return all(os.path.exists(os.path.join(HERE, n)) for n in MEASURED_FILES)


def inputs():
    if not measured():
        return assumed_inputs()
    cap = load("capacity-B-8load-0bot.json")
    seats = [c for c in cap["clients"] if c]
    down = sum(c["rx_bytes_per_sec"] + c["messages_per_sec"] * OVERHEAD for c in seats) / len(seats)
    up = sum(c["tx_bytes_per_sec"] + 60 * OVERHEAD for c in seats) / len(seats)
    four = load("relay-4room.json")
    fixed = four["no_room"]["cpu_sec_per_sec"]
    per_room = (four["with_rooms"]["cpu_sec_per_sec"] - fixed) / four["rooms"]
    m = load("matches-per-core.json")["matches_per_core"]
    return {"down_bytes_per_seat_sec": down, "up_bytes_per_seat_sec": up, "relay_fixed_cores": fixed,
            "relay_cores_per_room": per_room, "rooms_per_relay_core": max(1, int((HEADROOM - fixed) / per_room)),
            "matches_per_core": m}


def gb(bytes_per_room_sec, avg_rooms):
    return bytes_per_room_sec * avg_rooms * HOURS * 3600 / 1e9


def rows(i, matches):
    out = []
    down, up = i["down_bytes_per_seat_sec"], i["up_bytes_per_seat_sec"]
    for name, peak, avg in VOLUMES:
        playtest = peak == 1
        relays = max(1, math.ceil(peak / i["rooms_per_relay_core"]))
        relay_cost = SHARED1X if playtest else relays * PERF1X
        boxes = math.ceil(peak / matches)
        busy_hours = avg / matches * HOURS
        rootfs = boxes * IMAGE_GB * ROOTFS_GB
        # relay egress: three joiners' pictures, and their input sent on to the host
        base = relay_cost + gb(3 * down + 3 * up, avg) * EGRESS
        # B: the relay sends four pictures; server and relay talk privately, free
        data_b = gb(4 * down, avg) * EGRESS
        # C: the server sends four pictures itself; today's relay stays for player hosting
        data_c = data_b
        out.append({"volume": name, "peak_rooms": peak, "avg_rooms": round(avg, 3), "match_machines": boxes,
                    "relay_machines": relays, "relay_cost": relay_cost, "data_gb_b": round(gb(4 * down, avg), 1),
                    "baseline": base,
                    "b_always": relay_cost + boxes * PERF1X + data_b,
                    "b_demand": relay_cost + busy_hours * PERF1X / HOURS + rootfs + data_b,
                    "c_always": SHARED1X + boxes * PERF1X + data_c,
                    "c_demand": SHARED1X + busy_hours * PERF1X / HOURS + rootfs + data_c})
    return out


def other_provider(i, matches):
    """B with the match servers on DigitalOcean and the relay still on Fly."""
    out = []
    down, up = i["down_bytes_per_seat_sec"], i["up_bytes_per_seat_sec"]
    for r, (name, peak, avg) in zip(rows(i, matches), VOLUMES):
        boxes = r["match_machines"]
        busy_hours = avg / matches * HOURS
        relay_data = gb(4 * down + 4 * up, avg) * EGRESS   # input now leaves Fly too
        sent_gib = gb(down, avg) * 1e9 / 2**30             # one broadcast copy to the relay
        for label, hours, month in (("always", boxes * HOURS, boxes * DO_MONTH),
                                    ("demand", busy_hours, busy_hours * DO_HOUR)):
            over = max(0.0, sent_gib - DO_INCLUDED_GIB * hours / HOURS) * DO_OVER
            r[label] = r["relay_cost"] + month + relay_data + over
        out.append({"volume": name, "b_always": r["always"], "b_demand": r["demand"]})
    return out


def money(v):
    return "$%s" % (format(round(v), ",") if v >= 100 else "%.2f" % v)


def report():
    i = inputs()
    m = i["matches_per_core"]
    lines = [] if measured() else ["ESTIMATE from assumed inputs: server size and bandwidth were not measured.", ""]
    lines += ["Inputs: " +", ".join("%s=%s" % (k, round(v, 4)) for k, v in i.items())]
    for matches in (m, m / 2):
        lines += ["", "Matches per core: %g" % matches, "",
                  "| Volume | Peak / average rooms | Player-hosted (baseline) | B always-on | B on-demand | C always-on | C on-demand |",
                  "|---|---|---|---|---|---|---|"]
        for r in rows(i, matches):
            inc = lambda k: "%s (+%s)" % (money(r[k]), money(r[k] - r["baseline"]))
            lines.append("| %s | %d / %.3g | %s | %s | %s | %s | %s |" % (
                r["volume"], r["peak_rooms"], r["avg_rooms"], money(r["baseline"]),
                inc("b_always"), inc("b_demand"), inc("c_always"), inc("c_demand")))
    lines += ["", "Machines and data at %g per core:" % m, "",
              "| Volume | Match machines (peak) | Relay machines | Data out in B, GB a month |", "|---|---|---|---|"]
    lines += ["| %s | %d | %d | %s |" % (r["volume"], r["match_machines"], r["relay_machines"], format(r["data_gb_b"], ",")) for r in rows(i, m)]
    lines += ["", "B with match servers on DigitalOcean, %g per machine:" % m, "",
              "| Volume | B always-on | B on-demand |", "|---|---|---|"]
    lines += ["| %s | %s | %s |" % (r["volume"], money(r["b_always"]), money(r["b_demand"])) for r in other_provider(i, m)]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    text = report()
    print(text)
    if "--write" in sys.argv:
        with open(os.path.join(HERE, "cost.md"), "w") as f:
            f.write(text)
