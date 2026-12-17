#!/usr/bin/env bash
# Post one triage message to Discord #incidents as the idea-bot, or to ntfy if
# Discord can't be reached, so a diagnosis is never lost:
#   post_incident.sh "title" "body"
# Prints "discord thread <id>", "discord" (posted, but the thread could not be
# opened) or "ntfy (<why>)". Each post gets its own thread, so replies stay
# under their incident; the idea-bot answers replies there (reply_triage.sh).
# Nothing else goes to #incidents: "X broke" alerts are healthcheck.sh's, on ntfy.
#
# INCIDENTS_CHANNEL_ID is in ~/.config/claude-triage/env; the bot token stays in
# ~/.config/idea-bot/env (README there). Neither is printed or put in argv.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
title="${1:?title}"; body="${2:-}"
val() { grep -m1 "^$2=" "$1" 2>/dev/null | cut -d= -f2- | tr -d '"'; }
channel=$(val "${TRIAGE_ENV:-$HOME/.config/claude-triage/env}" INCIDENTS_CHANNEL_ID)
token=$(val "${IDEA_BOT_ENV:-$HOME/.config/idea-bot/env}" DISCORD_TOKEN)

why="no channel or bot token set"
if [ -n "$channel" ] && [ -n "$token" ]; then
  # Discord's limit is 2000 characters. No pings, no link previews (flag 4).
  payload=$(jq -nc --arg t "$title" --arg b "$body" \
    '{content: ("**" + $t + "**\n" + $b | if length > 1950 then .[:1940] + "\n(cut)" else . end), flags: 4, allowed_mentions: {parse: []}}')
  api() { # api <path> <json>: POST; prints the response body, then the HTTP code
    curl -s -w '\n%{http_code}' -m 20 --retry 2 -K - -H 'Content-Type: application/json' \
      -H 'User-Agent: DiscordBot (homelab, 1)' --data-binary "$2" \
      "https://discord.com/api/v10/$1" <<<"header = \"Authorization: Bot $token\""
  }
  resp=$(api "channels/$channel/messages" "$payload"); code=$(tail -n1 <<<"$resp")
  if [ "$code" = 200 ]; then
    msg_id=$(sed '$d' <<<"$resp" | jq -r '.id // empty' 2>/dev/null)
    # Thread named after the title; Discord's limit is 100. Archived after a
    # week of quiet (10080 min); a reply un-archives it.
    name=$(jq -nc --arg t "$title" '{name: ($t[:95] | if . == "" then "incident" else . end), auto_archive_duration: 10080}')
    tresp=$(api "channels/$channel/messages/$msg_id/threads" "$name")
    thread_id=$(sed '$d' <<<"$tresp" | jq -r '.id // empty' 2>/dev/null)
    if [ -n "$msg_id" ] && [[ "$(tail -n1 <<<"$tresp")" == 20[01] ]] && [ -n "$thread_id" ]; then
      echo "discord thread $thread_id"
    else
      logger -t claude-triage "posted to Discord, but no thread (HTTP $(tail -n1 <<<"$tresp"))"
      echo discord
    fi
    exit 0
  fi
  why="Discord HTTP ${code:-none}"
fi
logger -t claude-triage "not posted to Discord ($why) - sending to ntfy"
NTFY_HEALTH_TOKEN=$(val "$REPO/.env.ntfy" NTFY_HEALTH_TOKEN)
source "$REPO/tools/notify/push_ntfy.sh"
push_ntfy "$title" "$(head -c 3800 <<<"$body")" 3 robot
echo "ntfy ($why)"
