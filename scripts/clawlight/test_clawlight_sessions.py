#!/usr/bin/env python3
"""Tests how long a session stays on the light: pane reports, staleness, restarts.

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
    srv.last_needing = set()
    srv.last_notify_ts = 0.0
    pushes.clear()


def event(sid, state, pane="%1", host="mac"):
    srv.report(sid, host, state, f"/x/{sid}", SOCK if pane else "", pane, "", "100")
    while pending:
        pending.pop()()


def light():
    return {s["id"]: s["state"] for s in srv.snapshot()["sessions"]}


def quiet(minutes, panes=None, host="mac", sock="/tmp/tmux-501/default", pid="100"):
    """Time passes; the agent reports `panes` every 30 s, or not at all."""
    for _ in range(minutes * 2):
        clock[0] += 30
        if panes is not None:
            srv.report_panes(host, sock, pid, set(panes))


reset(); event("a", "waiting"); quiet(300, ["%1"])
check("a waiting session stays while Claude runs in its pane", light(), {"a": "waiting"})
quiet(1, [])
check("and leaves within a minute of closing", light(), {})

reset(); event("a", "waiting"); quiet(1, ["%1"]); srv.report_panes("mac", SOCK, "100", set()); srv.report_panes("mac", SOCK, "100", {"%1"})
srv.report_panes("mac", SOCK, "100", set())
check("one missed sighting does not remove it", light(), {"a": "waiting"})

reset(); event("a", "waiting", pane=""); quiet(31, ["%1"])
check("outside tmux the 30 minutes still apply", light(), {})

reset(); event("a", "waiting"); event("x", "waiting", host="xero"); quiet(1, ["%1"]); quiet(2, [])
check("one host's report leaves another host alone", light(), {"x": "waiting"})

reset(); event("a", "waiting"); quiet(2, [], sock="/tmp/other")
check("and another tmux server's too", light(), {"a": "waiting"})

reset(); event("a", "input_needed"); check("a prompt pushes once", len(pushes), 1)
quiet(45)
check("no agent (laptop asleep): off the light after 30 min", light(), {})
quiet(1, ["%1"]); event("b", "active", pane="%2")
check("back when the agent is, without a second push", (light(), len(pushes)), ({"a": "waiting", "b": "active"}, 1))

reset(); event("a", "waiting"); quiet(45); event("a", "active")
check("a hook event brings it back as well", light(), {"a": "active"})
reset(); event("a", "waiting"); quiet(45); event("a", "end"); quiet(1, ["%1"])
check("a session that ended does not come back", light(), {})
reset(); event("a", "waiting"); quiet(25 * 60); quiet(1, ["%1"])
check("set-aside sessions are forgotten after a day", (light(), srv.dormant), ({}, {}))

reset(); event("a", "active"); event("a", "task_start"); quiet(29, ["%1"])
check("a working session stays green", light(), {"a": "active"})
quiet(2, ["%1"])
check("silent for 30 min it is your turn, without a push", (light(), pushes), ({"a": "waiting"}, []))

reset(); event("old", "waiting"); clock[0] += 5; event("new", "active"); quiet(20, ["%1"]); event("new", "active"); quiet(12, ["%1"])
check("only the newest session in a pane is kept", light(), {"new": "active"})

reset(); event("a", "input_needed"); quiet(45); quiet(1, ["%1"], pid="200")
check("a new tmux reusing the pane number does not revive an old session", (light(), srv.dormant), ({}, {}))
reset(); event("a", "waiting"); quiet(1, ["%1"]); srv.report_panes("mac", SOCK, "200", {"%1"})
check("and drops one still listed", light(), {})
reset(); event("a", "waiting"); quiet(20, [])
check("a pane never recognised keeps the 30 minutes", light(), {"a": "waiting"})

# --- restarts -------------------------------------------------------------------
srv.STATE_FILE = Path(tempfile.mkdtemp()) / "deep" / "sessions.json"
reset(); event("a", "input_needed"); event("b", "shells", pane="%2"); before = srv.snapshot(); srv.save_sessions()
reset(); srv.load_sessions()
check("a restart keeps every session", srv.snapshot(), before)
event("b", "active", pane="%2")
check("and does not push again for one already asking", pushes, [])
reset(); clock[0] += 3600; srv.load_sessions()
check("what went stale while down is not shown", light(), {})
for bad in ("", "[]", '{"sessions": 5, "dormant": {}}', json.dumps({"sessions": {"a": {}}, "dormant": {}})):
    reset(); srv.STATE_FILE.write_text(bad); srv.load_sessions()
    check(f"unusable file starts empty: {bad[:24]!r}", light(), {})

print(f"\n{failures} failure(s)" if failures else "\nall passed")
raise SystemExit(bool(failures))
