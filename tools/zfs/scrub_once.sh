#!/usr/bin/env bash
# One scrub of datapool at a chosen time, then clear the old error counts if,
# and only if, it comes out clean. The result goes to ntfy either way.
#   sudo tools/zfs/scrub_once.sh schedule 02:00   # the next 02:00
#   sudo tools/zfs/scrub_once.sh cancel
#   sudo tools/zfs/scrub_once.sh run              # now, in this terminal
# Scheduling makes a one-off systemd timer, `scrub-once`; a reboot before then
# drops it. Log: journalctl -u scrub-once
# Clean = the scrub finished with 0 errors and repaired nothing, ZFS knows of
# no data errors, and the read/write/checksum counts did not rise meanwhile.
set -uo pipefail
POOL="${POOL:-datapool}"
REPO="${REPO:-$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)}"

notify() { # title body priority tag
  echo "$1 - $2"
  NTFY_HEALTH_TOKEN=$(grep -m1 '^NTFY_HEALTH_TOKEN=' "$REPO/.env.ntfy" | cut -d= -f2- | tr -d '"')
  source "$REPO/tools/notify/push_ntfy.sh"
  push_ntfy "$1" "$2" "$3" "$4"
}
# read/write/checksum counts of every vdev, as one comparable string
counts() { zpool status -p "$POOL" | awk '/^config:/{c=1} /^errors:/{c=0} c && NF>=5 && $1!="NAME" {printf "%s=%s/%s/%s ", $1, $3, $4, $5}'; }

run() {
  local before after status scan
  before=$(counts)
  if ! zpool scrub -w "$POOL"; then
    notify "Disk check did not run" "zpool scrub $POOL failed. Counts not cleared. journalctl -u scrub-once" 4 warning
    return 1
  fi
  after=$(counts); status=$(zpool status "$POOL"); scan=$(grep 'scan:' <<<"$status" | sed 's/^ *scan: //')
  if grep -q 'scrub repaired 0B in .* with 0 errors' <<<"$scan" &&
    grep -q '^errors: No known data errors' <<<"$status" &&
    grep -q '^ *state: ONLINE' <<<"$status" && [ -n "$before" ] && [ "$before" = "$after" ]; then
    if zpool clear "$POOL"; then
      notify "Disk check clean, alert cleared" "$scan. Old counts cleared: $before" 2 white_check_mark
    else
      notify "Disk check clean, but clearing failed" "$scan. Run: sudo zpool clear $POOL" 3 warning
    fi
  else
    notify "Disk check found a problem" "$scan. Nothing cleared. Counts before: $before after: $after. Run: zpool status -v $POOL" 4 warning
    return 1
  fi
}

case "${1:-}" in
  run) [ -n "${SCRUB_TEST:-}" ] || [ "$(id -u)" -eq 0 ] || { echo "needs sudo"; exit 1; }; run ;;
  schedule)
    [ "$(id -u)" -eq 0 ] || { echo "needs sudo"; exit 1; }
    [[ "${2:-}" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || { echo "usage: $0 schedule HH:MM"; exit 2; }
    at=$(date -d "$2" +%s); [ "$at" -gt "$(date +%s)" ] || at=$(date -d "tomorrow $2" +%s)
    systemctl stop scrub-once.timer 2>/dev/null
    # root runs its own copy, so a later edit in the repo cannot change it
    # (through bash: /run is mounted noexec)
    install -m 700 -o root -g root "$(readlink -f "$0")" /run/scrub-once.sh
    systemd-run --quiet --collect --unit scrub-once --on-calendar="$(date -d "@$at" '+%F %T')" \
      --timer-property=AccuracySec=1s --setenv=REPO="$REPO" /bin/bash /run/scrub-once.sh run &&
      echo "Scheduled for $(date -d "@$at" '+%a %F %H:%M'). Cancel: sudo $0 cancel"
    ;;
  cancel) [ "$(id -u)" -eq 0 ] || { echo "needs sudo"; exit 1; }; systemctl stop scrub-once.timer && echo "Cancelled." ;;
  *) sed -n '2,11p' "$0"; exit 2 ;;
esac
