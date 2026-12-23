#!/usr/bin/env python3
"""Issue #1427: drives tools/dedicated_spike.gd. Standard library only, macOS.

  python3 -I tools/dedicated_spike.py smoke|latency|capacity|limits

Every relay address is 127.0.0.1. Each PC gets its own delay leg through one
proxy that holds traffic both ways. Child processes get a temporary HOME, so
they never read or write the owner's game settings or match statistics.
`limits` emulates a CPU quota by pausing the process (the technique #1422
used); it is not a Linux cgroup limit. Results: test-results/issue-1427/.
The Dockerfile beside this file is not driven from here.
"""
import atexit, collections, ctypes, json, math, os, platform, select, shutil, signal, socket
import subprocess, sys, tempfile, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.abspath(__file__)
OUT = os.path.join(ROOT, "test-results", "issue-1427")
LEG_MS = 25.0
CHILDREN = []


def pct(a, q):
    s = sorted(a)
    return s[max(0, min(len(s) - 1, math.ceil(q * len(s)) - 1))] if s else -1


# --- the delay proxy (from #1422's proxy.py, now holding both directions) -----

def proxy(config_path):
    cfg = json.load(open(config_path))
    spin = cfg["pace"] == "spin"
    done = []
    signal.signal(signal.SIGTERM, lambda *_: done.append(1))
    listeners, peer, queues, leg_of, up = {}, {}, {}, {}, set()
    stats = {leg["name"]: {"to_server_bytes": 0, "to_client_bytes": 0} for leg in cfg["legs"]}
    late = []
    for leg in cfg["legs"]:
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", leg["listen"]))
        s.listen(16)
        listeners[s] = leg
    print("proxy ready", flush=True)

    def drop(s):
        o = peer.pop(s, None)
        for x in (s, o):
            if x is not None:
                peer.pop(x, None)
                queues.pop(x, None)
                x.close()

    while not done:
        now = time.monotonic()
        timeout = 0
        if not spin:
            heads = [q[0][0] - now for q in queues.values() if q]
            timeout = max(0.0, min(heads + [0.002]))
        readable, _, _ = select.select(list(listeners) + list(peer), [], [], timeout)
        now = time.monotonic()
        for s in readable:
            if s in listeners:
                leg = listeners[s]
                a, _ = s.accept()
                b = socket.create_connection(("127.0.0.1", leg["target"]))
                for x in (a, b):
                    x.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                    leg_of[x] = leg
                    queues[x] = collections.deque()
                up.add(b)
                peer[a], peer[b] = b, a
                continue
            if s not in peer:
                continue
            try:
                data = s.recv(65536)
            except OSError:
                data = b""
            other = peer[s]
            leg = leg_of[s]
            stats[leg["name"]]["to_server_bytes" if other in up else "to_client_bytes"] += len(data)
            queues[other].append((now + leg["delay_ms"] / 1000.0, data))
        for s, q in list(queues.items()):
            if s not in queues or not q:
                continue
            leg = leg_of[s]
            period, hold = leg.get("period_ms", 0) / 1000.0, leg.get("hold_ms", 0) / 1000.0
            if period and (now % period) < hold:
                continue
            while q and q[0][0] <= now:
                due, data = q.popleft()
                if period and (due % period) < hold:
                    due += hold - (due % period)
                late.append(max(0.0, now - due) * 1000.0)
                if not data:
                    drop(s)
                    break
                try:
                    s.sendall(data)
                except OSError:
                    drop(s)
                    break
    json.dump({"legs": stats, "late_ms_p99": pct(late, 0.99), "late_ms_max": max(late or [0]), "sends": len(late)},
              open(cfg["stats"], "w"))


# --- CPU quota emulation (from #1422's throttle.py, "quota" mode) -------------

class _RUsage(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16), ("user", ctypes.c_uint64), ("system", ctypes.c_uint64),
                ("rest", ctypes.c_uint64 * 32)]


def throttle(pid, quota_ms, stats_path):
    """Pauses `pid` once it has used quota_ms of CPU in an 80 ms period (0: never)."""
    lib = ctypes.CDLL("/usr/lib/libproc.dylib")
    ru = _RUsage()

    def cpu():
        if lib.proc_pid_rusage(pid, 2, ctypes.byref(ru)) != 0:
            raise ProcessLookupError
        return (ru.user + ru.system) / 1e9

    done = []
    signal.signal(signal.SIGTERM, lambda *_: done.append(1))
    period, quota = 0.080, quota_ms / 1000.0
    periods = paused = 0
    total = 0.0
    nxt = began = time.monotonic()
    try:
        while not done:
            base = cpu()
            nxt += period
            stopped = False
            os.kill(pid, signal.SIGCONT)
            while time.monotonic() < nxt and not done:
                if not quota:
                    time.sleep(0.02)
                elif not stopped and cpu() - base >= quota:
                    os.kill(pid, signal.SIGSTOP)
                    stopped = True
                elif stopped:
                    time.sleep(min(0.002, max(0.0, nxt - time.monotonic())))
            periods += 1
            paused += stopped
            total += cpu() - base
    except ProcessLookupError:
        pass
    finally:
        try:
            os.kill(pid, signal.SIGCONT)
        except ProcessLookupError:
            pass
        wall = time.monotonic() - began
        json.dump({"quota_ms_per_80ms": quota_ms, "periods": periods, "paused_periods": paused,
                   "cpu_pct_of_a_core": round(100 * total / wall, 1) if wall else 0}, open(stats_path, "w"))


# --- process handling ---------------------------------------------------------

def cleanup():
    for p in CHILDREN:
        if p.poll() is None:
            try:
                p.send_signal(signal.SIGCONT)
                p.kill()
                p.wait(5)
            except (OSError, subprocess.TimeoutExpired):
                pass


atexit.register(cleanup)
signal.signal(signal.SIGINT, lambda *_: sys.exit(130))
signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))


def free_ports(n):
    socks = [socket.socket() for _ in range(n)]
    for s in socks:
        s.bind(("127.0.0.1", 0))
    ports = [s.getsockname()[1] for s in socks]
    for s in socks:
        s.close()
    return ports


def sh(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, cwd=ROOT).stdout.strip()


def meta():
    return {"utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "machine": "%s, %s logical CPUs, macOS %s" % (sh("sysctl", "-n", "machdep.cpu.brand_string"),
                                                          os.cpu_count(), platform.mac_ver()[0]),
            "engine": sh("godot", "--version"), "load_average": os.getloadavg(),
            "commit": sh("git", "rev-parse", "HEAD"),
            "spike_files_dirty": sh("git", "status", "--porcelain", "--", "tools", "scripts", "relay"),
            "command": "python3 -I tools/dedicated_spike.py " + " ".join(sys.argv[1:])}


class Run:
    """One set of processes in a temporary folder."""

    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="pf1427-")
        home = os.path.join(self.dir, "home")
        os.makedirs(home)
        self.env = {"PATH": os.environ["PATH"], "HOME": home, "CFFIXED_USER_HOME": home}
        self.code = os.path.join(self.dir, "code")
        self.procs = {}

    def start(self, name, argv):
        log = open(os.path.join(self.dir, name + ".log"), "w")
        p = subprocess.Popen(argv, stdout=log, stderr=subprocess.STDOUT, env=self.env, cwd=self.dir)
        CHILDREN.append(p)
        self.procs[name] = p
        return p

    def godot(self, proc, role, **args):
        args.setdefault("out", os.path.join(self.dir, proc + ".json"))
        args.setdefault("codefile", self.code)
        argv = ["godot", "--headless", "--path", ROOT, "-s", "tools/dedicated_spike.gd", "--", "--role=" + role]
        argv += ["--%s=%s" % (k.replace("_", "-"), v) for k, v in args.items()]
        return self.start(proc, argv)

    def log(self, name):
        try:
            return open(os.path.join(self.dir, name + ".log"), errors="replace").read()
        except OSError:
            return ""

    def wait_log(self, name, text, secs=30):
        end = time.time() + secs
        while time.time() < end:
            if text in self.log(name):
                return
            if self.procs[name].poll() is not None:
                break
            time.sleep(0.1)
        raise RuntimeError("%s never printed %r:\n%s" % (name, text, self.log(name)[-1500:]))

    def relay(self, port):
        self.godot("relay", "relay", port=port)
        self.wait_log("relay", "relay listening")

    def proxy(self, legs, pace):
        cfg = os.path.join(self.dir, "proxy.cfg")
        json.dump({"legs": legs, "pace": pace, "stats": os.path.join(self.dir, "proxy.json")}, open(cfg, "w"))
        self.start("proxy", [sys.executable, "-I", TOOL, "proxy", cfg])
        self.wait_log("proxy", "proxy ready")

    def wait_done(self, names, secs):
        end = time.time() + secs
        for n in names:
            try:
                self.procs[n].wait(max(0.1, end - time.time()))
            except subprocess.TimeoutExpired:
                raise RuntimeError("%s did not finish:\n%s" % (n, self.log(n)[-1500:]))

    def result(self, name):
        try:
            return json.load(open(os.path.join(self.dir, name + ".json")))
        except (OSError, ValueError):
            return None

    def errors(self):
        bad = []
        for n in self.procs:
            bad += ["%s: %s" % (n, l) for l in self.log(n).splitlines() if "SCRIPT ERROR" in l or "Failed to load script" in l]
        return bad[:5]

    def stop(self):
        open(self.code + ".stop", "w").close()

    def close(self):
        for n in ("proxy", "throttle"):
            p = self.procs.get(n)
            if p and p.poll() is None:
                p.terminate()
                try:
                    p.wait(5)
                except subprocess.TimeoutExpired:
                    p.kill()
        for p in self.procs.values():
            if p.poll() is None:
                try:
                    p.send_signal(signal.SIGCONT)
                except OSError:
                    pass
                p.kill()
                p.wait()
        shutil.rmtree(self.dir, ignore_errors=True)


class Sampler(threading.Thread):
    """CPU time and resident memory of each process, once a second (`ps`)."""

    def __init__(self, procs):
        super().__init__(daemon=True)
        self.pids = {n: p.pid for n, p in procs.items()}
        self.rows = {n: [] for n in procs}
        self.stop_flag = threading.Event()
        self.start()

    def run(self):
        while not self.stop_flag.is_set():
            for name, pid in self.pids.items():
                out = subprocess.run(["ps", "-o", "time=,rss=", "-p", str(pid)], capture_output=True, text=True).stdout.split()
                if len(out) == 2:
                    secs = 0.0
                    for part in out[0].split(":"):
                        secs = secs * 60 + float(part)
                    self.rows[name].append((time.time(), secs, int(out[1])))
            self.stop_flag.wait(1.0)

    def summary(self, open_unix, close_unix):
        out = {}
        for name, rows in self.rows.items():
            inside = [r for r in rows if open_unix <= r[0] <= close_unix]
            if len(inside) < 2:
                continue
            out[name] = {"cpu_sec_per_sec": round((inside[-1][1] - inside[0][1]) / (inside[-1][0] - inside[0][0]), 4),
                         "peak_rss_mb": round(max(r[2] for r in rows) / 1024.0, 1)}
        return out


def save(name, data):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), "w") as f:
        if isinstance(data, str):
            f.write(data)
        else:
            json.dump(data, f, indent=1)
            f.write("\n")


# --- V1 smoke -----------------------------------------------------------------

# Belt for the guard check: even a broken guard could not reach past this Mac.
LOCAL_ONLY = '(version 1)(allow default)(deny network-outbound)(allow network-outbound (remote ip "localhost:*"))'


def smoke():
    lines, ok = [], True

    def check(label, passed, detail=""):
        nonlocal ok
        ok = ok and passed
        lines.append("%s %s %s" % ("PASS" if passed else "FAIL", label, detail))
        print(lines[-1], flush=True)

    run = Run()
    try:
        port = free_ports(1)[0]
        url = "ws://127.0.0.1:%d" % port
        run.relay(port)
        run.godot("server", "server", relay=url, clients=2, secs=10, warm=2)
        for n in "AB":
            run.godot(n, "client", relay=url, name=n, secs=10, warm=2)
        run.wait_done("AB", 60)
        run.stop()
        run.wait_done(["server"], 15)
        server = run.result("server") or {}
        check("a round starts", server.get("open_unix", 0) > 0, "server fps=%.1f snap_hz=%.1f" % (server.get("fps", 0), server.get("snap_hz", 0)))
        for n in "AB":
            r = run.result(n) or {}
            check("client %s gets snapshots and felt samples" % n, r.get("snap_hz", 0) > 30 and len(r.get("felts", [])) > 0,
                  "snap_hz=%.1f felt_n=%d felt_p50=%s" % (r.get("snap_hz", 0), len(r.get("felts", [])), pct(r.get("felts", []), 0.5)))
        check("no SCRIPT ERROR", not run.errors(), "; ".join(run.errors()))
    finally:
        run.close()
    guard = Run()
    try:
        for label, extra in (("without --relay=", []), ("with a non-loopback --relay=", ["--relay=ws://192.0.2.1:9080"])):
            res = subprocess.run(["sandbox-exec", "-p", LOCAL_ONLY, "godot", "--headless", "--path", ROOT, "-s",
                                  "tools/dedicated_spike.gd", "--", "--role=host", "--codefile=" + guard.code,
                                  "--out=" + guard.code + ".json"] + extra, capture_output=True, text=True, env=guard.env, timeout=60)
            said = [l for l in res.stdout.splitlines() if l.startswith("REFUSED")]
            check("host role %s quits before connecting" % label,
                  res.returncode == 2 and bool(said) and not os.path.exists(guard.code), "exit=%d %s" % (res.returncode, said[:1]))
    finally:
        guard.close()
    left = sh("pgrep", "-f", "dedicated_spike.(gd|py proxy)")
    check("no process left running", not left, left)
    m = meta()
    save("smoke.txt", "\n".join(["%s: %s" % kv for kv in m.items()] + lines + ["RESULT " + ("PASS" if ok else "FAIL")]) + "\n")
    print("RESULT", "PASS" if ok else "FAIL")
    return 0 if ok else 1


# --- V2 latency ---------------------------------------------------------------

def latency_run(case, topo, secs):
    """One three-player run (or `check`: #1422's seatless host and two clients)."""
    run = Run()
    try:
        ports = free_ports(8)
        relay_port, server_port = ports[0], ports[1]
        target = server_port if topo == "C" else relay_port
        names = ["creator", "joiner1", "joiner2"]
        if case == "check" or topo == "A":
            legged = (["server"] if case == "check" else ["creator"]) + ["joiner1", "joiner2"]
        else:
            legged = names
        legs, url_of = [], {}
        for i, n in enumerate(legged):
            leg = {"name": n, "listen": ports[2 + i], "target": target, "delay_ms": LEG_MS}
            if case == "M3" and n == "creator":
                leg.update(period_ms=1000, hold_ms=150)
            legs.append(leg)
            url_of[n] = "ws://127.0.0.1:%d" % ports[2 + i]
        if topo != "C":
            run.relay(relay_port)
        slow = 20 if case == "M2" else 60
        clients = ["joiner1", "joiner2"] if (case == "check" or topo == "A") else names
        if topo == "C":
            run.proxy(legs, "spin")
            run.godot("server", "server", relay="ws://127.0.0.1:%d" % server_port, embed_relay=1,
                      clients=len(clients), secs=secs)
            run.wait_log("server", "ROOM")
        else:
            run.proxy(legs, "spin")
            if topo == "A" and case != "check":
                run.godot("creator", "host", relay=url_of["creator"], clients=2, secs=secs, fps=slow)
            else:
                run.godot("server", "server", relay=url_of.get("server", "ws://127.0.0.1:%d" % relay_port),
                          clients=len(clients), secs=secs)
        for n in clients:
            run.godot(n, "client", relay=url_of[n], name=n, secs=secs, fps=slow if n == "creator" else 60)
        sim = "creator" if (topo == "A" and case != "check") else "server"
        run.wait_done(clients, secs + 60)
        run.stop()
        run.wait_done([sim], 20)
        run.procs["proxy"].terminate()
        run.procs["proxy"].wait(10)
        results = {n: run.result(n) for n in clients + [sim]}
        lag = [l for l in run.log(sim).splitlines() if l.startswith("lag:")]
        px = run.result("proxy")
        invalid = list(run.errors())
        for n, r in results.items():
            if r is None:
                invalid.append(n + " wrote no result")
                continue
            want_slow = slow == 20 and n == "creator"
            if not want_slow and r["fps"] < (58 if n == sim else 55):
                invalid.append("%s fps %.1f" % (n, r["fps"]))
        if px is None or px["late_ms_p99"] > 5:
            invalid.append("proxy fell behind: %s" % (px and px["late_ms_p99"]))
        return {"case": case, "topology": topo, "roles": results, "proxy": px, "lag_lines": lag[-4:], "invalid": invalid}
    finally:
        run.close()


def cell_rows(runs):
    """Per (case, topology): creator and joiner figures from the valid runs."""
    cells = collections.OrderedDict()
    for r in runs:
        cells.setdefault((r["case"], r["topology"]), []).append(r)
    out = []
    for (case, topo), rs in cells.items():
        good = [r for r in rs if not r["invalid"]]
        row = {"case": case, "topology": topo, "runs": len(good), "discarded": len(rs) - len(good), "unreliable": not good}
        use = good or rs
        for who, members in (("creator", ["creator"]), ("joiners", ["joiner1", "joiner2"])):
            per, pooled, gaps = [], [], []
            for r in use:
                xs = []
                for m in members:
                    res = r["roles"].get(m)
                    if res:
                        xs += res["felts"]
                        if "gap_p95" in res:
                            gaps.append(res["gap_p95"])
                if xs:
                    per.append(pct(xs, 0.5))
                    pooled += xs
            if pooled:
                row[who] = {"p50": pct(pooled, 0.5), "per_run_p50": per, "n": len(pooled),
                            "over700_pct": round(100.0 * len([v for v in pooled if v > 700]) / len(pooled), 1),
                            "gap_p95": pct(gaps, 0.5) if gaps else None}
        row["lag"] = next((r["lag_lines"][-1] for r in reversed(use) if r["lag_lines"]), "")
        out.append(row)
    return out


def table(rows):
    lines = ["| Case | Topo | Runs (discarded) | Creator p50 (per run) | n | >700 ms | Joiners p50 (per run) | n | >700 ms | Joiner gap p95 |",
             "|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        cols = [r["case"], r["topology"], "%d (%d)%s" % (r["runs"], r["discarded"], " UNRELIABLE" if r["unreliable"] else "")]
        for who in ("creator", "joiners"):
            c = r.get(who)
            cols += ["%s (%s)" % (c["p50"], ", ".join(str(v) for v in c["per_run_p50"])), str(c["n"]), "%s%%" % c["over700_pct"]] if c else ["-", "-", "-"]
        cols.append(str((r.get("joiners") or {}).get("gap_p95", "-")))
        lines.append("| " + " | ".join(cols) + " |")
    lines += [""] + ["%s/%s %s" % (r["case"], r["topology"], r["lag"]) for r in rows if r["lag"]]
    return "\n".join(lines) + "\n"


def latency(secs):
    core = [("M1", "A"), ("M1", "B"), ("M2", "A"), ("M2", "B")]
    other = [("M1", "C"), ("M3", "A"), ("M3", "B")]
    one = core[:2] + [other[0]] + core[2:] + other[1:]
    # The check first; every cell mirrored; then the four-run cells again, mirrored.
    order = [("check", "B")] + one + one[::-1] + core + core[::-1] + [("check", "B")]
    runs = []
    os.makedirs(os.path.join(OUT, "latency"), exist_ok=True)
    seen = collections.Counter()
    for i, (case, topo) in enumerate(order):
        seen[(case, topo)] += 1
        for attempt in range(3):
            m = meta()
            try:
                r = latency_run(case, topo, secs)
            except RuntimeError as e:
                r = {"case": case, "topology": topo, "roles": {}, "proxy": None, "lag_lines": [], "invalid": [str(e)]}
            r.update(meta=m, load_after=os.getloadavg(), sample_sec=secs)
            save("latency/%s-%s-run%d%s.json" % (case, topo, seen[(case, topo)], "-retry%d" % attempt if attempt else ""), r)
            runs.append(r)
            brief = {n: (pct(v["felts"], 0.5), len(v["felts"]), round(v["fps"], 1)) for n, v in r["roles"].items() if v}
            print("%d/%d %s/%s %s %s" % (i + 1, len(order), case, topo, brief, r["invalid"] or ""), flush=True)
            if not r["invalid"]:
                break
        rows = cell_rows(runs)
        save("latency-summary.json", {"meta": meta(), "sample_sec": secs, "cells": rows})
        save("latency-summary.md", table(rows))
    print(table(cell_rows(runs)))
    return 0


# --- V3 capacity and V4 limits ------------------------------------------------

def capacity_run(topo, loads, bots, secs):
    run = Run()
    try:
        port = free_ports(1)[0]
        url = "ws://127.0.0.1:%d" % port
        if topo == "B":
            run.relay(port)
        run.godot("server", "server", relay=url, embed_relay=int(topo == "C"), clients=loads, bots=bots,
                  secs=secs, warm=5, mode="capacity", pace="sleep")
        run.wait_log("server", "ROOM")
        names = ["load%d" % (i + 1) for i in range(loads)]
        for n in names:
            run.godot(n, "load", relay=url, name=n, secs=secs, pace="sleep")
        sampler = Sampler(run.procs)
        run.wait_done(names, secs + 90)
        time.sleep(1.5)
        run.stop()
        run.wait_done(["server"], 30)
        sampler.stop_flag.set()
        server = run.result("server")
        usage = sampler.summary(server["open_unix"], server["close_unix"])
        clients = [run.result(n) for n in names]
        return {"meta": meta(), "topology": topo, "loads": loads, "bots": bots, "server": server,
                "server_usage": usage.get("server"), "relay_usage": usage.get("relay"),
                "clients": clients, "errors": run.errors(),
                "all_clients_healthy": all(c and c["seated"] and c["snap_hz"] > 30 for c in clients),
                "rx_bytes_per_seat_per_sec": round(sum(c["rx_bytes_per_sec"] for c in clients if c) / loads),
                "tx_bytes_per_seat_per_sec": round(sum(c["tx_bytes_per_sec"] for c in clients if c) / loads)}
    finally:
        run.close()


def alone(role, secs):
    """The idle-server check, and the relay with no room open."""
    run = Run()
    try:
        port = free_ports(1)[0]
        if role == "relay":
            run.relay(port)
            sampler = Sampler(run.procs)
            began = time.time()
            time.sleep(secs + 2)
            sampler.stop_flag.set()
            return {"meta": meta(), "relay_no_room": sampler.summary(began + 1, time.time())["relay"]}
        run.relay(port)
        run.godot("server", "server", relay="ws://127.0.0.1:%d" % port, idle=1, secs=secs, warm=2, mode="capacity", pace="sleep")
        sampler = Sampler(run.procs)
        run.wait_done(["server"], secs + 60)
        sampler.stop_flag.set()
        server = run.result("server")
        usage = sampler.summary(server["open_unix"], server["close_unix"])["server"]
        return {"meta": meta(), "server": server, "server_usage": usage,
                "passes": server["fps"] >= 58 and usage["cpu_sec_per_sec"] < 0.10}
    finally:
        run.close()


def capacity(secs):
    idle = alone("server", 20)
    save("capacity-idle.json", idle)
    print("idle server fps=%.1f cpu=%.3f cores pass=%s" % (idle["server"]["fps"], idle["server_usage"]["cpu_sec_per_sec"], idle["passes"]), flush=True)
    relay = alone("relay", 15)
    save("capacity-relay-no-room.json", relay)
    print("relay no room", relay["relay_no_room"], flush=True)
    for topo in "BC":
        for loads, bots in ((2, 6), (8, 0)):
            r = capacity_run(topo, loads, bots, secs)
            save("capacity-%s-%dload-%dbot.json" % (topo, loads, bots), r)
            s = r["server"]
            print("%s %d load + %d bot: server %s relay %s fps=%.1f frame p50/p95/max=%.1f/%.1f/%.1f ms rx/seat=%d B/s tx/seat=%d B/s healthy=%s stages=%d %s" % (
                topo, loads, bots, r["server_usage"], r["relay_usage"], s["fps"], s["frame_ms_p50"], s["frame_ms_p95"], s["frame_ms_max"],
                r["rx_bytes_per_seat_per_sec"], r["tx_bytes_per_seat_per_sec"], r["all_clients_healthy"], len(s["stages"]), r["errors"] or ""), flush=True)
    return 0


def limit_run(quota_ms, secs):
    """Topology C paused to a CPU quota: 2 probe clients on 25 ms legs + 6 bots."""
    run = Run()
    try:
        server_port, a, b = free_ports(3)
        url = "ws://127.0.0.1:%d" % server_port
        legs = [{"name": n, "listen": p, "target": server_port, "delay_ms": LEG_MS} for n, p in (("joiner1", a), ("joiner2", b))]
        run.proxy(legs, "sleep")
        began = time.time()
        server = run.godot("server", "server", relay=url, embed_relay=1, clients=2, bots=6, secs=secs, warm=5, mode="capacity", pace="sleep")
        run.start("throttle", [sys.executable, "-I", TOOL, "throttle", str(server.pid), str(quota_ms), os.path.join(run.dir, "throttle.json")])
        run.wait_log("server", "ROOM", 240)
        boot = float(run.log("server").split("ROOM unix=")[1].split()[0]) - began
        for i, p in enumerate((a, b)):
            n = "joiner%d" % (i + 1)
            run.godot(n, "client", relay="ws://127.0.0.1:%d" % p, name=n, secs=secs, warm=5, pace="sleep")
        run.wait_done(["joiner1", "joiner2"], secs + 120)
        run.stop()
        run.wait_done(["server"], 60)
        run.procs["throttle"].terminate()
        run.procs["throttle"].wait(10)
        clients = [run.result("joiner1"), run.result("joiner2")]
        felts = [v for c in clients if c for v in c["felts"]]
        return {"meta": meta(), "quota_ms_per_80ms": quota_ms, "seconds_to_room_code": round(boot, 1),
                "server": run.result("server"), "clients": clients, "throttle": run.result("throttle"),
                "errors": run.errors(), "felt_p50": pct(felts, 0.5), "felt_n": len(felts),
                "gap_p95": max([c["gap_p95"] for c in clients if c] or [-1])}
    finally:
        run.close()


def limits(secs):
    rows, control = [], None
    for quota in (0, 80, 10, 5):
        try:
            r = limit_run(quota, secs)
        except RuntimeError as e:
            r = {"meta": meta(), "quota_ms_per_80ms": quota, "failed": str(e)}
        save("limits-emulated-%dms.json" % quota, r)
        if "failed" not in r:
            control = control or r
            r["fits"] = (r["gap_p95"] <= control["gap_p95"] + 17 and r["server"]["fps"] >= 58
                         and r["felt_n"] > 0 and r["felt_p50"] <= control["felt_p50"] + 25)
            save("limits-emulated-%dms.json" % quota, r)
            line = "EMULATED quota=%s ms/80ms fps=%.1f gap_p95=%s felt_p50=%s n=%d room_code_after=%ss cpu=%s%% fits=%s" % (
                quota or "none", r["server"]["fps"], r["gap_p95"], r["felt_p50"], r["felt_n"], r["seconds_to_room_code"],
                (r["throttle"] or {}).get("cpu_pct_of_a_core"), r["fits"])
        else:
            line = "EMULATED quota=%s FAILED %s" % (quota, r["failed"][:200])
        rows.append(line)
        print(line, flush=True)
    save("limits-summary.txt", "Pause-the-process emulation on macOS, not a Linux cgroup limit.\n" + "\n".join(rows) + "\n")
    return 0


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    opt = dict(a.lstrip("-").split("=", 1) for a in sys.argv[2:] if a.startswith("--"))
    if cmd == "proxy":
        proxy(sys.argv[2])
    elif cmd == "throttle":
        throttle(int(sys.argv[2]), float(sys.argv[3]), sys.argv[4])
    elif cmd == "smoke":
        return smoke()
    elif cmd == "latency":
        return latency(int(opt.get("secs", 30)))
    elif cmd == "capacity":
        return capacity(int(opt.get("secs", 60)))
    elif cmd == "limits":
        return limits(int(opt.get("secs", 45)))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
