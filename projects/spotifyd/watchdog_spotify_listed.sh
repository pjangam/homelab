#!/usr/bin/env bash
# Watchdog for the failure watchdog_spotifyd.sh cannot see: Spotify's backend
# no longer lists the device, while spotifyd runs, advertises and has no stuck
# socket (xero, 2026-11-01 to 11-03: websocket dead, gone from the app for
# two days). The per-host watchdog has no view of Spotify's device list - only
# HA's spotcast sensor does, and HA is on xero - so this runs on xero, from
# cron every 5 minutes, for both hosts: xero's spotifyd restarted locally, the
# wol Pi's over ssh.
#
# A device missing for MISSING_GRACE_MIN is restarted, at most once per
# COOLDOWN_MIN per host: if a restart doesn't bring it back, the cause is
# elsewhere (Spotify, the account, the network) and restarting every 5
# minutes would only add noise. healthcheck.sh alerts on that case.
# "Can't tell" (HA or spotcast down) neither starts nor clears a countdown.
#
# Right after an internet outage the grace is 0 (since 2026-12-13): a
# session that went stale in an outage never heals on its own, so waiting the
# full MISSING_GRACE_MIN only keeps the speakers unusable (2026-12-13: internet
# back ~10:40, both missing from 11:15, restarted only at 11:30, a voice "play
# song" at 11:25 failed). Each run pings NET_HOSTS; a run with no internet
# records internet-down-at and skips the hosts, the first run back records
# internet-up-at, and for OUTAGE_WINDOW_MIN after that a missing device is
# restarted at once. Plan and flow: plan-listed-after-outage.md.
#
# A host whose spotifyd is playing is not restarted until the music stops, for
# PLAYING_MAX_MIN at most (since 2026-12-18; same rule as watchdog_spotifyd.sh).
#
# Restarts are appended to listed-restarts-<name>.log under the watchdog's
# state dir, which healthcheck.sh counts into each host's restarts.
set -uo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
STATE_DIR="${STATE_DIR:-$HOME/.cache/spotifyd-watchdog}"
MISSING_GRACE_MIN="${MISSING_GRACE_MIN:-15}"
COOLDOWN_MIN="${COOLDOWN_MIN:-60}"
OUTAGE_WINDOW_MIN="${OUTAGE_WINDOW_MIN:-60}"
PLAYING_MAX_MIN="${PLAYING_MAX_MIN:-60}"
NET_HOSTS="${NET_HOSTS:-1.1.1.1 8.8.8.8}"
CHECK="${CHECK:-$REPO/projects/spotifyd/check_spotify_listed.sh}"
PI="${PI:-pramod@192.168.1.124}"
TRIAGE="${TRIAGE:-$REPO/projects/claude-auto-remediation/triage.sh}" # no-op unless armed
LOGGED_IN="${LOGGED_IN:-$REPO/projects/spotifyd/check_spotifyd_logged_in.sh}"
LOG_TAG="spotify-listed-watchdog"

export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
mkdir -p "$STATE_DIR"

restart_host() { # name
  if [ -n "${RESTART_CMD:-}" ]; then "$RESTART_CMD" "$1"; return; fi
  case "$1" in
    xero) systemctl --user restart spotifyd ;;
    raspberrypi) ssh -o BatchMode=yes -o ConnectTimeout=10 "$PI" 'systemctl --user restart spotifyd' ;;
  esac
}

# Piped to the Pi rather than run from its copy, so it can't be out of date.
# An unreachable Pi reads as not playing: the restart then fails and escalates.
host_playing() { # name
  if [ -n "${PLAYING_CMD:-}" ]; then "$PLAYING_CMD" "$1"; return; fi
  local helper="$REPO/projects/spotifyd/spotifyd_playing.sh"
  case "$1" in
    xero) "$helper" ;;
    raspberrypi) ssh -o BatchMode=yes -o ConnectTimeout=10 "$PI" 'bash -s' < "$helper" ;;
  esac
}

internet_up() {
  if [ -n "${NET_CHECK:-}" ]; then "$NET_CHECK"; return; fi
  local h
  for h in $NET_HOSTS; do ping -c1 -W3 "$h" >/dev/null 2>&1 && return 0; done
  return 1
}

down_file="$STATE_DIR/internet-down-at"
up_file="$STATE_DIR/internet-up-at"
now=$(date +%s)
in_outage() { # the last recorded event is "down"
  [ -f "$down_file" ] && { [ ! -f "$up_file" ] || [ "$(cat "$down_file")" -gt "$(cat "$up_file")" ]; }
}
if ! internet_up; then
  in_outage || logger -t "$LOG_TAG" "internet unreachable - skipping until it is back"
  echo "$now" > "$down_file"
  exit 0
fi
if in_outage; then
  echo "$now" > "$up_file"
  logger -t "$LOG_TAG" "internet back - missing devices restart at once for ${OUTAGE_WINDOW_MIN}m"
fi
grace="$MISSING_GRACE_MIN"
if [ -f "$up_file" ] && [ $(( (now - $(cat "$up_file")) / 60 )) -lt "$OUTAGE_WINDOW_MIN" ]; then
  grace=0
fi

# pi_spotifyd_off: the Pi's is stopped on purpose, and a restart would start it.
default_hosts="xero raspberrypi"
[ -e "$REPO/projects/spotifyd/pi_spotifyd_off" ] && default_hosts="xero"
for name in ${HOSTS:-$default_hosts}; do
  since_file="$STATE_DIR/listed-missing-since-$name"
  last_file="$STATE_DIR/listed-last-restart-$name"
  defer_file="$STATE_DIR/listed-deferred-since-$name"
  "$CHECK" "$name" >/dev/null 2>&1
  rc=$?
  [ "$rc" -eq 2 ] && continue
  if [ "$rc" -eq 0 ]; then rm -f "$since_file" "$defer_file"; continue; fi

  if [ ! -f "$since_file" ]; then
    echo "$now" > "$since_file"; logger -t "$LOG_TAG" "$name not listed by Spotify - starting watch"
    [ "$grace" -eq 0 ] || continue
  fi
  missing_min=$(( (now - $(cat "$since_file")) / 60 ))
  [ "$missing_min" -ge "$grace" ] || continue
  if [ -f "$last_file" ] && [ $(( (now - $(cat "$last_file")) / 60 )) -lt "$COOLDOWN_MIN" ]; then
    continue
  fi
  if host_playing "$name"; then
    if [ ! -f "$defer_file" ]; then
      echo "$now" > "$defer_file"
      logger -t "$LOG_TAG" "$name not listed by Spotify for ${missing_min}m, but music is playing - waiting up to ${PLAYING_MAX_MIN}m for it to stop"
    fi
    [ $(( (now - $(cat "$defer_file")) / 60 )) -ge "$PLAYING_MAX_MIN" ] || continue
    logger -t "$LOG_TAG" "$name still playing after ${PLAYING_MAX_MIN}m - not waiting any longer"
  fi
  if [ -f "$last_file" ] && [ "$(cat "$since_file")" -le "$(cat "$last_file")" ]; then
    if [ "$name" = xero ] && ! "$LOGGED_IN"; then
      # healthcheck.sh's alert already says what to do, so no Claude run
      logger -t "$LOG_TAG" "xero is logged out of Spotify - needs picking in the app, not triaged"
    else
      "$TRIAGE" "spotify-still-missing-$name" "Spotify still does not list $name ${missing_min}m after it went missing, although spotify-listed-watchdog restarted its spotifyd; restarting it again" spotifyd || true
    fi
  fi
  why=""; [ "$grace" -eq 0 ] && why=" (internet came back recently)"
  logger -t "$LOG_TAG" "$name not listed by Spotify for ${missing_min}m${why} - restarting its spotifyd"
  if restart_host "$name"; then
    echo "$now" > "$last_file"
    rm -f "$defer_file"
    date -Iseconds >> "$STATE_DIR/listed-restarts-$name.log"
  else
    logger -t "$LOG_TAG" "restart of $name's spotifyd failed"
    "$TRIAGE" "spotify-restart-failed-$name" "spotify-listed-watchdog could not restart $name's spotifyd (missing from Spotify for ${missing_min}m)" spotifyd || true
  fi
done
exit 0
