#!/usr/bin/env bash
# Tests triage.sh's gates with a stubbed launcher, network check and logger,
# so no Claude run starts and nothing reaches the real journal or ntfy:
# unarmed is a no-op, no internet is a no-op that spends no cooldown, the
# per-key cooldown holds, --force skips arm and cooldown, the daily cap stops
# the 6th run, and a bad call still exits 0.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
export TRIAGE_STATE_DIR="$T/state" TRIAGE_ARM_FILE="$T/armed" TRIAGE_LAUNCH="$T/launch" NET_CHECK="$T/net"
printf '#!/bin/sh\necho "$1" >> %s/launched\n' "$T" > "$T/launch"
printf '#!/bin/sh\nexit $(cat %s/net_rc)\n' "$T" > "$T/net"; echo 0 > "$T/net_rc"
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$*" >> %s/journal\n' "$T" > "$T/bin/logger"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/curl" # the cap's ntfy goes nowhere
chmod +x "$T/launch" "$T/net" "$T/bin/logger" "$T/bin/curl"; export PATH="$T/bin:$PATH"
run() { "$HERE/triage.sh" "$@" 2>/dev/null; }
launched() { [ -f "$T/launched" ] && wc -l < "$T/launched" || echo 0; }
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }

run tinxy-down "Tinxy down" tinxy-watchdog; rc=$?
expect "unarmed: exits 0" "$rc" 0
expect "unarmed: nothing launched" "$(launched)" 0
grep -q "triage not armed" "$T/journal" && expect "unarmed: logged" yes yes || expect "unarmed: logged" no yes

touch "$T/armed"; echo 1 > "$T/net_rc"; run tinxy-down "Tinxy down"
expect "no internet: nothing launched" "$(launched)" 0
[ -f "$TRIAGE_STATE_DIR/keys/tinxy-down" ] && expect "no internet: no cooldown spent" no yes || expect "no internet: no cooldown spent" yes yes

echo 0 > "$T/net_rc"; run tinxy-down "Tinxy down"
expect "armed: launched" "$(launched)" 1
run tinxy-down "Tinxy down"
expect "same key in cooldown: not launched" "$(launched)" 1
run "spotify still/missing xero" "x" spotifyd
expect "other key: launched" "$(launched)" 2
expect "key sanitised" "$(tail -1 "$T/launched")" "spotify-still-missing-xero"

echo $(( $(date +%s) - 7 * 3600 )) > "$TRIAGE_STATE_DIR/keys/tinxy-down"; run tinxy-down "Tinxy down"
expect "after 6h cooldown: launched again" "$(launched)" 3

rm "$T/armed"; run tinxy-down "Tinxy down" --force
expect "--force skips arm and cooldown" "$(launched)" 4

touch "$T/armed"; run k5 x; run k6 x
expect "5 runs a day" "$(launched)" 5
[ -f "$TRIAGE_STATE_DIR/cap-notified-$(date +%F)" ] && expect "6th: cap noted once" yes yes || expect "6th: cap noted once" no yes

run; rc=$?
expect "missing args: exits 0" "$rc" 0

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
