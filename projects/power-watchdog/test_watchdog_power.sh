#!/usr/bin/env bash
# Tests watchdog_power.sh's two outage signals (carrier loss, all ping hosts
# silent) with a fake carrier file and a fake ping. Runs in a throwaway HOME,
# so the real state, arm flag, email/ntfy and shutdown are never touched.
# Usage: projects/power-watchdog/test_watchdog_power.sh
set -euo pipefail
WD="$(cd "$(dirname "$0")" && pwd)/watchdog_power.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"
# Fake ping: succeeds only for hosts listed in $T/up.
cat > "$T/bin/ping" <<'P'
#!/usr/bin/env bash
host="${@: -1}"; grep -qx "$host" "$FAKE_UP"
P
chmod +x "$T/bin/ping"
export PATH="$T/bin:$PATH" HOME="$T/home" FAKE_UP="$T/up" POWER_WATCHDOG_TEST=1 \
  POWER_WATCHDOG_CARRIER_FILE="$T/carrier" POWER_WATCHDOG_PING_HOSTS="10.0.0.7 10.0.0.126"
S="$T/home/.cache/power-watchdog"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
run() { out=$("$WD"); }
set_state() { echo "$1" > "$T/carrier"; printf '%s\n' $2 > "$T/up"; }

set_state 1 "10.0.0.7 10.0.0.126"; run
check "all fine: no watch" '[ ! -f "$S/down-since" ] && [ -z "$out" ]'

set_state 1 "10.0.0.126"; run
check "one host silent: no watch" '[ ! -f "$S/down-since" ]'

set_state 1 ""; run
check "both silent: watch starts" '[ -f "$S/down-since" ] && grep -q "no answer from any" <<<"$out"'
check "both silent: alert sent" 'grep -q "PUSH: Power cut?" <<<"$out"'

echo $(( $(date +%s) - 11*60 )) > "$S/down-since"; touch "$T/home/.power-watchdog-armed"; run
check "11m silent: would shut down (dry run in test)" 'grep -q "DRY RUN.*no answer from any.*for 11m" <<<"$out"'

set_state 1 "10.0.0.7"; run
check "one host back: watch cleared" '[ ! -f "$S/down-since" ] && grep -q "PUSH: Power back" <<<"$out"'

set_state 0 "10.0.0.7 10.0.0.126"; run
check "carrier lost, pings fine: watch starts" '[ -f "$S/down-since" ] && grep -q "enp1s0 lost carrier" <<<"$out"'

set_state 1 "10.0.0.7 10.0.0.126"; run
check "carrier back: watch cleared" '[ ! -f "$S/down-since" ]'

touch "$T/home/.power-watchdog-disabled"; set_state 0 ""; run
check "disabled flag: does nothing" '[ ! -f "$S/down-since" ] && [ -z "$out" ]'

exit $fail
