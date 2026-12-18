#!/usr/bin/env bash
# Tests watchdog_spotify_listed.sh with a stubbed Spotify check and a stubbed
# restart, so nothing real is queried or restarted:
# first miss only starts a watch, a miss past the grace restarts once, the
# cooldown stops a second restart, "can't tell" changes nothing, and
# recovery clears the watch. Since 2026-12-13 also the internet-outage rule:
# a run without internet skips everything, and for OUTAGE_WINDOW_MIN after the
# internet returns a missing device is restarted at once (cooldown still holds).
# Since 2026-12-13 also the triage escalation (stubbed): a failed restart, or a
# device still missing since before the last restart, calls TRIAGE.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
export STATE_DIR="$T/state" HOSTS="raspberrypi" CHECK="$T/check" RESTART_CMD="$T/restart" NET_CHECK="$T/net" TRIAGE="$T/triage" LOGGED_IN="$T/logged_in" PLAYING_CMD="$T/playing"
printf '#!/bin/sh\nexit $(cat %s/playing_rc)\n' "$T" > "$T/playing"; chmod +x "$T/playing"; echo 1 > "$T/playing_rc"
printf '#!/bin/sh\nexit $(cat %s/login_rc)\n' "$T" > "$T/logged_in"; chmod +x "$T/logged_in"; echo 0 > "$T/login_rc"
printf '#!/bin/sh\necho "$1" >> %s/triaged\n' "$T" > "$T/triage"; chmod +x "$T/triage"
triaged() { [ -f "$T/triaged" ] && wc -l < "$T/triaged" || echo 0; }
printf '#!/bin/sh\nexit $(cat %s/rc)\n' "$T" > "$T/check"
printf '#!/bin/sh\nexit $(cat %s/net_rc)\n' "$T" > "$T/net"; echo 0 > "$T/net_rc"
printf '#!/bin/sh\necho "$1" >> %s/restarted\n' "$T" > "$T/restart"
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$*" >> %s/journal\n' "$T" > "$T/bin/logger" # keep test runs out of the real journal
chmod +x "$T/check" "$T/restart" "$T/net" "$T/bin/logger"; export PATH="$T/bin:$PATH"
run() { "$HERE/watchdog_spotify_listed.sh"; }
restarts() { [ -f "$T/restarted" ] && wc -l < "$T/restarted" || echo 0; }
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }
age() { echo $(( $(date +%s) - $2 * 60 )) > "$STATE_DIR/$1"; } # file minutes-ago

echo 1 > "$T/rc"; run
expect "first miss starts a watch, no restart" "$(restarts)" 0
[ -f "$STATE_DIR/listed-missing-since-raspberrypi" ] && expect "watch file written" yes yes || expect "watch file written" no yes

age listed-missing-since-raspberrypi 16; run
expect "miss past grace restarts" "$(restarts)" 1
expect "restart logged" "$(wc -l < "$STATE_DIR/listed-restarts-raspberrypi.log")" 1

run
expect "cooldown blocks a second restart" "$(restarts)" 1

age listed-last-restart-raspberrypi 61; run
expect "after cooldown it restarts again" "$(restarts)" 2

echo 2 > "$T/rc"; run
[ -f "$STATE_DIR/listed-missing-since-raspberrypi" ] && expect "can't-tell keeps the watch" yes yes || expect "can't-tell keeps the watch" no yes

echo 0 > "$T/rc"; run
[ -f "$STATE_DIR/listed-missing-since-raspberrypi" ] && expect "recovery clears the watch" no yes || expect "recovery clears the watch" yes yes

# --- internet-outage rule (fresh state) ---
rm -rf "$STATE_DIR" "$T/restarted"
echo 1 > "$T/rc"; echo 1 > "$T/net_rc"; run
expect "no internet: nothing restarted" "$(restarts)" 0
[ -f "$STATE_DIR/listed-missing-since-raspberrypi" ] && expect "no internet: no watch started" no yes || expect "no internet: no watch started" yes yes
[ -f "$STATE_DIR/internet-down-at" ] && expect "outage recorded" yes yes || expect "outage recorded" no yes

age internet-down-at 1; echo 0 > "$T/net_rc"; run
[ -f "$STATE_DIR/internet-up-at" ] && expect "internet back recorded" yes yes || expect "internet back recorded" no yes
expect "missing right after the outage restarts at once" "$(restarts)" 1

run
expect "cooldown still holds after an outage restart" "$(restarts)" 1

rm -rf "$STATE_DIR" "$T/restarted"; mkdir -p "$STATE_DIR"
age internet-down-at 80; age internet-up-at 70; run
expect "outage long ago: first miss only starts a watch" "$(restarts)" 0

expect "no escalation so far" "$(triaged)" 0

# --- triage escalation (fresh state) ---
rm -rf "$STATE_DIR" "$T/restarted"; mkdir -p "$STATE_DIR"
echo 1 > "$T/rc"; age listed-missing-since-raspberrypi 90; age listed-last-restart-raspberrypi 61; run
expect "still missing since before the last restart: restarts" "$(restarts)" 1
expect "still missing since before the last restart: escalates" "$(tail -1 "$T/triaged")" "spotify-still-missing-raspberrypi"
rm -rf "$STATE_DIR" "$T/triaged" "$T/restarted"; mkdir -p "$STATE_DIR"
age listed-missing-since-xero 90; age listed-last-restart-xero 61; echo 1 > "$T/login_rc"; HOSTS=xero run
expect "xero logged out: no escalation, still restarts" "$(triaged)/$(restarts)" 0/1
age listed-last-restart-xero 61; echo 0 > "$T/login_rc"; HOSTS=xero run
expect "xero logged in but missing: escalates" "$(tail -1 "$T/triaged" 2>/dev/null)" "spotify-still-missing-xero"
rm -rf "$STATE_DIR" "$T/triaged"; mkdir -p "$STATE_DIR"
printf '#!/bin/sh\nexit 1\n' > "$T/restart"; age listed-missing-since-raspberrypi 16; run
expect "failed restart escalates" "$(tail -1 "$T/triaged" 2>/dev/null)" "spotify-restart-failed-raspberrypi"

# --- never cut a song (2026-12-18, fresh state) ---
printf '#!/bin/sh\necho "$1" >> %s/restarted\n' "$T" > "$T/restart"
D="$STATE_DIR/listed-deferred-since-raspberrypi"
has() { [ -f "$1" ] && echo yes || echo no; }
rm -rf "$STATE_DIR" "$T/triaged" "$T/restarted"; mkdir -p "$STATE_DIR"
echo 0 > "$T/playing_rc"; age listed-missing-since-raspberrypi 90; age listed-last-restart-raspberrypi 61; run
expect "missing but playing: waits, no escalation" "$(restarts)/$(triaged)/$(has "$D")" 0/0/yes
age listed-deferred-since-raspberrypi 59; run
expect "still playing after 59m: still waits" "$(restarts)" 0
age listed-deferred-since-raspberrypi 61; run
expect "still playing after 61m: restarts anyway, wait cleared" "$(restarts)/$(has "$D")" 1/no
rm -f "$STATE_DIR"/listed-last-restart-*; age listed-deferred-since-raspberrypi 10; echo 1 > "$T/playing_rc"; run
expect "music stopped: restarts, wait cleared" "$(restarts)/$(has "$D")" 2/no
age listed-deferred-since-raspberrypi 10; echo 0 > "$T/rc"; run
expect "listed again: wait cleared" "$(has "$D")" no
rm -rf "$STATE_DIR" "$T/restarted"; mkdir -p "$STATE_DIR"
echo 1 > "$T/rc"; echo 0 > "$T/playing_rc"; age internet-up-at 5; run
expect "right after an outage: still waits for the music" "$(restarts)" 0

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
