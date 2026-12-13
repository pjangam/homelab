#!/usr/bin/env bash
# Entry point watchdogs call when their own fix did not cure a failure:
#
#   triage.sh <incident-key> "<short description>" [project]
#
# Decides whether a headless Claude triage run may start, and if so launches
# run_triage.sh as its own transient systemd --user unit (so the run outlives
# the watchdog's job unit, gets a journal, and RuntimeMaxSec backs the
# timeout), then returns at once. Never fails its caller: always exit 0.
#
# Gates, in order (all logged with `logger -t claude-triage`):
#   1. not armed (no ~/.config/claude-triage/armed)  -> log, exit 0
#   2. internet down (Claude is a cloud model)       -> log, exit 0, no cooldown used
#   3. same incident key within COOLDOWN_H (6h)      -> log, exit 0
#   4. MAX_PER_DAY (5) runs already today            -> one "cap reached" ntfy per day
#
# Flags, for replays by hand only (never from a watchdog):
#   --force       skip the arm check and the per-key cooldown (daily cap still applies)
#   --foreground  run in this terminal instead of a systemd unit
#   --test        label the ntfy title "[TEST]"
#   --no-ntfy     print the result, send nothing
set -uo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
STATE_DIR="${TRIAGE_STATE_DIR:-$HOME/.local/state/claude-triage}"
ARM_FILE="${TRIAGE_ARM_FILE:-$HOME/.config/claude-triage/armed}"
COOLDOWN_H="${TRIAGE_COOLDOWN_H:-6}"
MAX_PER_DAY="${TRIAGE_MAX_PER_DAY:-5}"
NET_HOSTS="${NET_HOSTS:-1.1.1.1 8.8.8.8}"
LOG_TAG="claude-triage"

force=0; foreground=0; run_flags=()
args=()
for a in "$@"; do
  case "$a" in
    --force) force=1 ;;
    --foreground) foreground=1 ;;
    --test|--no-ntfy) run_flags+=("$a") ;;
    *) args+=("$a") ;;
  esac
done
key_raw="${args[0]:-}"; desc="${args[1]:-}"; project="${args[2]:-}"
if [ -z "$key_raw" ] || [ -z "$desc" ]; then
  echo "usage: $0 <incident-key> \"<short description>\" [project] [--force --foreground --test --no-ntfy]" >&2
  exit 0
fi
key=$(tr -c 'A-Za-z0-9_-' '-' <<<"$key_raw" | sed 's/-*$//' | cut -c1-60)

log() { logger -t "$LOG_TAG" "$*"; echo "claude-triage: $*" >&2; }

if [ "$force" -eq 0 ] && [ ! -f "$ARM_FILE" ]; then
  log "triage not armed - $key not run ($desc)"
  exit 0
fi

internet_up() {
  if [ -n "${NET_CHECK:-}" ]; then "$NET_CHECK"; return; fi
  local h
  for h in $NET_HOSTS; do ping -c1 -W3 "$h" >/dev/null 2>&1 && return 0; done
  return 1
}
if ! internet_up; then
  log "internet down - $key not run (Claude unreachable); the watchdog's next escalation retries"
  exit 0
fi

mkdir -p "$STATE_DIR/keys" "$STATE_DIR/transcripts"
exec 9>"$STATE_DIR/lock"
flock -w 20 9 || { log "lock busy - $key not run"; exit 0; }

now=$(date +%s); today=$(date +%F)
key_file="$STATE_DIR/keys/$key"
if [ "$force" -eq 0 ] && [ -f "$key_file" ] && [ $(( (now - $(cat "$key_file")) / 3600 )) -lt "$COOLDOWN_H" ]; then
  log "$key already triaged within ${COOLDOWN_H}h - not run again"
  exit 0
fi

runs_file="$STATE_DIR/runs-$today"
runs=0; [ -f "$runs_file" ] && runs=$(wc -l < "$runs_file")
if [ "$runs" -ge "$MAX_PER_DAY" ]; then
  log "daily cap of $MAX_PER_DAY runs reached - $key not run"
  if [ ! -f "$STATE_DIR/cap-notified-$today" ]; then
    touch "$STATE_DIR/cap-notified-$today"
    NTFY_HEALTH_TOKEN=$(grep -m1 '^NTFY_HEALTH_TOKEN=' "$REPO/.env.ntfy" 2>/dev/null | cut -d= -f2- | tr -d '"')
    source "$REPO/tools/notify/push_ntfy.sh"
    push_ntfy "claude-triage: daily cap reached" \
      "$MAX_PER_DAY triage runs today; $key not triaged: $desc. Look in a Claude session." 3 robot
  fi
  exit 0
fi

echo "$now" > "$key_file"
echo "$now $key" >> "$runs_file"
find "$STATE_DIR" -maxdepth 1 -name 'runs-*' -mtime +7 -delete 2>/dev/null
find "$STATE_DIR" -maxdepth 1 -name 'cap-notified-*' -mtime +7 -delete 2>/dev/null
flock -u 9

if [ -n "${TRIAGE_LAUNCH:-}" ]; then  # tests
  "$TRIAGE_LAUNCH" "$key" "$desc" "$project" "${run_flags[@]}"
  exit 0
fi
if [ "$foreground" -eq 1 ]; then
  "$HERE/run_triage.sh" "$key" "$desc" "$project" "${run_flags[@]}"
  exit 0
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"
unit="claude-triage-$key-$now"
if systemd-run --user --quiet --collect --unit "$unit" -p RuntimeMaxSec=720 \
     "$HERE/run_triage.sh" "$key" "$desc" "$project" "${run_flags[@]}"; then
  log "$key: triage started as $unit ($desc)"
else
  log "$key: systemd-run failed - triage not started"
fi
exit 0
