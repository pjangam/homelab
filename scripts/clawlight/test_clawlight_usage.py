#!/usr/bin/env python3
"""Tests the usage limits: how reports merge, and what report-usage.sh sends.

The risk is a wrong number that looks right: an idle session re-reporting hours
old figures over fresh ones. Uses a throwaway local server, never the live one.

Run: python3 scripts/clawlight/test_clawlight_usage.py
"""
import importlib.util
import json
import os
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
REPORT = REPO / "clawlight" / "report-usage.sh"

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


now = int(time.time())
RESET = now + 3600


def merge(used, at, first=False, resets=RESET, name="five_hour", account="a"):
    srv.merge_usage(account, "mac", at, first, {name: {"used_percentage": used, "resets_at": resets}})


def used(name="five_hour", account="a"):
    return srv.usage[account]["windows"][name]["used_percentage"]


merge(10, now - 100, first=True)
merge(20, now - 50)
check("a newer observation wins", used(), 20)
merge(15, now - 80)
check("an older observation is ignored", used(), 20)
merge(5, now, first=True)
check("a first report of unknown age cannot lower the figure", used(), 20)
merge(3, now - 10)
check("a genuinely newer lower figure is accepted (early limit reset)", used(), 3)
merge(99, now, resets=RESET - 18000)
check("an earlier window never replaces a later one", used(), 3)
merge(1, now - 5, first=True, resets=RESET + 18000)
check("a later window always replaces", used(), 1)
merge(50, now - 5, name="seven_day")
check("a report without a window leaves that window alone", (used(), used("seven_day")), (1, 50))
for other_first in (True, False):
    srv.usage.pop("idle", None)
    merge(8, now, first=True, account="idle")
    merge(11, now - 100, first=other_first, account="idle")
    check(f"an idle session's first report (8) loses to an earlier-seen 11 (first={other_first})",
          used(account="idle"), 11)
srv.usage.pop("idle")
merge(7, now - 1, account="b")
check("accounts are kept apart, most recent first",
      [e["windows"]["five_hour"]["used_percentage"] for e in srv.snapshot()["usage"]], [7, 1])
check("the snapshot holds still between reports", srv.snapshot(), srv.snapshot())
merge(9, now - 200000, resets=now - 100000, account="gone")
check("a long-expired account is dropped", (len(srv.snapshot()["usage"]), "gone" in srv.usage), (2, False))

# --- the sender, against a real server on a spare port -------------------------
srv.usage.clear()
received = []
real_merge = srv.merge_usage
srv.merge_usage = lambda *a: (received.append(a), real_merge(*a))
httpd = srv.ThreadingHTTPServer(("127.0.0.1", 0), srv.Handler)
threading.Thread(target=httpd.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{httpd.server_port}"

tmp = Path(tempfile.mkdtemp())
(tmp / ".claude").mkdir()
(tmp / ".claude.json").write_text(json.dumps({"oauthAccount": {"accountUuid": "secret-uuid"}}))
(tmp / ".claude" / "settings.json").write_text(json.dumps({"hooks": {"Stop": [{"hooks": [
    {"type": "command", "command": f"CLAWLIGHT_SERVER_URL={base} CLAWLIGHT_HOST_NAME=testhost /x/set-status.sh waiting"}]}]}}))
# A stand-in for the real CLI: logs its arguments, prints what /usage prints.
(tmp / "bin").mkdir()
reset_text = time.strftime("%b %d at %I:%M%p", time.gmtime(RESET)).replace("AM", "am").replace("PM", "pm")
fake = tmp / "bin" / "claude"
fake.write_text(f"""#!/bin/sh
echo "$@" >> {tmp}/claude-calls
echo 'Current week (all models): 53% used · day 5 of 7 · resets {reset_text} (UTC)'
echo 'Current week (Fable): 4% used · resets {reset_text} (UTC)'
""")
fake.chmod(0o755)
env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAWLIGHT_", "CLAUDE_"))} | {"HOME": str(tmp), "PATH": f"{tmp}/bin:{os.environ['PATH']}"}


def send(limits, session="s1"):
    body = {"session_id": session, "cwd": "/private/path"} | ({"rate_limits": limits} if limits else {})
    out = subprocess.run(["bash", str(REPORT)], input=json.dumps(body), env=env, capture_output=True, text=True)
    return out.returncode, out.stdout + out.stderr


def limits(session_pct):
    return {"five_hour": {"used_percentage": session_pct, "resets_at": RESET},
            "seven_day": {"used_percentage": 52, "resets_at": now + 86400}}


check("no rate_limits: silent, exit 0", send(None), (0, ""))
check("no rate_limits: nothing sent", len(received), 0)
check("a report prints nothing, exit 0", send(limits(11)), (0, ""))
check("server found from the hooks, host label included", [r[1] for r in received], ["testhost", "testhost"])
check("the account id itself is never sent", "secret" in received[0][0] or len(received[0][0]) != 8, False)
check("the first report says so", received[0][3], True)
fable = received[1][4]["seven_day_fable"]
check("Fable comes from /usage, reset time parsed",
      (fable["used_percentage"], abs(fable["resets_at"] - RESET) < 60), (4, True))
check("/usage runs with hooks off", "disableAllHooks" in (tmp / "claude-calls").read_text(), True)
send(limits(11))
check("unchanged numbers are not re-sent", len(received), 2)
send(limits(12))
check("changed numbers are sent, and not as a first report", (len(received), received[-1][3]), (3, False))
check("/usage is not asked again straight away", len((tmp / "claude-calls").read_text().splitlines()), 1)
with urllib.request.urlopen(f"{base}/clawlight/api/status") as res:
    status = json.load(res)
check("status carries all three windows",
      {k: w["used_percentage"] for k, w in status["usage"][0]["windows"].items()}, {"five_hour": 12, "seven_day": 52, "seven_day_fable": 4})

for desc, bad in [("no windows", {"at": now, "windows": {}}),
                  ("windows not an object", {"at": now, "windows": 5}),
                  ("absurd reset time", {"at": now, "windows": {"five_hour": {"used_percentage": 1, "resets_at": now * 2}}}),
                  ("NaN percentage", {"at": now, "windows": {"five_hour": {"used_percentage": float("nan"), "resets_at": RESET}}})]:
    try:
        urllib.request.urlopen(f"{base}/clawlight/api/usage", data=json.dumps(bad).encode())
        code = 200
    except urllib.error.HTTPError as e:
        code = e.code
    check(f"rejected: {desc}", code, 400)

print(f"\n{failures} failure(s)" if failures else "\nall passed")
raise SystemExit(bool(failures))
