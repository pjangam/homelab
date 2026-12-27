#!/bin/bash
# One-shot, runs ON the wol Pi: wait for xero to go down, leave it off for N
# minutes, then wake it with the usual sender (wol-xero-sender.sh: a packet
# every 20s until xero has been up for 2 min, 20 min at most).
# For clearing hardware that a quick off/on does not reset (the Bluetooth chip,
# projects/spotifyd/README.md Traps). If xero answers again during the wait
# (a Wi-Fi blip on the Pi, or it was started by hand) it goes back to watching.
#
#   wake_after_off.sh [minutes]     # default 10; gives up after 3h with no shutdown
set -uo pipefail
OFF_MIN=${1:-10}
XERO=${XERO:-192.168.1.123}
SENDER=${SENDER:-/usr/local/bin/wol-xero-sender.sh}
POLL=${POLL:-5}
GIVE_UP_S=${GIVE_UP_S:-10800}

up() { ping -c1 -W2 "$XERO" &>/dev/null; }
log() { logger -t wake-after-off "$*"; echo "$*"; }

log "watching $XERO; will wake it ${OFF_MIN} min after it goes down"
misses=0 down_at=0
while :; do
  if up; then
    [ "$down_at" -eq 0 ] || log "xero answers again - back to watching"
    misses=0 down_at=0
    [ "$SECONDS" -lt "$GIVE_UP_S" ] || { log "no shutdown seen - giving up"; exit 1; }
  else
    misses=$((misses + 1))
    if [ "$misses" -eq 6 ]; then down_at=$SECONDS; log "xero is down"; fi
    if [ "$down_at" -gt 0 ] && [ $((SECONDS - down_at)) -ge $((OFF_MIN * 60)) ]; then
      log "off for ${OFF_MIN} min - waking it"
      exec "$SENDER"
    fi
  fi
  sleep "$POLL"
done
