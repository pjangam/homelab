#!/bin/bash
# Synthetic healthcheck for the homelab. Checks containers, systemd units,
# ZFS pool health, disk space, and linger (the systemd --user gotcha that
# broke white-noise). Emails pjangam2015@gmail.com only when something's
# actually wrong - silent on success to avoid alert fatigue.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
set -a
source "$SCRIPT_DIR/.env.healthcheck"
source "$SCRIPT_DIR/.env.mqtt"
# Optional: push alerts to self-hosted ntfy as well as email. Guarded because
# this file only exists on xero, where ntfy runs.
[ -f "$SCRIPT_DIR/.env.ntfy" ] && source "$SCRIPT_DIR/.env.ntfy"
set +a

# cron runs with no XDG_RUNTIME_DIR, so `systemctl --user` fails with
# "Failed to connect to bus" and (since we redirect stderr) would silently
# report zero failed units regardless of actual state. Same env this repo's
# other scripts (white-noise-mqtt.py) already set for the same reason.
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"

# cron's PATH doesn't include ~/.local/bin, so publish_healthcheck_mqtt.py's
# `#!/usr/bin/env -S uv run --script` shebang can't find uv - it fails with
# "uv: No such file or directory" on every run, silently going nowhere since
# the publish step is wrapped in `|| true` below.
export PATH="$HOME/.local/bin:$PATH"

problems=()
docker_bad_containers=()

# Containers stopped on purpose: no alert while they are stopped. Once started
# again they are checked for health like any other.
STOPPED_ON_PURPOSE=" openclaw-gateway openclaw-tailscale "

# Docker containers: anything not running, or running but unhealthy
while IFS=$'\t' read -r name state status; do
  [ -z "$name" ] && continue
  if [ "$state" != "running" ]; then
    [ "$state" = exited ] && [[ "$STOPPED_ON_PURPOSE" == *" $name "* ]] && continue
    problems+=("🐳 $name container $state"$'\n'"  $status")
    docker_bad_containers+=("$name")
  fi
done < <(docker ps -a --format '{{.Names}}	{{.State}}	{{.Status}}')

while read -r name; do
  [ -z "$name" ] && continue
  problems+=("🐳 $name container unhealthy")
  docker_bad_containers+=("$name")
done < <(docker ps --filter health=unhealthy --format '{{.Names}}')

# Failed units, one readable line each: "Ubuntu firmware update check
# (fwupd-refresh)" instead of systemctl's "● fwupd-refresh.service loaded
# failed failed Refresh fwupd metadata and update motd". Units not named
# here fall back to their own description.
unit_label() {
  case "$1" in
    fwupd-refresh) echo "Ubuntu firmware update check" ;;
    fwupd)         echo "Ubuntu firmware updater" ;;
    apt-daily|apt-daily-upgrade) echo "Ubuntu package update check" ;;
    unattended-upgrades) echo "Ubuntu automatic security updates" ;;
    motd-news)     echo "Ubuntu login message news" ;;
    snapd*)        echo "Snap package service" ;;
    getty@*)       echo "Console login on ${1#getty@}" ;;
    *) return 1 ;;
  esac
}
readable_failed() {
  local unit desc
  while read -r unit _ _ _ desc; do
    [ -z "$unit" ] && continue
    unit=${unit%.service}
    echo "  $(unit_label "$unit" || echo "$desc") ($unit)"
  done < <(sed 's/^[●* ]*//' <<< "$1")
}

# systemd --user failed units (this is what caught the white-noise/linger bug)
# job-* units (projects/jobs-dashboard) are scheduled scripts: one failed run
# leaves the unit failed until the next. Their failures show on the Grafana
# Jobs dashboard; alerting on them is a separate decision (2026-11-18).
user_failed=$(systemctl --user --failed --no-legend 2>/dev/null | grep -v ' job-[^ ]*\.service ')
[ -n "$user_failed" ] && problems+=("⚙️ User services failed (systemctl --user)"$'\n'"$(readable_failed "$user_failed")")

# systemd system failed units (would have caught the getty@tty1 crash-loop)
sys_failed=$(systemctl --failed --no-legend 2>/dev/null)
[ -n "$sys_failed" ] && problems+=("⚙️ System services failed (systemctl)"$'\n'"$(readable_failed "$sys_failed")")

# ZFS pool health
zfs_status=$(zpool status -x 2>&1)
[ "$zfs_status" != "all pools are healthy" ] && problems+=("💾 ZFS pool not healthy"$'\n'"$(sed 's/^/  /' <<< "$zfs_status")")

# Disk space
disk_root_pct=""
disk_datapool_pct=""
while read -r mount pct; do
  pct_num="${pct%\%}"
  case "$mount" in
    /) disk_root_pct="$pct_num" ;;
    /datapool) disk_datapool_pct="$pct_num" ;;
  esac
  if [ "$pct_num" -ge 90 ]; then
    problems+=("💽 Disk $mount ${pct} full")
  fi
done < <(df -h --output=target,pcent / /datapool 2>/dev/null | tail -n +2)

# Linger (systemd --user services die on logout without this - bit us once already)
linger=$(loginctl show-user pramod -p Linger 2>/dev/null)
[ "$linger" != "Linger=yes" ] && problems+=("⚙️ Linger off for pramod"$'\n'"  user services die on logout ($linger)")

# Backup freshness: backup_vaultwarden.sh/backup_homeassistant.sh run daily
# via cron and report success into backup.log, but nothing was checking
# whether they actually succeeded - an expired rclone token or a full
# remote could fail them silently for weeks until a backup is needed.
BACKUP_LOG="$SCRIPT_DIR/backup.log"
MAX_BACKUP_AGE_HOURS=30  # daily cadence + generous slack, not tied to time-of-day

check_backup_freshness() {
  local label="$1" pattern="$2" outvar="$3" max_hours="${4:-$MAX_BACKUP_AGE_HOURS}"
  local last_line last_ts last_epoch age_hours
  last_line=$(grep -F "$pattern" "$BACKUP_LOG" 2>/dev/null | tail -1)
  if [ -z "$last_line" ]; then
    problems+=("🗄️ $label backup never succeeded"$'\n'"  no successful run in backup.log")
    return
  fi
  last_ts=$(echo "$last_line" | grep -oP '(?<=\[)[^]]+(?=\])')
  if ! last_epoch=$(date -d "$last_ts" +%s 2>/dev/null); then
    problems+=("🗄️ $label backup: unreadable log"$'\n'"  can't parse timestamp '$last_ts' in backup.log")
    return
  fi
  age_hours=$(( ($(date +%s) - last_epoch) / 3600 ))
  printf -v "$outvar" '%s' "$age_hours"
  [ "$age_hours" -ge "$max_hours" ] && problems+=("🗄️ $label backup overdue (>${max_hours}h)"$'\n'"  last success $last_ts, ${age_hours}h ago")
}

backup_vw_age_hours=""
backup_ha_age_hours=""
backup_immich_age_hours=""
if [ -f "$BACKUP_LOG" ]; then
  check_backup_freshness "Vaultwarden" "Backup complete: vaultwarden_" backup_vw_age_hours
  check_backup_freshness "Home Assistant" "] Done." backup_ha_age_hours
  # Monthly (the 1st, retried on the 2nd; projects/immich-backup). A failed last
  # run is listed until one succeeds; the age check (33 days of slack) is for
  # a run that never started.
  immich_failed=$("$SCRIPT_DIR/projects/immich-backup/check_archive.sh")
  if [ -n "$immich_failed" ]; then
    problems+=("$immich_failed")
  else
    check_backup_freshness "Immich Deep Archive" "Immich archive complete:" backup_immich_age_hours 792
  fi
else
  problems+=("🗄️ backup.log missing"$'\n'"  $BACKUP_LOG - backup freshness unknown")
fi

# USB HDD backup of datapool (projects/hdd-backup). It alerts on its own failures;
# this catches a timer that stopped, or a scrub that never came round.
check_hdd_run() {
  local last age_hours
  last=$(grep -oP '\} \K[0-9]+' "$SCRIPT_DIR/services/node-exporter/textfile/hdd_$1.prom" 2>/dev/null)
  age_hours=$(( ($(date +%s) - ${last:-0}) / 3600 ))
  [ "$age_hours" -lt "$2" ] && return
  problems+=("🗄️ HDD $1 overdue (>$2h)"$'\n'"  last success $([ -n "$last" ] && date -d "@$last" '+%F %H:%M' || echo unknown). systemctl list-timers 'hdd-backup*'; hdd-backup.log")
}
check_hdd_run backup 30
check_hdd_run scrub 840   # monthly, 4 days of slack

# TLS cert expiry - see projects/certs-backup/check_certs.sh for why this is an independent
# check rather than something renew_certs.sh reports on itself.
while IFS= read -r cert_problem; do
  [ -n "$cert_problem" ] && problems+=("🔒 $cert_problem")
done < <("$SCRIPT_DIR/projects/certs-backup/check_certs.sh")

# Tailscale login expiry (since 2026-12-13): xero's 180-day login ran out on
# 2026-12-09 and nothing said so for four days. Each problem it prints is a
# 🔑 headline plus indented details.
ts_problem=""
while IFS= read -r ts_line; do
  if [[ "$ts_line" != " "* ]]; then
    [ -n "$ts_problem" ] && problems+=("$ts_problem")
    ts_problem="$ts_line"
  else
    ts_problem+=$'\n'"$ts_line"
  fi
done < <("$SCRIPT_DIR/projects/healthcheck/check_tailscale_expiry.py")
[ -n "$ts_problem" ] && problems+=("$ts_problem")

# Bluetooth chip crash loop, or the USB controller it takes down (since
# 2026-12-27, when that cost the backup HDD and went unnoticed for 2 hours).
bt_problem=$("$SCRIPT_DIR/projects/healthcheck/check_bluetooth_drops.sh")
[ -n "$bt_problem" ] && problems+=("$bt_problem")

# Tinxy switches (since 2026-12-13): tinxy-watchdog reloads, then restarts HA,
# but only ever wrote to the journal, so a night of useless restarts went
# unannounced (2026-12-07). It writes this file when Tinxy is still down 10 min
# after its HA restart with the internet up, and removes it on recovery.
TINXY_FIX_FAILED="$HOME/.cache/tinxy-watchdog/fix-failed-since"
[ -f "$TINXY_FIX_FAILED" ] && [ ! -f "$HOME/.tinxy-watchdog-disabled" ] && \
  problems+=("🔌 Tinxy switches down (since $(date -d "@$(cat "$TINXY_FIX_FAILED")" '+%H:%M'))"$'\n'"  reloading Tinxy and restarting Home Assistant did not fix it, and the internet is up. journalctl -t tinxy-watchdog; projects/tinxy-watchdog/README.md (Trap)")

# spotifyd watchdog (watchdog_spotifyd.sh): it silently self-heals a single
# stuck-connection hang by restarting the service, which never shows up as a
# failed systemd unit. Two things surface here: "stuck right now" (the
# watchdog is mid-countdown, for the dashboard tile) and "flapped repeatedly"
# (restarting every few minutes means something's actually wrong, e.g. a
# network issue, not a one-off - that's worth an email, not just a tile).
SPOTIFYD_STATE_DIR="$HOME/.cache/spotifyd-watchdog"
SPOTIFYD_DOWN_SINCE_FILE="$SPOTIFYD_STATE_DIR/down-since"
SPOTIFYD_RESTART_LOG="$SPOTIFYD_STATE_DIR/restarts.log"
SPOTIFYD_RESTART_THRESHOLD=3

spotifyd_stuck_now=false
[ -f "$SPOTIFYD_DOWN_SINCE_FILE" ] && spotifyd_stuck_now=true

spotifyd_restarts_24h=0
if [ -f "$SPOTIFYD_RESTART_LOG" ]; then
  cutoff_epoch=$(date -d "-24 hours" +%s)
  while read -r ts; do
    [ -z "$ts" ] && continue
    ts_epoch=$(date -d "$ts" +%s 2>/dev/null) || continue
    [ "$ts_epoch" -ge "$cutoff_epoch" ] && spotifyd_restarts_24h=$((spotifyd_restarts_24h + 1))
  done < "$SPOTIFYD_RESTART_LOG"
fi
# Plus watchdog_spotify_listed.sh's restarts of xero (Spotify had forgotten it).
if [ -f "$SPOTIFYD_STATE_DIR/listed-restarts-xero.log" ]; then
  cutoff_epoch=$(date -d "-24 hours" +%s)
  while read -r ts; do
    ts_epoch=$(date -d "$ts" +%s 2>/dev/null) || continue
    [ "$ts_epoch" -ge "$cutoff_epoch" ] && spotifyd_restarts_24h=$((spotifyd_restarts_24h + 1))
  done < "$SPOTIFYD_STATE_DIR/listed-restarts-xero.log"
fi

if [ "$spotifyd_restarts_24h" -ge "$SPOTIFYD_RESTART_THRESHOLD" ]; then
  problems+=("🎵 spotifyd keeps restarting (≥${SPOTIFYD_RESTART_THRESHOLD}× in 24h)"$'\n'"  watchdog restarted it $spotifyd_restarts_24h times - investigate")
fi

# spotifyd Connect advertisement. The checks above are all watchdog-derived,
# so they only see failures the watchdog already noticed - which is exactly
# how spotifyd sat for five days in Sept 2026 advertising nothing while every
# signal here stayed green (stuck_now false, restarts_24h 0, unit active).
# This asks the end-state question instead: is it actually discoverable?
#
# Alerting needs the fault to persist across two consecutive runs (~15min).
# A single miss is expected and harmless - the watchdog restarts spotifyd on
# its own, and there's a ~10s window mid-restart where it genuinely isn't
# advertising yet. Alerting on that would page for something already fixed.
# The dashboard flag, by contrast, reflects the latest observation
# immediately: a tile is for looking at, an email is for interrupting you.
SPOTIFYD_ADVERT_FAIL_FILE="$SPOTIFYD_STATE_DIR/advert-failing-since"
mkdir -p "$SPOTIFYD_STATE_DIR"

spotifyd_advertising=true
"$SCRIPT_DIR/projects/spotifyd/check_spotifyd_advertising.sh" >/dev/null 2>&1
advert_rc=$?

if [ "$advert_rc" -eq 1 ]; then
  spotifyd_advertising=false
  if [ -f "$SPOTIFYD_ADVERT_FAIL_FILE" ]; then
    advert_since=$(cat "$SPOTIFYD_ADVERT_FAIL_FILE")
    advert_mins=$(( ($(date +%s) - advert_since) / 60 ))
    problems+=("🎵 spotifyd hidden from Spotify Connect"$'\n'"  running but has not advertised itself as a Spotify Connect device for ${advert_mins}m; HA scripts using it fail. journalctl --user -u spotifyd -b | grep dns-sd")
  else
    date +%s > "$SPOTIFYD_ADVERT_FAIL_FILE"
  fi
else
  # Clear on recovery, and also on rc=2 (not running / can't verify) so a
  # deliberate stop doesn't leave a stale countdown to alert on at restart.
  rm -f "$SPOTIFYD_ADVERT_FAIL_FILE"
fi

# Is the device still in Spotify's own device list (spotcast's sensor)? The
# state above can all be green while Spotify has forgotten it - xero,
# 2026-11-01 to 11-03. watchdog_spotify_listed.sh restarts it after 15m, so
# this alerts only at 30m, i.e. when that restart did not bring it back.
# The tile goes red on the first miss. "Can't tell" (rc 2) leaves any
# countdown as it is.
SPOTIFY_LISTED_ALERT_MIN=30
# Logged out = running, but no "Authenticated as" since its current start.
# spotifyd then sits advertising on the LAN until a Spotify app picks it, so
# the generic "forgotten" text below sent us restarting it (2026-12-07..11).
spotifyd_logged_out() { ! "$SCRIPT_DIR/projects/spotifyd/check_spotifyd_logged_in.sh"; }
spotify_listed() { # name rc fail_file -> sets spotify_listed_ok; may add a problem
  local name=$1 rc=$2 file=$3 mins
  spotify_listed_ok=true
  case "$rc" in
    0) rm -f "$file" ;;
    1)
      spotify_listed_ok=false
      [ -f "$file" ] || date +%s > "$file"
      mins=$(( ($(date +%s) - $(cat "$file")) / 60 ))
      if [ "$mins" -ge "$SPOTIFY_LISTED_ALERT_MIN" ] && [ "$name" = xero ] && spotifyd_logged_out; then
        problems+=("🎵 xero logged out of Spotify (since $(date -d "@$(cat "$file")" '+%H:%M'))"$'\n'"  spotifyd has not logged in since it started, so Spotify doesn't list it and voice play fails; restarts can't fix this. Your phone and car keep playing - this only affects xero. Fix when you're home: in the Spotify app on home Wi-Fi, pick xero in the device list once (playback moves to xero; switch back if you like); then reload Spotcast in HA. projects/spotifyd/README.md (Troubleshooting)")
      elif [ "$mins" -ge "$SPOTIFY_LISTED_ALERT_MIN" ]; then
        problems+=("🎵 Spotify has forgotten $name (since $(date -d "@$(cat "$file")" '+%H:%M'))"$'\n'"  not in Spotify's device list, so the app and HA scripts can't play to it; the watchdog's restart did not fix it. Spotcast devices sensor in HA; $( [ "$name" = xero ] && echo "journalctl --user -u spotifyd" || echo "ssh pramod@192.168.1.124 'journalctl _PID=\$(pgrep -x spotifyd)'") | tail")
      fi ;;
  esac
}
spotify_listed xero "$("$SCRIPT_DIR/projects/spotifyd/check_spotify_listed.sh" xero >/dev/null 2>&1; echo $?)" \
  "$SPOTIFYD_STATE_DIR/listed-failing-since-xero"
spotifyd_listed=$spotify_listed_ok

# HA's Spotify integration: voice "play" and the daily song sync use its
# login. Spotify can revoke it (refresh token -> 400, 2026-12-08); HA then
# retries setup forever and only shows a repair notice nobody saw for 2.5
# days. Only a person can sign in again, so alert after 30m with the steps.
HA_SPOTIFY_FAIL_FILE="$SPOTIFYD_STATE_DIR/ha-spotify-failing-since"
ha_spotify=$(curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" \
  http://localhost:8123/api/config/config_entries/entry \
  | jq -r '[.[] | select(.domain == "spotify")][0] | "\(.state)|\(.reason // "")"' 2>/dev/null)
case "$ha_spotify" in
  ""|null*) ;;   # HA did not answer: the container check covers it
  "loaded|"*) rm -f "$HA_SPOTIFY_FAIL_FILE" ;;
  *)
    [ -f "$HA_SPOTIFY_FAIL_FILE" ] || date +%s > "$HA_SPOTIFY_FAIL_FILE"
    if [ $(( ($(date +%s) - $(cat "$HA_SPOTIFY_FAIL_FILE")) / 60 )) -ge 30 ]; then
      problems+=("🎵 HA's Spotify login broken (${ha_spotify%%|*} since $(date -d "@$(cat "$HA_SPOTIFY_FAIL_FILE")" '+%H:%M'))"$'\n'"  voice play and the song sync fail. If HA asks to re-authenticate: Settings > Devices & services > Spotify > Re-authenticate, sign in to Spotify. ${ha_spotify#*|}")
    fi ;;
esac

# The wol Pi's spotifyd (`raspberrypi`, the bedroom speaker - Play Bedroom
# Track targets it). Until 2026-11-05 nothing here watched it: it had been
# disabled by mistake for two days and the first sign was the bedroom button
# "failing". One tile, red on any of: not advertising on the LAN, Spotify
# not listing it, or its watchdogs flapping. Same escalation as xero's.
read -r pi_advert_rc pi_listed_rc pi_spotifyd_restarts_24h < <("$SCRIPT_DIR/projects/spotifyd/check_pi_spotifyd.sh" 2>/dev/null || echo "2 2 -1")
PI_ADVERT_FAIL_FILE="$SPOTIFYD_STATE_DIR/pi-advert-failing-since"
pi_spotifyd_advertising=true
if [ "${pi_advert_rc:-2}" -eq 1 ]; then
  pi_spotifyd_advertising=false
  if [ -f "$PI_ADVERT_FAIL_FILE" ]; then
    problems+=("🎵 Pi spotifyd (raspberrypi) not on Spotify Connect"$'\n'"  not advertising on the LAN for $(( ($(date +%s) - $(cat "$PI_ADVERT_FAIL_FILE")) / 60 ))m; the bedroom button can't play. ssh pramod@192.168.1.124 'systemctl --user status spotifyd'")
  else
    date +%s > "$PI_ADVERT_FAIL_FILE"
  fi
else
  rm -f "$PI_ADVERT_FAIL_FILE"
fi
spotify_listed raspberrypi "${pi_listed_rc:-2}" "$SPOTIFYD_STATE_DIR/listed-failing-since-raspberrypi"
pi_spotifyd_listed=$spotify_listed_ok
[ "${pi_spotifyd_restarts_24h:--1}" -ge "$SPOTIFYD_RESTART_THRESHOLD" ] && \
  problems+=("🎵 Pi spotifyd keeps restarting (≥${SPOTIFYD_RESTART_THRESHOLD}× in 24h)"$'\n'"  watchdogs restarted it $pi_spotifyd_restarts_24h times - investigate")
pi_spotifyd_problem_bool=false
{ [ "$pi_spotifyd_advertising" = false ] || [ "$pi_spotifyd_listed" = false ] || \
  [ "${pi_spotifyd_restarts_24h:--1}" -ge "$SPOTIFYD_RESTART_THRESHOLD" ]; } && pi_spotifyd_problem_bool=true

# Audio MQTT bridges: white-noise-mqtt.py and volume-mqtt.py publish a
# retained `<node>/available` "online" on connect, with a last will
# "offline". Until 2026-11-28 nothing read those back, so a dead bridge
# only showed as a greyed-out switch/slider in HA. Read straight from the
# broker, so "missing" (never published, e.g. retained cleared) counts too.
# whitenoise/ and volume/ are the wol Pi's (since 2026-09-24; xero's copies
# are disabled), volume_xero/ is xero's own speaker bridge.
# Same debounce as the Pi advertising check: the tile goes red on the first
# bad run, the alert waits for a second (~15m), so a bridge restart or a
# broker blip never pages. A broker that does not answer at all is "can't
# tell" (the mosquitto container check covers it), not an alarm.
AUDIO_BRIDGE_TOPICS=${AUDIO_BRIDGE_TOPICS:-"whitenoise/available|wol Pi|ssh pramod@192.168.1.124 'systemctl --user status white-noise-mqtt'
volume/available|wol Pi|ssh pramod@192.168.1.124 'systemctl --user status volume-mqtt'
volume_xero/available|xero|systemctl --user status volume-mqtt"}
AUDIO_BRIDGE_FAIL_FILE="$HOME/.cache/healthcheck/audio-bridges-failing-since"
mosq_sub() { docker exec mosquitto mosquitto_sub -h localhost -u "$MQTT_USERNAME" -P "$MQTT_PASSWORD" "$@" 2>/dev/null; }
audio_bridges_problem_bool=false
audio_bridges_bad=()
audio_bridges_states="{}"
if [ -n "$(mosq_sub -t '$SYS/broker/version' -C 1 -W 5)" ]; then
  ab_topic_args=(); ab_n=0
  while IFS='|' read -r ab_topic _; do
    [ -n "$ab_topic" ] && { ab_topic_args+=(-t "$ab_topic"); ab_n=$((ab_n + 1)); }
  done <<< "$AUDIO_BRIDGE_TOPICS"
  ab_seen=$(mosq_sub -v --retained-only -C "$ab_n" -W 3 "${ab_topic_args[@]}")
  ab_details=()
  while IFS='|' read -r ab_topic ab_host ab_hint; do
    [ -n "$ab_topic" ] || continue
    ab_state=$(awk -v t="$ab_topic" '$1 == t { print $2 }' <<< "$ab_seen" | tail -1)
    ab_state=${ab_state:-missing}
    audio_bridges_states=$(jq -c --arg t "$ab_topic" --arg s "$ab_state" '. + {($t): $s}' <<< "$audio_bridges_states")
    if [ "$ab_state" != online ]; then
      audio_bridges_bad+=("${ab_topic%/available} ($ab_host)")
      ab_details+=("  ${ab_topic} is ${ab_state}: $ab_hint")
    fi
  done <<< "$AUDIO_BRIDGE_TOPICS"
  if [ ${#audio_bridges_bad[@]} -gt 0 ]; then
    audio_bridges_problem_bool=true
    mkdir -p "$(dirname "$AUDIO_BRIDGE_FAIL_FILE")"
    if [ -f "$AUDIO_BRIDGE_FAIL_FILE" ]; then
      ab_list=$(printf '%s, ' "${audio_bridges_bad[@]}"); ab_list=${ab_list%, }
      problems+=("🔈 audio bridge offline: $ab_list (since $(date -d "@$(cat "$AUDIO_BRIDGE_FAIL_FILE")" '+%H:%M'))"$'\n'"  HA's white noise switch / volume slider there is unavailable"$'\n'"$(printf '%s\n' "${ab_details[@]}")")
    else
      date +%s > "$AUDIO_BRIDGE_FAIL_FILE"
    fi
  else
    rm -f "$AUDIO_BRIDGE_FAIL_FILE"
  fi
else
  rm -f "$AUDIO_BRIDGE_FAIL_FILE"
fi

# MirAIe AC: is the climate entity actually usable in HA? Nothing watched
# this until 2026-09-11, when it broke twice in one evening from two
# unrelated causes (the indoor unit going silent to the MirAIe cloud, then an
# HA restart losing the retain=false availability) for nearly two hours
# combined. Every signal this script already had stayed green throughout -
# node-red is on the Pi so it is not even in the docker check above, and the
# container was `Up (healthy)` either way.
#
# Nothing happens on the first unavailable run. A brief unavailable is normal
# and self-healing: HA marks MQTT entities unavailable for a second or two
# whenever discovery re-registers, and every node-red restart drops the entity
# for ~20s. Two consecutive runs of this */15 cron seeing it is a real outage.
#
# Then fix_miraie_ac.sh --force runs, ONCE per outage, before anyone is
# alerted. Until 2026-09-15 this only alerted and a human ran that same
# script: that day HA restarted at 16:15, node-red's broker connection never
# dropped so it republished nothing, and the entity sat unavailable until
# 17:52 with the unit online the whole time - which the fix script cures in a
# minute (a node-red restart republishes discovery, then it re-delivers the
# `online` it sees). Only once,
# because its other verdicts are not restart-shaped: exit 2 is an indoor unit
# that is off the MirAIe cloud, and exit 3 is HA-side. Retrying those every
# 15 minutes would just knock the bridge over for nothing.
#
# The alert, when the fix does not cure it, says which of those it is, and
# says "since HH:MM" rather than a running minute count so the text is stable
# and the dedup at the bottom mails it once instead of every run. As with the
# spotifyd tile, the dashboard flag reflects the latest observation
# immediately - a tile is for looking at, an alert is for interrupting you.
MIRAIE_AC_STATE_DIR="$HOME/.cache/healthcheck"
MIRAIE_AC_FAIL_FILE="$MIRAIE_AC_STATE_DIR/miraie-ac-unavailable-since"
# Present = this outage already had its one fix attempt; holds its exit code.
MIRAIE_AC_FIX_RC_FILE="$MIRAIE_AC_STATE_DIR/miraie-ac-autofix-rc"
# One line per attempt ("<epoch> <rc>"), for the tile and the flapping alert.
MIRAIE_AC_FIX_LOG="$MIRAIE_AC_STATE_DIR/miraie-ac-autofixes.log"
MIRAIE_AC_FIX_AFTER_MIN=10
MIRAIE_AC_FIX_TIMEOUT_S=300
MIRAIE_AC_FIXES_THRESHOLD=3
mkdir -p "$MIRAIE_AC_STATE_DIR"

miraie_ac_check() {
  miraie_ac_detail="$("$SCRIPT_DIR/projects/miraie-ac/check_miraie_ac_available.sh" 2>/dev/null)"
  miraie_ac_rc=$?
}

miraie_ac_ok=true
miraie_ac_unavailable_minutes=""
# Off in winter by the "AC health alerts" switch in HA (since 2026-12-15): no
# check, no fix, no alert. rc=2 below clears any countdown.
miraie_ac_watched=true
if "$SCRIPT_DIR/projects/miraie-ac/ac_alerts_on.sh"; then
  miraie_ac_check
else
  miraie_ac_watched=false
  miraie_ac_rc=2
fi

if [ "$miraie_ac_rc" -eq 1 ] && [ ! -f "$MIRAIE_AC_FAIL_FILE" ]; then
  date +%s > "$MIRAIE_AC_FAIL_FILE"
  miraie_ac_ok=false
  miraie_ac_unavailable_minutes=0
elif [ "$miraie_ac_rc" -eq 1 ]; then
  miraie_ac_ok=false
  miraie_ac_since=$(cat "$MIRAIE_AC_FAIL_FILE")
  miraie_ac_unavailable_minutes=$(( ($(date +%s) - miraie_ac_since) / 60 ))

  if [ "$miraie_ac_unavailable_minutes" -ge "$MIRAIE_AC_FIX_AFTER_MIN" ] && [ ! -f "$MIRAIE_AC_FIX_RC_FILE" ]; then
    echo "[$(date '+%F %T')] MirAIe AC unavailable ${miraie_ac_unavailable_minutes}m - running fix_miraie_ac.sh --force"
    timeout "$MIRAIE_AC_FIX_TIMEOUT_S" "$SCRIPT_DIR/projects/miraie-ac/fix_miraie_ac.sh" --force 2>&1 | sed 's/^/  /'
    miraie_ac_fix_rc=${PIPESTATUS[0]}
    echo "[$(date '+%F %T')] fix_miraie_ac.sh exited $miraie_ac_fix_rc"
    echo "$miraie_ac_fix_rc" > "$MIRAIE_AC_FIX_RC_FILE"
    echo "$(date +%s) $miraie_ac_fix_rc" >> "$MIRAIE_AC_FIX_LOG"
    miraie_ac_check
  fi

  if [ "$miraie_ac_rc" -ne 1 ]; then
    echo "[$(date '+%F %T')] MirAIe AC recovered after the fix"
    miraie_ac_ok=true
    miraie_ac_unavailable_minutes=""
    rm -f "$MIRAIE_AC_FAIL_FILE" "$MIRAIE_AC_FIX_RC_FILE"
  elif [ -f "$MIRAIE_AC_FIX_RC_FILE" ]; then
    miraie_ac_since_hm=$(date -d "@$miraie_ac_since" '+%H:%M')
    case "$(cat "$MIRAIE_AC_FIX_RC_FILE")" in
      2) miraie_ac_why="the Node-RED bridge is fine but the indoor unit is not reporting to the MirAIe cloud. Switch the AC on (or power-cycle it at the wall) - restarting cannot fix this." ;;
      3) miraie_ac_why="the bridge and the unit are both fine but HA will not take the entity back. Restart HA's MQTT integration (or HA)." ;;
      1) miraie_ac_why="the Node-RED bridge on the Pi did not reconnect (DNS, credentials or the MirAIe cloud). Check: ssh pramod@192.168.1.124 'docker logs --tail 30 node-red'" ;;
      124) miraie_ac_why="the fix script timed out after ${MIRAIE_AC_FIX_TIMEOUT_S}s. Run projects/miraie-ac/fix_miraie_ac.sh --force by hand." ;;
      *) miraie_ac_why="fix_miraie_ac.sh --force reported success but HA still shows it unavailable. Check HA directly." ;;
    esac
    problems+=("❄️ AC unavailable in HA since $miraie_ac_since_hm, auto-fix failed"$'\n'"  $miraie_ac_why"$'\n'"  Fix output: healthcheck.log")
  fi
else
  # Clear on recovery, and on rc=2 (can't tell) so a missing token or an HA
  # that was briefly down does not leave a countdown primed to fire later.
  rm -f "$MIRAIE_AC_FAIL_FILE" "$MIRAIE_AC_FIX_RC_FILE"
fi

# A fix that works every time can still hide an AC that keeps dropping - the
# same reason spotifyd's silent watchdog restarts are counted.
miraie_ac_autofixes_24h=0
miraie_ac_last_autofix=""
if [ -f "$MIRAIE_AC_FIX_LOG" ]; then
  miraie_ac_cutoff=$(( $(date +%s) - 86400 ))
  while read -r ts rc; do
    [ -n "$ts" ] || continue
    miraie_ac_last_autofix="$(date -d "@$ts" '+%F %T') exit $rc"
    [ "$ts" -ge "$miraie_ac_cutoff" ] && miraie_ac_autofixes_24h=$((miraie_ac_autofixes_24h + 1))
  done < "$MIRAIE_AC_FIX_LOG"
  tail -n 50 "$MIRAIE_AC_FIX_LOG" > "$MIRAIE_AC_FIX_LOG.tmp" && mv "$MIRAIE_AC_FIX_LOG.tmp" "$MIRAIE_AC_FIX_LOG"
fi
# At most once a day. The text used to carry the count, so every new fix
# (3 -> 4 -> 3) changed the message and the dedup below re-sent the whole
# alert - four times in one night on 2026-10-08. Now the line carries the time
# it was raised instead, re-stamped only after 24h, so it goes out once and
# then once a day while fixes keep coming. It also stays up for that day even
# if the count dips under the threshold, so it cannot flap in and out.
MIRAIE_AC_FLAP_FILE="$MIRAIE_AC_STATE_DIR/miraie-ac-flapping-alerted"
miraie_ac_flap_at=$(cat "$MIRAIE_AC_FLAP_FILE" 2>/dev/null)
miraie_ac_flap_age=$(( $(date +%s) - ${miraie_ac_flap_at:-0} ))
if [ "$miraie_ac_watched" = false ]; then
  rm -f "$MIRAIE_AC_FLAP_FILE"
  miraie_ac_flap_at=""
elif [ "$miraie_ac_autofixes_24h" -ge "$MIRAIE_AC_FIXES_THRESHOLD" ]; then
  if [ -z "$miraie_ac_flap_at" ] || [ "$miraie_ac_flap_age" -ge 86400 ]; then
    miraie_ac_flap_at=$(date +%s)
    echo "$miraie_ac_flap_at" > "$MIRAIE_AC_FLAP_FILE"
  fi
elif [ -n "$miraie_ac_flap_at" ] && [ "$miraie_ac_flap_age" -ge 86400 ]; then
  rm -f "$MIRAIE_AC_FLAP_FILE"
  miraie_ac_flap_at=""
fi
if [ -n "$miraie_ac_flap_at" ]; then
  problems+=("❄️ AC keeps needing auto-fixes (≥${MIRAIE_AC_FIXES_THRESHOLD} in 24h, raised $(date -d "@$miraie_ac_flap_at" '+%d %b %H:%M'))"$'\n'"  $miraie_ac_autofixes_24h fixes in 24h; something keeps knocking it out. Daily reminder. Attempts: healthcheck.log")
fi

# Voice speech-to-text (projects/voice-assistant/check_stt.sh): a saved
# "turn off the AC" clip must transcribe. When it doesn't, speech-to-phrase
# either trained before HA had loaded the custom voice sentences (after a
# xero boot) or its decoder is stuck - a restart fixes both, so restart once
# per run, tell the user it happened (low priority: it fixed itself), and
# only raise a problem if the restart did not help.
STT_RESTART_LOG="$HOME/.cache/healthcheck/stt-restarts.log"
mkdir -p "$(dirname "$STT_RESTART_LOG")"
stt_detail="$("$SCRIPT_DIR/projects/voice-assistant/check_stt.sh" 2>&1)"
stt_rc=$?
if [ "$stt_rc" -eq 1 ]; then
  echo "[$(date '+%F %T')] speech-to-text check failed ($stt_detail) - restarting speech-to-phrase"
  stt_restart_at=$(date '+%Y-%m-%dT%H:%M:%S')
  docker restart speech-to-phrase >/dev/null 2>&1
  for _ in $(seq 1 24); do
    sleep 5
    docker logs --since "$stt_restart_at" speech-to-phrase 2>&1 | grep -q 'Finished training' && break
  done
  stt_detail="$("$SCRIPT_DIR/projects/voice-assistant/check_stt.sh" 2>&1)"
  stt_rc=$?
  echo "$(date +%s) $stt_rc" >> "$STT_RESTART_LOG"
  tail -n 50 "$STT_RESTART_LOG" > "$STT_RESTART_LOG.tmp" && mv "$STT_RESTART_LOG.tmp" "$STT_RESTART_LOG"
  echo "[$(date '+%F %T')] after restart: $stt_detail"
  if [ "$stt_rc" -eq 0 ]; then
    source "$SCRIPT_DIR/tools/notify/push_ntfy.sh"
    push_ntfy "voice: speech-to-text retrained" \
      "Custom voice commands (AC, fan speed) were not being recognised; restarted speech-to-phrase and they are back." \
      2 microphone
  elif [ "$stt_rc" -eq 1 ]; then
    problems+=("🎙️ Voice commands not recognised, restart did not help"$'\n'"  $stt_detail"$'\n'"  Check: docker logs --tail 30 speech-to-phrase")
  fi
fi

# Power watchdog (watchdog_power.sh): surfaces whether enp1s0 is currently
# down (proxy for "on UPS battery") on the dashboard, not just in
# power-watchdog.log/journalctl. Dashboard-only signal, not added to
# problems[] - a carrier-loss email already fires directly from
# watchdog_power.sh (see projects/power-watchdog/watchdog_power.sh) so this wouldn't add
# anything except a duplicate alert.
POWER_STATE_DIR="$HOME/.cache/power-watchdog"
POWER_DOWN_SINCE_FILE="$POWER_STATE_DIR/down-since"

power_on_battery=false
power_down_minutes=""
if [ -f "$POWER_DOWN_SINCE_FILE" ]; then
  power_on_battery=true
  power_down_since=$(cat "$POWER_DOWN_SINCE_FILE")
  power_down_minutes=$(( ($(date +%s) - power_down_since) / 60 ))
fi

# wol Pi health (projects/pi-health/): the Pi publishes its own power state
# to MQTT every minute, so read it back from HA. Sticky since-boot flag, not
# "now": a dip between two runs still alerts, once per Pi boot (the text
# carries the boot time, so the dedup below keys on it). Unavailable means
# the Pi or its publisher went silent - its last-will fired. An empty answer
# means HA itself did not reply, which the container check already covers.
ha_state() {
  curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" "http://localhost:8123/api/states/$1" \
    | jq -r '.state // empty' 2>/dev/null
}
wol_pi_uv=$(ha_state binary_sensor.wol_pi_under_voltage_since_boot)
case "$wol_pi_uv" in
  on)
    problems+=("⚡ wol Pi under-voltage (boot $(ha_state sensor.wol_pi_booted))"$'\n'"  supply or cable not holding 5V; when/how often: wol Pi device in HA") ;;
  unavailable|unknown)
    problems+=("📡 wol Pi not reporting ($wol_pi_uv)"$'\n'"  off the network or pi-health-mqtt stopped: ssh pramod@192.168.1.124 'systemctl --user status pi-health-mqtt'") ;;
esac

# Spoken voice replies (projects/voice-assistant/voice_reply_mqtt.py): each
# room's bridge publishes online only while its VLC answers, with a last
# will offline. Off for more than 15 min (HA's own last_changed, no state
# file) means replies in that room are silently dropped.
for vr in "bedroom|pi|ssh pramod@192.168.1.124 'journalctl _SYSTEMD_USER_UNIT=voice-reply.service | tail'" \
          "living_room|xero|journalctl --user -u voice-reply -u voice-reply-vlc | tail"; do
  vr_room=${vr%%|*}; vr_rest=${vr#*|}; vr_host=${vr_rest%%|*}; vr_logs=${vr_rest#*|}
  vr_json=$(curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" \
    "http://localhost:8123/api/states/binary_sensor.${vr_room}_voice_replies")
  vr_state=$(jq -r '.state // empty' <<<"$vr_json" 2>/dev/null)
  [ -n "$vr_state" ] && [ "$vr_state" != on ] || continue
  vr_since=$(date -d "$(jq -r '.last_changed' <<<"$vr_json")" +%s 2>/dev/null) || continue
  if (( $(date +%s) - vr_since > 900 )); then
    problems+=("🗣️ ${vr_room/_/ } voice replies offline since $(date -d "@$vr_since" '+%H:%M') ($vr_state)"$'\n'"  the reply bridge or its VLC on $vr_host is down, replies there are dropped: $vr_logs")
  fi
done

# xero CPU temperature. On 2026-10-08 memtest86+ hit 103°C (TjMax 105) with
# xero's fan side against the Skadis pegboard, and flipped a RAM bit there;
# the same run in open air peaked at 86°C and was clean. Heat may also be
# behind the 2026-09-23 oops under a full-core build. Nothing alerted on it.
#
# This runs every 15 minutes, but a build heats the chip in seconds, so it
# takes the peak over the window of sensor.xero_cpu_temperature_max_1_min - the
# max of per-second samples each minute, from projects/xero-stats (until
# 2026-10-09 it was System Monitor's one reading a minute, which can miss a
# spike entirely) - not just the reading now. sysfs is read too, so the check
# still works with HA down. The text names the band, not the peak, so the
# dedup below mails once per hot spell rather than every run.
CPU_TEMP_WARN=90
CPU_TEMP_URGENT=98
cpu_temp_window_start=$(date -u -d "-15 min" +%Y-%m-%dT%H:%M:%SZ)
cpu_temp_peak=$(
  {
    curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" \
      "http://localhost:8123/api/history/period/$cpu_temp_window_start?filter_entity_id=sensor.xero_cpu_temperature_max_1_min&minimal_response&no_attributes" \
      | jq -r '.[0][]?.state' 2>/dev/null
    for zone in /sys/class/thermal/thermal_zone*; do
      [ "$(cat "$zone/type")" = x86_pkg_temp ] && echo $(( $(cat "$zone/temp") / 1000 ))
    done
  } | grep -E '^[0-9]+(\.[0-9]+)?$' | sort -n | tail -1
)
cpu_temp_peak=${cpu_temp_peak%.*}
# The alert names the real peak, but the dedup below re-sends on any change of
# text, so it cannot simply print the latest reading (that would mail every 15
# minutes while xero stays hot). Instead a hot spell records its peak and when
# it was reached, and the text changes - and so re-sends - only when the peak
# climbs CPU_TEMP_RENOTIFY_RISE more, or crosses into urgent. The spell ends,
# and the "all clear" goes out, once a 15-minute window stays under warn.
CPU_TEMP_RENOTIFY_RISE=3
CPU_TEMP_SPELL_FILE=${CPU_TEMP_SPELL_FILE:-$HOME/.cache/healthcheck/cpu-temp-hot-spell}
if [ -n "$cpu_temp_peak" ] && [ "$cpu_temp_peak" -ge "$CPU_TEMP_WARN" ]; then
  spell_peak=""; spell_at=""
  [ -f "$CPU_TEMP_SPELL_FILE" ] && read -r spell_peak spell_at < "$CPU_TEMP_SPELL_FILE"
  if [ -z "$spell_peak" ] || [ "$cpu_temp_peak" -ge $(( spell_peak + CPU_TEMP_RENOTIFY_RISE )) ] \
     || { [ "$spell_peak" -lt "$CPU_TEMP_URGENT" ] && [ "$cpu_temp_peak" -ge "$CPU_TEMP_URGENT" ]; }; then
    spell_peak=$cpu_temp_peak; spell_at=$(date +%s)
    mkdir -p "$(dirname "$CPU_TEMP_SPELL_FILE")"
    echo "$spell_peak $spell_at" > "$CPU_TEMP_SPELL_FILE"
  fi
  spell_when=$(date -d "@$spell_at" '+%H:%M')
  if [ "$spell_peak" -ge "$CPU_TEMP_URGENT" ]; then
    problems+=("🔥🌡️ URGENT xero CPU ${spell_peak}°C at ${spell_when}"$'\n'"  stop heavy jobs, check fan and airflow; shuts down at 105°C, RAM errors seen at 103°C")
  else
    problems+=("🌡️ xero CPU ${spell_peak}°C at ${spell_when}"$'\n'"  warn ≥${CPU_TEMP_WARN}°C, re-alerts at +${CPU_TEMP_RENOTIFY_RISE}°C; check load and airflow")
  fi
else
  rm -f "$CPU_TEMP_SPELL_FILE"
fi

# SSD temperatures, same shape as the CPU check: the 15-minute peak of
# projects/xero-stats' per-minute max, sysfs (drivetemp) as the fallback, one
# alert per hot spell. Both are consumer SATA SSDs rated to 70°C. On
# 2026-10-22 long bulk reads (SHA-1 of 43G of zips, ffmpeg over 82 videos)
# had the Kingston at 84-87°C for 20-50 minutes, and nothing said so; a 4G
# burst read only reached 66°C, so warn sits a little above the rating.
SSD_TEMP_WARN=75
SSD_TEMP_URGENT=85
check_ssd_temp() {  # label, HA entity, sysfs model match, spell file
  local label=$1 entity=$2 model=$3 spell_file=$4 peak spell_peak="" spell_at="" when
  peak=$(
    {
      curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" \
        "http://localhost:8123/api/history/period/$cpu_temp_window_start?filter_entity_id=$entity&minimal_response&no_attributes" \
        | jq -r '.[0][]?.state' 2>/dev/null
      for dev in /sys/block/sd*; do
        grep -qi "$model" "$dev/device/model" 2>/dev/null || continue
        for t in "$dev"/device/hwmon/hwmon*/temp1_input; do
          [ -r "$t" ] && echo $(( $(cat "$t") / 1000 ))
        done
      done
    } | grep -E '^[0-9]+(\.[0-9]+)?$' | sort -n | tail -1
  )
  peak=${peak%.*}
  if [ -z "$peak" ] || [ "$peak" -lt "$SSD_TEMP_WARN" ]; then
    rm -f "$spell_file"; return
  fi
  [ -f "$spell_file" ] && read -r spell_peak spell_at < "$spell_file"
  if [ -z "$spell_peak" ] || [ "$peak" -ge $(( spell_peak + CPU_TEMP_RENOTIFY_RISE )) ] \
     || { [ "$spell_peak" -lt "$SSD_TEMP_URGENT" ] && [ "$peak" -ge "$SSD_TEMP_URGENT" ]; }; then
    spell_peak=$peak; spell_at=$(date +%s)
    mkdir -p "$(dirname "$spell_file")"
    echo "$spell_peak $spell_at" > "$spell_file"
  fi
  when=$(date -d "@$spell_at" '+%H:%M')
  if [ "$spell_peak" -ge "$SSD_TEMP_URGENT" ]; then
    problems+=("🔥💽 URGENT $label ${spell_peak}°C at ${when}"$'\n'"  rated to 70°C; stop bulk reads/writes (backups, scans, imports) and check airflow")
  else
    problems+=("💽 $label ${spell_peak}°C at ${when}"$'\n'"  warn ≥${SSD_TEMP_WARN}°C (rated 70°C), re-alerts at +${CPU_TEMP_RENOTIFY_RISE}°C; a long read or write job is the usual cause")
  fi
}
check_ssd_temp "Kingston SSD (datapool)" sensor.xero_kingston_ssd_datapool_temperature_max_1_min KINGSTON \
  "$HOME/.cache/healthcheck/ssd-datapool-hot-spell"
check_ssd_temp "BIWIN SSD (boot)" sensor.xero_biwin_ssd_boot_temperature_max_1_min BIWIN \
  "$HOME/.cache/healthcheck/ssd-boot-hot-spell"

# Heartbeat: proves this script ran to completion, regardless of what it
# found. If the machine hard-locks (e.g. the ZFS+postgres freeze from
# 2026-06-29) and cron itself stops running, this ping goes silent and
# healthchecks.io alerts on the missing check-in - the one failure mode a
# script running ON this machine can never detect about itself.
curl -fsS -m 10 --retry 3 "$HEALTHCHECK_PING_URL" -o /dev/null || true

# Publish results to MQTT (HA discovery) for the consolidated status
# dashboard - independent of the email-dedup logic below, so it runs on
# every invocation including all-clear ones. A publish failure here must
# never break the actual alerting this script exists for.
{
  docker_problem_bool=false
  [ ${#docker_bad_containers[@]} -gt 0 ] && docker_problem_bool=true
  systemd_problem_bool=false
  { [ -n "$user_failed" ] || [ -n "$sys_failed" ]; } && systemd_problem_bool=true
  zfs_ok_bool=true
  [ "$zfs_status" != "all pools are healthy" ] && zfs_ok_bool=false
  overall_problem_bool=false
  [ ${#problems[@]} -gt 0 ] && overall_problem_bool=true

  spotifyd_problem_bool=$spotifyd_stuck_now
  [ "$spotifyd_restarts_24h" -ge "$SPOTIFYD_RESTART_THRESHOLD" ] && spotifyd_problem_bool=true
  [ "$spotifyd_advertising" = false ] && spotifyd_problem_bool=true
  [ "$spotifyd_listed" = false ] && spotifyd_problem_bool=true

  docker_bad_json=$(jq -n --args '$ARGS.positional' "${docker_bad_containers[@]}")
  problems_json=$(jq -n --args '$ARGS.positional' "${problems[@]}")

  jq -n \
    --argjson docker_problem "$docker_problem_bool" \
    --argjson docker_bad "$docker_bad_json" \
    --argjson systemd_problem "$systemd_problem_bool" \
    --arg systemd_failed_text "$(printf '%s\n%s' "$user_failed" "$sys_failed" | sed '/^$/d')" \
    --argjson zfs_ok "$zfs_ok_bool" \
    --arg zfs_status "$zfs_status" \
    --argjson overall_problem "$overall_problem_bool" \
    --argjson problems "$problems_json" \
    --arg disk_root "${disk_root_pct:-}" \
    --arg disk_datapool "${disk_datapool_pct:-}" \
    --arg backup_vw_age "${backup_vw_age_hours:-}" \
    --arg backup_ha_age "${backup_ha_age_hours:-}" \
    --argjson spotifyd_problem "$spotifyd_problem_bool" \
    --argjson spotifyd_stuck_now "$spotifyd_stuck_now" \
    --arg spotifyd_restarts_24h "$spotifyd_restarts_24h" \
    --argjson spotifyd_advertising "$spotifyd_advertising" \
    --argjson spotifyd_listed "$spotifyd_listed" \
    --argjson pi_spotifyd_problem "$pi_spotifyd_problem_bool" \
    --argjson pi_spotifyd_advertising "$pi_spotifyd_advertising" \
    --argjson pi_spotifyd_listed "$pi_spotifyd_listed" \
    --arg pi_spotifyd_restarts_24h "${pi_spotifyd_restarts_24h:--1}" \
    --argjson audio_bridges_problem "$audio_bridges_problem_bool" \
    --argjson audio_bridges_states "$audio_bridges_states" \
    --argjson miraie_ac_ok "$miraie_ac_ok" \
    --argjson miraie_ac_watched "$miraie_ac_watched" \
    --arg miraie_ac_unavailable_minutes "${miraie_ac_unavailable_minutes:-}" \
    --arg miraie_ac_autofixes_24h "$miraie_ac_autofixes_24h" \
    --arg miraie_ac_last_autofix "$miraie_ac_last_autofix" \
    --arg miraie_ac_flap_at "$miraie_ac_flap_at" \
    --argjson power_on_battery "$power_on_battery" \
    --arg power_down_minutes "${power_down_minutes:-}" \
    '{
      docker_problem: $docker_problem,
      docker_bad: $docker_bad,
      systemd_problem: $systemd_problem,
      systemd_failed_text: $systemd_failed_text,
      zfs_ok: $zfs_ok,
      zfs_status: $zfs_status,
      overall_problem: $overall_problem,
      problems: $problems,
      disk_root: (if $disk_root == "" then null else ($disk_root|tonumber) end),
      disk_datapool: (if $disk_datapool == "" then null else ($disk_datapool|tonumber) end),
      backup_vw_age_hours: (if $backup_vw_age == "" then null else ($backup_vw_age|tonumber) end),
      backup_ha_age_hours: (if $backup_ha_age == "" then null else ($backup_ha_age|tonumber) end),
      spotifyd_problem: $spotifyd_problem,
      spotifyd_stuck_now: $spotifyd_stuck_now,
      spotifyd_restarts_24h: ($spotifyd_restarts_24h|tonumber),
      spotifyd_advertising: $spotifyd_advertising,
      spotifyd_listed: $spotifyd_listed,
      pi_spotifyd_problem: $pi_spotifyd_problem,
      pi_spotifyd_advertising: $pi_spotifyd_advertising,
      pi_spotifyd_listed: $pi_spotifyd_listed,
      pi_spotifyd_restarts_24h: (if ($pi_spotifyd_restarts_24h|tonumber) < 0 then null else ($pi_spotifyd_restarts_24h|tonumber) end),
      audio_bridges_problem: $audio_bridges_problem,
      audio_bridges_states: $audio_bridges_states,
      miraie_ac_ok: $miraie_ac_ok,
      miraie_ac_watched: $miraie_ac_watched,
      miraie_ac_unavailable_minutes: (if $miraie_ac_unavailable_minutes == "" then null else ($miraie_ac_unavailable_minutes|tonumber) end),
      miraie_ac_autofixes_24h: ($miraie_ac_autofixes_24h|tonumber),
      miraie_ac_last_autofix: (if $miraie_ac_last_autofix == "" then null else $miraie_ac_last_autofix end),
      miraie_ac_flapping: ($miraie_ac_flap_at != ""),
      miraie_ac_flap_raised: (if $miraie_ac_flap_at == "" then null else ($miraie_ac_flap_at|tonumber|strflocaltime("%Y-%m-%d %H:%M")) end),
      power_on_battery: $power_on_battery,
      power_down_minutes: (if $power_down_minutes == "" then null else ($power_down_minutes|tonumber) end)
    }' | "$SCRIPT_DIR/projects/healthcheck/publish_healthcheck_mqtt.py"
} || true

# Verify the dashboard actually received all of the above. Runs after the
# publish, so a problem found here is intentionally NOT in the `problems`
# list that was just published - if the board is broken, publishing a problem
# about the board to that same board is not a plan. It reaches email/ntfy,
# which don't depend on MQTT or HA at all.
#
# Two consecutive failures (~30min) before alerting. HA marks every MQTT
# entity unavailable for a second or two whenever discovery re-registers -
# that happened at 19:35 on 2026-09-11 and self-healed in 2s. Paging for a
# blip that's over before you can read the alert is how alerts get ignored.
DASHBOARD_STATE_DIR="$HOME/.cache/healthcheck"
DASHBOARD_FAIL_FILE="$DASHBOARD_STATE_DIR/dashboard-failing-since"
mkdir -p "$DASHBOARD_STATE_DIR"

dashboard_faults=$("$SCRIPT_DIR/projects/healthcheck/verify_healthcheck_entities.sh" 2>/dev/null)
dashboard_rc=$?

if [ "$dashboard_rc" -eq 1 ] && [ -n "$dashboard_faults" ]; then
  if [ -f "$DASHBOARD_FAIL_FILE" ]; then
    dash_since=$(cat "$DASHBOARD_FAIL_FILE")
    dash_mins=$(( ($(date +%s) - dash_since) / 60 ))
    while IFS= read -r fault; do
      [ -n "$fault" ] && problems+=("📊 $fault"$'\n'"  ongoing ${dash_mins}m")
    done <<< "$dashboard_faults"
  else
    date +%s > "$DASHBOARD_FAIL_FILE"
  fi
else
  # Clear on recovery, and on rc=2 (can't verify) so a missing token doesn't
  # leave a countdown primed to fire the moment it comes back.
  rm -f "$DASHBOARD_FAIL_FILE"
fi

source "$SCRIPT_DIR/tools/notify/send_email.sh"

source "$SCRIPT_DIR/tools/notify/push_ntfy.sh"

# Only email on a *change* from the last alert (new/different problems, or a
# prior problem clearing) - not on every repeat of the same ongoing issue.
# Otherwise an unresolved problem (like the ZFS corruption found while
# building this) would re-email every 15 minutes forever.
STATE_FILE="$SCRIPT_DIR/.healthcheck_state"
# A problem is an emoji headline plus indented detail lines; this keeps the headlines.
headlines() { grep -v '^ ' | grep -v '^$'; }
previous=""
[ -f "$STATE_FILE" ] && previous=$(cat "$STATE_FILE")

# Email and the phone push (via ntfy.sh) both need the internet. Offline, send
# nothing and leave the state file alone, so the next run with a connection
# sends it; marking it sent here lost the alert for good (2027-01-01).
online() {
  curl -fsS -m 10 -o /dev/null https://ntfy.sh/v1/health 2>/dev/null ||
    curl -fsS -m 10 -o /dev/null https://www.google.com/generate_204 2>/dev/null
}
alert_offline() {
  online && return 1
  echo "[$(date)] no internet, alert held for the next run: $1"
}

if [ ${#problems[@]} -eq 0 ]; then
  if [ -n "$previous" ]; then
    alert_offline "all clear" && exit 0
    send_email "[homelab] ✅ all clear" "Resolved:"$'\n\n'"$previous"
    push_ntfy "homelab: all clear" "Resolved:"$'\n'"$(headlines <<< "$previous")" 3 white_check_mark
    rm -f "$STATE_FILE"
  fi
  exit 0
fi

# Only the headlines decide whether to send again: details carry live numbers (minutes
# down, hours since a backup, a fix count) that change every run and used to
# re-send the same alert. The title is the one headline, or the count and
# each problem's emoji, so a phone notification reads at a glance.
current=$(printf '%s\n\n' "${problems[@]}")
if [ "$(headlines <<< "$current")" != "$(headlines <<< "$previous")" ]; then
  push_body=$current
  if [ ${#problems[@]} -eq 1 ]; then
    title=$(headlines <<< "$current" | head -1)
    # The title already is the headline: the push carries just the details.
    push_body=$(grep '^ ' <<< "$current" | sed 's/^ *//')
    [ -n "$push_body" ] || push_body=$title
  else
    title="${#problems[@]} homelab problems: $(headlines <<< "$current" | cut -d' ' -f1 | tr '\n' ' ')"
  fi
  priority=4; tag=warning
  grep -q '^🔥' <<< "$current" && { priority=5; tag=rotating_light; }
  alert_offline "$title" && exit 0
  send_email "[homelab] $title" "$current"
  push_ntfy "$title" "$push_body" "$priority" "$tag"
  printf '%s' "$current" > "$STATE_FILE"
fi
