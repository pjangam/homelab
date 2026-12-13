#!/usr/bin/env bash
# Post one triage message to Discord #incidents as the idea-bot, or to ntfy if
# Discord can't be reached, so a diagnosis is never lost:
#   post_incident.sh "title" "body"
# Prints "discord" or "ntfy (<why>)". Nothing else goes to #incidents: "X broke"
# alerts are healthcheck.sh's, on ntfy.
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
  code=$(curl -s -o /dev/null -w '%{http_code}' -m 20 --retry 2 -K - -H 'Content-Type: application/json' \
    -H 'User-Agent: DiscordBot (homelab, 1)' --data-binary "$payload" \
    "https://discord.com/api/v10/channels/$channel/messages" <<<"header = \"Authorization: Bot $token\"")
  [ "$code" = 200 ] && { echo discord; exit 0; }
  why="Discord HTTP ${code:-none}"
fi
logger -t claude-triage "not posted to Discord ($why) - sending to ntfy"
NTFY_HEALTH_TOKEN=$(val "$REPO/.env.ntfy" NTFY_HEALTH_TOKEN)
source "$REPO/tools/notify/push_ntfy.sh"
push_ntfy "$title" "$(head -c 3800 <<<"$body")" 3 robot
echo "ntfy ($why)"
