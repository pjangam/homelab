#!/usr/bin/env python3
"""Tests how long a session stays on the light: process reports, staleness, restarts.

Run: python3 scripts/clawlight/test_clawlight_sessions.py
"""
import importlib.util
import json
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent

spec = importlib.util.spec_from_file_location("clawlight_server", REPO / "clawlight" / "server.py")
srv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(srv)

failures = 0
clock = [1_000_000.0]
srv.time.time = lambda: clock[0]
srv.NTFY_TOKEN = "x"
pushes = []
pending = []  # run after the event: the server queues a push while holding its lock
srv.schedule = lambda delay, fn: pending.append(fn)
srv.push_notification = lambda labels: pushes.append(labels)
SOCK = "/private/tmp/tmux-501/default"


def check(desc, got, want):
    global failures
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {desc}")
    if not ok:
        print(f"      expected {want!r}, got {got!r}")
        failures += 1


def reset():
    srv.sessions.clear()
    srv.dormant.clear()
    srv.last_notify_ts = 0.0
    pushes.clear()


def event(sid, state, pid="1", host="mac", tmux=True):
    srv.report(sid, host, state, f"/x/{sid}", SOCK if tmux else "", "%1" if tmux else "", "", pid)
    run_pending()


def run_pending():
    while pending:
        pending.pop()()


def light():
    return {s["id"]: s["state"] for s in srv.snapshot()["sessions"]}


def quiet(minutes, pids=None, host="mac"):
    """Time passes; the agent reports `pids` every 30 s, or not at all."""
    for _ in range(minutes * 2):
        clock[0] += 30
        if pids is not None:
            srv.report_alive(host, set(pids))
            run_pending()


reset(); event("a", "waiting"); quiet(300, ["1"])
check("a waiting session stays while its Claude runs", light(), {"a": "waiting"})
quiet(1, [])
check("and leaves within a minute of closing", light(), {})

reset(); event("a", "waiting"); quiet(1, ["1"])
for pids in ([], ["1"], []):
    srv.report_alive("mac", set(pids))
check("one missed sighting does not remove it", light(), {"a": "waiting"})

reset(); event("old", "waiting", pid="1"); quiet(1, ["1"]); event("new", "active", pid="2"); quiet(1, ["2"])
check("a killed Claude leaves though a new one took its pane", light(), {"new": "active"})

reset(); event("a", "waiting", tmux=False); quiet(31, ["1"])
check("outside tmux the 30 minutes still apply", light(), {})

reset(); event("a", "waiting"); event("x", "waiting", host="xero"); quiet(1, ["1"]); quiet(2, [])
check("one host's report leaves another host alone", light(), {"x": "waiting"})

reset(); event("a", "waiting"); quiet(20, [])
check("a process never recognised keeps the 30 minutes", light(), {"a": "waiting"})

for how, wake in (("its agent", lambda: quiet(1, ["1"])), ("a hook", lambda: event("a", "input_needed")),
                  ("a subagent ending", lambda: event("a", "task_end"))):
    reset(); event("a", "input_needed"); quiet(45); asleep = light(); event("b", "active", pid="2"); wake()
    check(f"asleep it is off the light; {how} brings it back without a second push",
          (asleep, light(), len(pushes)), ({}, {"a": "waiting", "b": "active"}, 1))
reset(); event("a", "input_needed"); event("a", "active"); clock[0] += 3600; event("a", "input_needed")
check("a new prompt does push again", len(pushes), 2)

reset(); event("a", "waiting"); quiet(45); event("a", "end"); quiet(1, ["1"])
check("a session that ended does not come back", light(), {})
reset(); event("a", "waiting"); quiet(3 * 24 * 60); quiet(1, ["1"])
check("a weekend away does not lose it", light(), {"a": "waiting"})
reset(); event("a", "waiting"); quiet(15 * 24 * 60); quiet(1, ["1"])
check("two weeks do", (light(), srv.dormant), ({}, {}))

reset(); event("a", "active"); event("a", "task_start"); quiet(29, ["1"])
check("a working session stays green", light(), {"a": "active"})
quiet(2, ["1"])
check("silent for 30 min it is your turn, without a push", (light(), pushes), ({"a": "waiting"}, []))

reset(); event("old", "waiting"); clock[0] += 5; event("new", "active"); quiet(20, ["1"]); event("new", "active"); quiet(12, ["1"])
check("only the newest session of a process is kept", light(), {"new": "active"})

# --- the car's lines -----------------------------------------------------------
def lines():
    return [srv.summary(srv.snapshot(), group)["text"] for group in srv.HA_SENSORS]


def named(name, cwd, state):
    srv.report(cwd + name, "mac", state, cwd, SOCK, "%1", name, "1")


reset()
check("nothing running", lines(), ["No sessions"] * 3)
named("hardware", "/home/p/code/homelab", "waiting"); named("homelab", "/x/homelab", "active")
named("postbooking", "/x/postbooking", "active"); named("cruisebound", "/x/java-api", "shells")
check("a waiting homelab session does not hide the work", lines(),
      ["Needs you: homelab:hardware", "Working: postbooking", "Needs you: hardware"])
named("postbooking", "/x/postbooking", "waiting"); named("0", "/x/api", "waiting")
check("together, work comes first; an unnamed tmux session shows its directory", lines(),
      ["Needs you: api:0, postbooking, homelab:hardware", "Needs you: api:0, postbooking", "Needs you: hardware"])

# --- restarts -------------------------------------------------------------------
srv.STATE_FILE = Path(tempfile.mkdtemp()) / "deep" / "sessions.json"
reset(); event("a", "input_needed"); event("b", "shells", pid="2"); before = srv.snapshot(); srv.save_sessions()
reset(); srv.load_sessions()
check("a restart keeps every session", srv.snapshot(), before)
event("b", "active", pid="2")
check("and does not push again for one already asking", pushes, [])
reset(); srv.report("a", "mac", "input_needed", "/x/a", SOCK, "%1", "", "1"); srv.save_sessions()
reset(); pending.clear(); srv.load_sessions(); run_pending()
check("a push still in its delay is sent after the restart", len(pushes), 1)
reset(); clock[0] += 3600; srv.load_sessions()
check("what went stale while down is not shown", light(), {})
for bad in ("", "[]", '{"sessions": 5, "dormant": {}}', json.dumps({"sessions": {"a": {}}, "dormant": {}})):
    reset(); srv.STATE_FILE.write_text(bad); srv.load_sessions()
    check(f"unusable file starts empty: {bad[:24]!r}", light(), {})

print(f"\n{failures} failure(s)" if failures else "\nall passed")
raise SystemExit(bool(failures))
