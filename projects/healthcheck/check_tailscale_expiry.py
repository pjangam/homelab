#!/usr/bin/env python3
"""Warn before a homelab server's Tailscale login (node key) expires.

Logins last 180 days unless key expiry is switched off for the machine. xero's
ran out on 2026-12-09 and every https://xero.<tailnet>/ page was gone for four
days before anyone noticed.

Prints one problem per expiring login: a headline, then indented detail lines
(healthcheck.sh re-alerts only when a headline changes, so the day count stays
in the detail). Headlines change at WARN_DAYS, URGENT_DAYS and on expiry, which
makes three alerts per login. Silent when all is well.

Linux nodes only (xero, the Pi, the container sidecars): phones and laptops
ask for a new login themselves, and old ones sit expired on purpose.

  projects/healthcheck/check_tailscale_expiry.py              # live
  projects/healthcheck/check_tailscale_expiry.py status.json  # a saved status
"""
import json
import os
import subprocess
import sys
from datetime import datetime, timezone

WARN_DAYS = int(os.environ.get("TS_WARN_DAYS", 14))
URGENT_DAYS = int(os.environ.get("TS_URGENT_DAYS", 3))
OFF = "Tailscale admin console -> Machines -> {} -> ... -> Disable key expiry"


def problem(headline, *details):
    print("\n".join([f"🔑 {headline}", *(f"  {d}" for d in details)]))


def main():
    if len(sys.argv) > 1:
        status = json.load(open(sys.argv[1]))
    else:
        try:
            out = subprocess.run(["tailscale", "status", "--json"], capture_output=True, text=True, timeout=20)
            status = json.loads(out.stdout)
        except (OSError, ValueError, subprocess.TimeoutExpired):
            problem("Tailscale on xero not answering", "check: systemctl status tailscaled")
            return
    state = status.get("BackendState")
    if state in ("NeedsLogin", "Stopped"):
        # No peer list in this state, so nothing else can be checked
        what = "logged out of" if state == "NeedsLogin" else "disconnected from"
        problem(f"xero {what} Tailscale", "its tailnet pages and DNS are unreachable",
                "on xero: tailscale up --operator=pramod", "then " + OFF.format("xero"))
        return
    now = datetime.now(timezone.utc)
    nodes = [status.get("Self") or {}] + list((status.get("Peer") or {}).values())
    for node in sorted(nodes, key=lambda n: n.get("HostName", "")):
        if node.get("OS") != "linux" or not node.get("KeyExpiry"):
            continue
        name = node["HostName"]
        # Go prints up to nanoseconds; seconds are enough
        expiry = datetime.strptime(node["KeyExpiry"][:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
        days = (expiry - now).total_seconds() / 86400
        date = expiry.astimezone().strftime("%Y-%m-%d")
        if node.get("Expired") or days <= 0:
            problem(f"Tailscale login for {name} EXPIRED", f"on {date}; its tailnet address is down",
                    "sign that node in again (tailscale up), then " + OFF.format(name))
        elif days < WARN_DAYS:
            when = "very soon" if days < URGENT_DAYS else "soon"
            problem(f"Tailscale login for {name} expires {when} ({date})", f"{days:.0f} days left",
                    OFF.format(name))


if __name__ == "__main__":
    main()
