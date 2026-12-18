#!/usr/bin/env bash
# Is this host's spotifyd playing right now? Exit 0 = yes, 1 = no or can't tell.
#   spotifyd_playing.sh [pid]     (default: spotifyd.service's MainPID)
#
# Both watchdogs ask this before a restart, because a restart cuts the song
# (2026-12-18: a 17 min track was most likely cut that way). It looks at the
# audio output, not at Spotify: once the session is dead, Spotify's own view
# is stale. librespot closes its output on pause and stop, so an open one
# means music. Two ways to see it, as the hosts may differ:
#   - the process holds an ALSA playback device open
#   - PipeWire has a running output stream from the process
# "Can't tell" counts as not playing, so a broken check never blocks a restart.
# Must stay self-contained: watchdog_spotify_listed.sh pipes it to the Pi.
set -uo pipefail
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"

pid="${1:-$(systemctl --user show -p MainPID --value spotifyd.service 2>/dev/null)}"
[[ "$pid" =~ ^[1-9][0-9]*$ ]] || exit 1

for fd in "${PROC_ROOT:-/proc}/$pid"/fd/*; do
  [[ "$(readlink "$fd" 2>/dev/null)" == /dev/snd/pcm*p ]] && exit 0
done

timeout 5 pw-dump 2>/dev/null | python3 -c '
import json, sys
pid = sys.argv[1]
try:
    objs = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
def props(o):
    return (o.get("info") or {}).get("props") or {}
def owned(p):
    return str(p.get("application.process.id")) == pid or str(p.get("pipewire.sec.pid")) == pid
clients = {o["id"] for o in objs if o.get("type", "").endswith(":Client") and owned(props(o))}
for o in objs:
    p = props(o)
    if (p.get("media.class") == "Stream/Output/Audio" and o["info"].get("state") == "running"
            and (owned(p) or p.get("client.id") in clients)):
        sys.exit(0)
sys.exit(1)
' "$pid" 2>/dev/null || exit 1
