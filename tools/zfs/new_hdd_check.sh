#!/usr/bin/env bash
# Acceptance checks for a new USB hard disk, before any data goes on it:
#   SMART health + short test -> f3probe (real capacity) -> SMART long test.
#
#   sudo tools/zfs/new_hdd_check.sh /dev/sdX     start (long test goes on in the background)
#   tail tools/zfs/results/new-hdd-*.txt         progress and verdict, no sudo
#
# Does not format the disk. f3probe writes test blocks and puts the old contents
# back, but only run this on a disk with nothing on it you need.
set -uo pipefail

UNIT=new-hdd-longtest
HERE=$(dirname "$(readlink -f "$0")")
smart() { smartctl -d sat -q noserial "$@"; }
say() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }
die() { if [ -n "${LOG:-}" ]; then say "FAIL: $*"; else echo "FAIL: $*" >&2; fi; exit 1; }

temp() { smart -A "$DEV" | awk '$1==194{print $10; exit}'; }

# Attributes that must be zero on a new disk. Missing output is a failure too.
check_attrs() {
  local out bad
  out=$(smart -H -A "$DEV")
  echo "$out" >>"$LOG"
  grep -q 'PASSED' <<<"$out" || die "SMART overall health is not PASSED"
  grep -q 'Reallocated_Sector_Ct' <<<"$out" || die "could not read SMART attributes"
  bad=$(awk '($1==5||$1==197||$1==198) && $10+0>0 {print $2"="$10}' <<<"$out")
  [ -z "$bad" ] || die "bad sectors: $bad"
  say "SMART PASSED, 0 reallocated/pending/uncorrectable, $(awk '$1==9{print $10}' <<<"$out") power-on hours, $(temp)C"
}

# Wait for the running self-test. A failed read (USB hiccup) is retried, never
# taken as "finished".
wait_test() { # interval-seconds
  local out misses=0
  while :; do
    sleep "$1"
    out=$(smart -c "$DEV")
    if ! grep -q 'Self-test execution status' <<<"$out"; then
      misses=$((misses + 1)); [ "$misses" -lt 5 ] || die "disk stopped answering"
      continue
    fi
    misses=0
    grep -q 'in progress' <<<"$out" || return 0
    say "self-test running, $(grep -oE '[0-9]+% of test' <<<"$out") remaining, $(temp)C"
  done
}

verdict() { # Short|Extended
  local line
  line=$(smart -l selftest "$DEV" | grep -m1 '^# *1 ')
  say "$line"
  grep -q "$1.*Completed without error" <<<"$line" || die "$1 self-test did not complete cleanly"
}

[ "$(id -u)" = 0 ] || die "run with sudo"

if [ "${1:-}" = --watch ]; then
  DEV=$2 LOG=$3
  wait_test 600
  verdict Extended
  check_attrs
  say "ALL CHECKS PASSED"
  exit 0
fi

# by-id path, because a USB reset can change the sdX letter
REAL=$(readlink -f "${1:?usage: sudo $0 /dev/sdX}")
[ "$(lsblk -dno TYPE,TRAN "$REAL" | xargs)" = "disk usb" ] || die "$REAL is not a whole USB disk"
[ -z "$(lsblk -no MOUNTPOINTS "$REAL" | tr -d '[:space:]')" ] || die "$REAL is mounted"
lsblk -no FSTYPE "$REAL" | grep -q zfs_member && die "$REAL already holds a ZFS pool"
systemctl is-active -q $UNIT && die "a long test is already running"
DEV=
for l in /dev/disk/by-id/usb-*; do [ "$(readlink -f "$l")" = "$REAL" ] && DEV=$l; done
[ -n "$DEV" ] || die "no by-id link for $REAL"

command -v f3probe >/dev/null && command -v sdparm >/dev/null ||
  apt-get install -y --no-install-recommends f3 sdparm || die "could not install f3/sdparm"

mkdir -p "$HERE/results"
LOG=$HERE/results/new-hdd-$(date +%F-%H%M).txt
: >"$LOG"
chown -R "${SUDO_USER:-root}:" "$HERE/results"

say "disk: $(lsblk -dno MODEL,SIZE "$REAL")"
smart -i -c "$DEV" >>"$LOG"
check_attrs

say "1/3 short self-test (~2 min)"
smart -t short "$DEV" >>"$LOG" || die "could not start the short test"
wait_test 30
verdict Short

say "2/3 f3probe: is the capacity real?"
out=$(f3probe --time-ops "$(readlink -f "$DEV")" 2>&1 | tr '\r\b' '\n\n')
echo "$out" | tee -a "$LOG"
grep -q 'the real thing' <<<"$out" || die "f3probe did not confirm the capacity"
udevadm settle
for _ in $(seq 30); do [ -b "$DEV" ] && break; sleep 1; done

say "3/3 long self-test (many hours), watched in the background"
smart -t long "$DEV" | tee -a "$LOG" | grep -iE 'wait|complete after'
systemd-run --quiet --collect --unit=$UNIT "$(readlink -f "$0")" --watch "$DEV" "$LOG" ||
  die "long test started, but the background watcher did not"
say "watching; leave the disk plugged in. Log: $LOG"
