#!/usr/bin/env bash
# Watchdog: shuts this server down cleanly if it's been running on UPS
# battery for too long, to avoid the kind of ZFS corruption a hard,
# uncontrolled power loss can cause (found in datapool on 2026-07-12,
# most likely from the 2026-06-29 kernel-lockup hard power cycle).
#
# Two outage signals since 2026-11-29 (either one starts the clock):
#   1. enp1s0 loses carrier - the router has no UPS and drops with mains.
#   2. Every host in PING_HOSTS stops answering ping. They are mains-only
#      devices with no battery: the TP-Link extender (.7, static on the
#      extender) and the living-room voice satellite (.126). This is the
#      signal that still works once the router is back on a UPS and the
#      carrier stays up through an outage. Not the wol Pi: it reaches the LAN
#      through the extender, so an extender crash alone would silence both.
#      Trap: both are on the router's WiFi, so a WiFi-only router failure
#      lasting past the threshold looks like a power cut.
# Since 2026-10-17 xero is cabled to the Airtel router, not the extender.
# The context below describes the extender setup this was written for.
#
# Context: enp1s0 connects through a WiFi extender with no battery backup
# of its own (see the WiFi failover step in new_machine_setup.sh). When it loses carrier, mains
# power is very likely out, and this server is separately running on its
# own RouterUPS battery - measured at ~288min (4h49m) real runtime under
# this load via a live outage test on 2026-07-31 (rated 8h, but that's for
# the lighter router/modem load it's normally sold for). If that battery
# runs out before mains returns, the server crashes uncontrolled - which is
# exactly what happened during that same test, since the watchdog was still
# unarmed (dry-run only) the whole time. ZFS came back healthy afterward,
# but that's not something to rely on happening again. Threshold set to
# 200min, leaving ~88min of real margin before the confirmed failure point.
# Cut to 10min on 2026-10-08: that UPS failed (dead, under warranty claim),
# power cuts have become frequent, and xero runs on the router's UPS or none,
# whose runtime under xero's load is unmeasured. Short cuts still ride
# through; anything longer gets a clean shutdown, and the wol Pi's WoL brings
# xero back once mains returns. Raise it again once a UPS is measured.
# A clean shutdown well before that happens avoids it entirely - everything
# unmounts properly, no torn writes.
#
# Safety: defaults to DRY RUN (logs what it would do, never actually shuts
# down) until armed. Arm with: touch ~/.power-watchdog-armed
# Disarm/disable anytime with: rm ~/.power-watchdog-armed
#                          or: touch ~/.power-watchdog-disabled
#
# Requires passwordless sudo for /usr/sbin/shutdown only (installed by
# new_machine_setup.sh) since this runs unattended from cron.
#
# Run via cron every 5 minutes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
LOG_TAG="${POWER_WATCHDOG_LOG_TAG:-power-watchdog}"
if [ "${POWER_WATCHDOG_TEST:-0}" = 1 ]; then
  # test_watchdog_power.sh: no email/push, no journal, never a real shutdown.
  send_email() { echo "EMAIL: $1 | $2"; }
  push_ntfy() { echo "PUSH: $1 | $2"; }
  logger() { shift 2; echo "LOG: $*"; }
else
  set -a
  source "$SCRIPT_DIR/.env.healthcheck"
  # Optional: push alerts to self-hosted ntfy as well as email. Guarded because
  # this file only exists on xero, where ntfy runs.
  [ -f "$SCRIPT_DIR/.env.ntfy" ] && source "$SCRIPT_DIR/.env.ntfy"
  set +a
  source "$SCRIPT_DIR/tools/notify/send_email.sh"
  source "$SCRIPT_DIR/tools/notify/push_ntfy.sh"
fi

DISABLE_FLAG="$HOME/.power-watchdog-disabled"
ARM_FLAG="$HOME/.power-watchdog-armed"
IFACE="enp1s0"
CARRIER_FILE="${POWER_WATCHDOG_CARRIER_FILE:-/sys/class/net/$IFACE/carrier}"
# Mains-only devices; the outage signal is ALL of them silent (see header).
PING_HOSTS="${POWER_WATCHDOG_PING_HOSTS:-192.168.1.7 192.168.1.126}"
STATE_DIR="$HOME/.cache/power-watchdog"
DOWN_SINCE_FILE="$STATE_DIR/down-since"
REASON_FILE="$STATE_DIR/down-reason"
LAST_MILESTONE_FILE="$STATE_DIR/last-logged-milestone-min"
THRESHOLD_CROSSED_FILE="$STATE_DIR/threshold-crossed"
DOWN_THRESHOLD_MIN=10
# How often to re-log while still down and below threshold, so a long
# outage doesn't spam a near-duplicate line every 5-minute cron tick (a
# real 288min test outage produced 48+ near-identical "waiting" lines,
# burying the two moments that actually matter: carrier lost/restored and
# the threshold being crossed). Those two moments are still logged
# immediately, every time, regardless of this interval.
MILESTONE_INTERVAL_MIN=30

if [ -f "$DISABLE_FLAG" ]; then
  exit 0
fi

mkdir -p "$STATE_DIR"

# True when at least one mains-only host answers. 3 pings each, ~3s per
# silent host, so one dropped packet or a slow WiFi wake is not an outage.
any_ping_answers() {
  local h
  for h in $PING_HOSTS; do
    ping -c 3 -i 0.5 -W 2 -q "$h" >/dev/null 2>&1 && return 0
  done
  return 1
}

carrier=$(cat "$CARRIER_FILE" 2>/dev/null || echo "1")
reason=""
if [ "$carrier" != "1" ]; then
  reason="$IFACE lost carrier"
elif ! any_ping_answers; then
  reason="no answer from any of $PING_HOSTS"
fi

if [ -z "$reason" ]; then
  if [ -f "$DOWN_SINCE_FILE" ]; then
    logger -t "$LOG_TAG" "mains signals back (carrier up, ping answered) - clearing watch"
    down_min=$(( ($(date +%s) - $(cat "$DOWN_SINCE_FILE")) / 60 ))
    send_email "[homelab] ✅ Power back" "Carrier up and ping answered at $(date +%H:%M), after ${down_min}m. Watch cleared." || true
    push_ntfy "Power back" "Back at $(date +%H:%M), after ${down_min}m" 3 white_check_mark || true
  fi
  rm -f "$DOWN_SINCE_FILE" "$REASON_FILE" "$LAST_MILESTONE_FILE" "$THRESHOLD_CROSSED_FILE"
  exit 0
fi

# An outage signal is on. Start (or continue) the clock.
if [ ! -f "$DOWN_SINCE_FILE" ]; then
  date +%s > "$DOWN_SINCE_FILE"
  echo "$reason" > "$REASON_FILE"
  rm -f "$LAST_MILESTONE_FILE" "$THRESHOLD_CROSSED_FILE"
  logger -t "$LOG_TAG" "$reason - likely on UPS battery, starting watch"
  send_email "[homelab] 🔌 Power cut?" "$reason at $(date +%H:%M) - likely on UPS battery. Clean shutdown after ${DOWN_THRESHOLD_MIN}m if still down (when armed)." || true
  # Caveat: in a whole-house outage the router is down too, so neither this
  # push nor the email above can leave the house until it returns. Sent
  # anyway - it costs nothing, and it gets through when the router is on a UPS
  # or the loss is upstream of the LAN.
  push_ntfy "Power cut?" "$reason at $(date +%H:%M); on UPS. Clean shutdown in ${DOWN_THRESHOLD_MIN}m if still down" 5 electric_plug || true
  exit 0
fi

down_since=$(cat "$DOWN_SINCE_FILE")
now=$(date +%s)
elapsed_min=$(( (now - down_since) / 60 ))

last_milestone=0
if [ -f "$LAST_MILESTONE_FILE" ]; then
  last_milestone=$(cat "$LAST_MILESTONE_FILE")
fi
at_milestone=0
if [ "$elapsed_min" -ge $(( last_milestone + MILESTONE_INTERVAL_MIN )) ]; then
  at_milestone=1
fi

if [ "$elapsed_min" -ge "$DOWN_THRESHOLD_MIN" ]; then
  if [ -f "$ARM_FLAG" ] && [ "${POWER_WATCHDOG_TEST:-0}" != 1 ]; then
    logger -t "$LOG_TAG" "$reason for ${elapsed_min}m (>=${DOWN_THRESHOLD_MIN}m) - shutting down cleanly to avoid a hard power-loss crash"
    sudo /usr/sbin/shutdown -h now
  else
    # First crossing logs immediately regardless of the milestone interval -
    # this is the critical "would shut down now" moment. Repeats after that
    # are throttled to the same milestone cadence as the waiting branch.
    if [ ! -f "$THRESHOLD_CROSSED_FILE" ] || [ "$at_milestone" = 1 ]; then
      logger -t "$LOG_TAG" "[DRY RUN] $reason for ${elapsed_min}m (>=${DOWN_THRESHOLD_MIN}m) - would shut down now (touch ~/.power-watchdog-armed to arm)"
      touch "$THRESHOLD_CROSSED_FILE"
      echo "$elapsed_min" > "$LAST_MILESTONE_FILE"
    fi
  fi
else
  if [ "$at_milestone" = 1 ]; then
    logger -t "$LOG_TAG" "$reason for ${elapsed_min}m (threshold ${DOWN_THRESHOLD_MIN}m) - waiting"
    echo "$elapsed_min" > "$LAST_MILESTONE_FILE"
  fi
fi
