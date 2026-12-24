#!/usr/bin/env python3
"""Issue #1427, step S5: the monthly cost tables in the plan's Part 2.

  python3 -I test-results/issue-1427/cost.py [--write]
  python3 -I test-results/issue-1427/cost_check.py     # measured files are picked up

Each input comes from the file beside this script that tools/dedicated_spike.py
writes for it: capacity-B-8load-0bot.json (`capacity`), relay-4room.json and
matches-per-core.json (`limits`). An input whose file is missing, or records a
failed run, is the ASSUMED value below and the output says so. Prices were read
on 2026-12-23 (links in Part 2). Volumes and overheads are assumptions.
"""
import json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))

# --- prices, US dollars, per 30 days = 720 h ----------------------------------
HOURS = 720
PERF1X = 33.00          # Fly performance-1x, 1 vCPU, 2 GB, iad ($0.0458 an hour)
SHARED1X = 2.19         # Fly shared-cpu-1x, 256 MB (the relay paid for today)
ROOTFS_GB = 0.15        # Fly stopped-machine root file system, per GB-month
EGRESS = 0.02           # Fly, per GB, North America and Europe
DO_MONTH, DO_HOUR = 42.00, 0.0625   # DigitalOcean CPU-Optimized 2 vCPU / 4 GiB
DO_VCPU = 2             # each one counted as one Fly performance vCPU (assumed)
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
# Stand-ins for the runs that do not exist. None of these is a measurement of this work.
ASSUMED = {
    "down": 17695 + 60 * OVERHEAD,   # payload from test-results/issue-1195/pr-b/README.md
    "up": 2000 + 60 * OVERHEAD,      # guessed input payload
    "cores_per_room": 0.05,          # four players; #1422 saw 7-8% of a core in all with two
    "matches_per_core": 2,           # the idle server alone used about a third of a Mac core
    "relay_fixed_cores": 0.066,      # the relay with no room, as measured on the Mac
}


def load(data, name):
    """A measured file, or None if it is missing or its run did not succeed."""
    try:
        with open(os.path.join(data, name)) as f:
            d = json.load(f)
    except FileNotFoundError:
        return None
    bad = d.get("failed") or d.get("errors") or d.get("all_clients_healthy") is False
    return None if bad else d


def inputs(data=HERE):
    """The inputs, and a line for each one that is assumed rather than measured."""
    missing = []
    down, up = ASSUMED["down"], ASSUMED["up"]
    cap = load(data, "capacity-B-8load-0bot.json")
    if cap:
        seats = [c for c in cap["clients"] if c]
        down = sum(c["rx_bytes_per_sec"] + c["messages_per_sec"] * OVERHEAD for c in seats) / len(seats)
        up = sum(c["tx_bytes_per_sec"] + 60 * OVERHEAD for c in seats) / len(seats)
    else:
        missing.append("bytes per player (capacity-B-8load-0bot.json)")
    four = load(data, "relay-4room.json")
    per_room = 0.0
    if four:
        fixed = four["no_room"]["cpu_sec_per_sec"]
        per_room = (four["with_rooms"]["cpu_sec_per_sec"] - fixed) / four["rooms"]
    if per_room <= 0:
        alone = load(data, "capacity-relay-no-room.json")
        fixed = alone["relay_no_room"]["cpu_sec_per_sec"] if alone else ASSUMED["relay_fixed_cores"]
        per_room = ASSUMED["cores_per_room"]
        if not alone:
            missing.append("relay with no room (capacity-relay-no-room.json)")
        missing.append("relay cost per room (relay-4room.json)")
    matches = ASSUMED["matches_per_core"]
    m = load(data, "matches-per-core.json")
    if m:
        matches = m["matches_per_core"]
        if matches < 1:
            sys.exit("matches-per-core.json: not one match fits on a core; this model cannot price that.")
    else:
        missing.append("matches per core (matches-per-core.json)")
    return {"down_bytes_per_seat_sec": down, "up_bytes_per_seat_sec": up, "relay_fixed_cores": fixed,
            "relay_cores_per_room": per_room, "rooms_per_relay_core": max(1, int((HEADROOM - fixed) / per_room)),
            "matches_per_core": matches}, missing


def gb(bytes_per_room_sec, avg_rooms):
    return bytes_per_room_sec * avg_rooms * HOURS * 3600 / 1e9


def machine_hours(peak, avg, per_machine):
    """On-demand machine hours, matches packed together. A machine that can hold
    more matches than there are rooms at peak still runs while one of them does."""
    return avg / min(per_machine, peak) * HOURS


def rows(i, matches):
    out = []
    down, up = i["down_bytes_per_seat_sec"], i["up_bytes_per_seat_sec"]
    for name, peak, avg in VOLUMES:
        playtest = peak == 1
        relays = max(1, math.ceil(peak / i["rooms_per_relay_core"]))
        relay_cost = SHARED1X if playtest else relays * PERF1X
        boxes = math.ceil(peak / matches)
        busy_hours = machine_hours(peak, avg, matches)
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
    per_machine = matches * DO_VCPU
    for r, (name, peak, avg) in zip(rows(i, matches), VOLUMES):
        boxes = math.ceil(peak / per_machine)
        busy_hours = machine_hours(peak, avg, per_machine)
        relay_data = gb(4 * down + 4 * up, avg) * EGRESS   # input now leaves Fly too
        sent_gib = gb(down, avg) * 1e9 / 2**30             # one broadcast copy to the relay
        row = {"volume": name, "match_machines": boxes, "baseline": r["baseline"]}
        for key, hours, month in (("b_always", boxes * HOURS, boxes * DO_MONTH),
                                  ("b_demand", busy_hours, busy_hours * DO_HOUR)):
            over = max(0.0, sent_gib - DO_INCLUDED_GIB * hours / HOURS) * DO_OVER
            row[key] = r["relay_cost"] + month + relay_data + over
        out.append(row)
    return out


def money(v):
    return "$%s" % (format(round(v), ",") if v >= 100 else "%.2f" % v)


def with_increase(r, key):
    return "%s (+%s)" % (money(r[key]), money(r[key] - r["baseline"]))


def report(data=HERE):
    i, missing = inputs(data)
    m = i["matches_per_core"]
    lines = ["ESTIMATE. Assumed, not measured: %s." % "; ".join(missing) if missing else "All inputs measured."]
    lines += ["", "Inputs: " + ", ".join("%s=%s" % (k, round(v, 4)) for k, v in i.items())]
    for matches in (m, m / 2):
        lines += ["", "Matches per core: %g" % matches, "",
                  "| Volume | Peak / average rooms | Player-hosted (baseline) | B always-on | B on-demand | C always-on | C on-demand |",
                  "|---|---|---|---|---|---|---|"]
        for r in rows(i, matches):
            lines.append("| %s | %d / %.3g | %s | %s | %s | %s | %s |" % (
                r["volume"], r["peak_rooms"], r["avg_rooms"], money(r["baseline"]), with_increase(r, "b_always"),
                with_increase(r, "b_demand"), with_increase(r, "c_always"), with_increase(r, "c_demand")))
    lines += ["", "Machines and data at %g per core:" % m, "",
              "| Volume | Match machines (peak) | Relay machines | Data out in B, GB a month |", "|---|---|---|---|"]
    lines += ["| %s | %d | %d | %s |" % (r["volume"], r["match_machines"], r["relay_machines"], format(r["data_gb_b"], ",")) for r in rows(i, m)]
    for matches in (m, m / 2):
        lines += ["", "B with match servers on DigitalOcean (%d vCPU each). Matches per core: %g, per machine: %g" % (
                      DO_VCPU, matches, matches * DO_VCPU), "",
                  "| Volume | Match machines (peak) | B always-on | B on-demand |", "|---|---|---|---|"]
        lines += ["| %s | %d | %s | %s |" % (r["volume"], r["match_machines"], with_increase(r, "b_always"),
                                             with_increase(r, "b_demand")) for r in other_provider(i, matches)]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    text = report()
    print(text)
    if "--write" in sys.argv:
        with open(os.path.join(HERE, "cost.md"), "w") as f:
            f.write(text)
