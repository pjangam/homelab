#!/usr/bin/env bash
# Watchdog: restarts spotifyd if its connection to Spotify's backend gets
# stuck. Observed failure mode (2026-08-04): after a "Websocket peer does
# not respond" warning, spotifyd sometimes never reconnects - the process
# stays alive and systemd reports it "active", but the TCP connection to
# Spotify's AP sits in CLOSE-WAIT forever and the daemon silently stops
# showing up as a Connect device. Restart=always doesn't help here because
# the process never exits, so systemd has no failure event to react to.
#
# Second failure mode (2026-09-11): spotifyd's libmdns zeroconf server sets
# itself up exactly once at startup. If no interface is usable at that moment
# - e.g. the user manager started before NetworkManager finished at boot - it
# logs "Setting up dns-sd failed" and then runs forever looking completely
# healthy: authenticated, connected to the AP, no stuck sockets, nothing for
# the CLOSE-WAIT check below to see. It just never advertises itself as a
# Connect device, so it vanishes from the Spotify app and any spotcast
# media_player entity targeting it goes unavailable. This never self-heals,
# so it's restarted on sight rather than after a threshold.
#
# Third failure mode (2026-10-26, on the Pi): spotifyd logs "Connection to
# server closed" and then never logs in to Spotify again by itself. The
# process stays up and keeps advertising on the LAN, so the advertising check
# is green, but Spotify's Web API no longer knows the device: spotcast's play
# fails with "Device not found". On 2026-10-26 it sat like that from 00:34 to
# 11:08, when a phone on the LAN woke it. Restarted once the closed
# connection has gone SESSION_GRACE_MIN without a later "Authenticated as".
#
# Every restart is appended to restarts.log so healthcheck.sh can flag
# repeated flapping (a one-off hang is fine to silently self-heal; restarting
# every few minutes means something's actually wrong and needs a look).
#
# None of these restarts happens while spotifyd is playing (since 2026-12-18,
# when a restart most likely cut a 17 min song): it waits for the music to
# stop, for PLAYING_MAX_MIN at most so a stuck player can't block it forever.
#
# Run every 5 minutes: a systemd timer on xero (jobs.toml), cron on the Pi.
set -uo pipefail

STATE_DIR="$HOME/.cache/spotifyd-watchdog"
DOWN_SINCE_FILE="$STATE_DIR/down-since"
RESTART_LOG="$STATE_DIR/restarts.log"
DOWN_THRESHOLD_MIN=15
SESSION_GRACE_MIN=5
PLAYING_MAX_MIN="${PLAYING_MAX_MIN:-60}"
PLAYING="${PLAYING:-$(dirname "$(readlink -f "$0")")/spotifyd_playing.sh}"
DEFER_FILE="$STATE_DIR/restart-deferred" # "<pid> <unix time the wait started>"
LOG_TAG="spotifyd-watchdog"

# cron runs with no XDG_RUNTIME_DIR, so `systemctl --user` fails with
# "Failed to connect to bus" - same env this repo's other scripts set for
# the same reason (see healthcheck.sh, white-noise-mqtt.py).
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"

mkdir -p "$STATE_DIR"

pid=$(systemctl --user show -p MainPID --value spotifyd.service 2>/dev/null)

if [ -z "$pid" ] || [ "$pid" = "0" ]; then
  # Not running at all - systemd's Restart=always owns getting it back up.
  rm -f "$DOWN_SINCE_FILE"
  exit 0
fi

# This process's log lines. Scoped to the current MainPID so a failure logged
# by a previous, already-replaced invocation can't retrigger this forever.
# Matched on _PID alone, not `--user -u`: the Pi keeps no user journal, so its
# spotifyd lines only exist in the system journal (readable through `adm`).
journal=$(journalctl _PID="$pid" -o short-unix --no-pager 2>/dev/null)

# The wait ends with the fault: any run that isn't deferring clears it, so a
# later fault gets its own full PLAYING_MAX_MIN.
deferring=false
trap '$deferring || rm -f "$DEFER_FILE"' EXIT

restart() { # reason
  local dpid="" since="" now
  now=$(date +%s)
  if "$PLAYING" "$pid"; then
    [ -f "$DEFER_FILE" ] && read -r dpid since < "$DEFER_FILE"
    if [ "$dpid" != "$pid" ] || ! [[ "$since" =~ ^[0-9]+$ ]]; then
      since=$now
      echo "$pid $now" > "$DEFER_FILE"
      logger -t "$LOG_TAG" "$1 (pid $pid) - music is playing, waiting up to ${PLAYING_MAX_MIN}m for it to stop"
    fi
    if [ $(( (now - since) / 60 )) -lt "$PLAYING_MAX_MIN" ]; then
      deferring=true
      exit 0
    fi
    logger -t "$LOG_TAG" "still playing after ${PLAYING_MAX_MIN}m - not waiting any longer"
  fi
  logger -t "$LOG_TAG" "$1 (pid $pid) - restarting"
  systemctl --user restart spotifyd
  rm -f "$DOWN_SINCE_FILE"
  date -Iseconds >> "$RESTART_LOG"
  logger -t "$LOG_TAG" "spotifyd restarted"
  exit 0
}

# Zeroconf check.
if grep -q "Setting up dns-sd failed" <<<"$journal"; then
  restart "spotifyd zeroconf setup failed at startup - not advertising as a Connect device"
fi

# Session check: the last session event decides. Field 1 is the unix time.
last=$(grep -E "Connection to server closed|Authenticated as" <<<"$journal" | tail -1)
if grep -q "Connection to server closed" <<<"$last"; then
  closed_at=${last%%.*}
  closed_min=$(( ($(date +%s) - closed_at) / 60 ))
  if [ "$closed_min" -ge "$SESSION_GRACE_MIN" ]; then
    restart "spotifyd lost its Spotify session ${closed_min}m ago and never logged back in"
  fi
fi

# A CLOSE-WAIT with Recv-Q 0 just means the remote end closed and spotifyd
# hasn't called close() yet - normal, and clears within seconds even during
# healthy reconnect cycling (observed 2026-08-04: a stale post-reconnect fd
# lingered in this state while a separate ESTAB connection worked fine).
# Recv-Q > 0 means data arrived that spotifyd never read - the actual hang
# signature from the 2026-08-04 incident this watchdog was built for.
stuck=$(ss -tnp 2>/dev/null | awk -v needle="pid=$pid," '$1 == "CLOSE-WAIT" && $2+0 > 0 && index($0, needle)')

if [ -z "$stuck" ]; then
  rm -f "$DOWN_SINCE_FILE"
  exit 0
fi

if [ ! -f "$DOWN_SINCE_FILE" ]; then
  date +%s > "$DOWN_SINCE_FILE"
  logger -t "$LOG_TAG" "spotifyd has a stuck CLOSE-WAIT connection - starting watch: $stuck"
  exit 0
fi

down_since=$(cat "$DOWN_SINCE_FILE")
now=$(date +%s)
elapsed_min=$(( (now - down_since) / 60 ))

if [ "$elapsed_min" -ge "$DOWN_THRESHOLD_MIN" ]; then
  restart "spotifyd stuck for ${elapsed_min}m"
else
  logger -t "$LOG_TAG" "spotifyd stuck for ${elapsed_min}m (threshold ${DOWN_THRESHOLD_MIN}m) - waiting"
fi
