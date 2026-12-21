# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Loopback replay server for testing stage.html and the video pipeline offline.

Serves stage.html and a /metrics.json that steps through a recorded sequence, so
the page can be laid out, screenshotted and recorded without running the lab.

Sources, in order of preference:
  --jsonl FILE   a real artifacts/showcase/metrics.jsonl (one snapshot per line)
  --synth DIR    DIR holds the last real metrics.json and summary.json. The run
                 itself keeps only the last snapshot, so the sequence is built
                 from that snapshot and the measured per-phase totals. Every
                 number is interpolated from measured totals; it is a stand-in
                 for layout and pipeline tests, not a measurement. Snapshots
                 carry "replay_synthetic": true.

Control (all loopback, GET):
  /seek?phase=race&frac=0.5   jump to a point in a phase (frac 0..1)
  /seek?i=120                 jump to snapshot index
  /pause   /play              freeze or continue the clock
Binds 127.0.0.1 only. --port 0 picks a free port and prints it.
"""
import argparse
import json
import random
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HERE = Path(__file__).resolve().parent
STEP = 0.25
STANDBY_S = 2.0
LINGER_S = 6.0


def synth(src):
    src = Path(src)
    last = json.loads((src / "metrics.json").read_text())
    summ = json.loads((src / "summary.json").read_text())
    rnd = random.Random(7)
    phases = summ["phases"]
    kids0 = last["supervisor"]["children"]
    target = last["sessions"]["target"]
    base_procs = last["beam"]["process_count_at_start"]
    avg_mem = last["sessions"]["avg_memory_bytes"]
    snaps = []
    acc = dict(attempted=0, created=0, taken=0, replayed=0, db_unavailable=0, pool_busy=0)
    cancels = 0
    t = 0.0
    seq = 0
    state = {"incidents": {}, "helper_restarts": 0, "cap_restarts": 0, "clerk_restarts": 0}
    cap_pid_old, cap_pid_new = last["incidents"]["capacity_process"]["old_pid"], last["incidents"]["capacity_process"]["new_pid"]
    os_pids = [last["incidents"]["helper"]["killed_os_pid"], last["incidents"]["helper"]["new_os_pid"], last["incidents"]["capacity_process"]["new_helper_os_pid"]]
    inc = last["incidents"]

    def snap(phase, idx, planned, pe, rates, live, grid, cap_restarts, helper_restarts, os_pid, db_up, db_for, incidents, summary=None):
        nonlocal seq
        kids = []
        for k in kids0:
            k = dict(k)
            if k["id"].endswith("Capacity"):
                k["restarts"] = cap_restarts
                k["pid"] = cap_pid_new if cap_restarts else cap_pid_old
            else:
                k["restarts"] = 0
            kids.append(k)
        s = {
            "schema": 1, "seq": seq, "phase": phase, "phase_index": idx, "phase_count": 6,
            "phase_planned_s": planned, "phase_elapsed_s": round(pe, 2), "t": round(t, 2),
            "utc": "replay", "replay_synthetic": True,
            "beam": {"process_count": base_procs + live + 7, "process_count_at_start": base_procs,
                     "memory_total": 0, "memory_processes": 0, "schedulers": 7},
            "sessions": {"kind": "simulated_clerks", "note": last["sessions"]["note"], "live": live,
                         "spawned": live, "target": target, "avg_memory_bytes": avg_mem if live else 0,
                         "total_memory_bytes": avg_mem * live, "grid": grid},
            "bookings": {"attempted": acc["attempted"], "succeeded": acc["created"], "refused_taken": acc["taken"],
                         "repeats_recognized": acc["replayed"], "refused_db_unavailable": acc["db_unavailable"],
                         "refused_pool_busy": acc["pool_busy"], "other_errors": 0, "key_conflicts": 0,
                         "cancels_attempted": cancels, "cancelled": min(cancels, acc["created"])},
            "rate": rates,
            "sql": {"double_bookings": 0, "bookings_bad_events": 0, "double_bookings_max_seen": 0,
                    "bookings_bad_events_max_seen": 0, "active_rows": 0, "rows_since_start": acc["created"], "age_of_answer_ms": 60},
            "delivery": {"inbox_lag_events": 0, "oldest_undelivered_age_s": 0.0, "drained_by": last["delivery"]["drained_by"]},
            "helper": {"state": "up", "os_pid": os_pid, "restarts": helper_restarts, "hints_ok": 0, "hints_unavailable": 0},
            "supervisor": {"name": "ServiceContinuity.Supervisor", "children": kids, "restarts_total": cap_restarts,
                           "script_clerk_restarts": state["clerk_restarts"]},
            "db": {"reachable": db_up, "state_for_s": round(db_for, 1)},
            "incidents": dict(incidents),
        }
        if summary:
            s["summary"] = summary
        snaps.append(s)
        seq += 1

    def grid_of(live, replaced=None, replaced_until=0):
        g = ["1"] * live + ["."] * (target - live)
        if replaced is not None:
            g[replaced] = "n" if t < replaced_until else "1"
        return "".join(g)

    incidents = {}
    # standby
    while t < STANDBY_S:
        snap("standby", 0, 0, t, {"attempts_per_s": 0.0, "succeeded_per_s": 0.0, "refused_per_s": 0.0}, 0, "." * target, 0, 0, None, True, t, incidents)
        t += STEP
    t = 0.0
    db_since = 0.0
    helper_restarts = 0
    cap_restarts = 0
    os_pid = os_pids[0]
    replaced_until = 0
    for idx, ph in enumerate(phases, start=1):
        name, secs, d = ph["name"], ph["seconds"], ph["deltas"]
        n = max(1, int(round(secs / STEP)))
        t0 = t
        for k in range(n):
            pe = (k + 1) * STEP
            frac = pe / secs
            w = 1.0 + rnd.uniform(-0.15, 0.15) if name != "warmup" else 0
            # rates: delta spread over the phase
            per_att = d["attempted"] / secs
            per_ok = d["created"] / secs
            if name == "db_outage":
                # fewer successes while the database is down (3 s to 15 s into the phase)
                pass
            rates = {"attempts_per_s": round(per_att * w, 1), "succeeded_per_s": round(per_ok * w, 1), "refused_per_s": round((d["taken"] + d["db_unavailable"] + d["pool_busy"]) / secs * w, 1)}
            for key in acc:
                tgt = d.get({"attempted": "attempted", "created": "created", "taken": "taken", "replayed": "replayed", "db_unavailable": "db_unavailable", "pool_busy": "pool_busy"}[key], 0)
                acc[key] += tgt / n
            if name == "warmup":
                live = int(target * frac)
            else:
                live = target
            t = t0 + pe
            if name == "warmup":
                rates = {"attempts_per_s": 0.0, "succeeded_per_s": 0.0, "refused_per_s": 0.0}
            cancels = int(acc["created"] * 0.95)
            # incidents and counters that change inside phases
            if name == "crash_helper":
                if pe >= 1.6 and helper_restarts == 0:
                    helper_restarts = 1
                    os_pid = os_pids[1]
                    incidents["helper"] = dict(inc["helper"])
                if pe >= 5.0 and cap_restarts == 0:
                    cap_restarts = 1
                    helper_restarts = 2
                    os_pid = os_pids[2]
                    incidents["capacity_process"] = dict(inc["capacity_process"])
            if name == "crash_one" and pe >= 1.0 and state["clerk_restarts"] == 0:
                state["clerk_restarts"] = 1
                replaced_until = t + 5
                incidents["clerk"] = dict(inc["clerk"])
            db_up = True
            db_for = t - db_since
            if name == "db_outage":
                if 1.0 <= pe <= 13.0:
                    db_up = False
                    db_for = pe - 1.0
                    rates["succeeded_per_s"] = 0.0
                    rates["attempts_per_s"] = round(rates["attempts_per_s"] * 0.55, 1)
                if pe >= 13.0:
                    db_for = pe - 13.0
                if pe >= secs - 0.01:
                    incidents["db"] = dict(inc["db"])
            if name == "settle":
                rates = {"attempts_per_s": 0.0, "succeeded_per_s": 0.0, "refused_per_s": 0.0}
            snap(name, idx, secs, pe, rates, live, grid_of(live, 51 if state["clerk_restarts"] else None, replaced_until), cap_restarts, helper_restarts, os_pid, db_up, db_for, incidents)
    # done: the real final snapshot, repeated for the linger time
    n = int(LINGER_S / STEP)
    for k in range(n):
        s = json.loads(json.dumps(last))
        t += STEP
        s["seq"] = seq
        seq += 1
        s["t"] = round(t, 2)
        s["phase_elapsed_s"] = round((k + 1) * STEP, 2)
        s["replay_synthetic"] = True
        snaps.append(s)
    return snaps


def load_jsonl(path):
    out = []
    for ln in Path(path).read_text().splitlines():
        ln = ln.strip()
        if ln:
            out.append(json.loads(ln))
    return out


class Clock:
    def __init__(self, n, speed):
        self.n, self.speed = n, speed
        self.lock = threading.Lock()
        self.pos = 0.0  # in snapshots
        self.last = time.monotonic()
        self.playing = True

    def index(self):
        with self.lock:
            now = time.monotonic()
            if self.playing:
                self.pos += (now - self.last) * self.speed / STEP
            self.last = now
            self.pos = min(self.pos, self.n - 1)
            return int(self.pos)

    def seek(self, i):
        with self.lock:
            self.pos = float(max(0, min(self.n - 1, i)))
            self.last = time.monotonic()

    def set_playing(self, v):
        self.index()
        with self.lock:
            self.playing = v


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jsonl")
    ap.add_argument("--synth", metavar="DIR")
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--speed", type=float, default=1.0)
    ap.add_argument("--paused", action="store_true", help="start frozen at snapshot 0")
    args = ap.parse_args()
    if args.jsonl:
        snaps = load_jsonl(args.jsonl)
    elif args.synth:
        snaps = synth(args.synth)
    else:
        ap.error("give --jsonl or --synth")
    if not snaps:
        ap.error("no snapshots")
    # first index of each phase, for /seek
    first = {}
    for i, s in enumerate(snaps):
        first.setdefault(s["phase"], [i, 0])[1] = i
    clock = Clock(len(snaps), args.speed)
    if args.paused:
        clock.set_playing(False)
    stage = (HERE / "stage.html").read_bytes()

    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def send(self, code, body, ctype):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            u = urlparse(self.path)
            q = parse_qs(u.query)
            if u.path in ("/", "/stage.html"):
                self.send(200, stage, "text/html; charset=utf-8")
            elif u.path == "/metrics.json":
                self.send(200, json.dumps(snaps[clock.index()]).encode(), "application/json")
            elif u.path == "/seek":
                if "i" in q:
                    clock.seek(int(q["i"][0]))
                elif "phase" in q and q["phase"][0] in first:
                    a, b = first[q["phase"][0]]
                    clock.seek(a + float(q.get("frac", ["0"])[0]) * (b - a))
                else:
                    return self.send(400, b"unknown phase", "text/plain")
                self.send(200, str(clock.index()).encode(), "text/plain")
            elif u.path in ("/pause", "/play"):
                clock.set_playing(u.path == "/play")
                self.send(200, b"ok", "text/plain")
            else:
                self.send(404, b"not found", "text/plain")

    srv = ThreadingHTTPServer(("127.0.0.1", args.port), H)
    print("replay: http://127.0.0.1:%d/  (%d snapshots, %.1f s)" % (srv.server_address[1], len(snaps), len(snaps) * STEP), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
