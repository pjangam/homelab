#!/usr/bin/env bash
# Reports this account's Claude usage limits (5-hour session, 7-day week, 7-day
# Fable) to the clawlight server, for the usage panel on the page.
#
# Called from the Claude Code STATUS LINE script, not a hook: `rate_limits` is
# only in the JSON Claude Code pipes to the status line. Add this right after
# the script reads its stdin (here into $input):
#   printf '%s' "$input" | <clone>/clawlight/report-usage.sh >/dev/null 2>&1 &
# Backgrounded and silenced, because a status line prints whatever it outputs
# and must not wait on the network.
#
# The server URL is read back out of the set-status.sh hooks when it is not in
# the environment, so the two reports cannot end up going to different places.
#
# Every open session re-renders its status line, including idle ones that still
# hold hours-old numbers. So each report says when THIS session first saw its
# numbers (`at`), and the server lets the newest observation win. `first` marks
# a session's first-ever report, whose age is unknown - see merge_usage().
#
# The status line has no Fable figure. `claude -p /usage` prints one, without
# calling a model (0 tokens), so that is asked at most every FABLE_SECONDS per
# machine. It is text meant for people: if the wording changes, the Fable row
# goes away and the other two carry on. Hooks are off for that run, or it would
# report itself to the light as a session.
#
# Only the percentages, reset times, host label and a short hash of the account
# id are sent. The hash keeps two logins apart without naming either.
#
# No `rate_limits` (API key, enterprise login, before the first reply) = no
# report. Never fails and never prints.
set -u

FABLE_SECONDS=900
RESEND_SECONDS=300   # unchanged numbers: repopulates a restarted server

CLAWLIGHT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
CACHE_DIR="${CLAWLIGHT_USAGE_CACHE:-$HOME/.cache/clawlight}"

input="$(cat)"
windows="$(printf '%s' "$input" | jq -c '
  (.rate_limits // {}) | {five_hour, seven_day}
  | with_entries(select((.value.used_percentage | type) == "number"
                    and (.value.resets_at | type) == "number")
                 | .value |= {used_percentage, resets_at})
  | select(length > 0)' 2>/dev/null)"
[ -n "$windows" ] || exit 0

session_id="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)"
case "$session_id" in "" | *[!A-Za-z0-9_-]*) exit 0 ;; esac   # becomes a filename

if [ -f "$CONFIG_DIR/.claude.json" ]; then account_file="$CONFIG_DIR/.claude.json"
else account_file="$HOME/.claude.json"; fi
account="$(jq -r '.oauthAccount.accountUuid // empty' "$account_file" 2>/dev/null)"
if [ -n "$account" ]; then
  if command -v sha256sum >/dev/null 2>&1; then account="$(printf '%s' "$account" | sha256sum)"
  else account="$(printf '%s' "$account" | shasum -a 256)"; fi
  account="${account:0:8}"
fi

# Cache, one file per session: numbers / first seen at / first report? / last sent
now="$(date +%s)"
mkdir -p "$CACHE_DIR" 2>/dev/null || exit 0
cache="$CACHE_DIR/usage-$session_id"
old_windows=""; at=""; first=""; sent=0
[ -f "$cache" ] && { read -r old_windows; read -r at; read -r first; read -r sent; } <"$cache"
if [ -z "$old_windows" ]; then
  at="$now"; first=true; sent=0
  find "$CACHE_DIR" -name 'usage-*' -mtime +8 -delete 2>/dev/null
elif [ "$old_windows" != "$windows" ]; then
  at="$now"; first=false; sent=0
fi
save() { printf '%s\n' "$windows" "$at" "$first" "$1" >"$cache.$$" && mv "$cache.$$" "$cache"; }


fable_checked="$(cat "$CACHE_DIR/fable-checked" 2>/dev/null)"
fable_due=false; [ $((now - ${fable_checked:-0})) -ge "$FABLE_SECONDS" ] && fable_due=true
send_due=false;  [ $((now - ${sent:-0})) -ge "$RESEND_SECONDS" ] && send_due=true
[ "$fable_due" = true ] || [ "$send_due" = true ] || exit 0
[ "$send_due" = true ] && save 0   # keep `at` even if the send below fails
# Stamped before asking, so other sessions (and failures) wait their turn too.
[ "$fable_due" = true ] && printf '%s\n' "$now" >"$CACHE_DIR/fable-checked"

if [ -z "${CLAWLIGHT_SERVER_URL:-}" ]; then
  hook="$(jq -r '.hooks | .. | .command? // empty' "$CONFIG_DIR/settings.json" 2>/dev/null | grep set-status.sh | head -1)"
  for name in CLAWLIGHT_SERVER_URL CLAWLIGHT_HOST_NAME CLAWLIGHT_LAN_URL CLAWLIGHT_HOME_GATEWAY_MAC; do
    value="$(printf '%s' "$hook" | grep -o "$name=[^ ]*" | head -1 | cut -d= -f2-)"
    [ -n "$value" ] && export "$name=$value"
  done
fi
. "$CLAWLIGHT_DIR/server-url.sh"

# post <windows json> <at> <first>
post() {
  local payload
  payload="$(jq -nc --argjson windows "$1" --argjson at "$2" --argjson first "$3" \
    --arg account "$account" --arg host "${CLAWLIGHT_HOST_NAME:-$(hostname)}" \
    '{account: $account, host: $host, at: $at, first: $first, windows: $windows}' 2>/dev/null)"
  [ -n "$payload" ] && curl -fsS -m 5 -X POST "$(clawlight_server_url)/clawlight/api/usage" \
    -H 'Content-Type: application/json' -d "$payload" >/dev/null 2>&1
}

# "Current week (Fable): 0% used · resets Dec 17 at 2:30pm (Asia/Calcutta)"
fable_window() {
  (cd "$CACHE_DIR" && claude -p "/usage" --no-session-persistence --strict-mcp-config \
    --settings '{"disableAllHooks": true}' </dev/null 2>/dev/null) | python3 -I -c '
import json, re, sys
from datetime import datetime
from zoneinfo import ZoneInfo
m = re.search(r"Current week \(Fable\): ([\d.]+)% used.*? resets (\w{3} \d+) at (\d+)(?::(\d+))?(am|pm) \(([^)]+)\)", sys.stdin.read())
if m:
    used, day, hour, minute, half, zone = m.groups()
    now = datetime.now(ZoneInfo(zone))
    at = datetime.strptime(f"{now.year} {day} {hour}:{minute or 0}{half}", "%Y %b %d %I:%M%p").replace(tzinfo=now.tzinfo)
    if (now - at).days > 180:  # printed without a year: a January reset seen in December
        at = at.replace(year=now.year + 1)
    print(json.dumps({"seven_day_fable": {"used_percentage": float(used), "resets_at": int(at.timestamp())}}))
' 2>/dev/null
}

[ "$send_due" = true ] && post "$windows" "$at" "$first" && save "$now"
if [ "$fable_due" = true ]; then
  fable="$(fable_window)"
  [ -n "$fable" ] && post "$fable" "$now" false
fi
exit 0
