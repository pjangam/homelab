#!/usr/bin/env bash
# Tests post_incident.sh with a stubbed curl: Discord first, a thread opened on
# the post, plain "discord" when the thread fails, ntfy when Discord refuses or
# is not set up, and the bot token never in argv. Sends nothing.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; mkdir "$T/bin"; fails=0
cat > "$T/bin/curl" <<S
#!/bin/sh
printf "%s\\n" "\$*" >> $T/curl.log
case "\$*" in
  */threads*) printf '{"id":"777"}\\n'; cat $T/tcode ;;
  *discord.com*) printf '{"id":"555"}\\n'; cat $T/code ;;
esac
S
printf '#!/bin/sh\n' > "$T/bin/logger"; chmod +x "$T/bin/"*; export PATH="$T/bin:$PATH"
echo "INCIDENTS_CHANNEL_ID=42" > "$T/tenv"; echo "DISCORD_TOKEN=sekret" > "$T/benv"
export TRIAGE_ENV="$T/tenv" IDEA_BOT_ENV="$T/benv"
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }
printf 200 > "$T/code"; printf 201 > "$T/tcode"
expect "goes to Discord, in a thread" "$("$HERE/post_incident.sh" "a \"quoted\" title" "$(printf 'x%.0s' {1..3000})")" "discord thread 777"
expect "two calls, no ntfy" "$(wc -l < "$T/curl.log")" 2
expect "thread on the post" "$(grep -c 'channels/42/messages/555/threads' "$T/curl.log")" 1
expect "token not in argv" "$(grep -c sekret "$T/curl.log")" 0
len=$(grep -o '{"content".*"parse":\[\]}}' "$T/curl.log" | jq '.content | length')
expect "cut to Discord's limit" "$([ "$len" -le 2000 ] && echo ok)" ok
expect "thread named after the title" "$(grep -o '{"name".*}' "$T/curl.log" | jq -r .name)" 'a "quoted" title'
printf 403 > "$T/tcode"; : > "$T/curl.log"
expect "thread refused: still posted" "$("$HERE/post_incident.sh" t b)" discord
expect "thread refused: no ntfy" "$(grep -c ntfy "$T/curl.log")" 0
: > "$T/curl.log"
printf 403 > "$T/code"
expect "refused: ntfy" "$("$HERE/post_incident.sh" t b)" "ntfy (Discord HTTP 403)"
: > "$T/tenv"; expect "no channel: ntfy" "$("$HERE/post_incident.sh" t b)" "ntfy (no channel or bot token set)"
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
