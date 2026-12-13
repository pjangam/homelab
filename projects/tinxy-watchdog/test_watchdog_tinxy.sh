#!/usr/bin/env bash
# Tests watchdog_tinxy.sh's "an HA restart did not help" rule with everything
# stubbed (docker, curl, ping, logger, triage), so nothing real is touched:
# the alert file and the Claude call come once, only 10+ min after the restart
# with the internet up for 10+ min, and only a real recovery clears them.
#   projects/tinxy-watchdog/test_watchdog_tinxy.sh
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" STATE_DIR="$T/state" LOG_FILE="$T/ha.log" ENV_FILE="$T/env" TRIAGE="$T/bin/triage"
mkdir -p "$HOME" "$STATE_DIR" "$T/bin"; touch "$LOG_FILE"; echo "HA_TOKEN=x" > "$ENV_FILE"
for c in docker triage logger; do printf '#!/bin/sh\necho "$*" >> %s/%s.log\n' "$T" "$c" > "$T/bin/$c"; done
printf '#!/bin/sh\necho 200\n' > "$T/bin/curl"
printf '#!/bin/sh\nexit $(cat %s/net_rc)\n' "$T" > "$T/bin/ping"; echo 0 > "$T/net_rc"
chmod +x "$T/bin/"*; export PATH="$T/bin:$PATH"
fails=0
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }
age() { echo $(( $(date +%s) - $2 * 60 )) > "$STATE_DIR/$1"; }
run() { TEST_ENTITIES_DOWN="$1" "$HERE/watchdog_tinxy.sh"; } # true | false | unknown
calls() { [ -f "$T/$1.log" ] && wc -l < "$T/$1.log" || echo 0; }
alert() { [ -f "$STATE_DIR/fix-failed-since" ] && echo yes || echo no; }

run true; age down-since 36; run true
expect "restarts HA at 35 min" "$(cat "$T/docker.log")" "restart homeassistant"
expect "no Claude at the restart itself" "$(calls triage)" 0
run true; expect "still settling: no alert" "$(alert)" no
run unknown; run false
expect "HA starting up is not a recovery" "$(ls "$STATE_DIR" | grep -c ha-restarted-at)" 1
age ha-restarted-at 12; echo 1 > "$T/net_rc"; run true
expect "internet down: no alert" "$(alert)$(calls triage)" no0
echo 0 > "$T/net_rc"; run true; expect "internet only just back: no alert" "$(alert)" no
age internet-down-at 11; run true
expect "still down, internet up: alert" "$(alert)" yes
expect "Claude called once" "$(calls triage)" 1
run true; age down-since 36; run true; age ha-restarted-at 12; run true
expect "same incident: not called again" "$(calls triage)" 1
expect "watchdog still restarts HA" "$(calls docker)" 2
run unknown; expect "can't tell keeps the alert" "$(alert)" yes
run false; expect "recovery clears the alert" "$(alert)$(ls "$STATE_DIR" | wc -l)" no0
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
