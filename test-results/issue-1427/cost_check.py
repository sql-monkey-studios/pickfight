#!/usr/bin/env python3
"""Issue #1427: does cost.py pick up what tools/dedicated_spike.py writes?

  python3 -I test-results/issue-1427/cost_check.py

The tool's own `capacity` and `limits` commands write their files into a temporary
folder, with the runs themselves (Godot, Docker) replaced by made-up results.
cost.py then reads that folder. Nothing is measured or written in the repository.
Expected values are worked by hand.
"""
import contextlib, importlib.util, io, json, os, sys, tempfile, types

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


cost = module("cost", os.path.join(HERE, "cost.py"))
tool = module("dedicated_spike", os.path.join(HERE, "..", "..", "tools", "dedicated_spike.py"))
FAILURES = []


def check(label, got, want):
    ok = got == want
    FAILURES.extend([] if ok else [label])
    print("%s %s got=%r want=%r" % ("PASS" if ok else "FAIL", label, got, want))


# --- made-up results of single runs -------------------------------------------

def fake_alone(role, secs):
    if role == "relay":
        return {"relay_no_room": {"cpu_sec_per_sec": 0.03}}
    return {"server": {"fps": 60.0}, "server_usage": {"cpu_sec_per_sec": 0.3}, "passes": False}


def fake_capacity_run(topo, loads, bots, secs):
    client = {"rx_bytes_per_sec": 20000, "messages_per_sec": 61, "tx_bytes_per_sec": 700}
    server = {"fps": 60.0, "frame_ms_p50": 16.0, "frame_ms_p95": 17.0, "frame_ms_max": 30.0, "stages": []}
    return {"server": server, "server_usage": {}, "relay_usage": {}, "clients": [client] * loads, "errors": [],
            "all_clients_healthy": True, "rx_bytes_per_seat_per_sec": 20000, "tx_bytes_per_seat_per_sec": 700}


def fake_limit_run(quota_ms, mem_mb, secs):
    return {"server": {"fps": 60.0, "phys_hz": 60.0}, "gap_p95": 17.0, "felt_p50": 100, "felt_n": 10,
            "seconds_to_room_code": 3.0, "errors": []}


def fake_cores_run(count, secs):
    gap = 80.0 if count >= 4 else 17.0  # the fourth match on a core misses the fit test
    boxes = [{"fps": 60.0, "healthy": True, "gap_p95": gap, "server": {}} for _ in range(count)]
    return {"containers": boxes, "errors": []}


def fake_relay_run(rooms, secs):
    return {"rooms": rooms, "no_room": {"cpu_sec_per_sec": 0.02},
            "with_rooms": {"cpu_sec_per_sec": 0.02 + 0.03 * rooms}, "gap_p95": 17.0,
            "all_clients_healthy": True, "errors": []}


def quietly(fn, *args):
    with contextlib.redirect_stdout(io.StringIO()) as out:
        fn(*args)
    return out.getvalue()


REAL_CORES_RUN = tool.cores_run
tool.sh = lambda *cmd: "stub"
tool.meta = lambda: {"command": "cost_check"}
tool.alone, tool.capacity_run = fake_alone, fake_capacity_run
tool.limit_run, tool.cores_run, tool.relay_run = fake_limit_run, fake_cores_run, fake_relay_run

with tempfile.TemporaryDirectory(prefix="pf1427-cost-") as tmp:
    tool.OUT = tmp
    quietly(tool.capacity, 60)
    i, missing = cost.inputs(tmp)
    check("capacity alone: bytes measured", (i["down_bytes_per_seat_sec"], i["up_bytes_per_seat_sec"]), (26100, 6700))
    check("capacity alone: the other two still assumed", (i["matches_per_core"], i["relay_cores_per_room"], len(missing)), (2, 0.05, 2))

    quietly(tool.limits, 120, "")
    i, missing = cost.inputs(tmp)
    check("limits: matches per core measured", i["matches_per_core"], 3)
    check("limits: relay measured", (i["relay_fixed_cores"], round(i["relay_cores_per_room"], 4), i["rooms_per_relay_core"]), (0.02, 0.03, 22))
    check("nothing left assumed", missing, [])
    check("report says so", cost.report(tmp).splitlines()[0], "All inputs measured.")

    # A relay run that failed, or lost a client, must not feed the cost.
    for label, bad in (("failed", {"rooms": 4, "failed": "no container"}),
                       ("unhealthy", dict(fake_relay_run(4, 1), all_clients_healthy=False))):
        tool.save("relay-4room.json", bad)
        check("%s relay run is not used" % label, cost.inputs(tmp)[0]["relay_cores_per_room"], 0.05)

# --- a matches-per-core run that broke ----------------------------------------
# The real cores_run for the second match, its container and docker stubbed.


class DeadRun:
    dir = "dead"

    def container(self, name, *args, **kwargs):
        tool.CONTAINERS.append("dead-" + name)

    def box(self, name):
        return "dead"

    def wait_file(self, name, path, secs):
        raise RuntimeError("no room code")

    def close(self):
        tool.CONTAINERS.clear()


real = (tool.cores_run, tool.Run, tool.subprocess)
for label, oom, want in (("a broken run records no capacity", "false", (2, False)),
                         ("running out of memory is a capacity", "true", (1, True))):
    with tempfile.TemporaryDirectory(prefix="pf1427-cost-") as tmp:
        tool.OUT, tool.Run = tmp, DeadRun
        state = types.SimpleNamespace(stdout="OOMKilled=%s exit=137" % oom)
        tool.subprocess = types.SimpleNamespace(run=lambda *a, state=state, **k: state)
        tool.cores_run = lambda count, secs: REAL_CORES_RUN(count, secs) if count == 2 else fake_cores_run(count, secs)
        quietly(tool.limits, 120, "cores")
        check(label, (cost.inputs(tmp)[0]["matches_per_core"], os.path.exists(os.path.join(tmp, "matches-per-core.json"))), want)
tool.cores_run, tool.Run, tool.subprocess = real

# --- a failed unlimited control run -------------------------------------------

with tempfile.TemporaryDirectory(prefix="pf1427-cost-") as tmp:
    tool.OUT = tmp
    tried = []

    def no_control(quota_ms, mem_mb, secs):
        tried.append(quota_ms)
        if quota_ms == 0:
            raise RuntimeError("control broke")
        return fake_limit_run(quota_ms, mem_mb, secs)

    tool.limit_run = no_control
    quietly(tool.limits, 120, "limits")
    check("no limit is judged without the unlimited control", sorted(set(tried)), [0])

# --- the other provider: machines sized by their two vCPUs --------------------

with tempfile.TemporaryDirectory(prefix="pf1427-cost-") as tmp:
    with open(os.path.join(tmp, "capacity-relay-no-room.json"), "w") as f:
        json.dump({"relay_no_room": {"cpu_sec_per_sec": 0.066}}, f)
    i = cost.inputs(tmp)[0]
    thousand = cost.other_provider(i, 2)[2]
    # 125 rooms / (2 per core x 2 vCPU) = 32 machines; 11 relays x $33 + 32 x $42 + 13,692 GB x $0.02
    check("1,000 peak: machines", thousand["match_machines"], 32)
    check("1,000 peak: always-on total", round(thousand["b_always"]), 1981)
    # One room at a time keeps a machine on for all 10 room-hours, however many it could hold.
    check("playtests on demand", round(cost.rows(i, 2)[0]["b_demand"], 2), 2.77)

print("RESULT", "FAIL %d" % len(FAILURES) if FAILURES else "PASS")
sys.exit(1 if FAILURES else 0)
