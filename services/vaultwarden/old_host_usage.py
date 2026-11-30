#!/usr/bin/env python3
"""Which clients still use Vaultwarden on the old name, https://xero.<tailnet>/.

Phase 3 of tracker/vaultwarden-own-hostname.md retires that name once no
client has used it for QUIET_DAYS. Caddy writes every request the old name's
catch-all sends to Vaultwarden to /data/vault-old-host.log (in the caddy
container; the other handles are log_skip'd, see services/caddy/Caddyfile).

    old_host_usage.py            # report: clients seen, last use, days quiet
    old_host_usage.py --notify   # daily job: also push to ntfy once quiet

Requests from xero itself are listed as "xero (tests)" and do not count: they
are manual checks, not a client. Exit code is always 0 unless the log cannot
be read.
"""
import json
import os
import subprocess
import sys
import time
from datetime import datetime

QUIET_DAYS = 7
STATE = os.path.expanduser("~/.local/state/vault-old-host/notified")
XERO_IPS = {"100.70.215.25", "127.0.0.1", "192.168.1.123", "::1"}


def read_log_lines():
    # Rolled files are named by Caddy with a timestamp; list them all.
    ls = subprocess.run(["docker", "exec", "caddy", "sh", "-c", "ls /data/vault-old-host*.log 2>/dev/null"],
                        capture_output=True, text=True)
    files = ls.stdout.split()
    if not files:
        return None
    out = subprocess.run(["docker", "exec", "caddy", "cat", *files], capture_output=True, text=True)
    return out.stdout.splitlines()


def tailnet_names():
    try:
        st = json.loads(subprocess.run(["tailscale", "status", "--json"], capture_output=True, text=True).stdout)
    except (ValueError, FileNotFoundError):
        return {}
    names = {}
    for peer in [st.get("Self", {})] + list(st.get("Peer", {}).values()):
        for ip in peer.get("TailscaleIPs", []):
            names[ip] = peer.get("HostName", ip)
    return names


def client_label(headers):
    def h(name):
        v = headers.get(name) or []
        return v[0] if v else ""
    name = h("Bitwarden-Client-Name")
    ver = h("Bitwarden-Client-Version")
    if name:
        return f"{name} {ver}".strip()
    ua = h("User-Agent")
    return ua[:60] if ua else "unknown"


def main():
    notify = "--notify" in sys.argv
    lines = read_log_lines()
    if lines is None:
        print("no log yet (/data/vault-old-host*.log in the caddy container)")
        return 0
    names = tailnet_names()
    clients = {}  # (device, client) -> [count, last_ts]
    last_real = 0.0
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        r = d.get("request", {})
        ip = r.get("client_ip") or r.get("remote_ip", "")
        ts = float(d.get("ts", 0))
        own = ip in XERO_IPS
        device = "xero (tests)" if own else names.get(ip, ip)
        key = (device, client_label(r.get("headers", {})))
        c = clients.setdefault(key, [0, 0.0])
        c[0] += 1
        c[1] = max(c[1], ts)
        if not own:
            last_real = max(last_real, ts)

    print(f"{'device':<22} {'client':<34} {'requests':>8}  last used")
    for (device, client), (n, ts) in sorted(clients.items(), key=lambda kv: -kv[1][1]):
        print(f"{device:<22} {client:<34} {n:>8}  {datetime.fromtimestamp(ts):%Y-%m-%d %H:%M}")
    if last_real:
        quiet = (time.time() - last_real) / 86400
        print(f"\nold name last used by a client {datetime.fromtimestamp(last_real):%Y-%m-%d %H:%M}, "
              f"{quiet:.1f} days ago (retire after {QUIET_DAYS})")
    else:
        # Logging started 2026-11-30; no client since then.
        first = min((float(json.loads(l).get("ts", 0)) for l in lines if l.startswith("{")), default=time.time())
        quiet = (time.time() - first) / 86400
        print(f"\nno client has used the old name since logging started "
              f"{datetime.fromtimestamp(first):%Y-%m-%d %H:%M} ({quiet:.1f} days)")

    if notify:
        if quiet >= QUIET_DAYS and not os.path.exists(STATE):
            here = os.path.dirname(os.path.abspath(__file__))
            root = os.path.abspath(os.path.join(here, "../.."))
            msg = (f"No client has used https://xero.<tailnet>/ for Vaultwarden in {quiet:.0f} days. "
                   "Ready for phase 3 (retire the old name), tracker/vaultwarden-own-hostname.md")
            subprocess.run(["bash", "-c",
                            f'set -a; [ -f "{root}/.env.ntfy" ] && . "{root}/.env.ntfy"; set +a; '
                            f'. "{root}/tools/notify/push_ntfy.sh"; push_ntfy "$0" "$1" 3 key',
                            "Vaultwarden old name quiet", msg])
            os.makedirs(os.path.dirname(STATE), exist_ok=True)
            open(STATE, "w").write(f"{datetime.now():%Y-%m-%d %H:%M}\n")
            print("ntfy sent")
        elif quiet < QUIET_DAYS and os.path.exists(STATE):
            os.remove(STATE)  # used again after the alert: alert again when quiet
    return 0


if __name__ == "__main__":
    sys.exit(main())
