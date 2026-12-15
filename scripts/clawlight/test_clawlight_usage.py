#!/usr/bin/env python3
"""Tests the usage limits: reading `claude -p /usage`, and what a failed poll does.

Run: python3 scripts/clawlight/test_clawlight_usage.py
"""
import importlib.util
import subprocess
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

REPO = Path(__file__).resolve().parent.parent.parent

spec = importlib.util.spec_from_file_location("clawlight_server", REPO / "clawlight" / "server.py")
srv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(srv)

failures = 0


def check(desc, got, want):
    global failures
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {desc}")
    if not ok:
        print(f"      expected {want!r}, got {got!r}")
        failures += 1


def ts(*when, zone="Asia/Kolkata"):
    return int(datetime(*when, tzinfo=ZoneInfo(zone)).timestamp())


NEW = """You are currently using your subscription to power your Claude Code usage

Current session: 14% used · 1h 38m of 5h · resets Dec 15, 6pm (Asia/Kolkata)
Current week (all models): 53% used · day 6 of 7 · resets Dec 17, 2:30pm (Asia/Kolkata)
Current week (Fable): 0% used · resets Dec 17, 2:30pm (Asia/Kolkata)

Last 24h · 3333 requests · 4 sessions
"""
OLD = NEW.replace(", 6pm", " at 6pm").replace(", 2:30pm", " at 2:30pm")
NOW = ts(2026, 12, 15, 14, 40)
WANT = {"five_hour": {"used_percentage": 14, "resets_at": ts(2026, 12, 15, 18)},
        "seven_day": {"used_percentage": 53, "resets_at": ts(2026, 12, 17, 14, 30)},
        "seven_day_fable": {"used_percentage": 0, "resets_at": ts(2026, 12, 17, 14, 30)}}

check("all three limits (2.1.347 wording)", srv.parse_usage(NEW, NOW), WANT)
check("all three limits (2.1.345 wording)", srv.parse_usage(OLD, NOW), WANT)
check("a January reset seen in December is next year",
      srv.parse_usage("Current session: 1% used · resets Jan 1, 2am (UTC)", ts(2026, 12, 31, 23, zone="UTC")),
      {"five_hour": {"used_percentage": 1, "resets_at": ts(2027, 1, 1, 2, zone="UTC")}})
check("unknown text gives nothing", srv.parse_usage("Please run /login", NOW), {})

clock = [float(NOW)]
srv.time.time = lambda: clock[0]
srv.fetch_usage = lambda: NEW
srv.poll_usage()
check("a poll reaches the snapshot", srv.snapshot()["usage"], WANT)


def broken():
    raise subprocess.CalledProcessError(1, "claude")


for desc, fetch in [("claude failing", broken), ("unreadable output", lambda: "Please run /login"),
                    ("claude repeating old numbers", lambda: NEW.replace("14%", "9%") + "Showing last-known usage")]:
    srv.fetch_usage = fetch
    srv.poll_usage()
    check(f"{desc} keeps the last numbers", srv.snapshot()["usage"], WANT)
clock[0] += srv.USAGE_MAX_AGE_SECONDS
check("but not once they are too old", srv.snapshot()["usage"], {})

print(f"\n{failures} failure(s)" if failures else "\nall passed")
raise SystemExit(bool(failures))
