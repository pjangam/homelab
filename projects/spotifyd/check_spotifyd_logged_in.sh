#!/usr/bin/env bash
# Has xero's spotifyd logged in to Spotify since its current start?
#   exit 0: yes, or can't tell    exit 1: no - it is logged out
# Logged out = running, but no "Authenticated as" in its journal since it
# started. Restarts can't fix that (2026-12-07 to 12-11): pick xero in the
# Spotify app once, README Troubleshooting. Used by healthcheck.sh (its alert
# says exactly that) and watchdog_spotify_listed.sh (no Claude run for it).
set -uo pipefail
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
since=$(systemctl --user show spotifyd -p ActiveEnterTimestamp --value 2>/dev/null)
[ -n "$since" ] || exit 0
journalctl --user -u spotifyd --since "$since" --no-pager 2>/dev/null | grep "Authenticated as" >/dev/null
