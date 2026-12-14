#!/usr/bin/env bash
# Moves Bhakti's Google Takeout zips from the SSD to the backup HDD, so the SSD
# has room for her import (next-steps.md stage 4).
#
#   sudo projects/hdd-backup/move_takeout.sh copy     # copy + read back, ~1.5 h in the background
#   tail -f takeout-move.log                          # must end in VERIFIED
#   sudo projects/hdd-backup/move_takeout.sh delete   # delete the SSD copy, asks first
#
# The SSD is read once, at 100 MB/s, with checksums taken on the way. Then the HDD
# is disconnected and reconnected, so the read-back comes from the disk and not
# from memory. Interrupted? Run copy again: finished files are skipped.
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
source "$HERE/hdd_backup.sh"     # open_pool, close_pool, alert, temperature sampling, the lock

FROM=${TAKEOUT_FROM:-/datapool/google-takeout/bhakti}
DS=$POOL/takeout-bhakti
TO=${TAKEOUT_TO:-/mnt/hdd-takeout}
SUMS=$STATE/takeout-bhakti.sha256      # written while copying
VERIFIED=$STATE/takeout-bhakti.verified # "<bytes> <name>" of what was read back correctly
UNIT=takeout-move

fail() { alert "Takeout move: $*"; exit 1; }
list_files() { (cd "$1" && find . -type f -printf '%s %P\n' | LC_ALL=C sort -k2); }

mount_takeout() {
  zfs list "$DS" >/dev/null 2>&1 || zfs create -o canmount=noauto -o mountpoint="$TO" -o compression=off "$DS" || return 1
  zfs mount "$DS" || return 1
  mountpoint -q "$TO"   # else the copy would fill the boot disk
}

wait_cool() {
  local t
  while t=$(sed -n 's/^homelab_hdd_temp_celsius.* //p' "$PROM_DIR/hdd_smart.prom" 2>/dev/null); [ "${t:-0}" -ge 52 ]; do
    log "HDD at ${t}C, waiting for it to cool"; sleep 120
  done
}

copy_files() {
  local size name sum
  touch "$SUMS"
  while read -r size name; do
    if [ "$(stat -c %s "$TO/$name" 2>/dev/null)" = "$size" ] && grep -qF "  $name" "$SUMS"; then continue; fi
    wait_cool
    log "copying $name ($((size >> 20)) MB)"
    mkdir -p "$(dirname "$TO/$name")"
    sum=$(pv -q -L "$RATE" "$FROM/$name" | tee "$TO/$name.part" | sha256sum) || return 1
    [ "$(stat -c %s "$TO/$name.part")" = "$size" ] || return 1
    mv "$TO/$name.part" "$TO/$name" || return 1
    { grep -vF "  $name" "$SUMS"; echo "${sum%% *}  $name"; } >"$SUMS.new"; mv "$SUMS.new" "$SUMS"
  done < <(list_files "$FROM")
}

verify_files() {
  local sum name
  while read -r sum name; do
    wait_cool
    [ "$(sha256sum <"$TO/$name" | cut -d' ' -f1)" = "$sum" ] || { log "MISMATCH $name"; return 1; }
    log "ok $name"
  done <"$SUMS"
  diff <(list_files "$FROM") <(list_files "$TO") || return 1
  list_files "$TO" >"$VERIFIED"
}

run_copy() {
  MODE=takeout NOW=$(date +%s)
  exec 9>"$LOCK"
  flock -w 7200 9 || fail "the backup never finished"
  rm -f "$VERIFIED"
  open_pool || exit 1
  mount_takeout || fail "could not mount $DS"
  copy_files || fail "copy failed; run copy again to continue"
  close_pool || exit 1
  log "all copied; reading everything back from the disk"
  open_pool || exit 1
  mount_takeout || fail "could not mount $DS"
  verify_files || fail "read-back differs; keep the SSD copy"
  close_pool || exit 1
  log "VERIFIED $(wc -l <"$VERIFIED") files. The SSD copy can go: sudo $HERE/move_takeout.sh delete"
}

run_delete() {
  local a
  [ -s "$VERIFIED" ] || { echo "not verified yet; run copy first" >&2; exit 1; }
  diff <(list_files "$FROM") "$VERIFIED" || { echo "the SSD folder changed since the check; run copy again" >&2; exit 1; }
  du -sh "$FROM"
  echo "All $(wc -l <"$VERIFIED") files are on the HDD and were read back correctly."
  read -rp "Delete them from the SSD? Type DELETE: " a
  [ "$a" = DELETE ] || { echo "stopped, nothing deleted"; exit 1; }
  while read -r _ a; do rm -f -- "$FROM/$a"; done <"$VERIFIED"
  find "$FROM" -mindepth 1 -type d -empty -delete
  zfs list -o name,used,avail "$SRC"
}

takeout_main() {
  [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
  case "${1:-}" in
    copy)
      if systemctl is-active -q $UNIT; then echo "already running: tail -f $REPO/$UNIT.log"; exit 1; fi
      touch "$REPO/$UNIT.log"; chown "${SUDO_USER:-root}:" "$REPO/$UNIT.log"
      systemctl reset-failed $UNIT 2>/dev/null
      systemd-run --quiet --unit=$UNIT -p Nice=10 -p "StandardOutput=append:$REPO/$UNIT.log" -p StandardError=inherit \
        "$HERE/move_takeout.sh" run &&
        echo "Started in the background: tail -f $REPO/$UNIT.log" ;;
    run) run_copy ;;
    delete) run_delete ;;
    *) sed -n '2,12p' "$0"; exit 2 ;;
  esac
}
if [ "${BASH_SOURCE[0]}" = "$0" ]; then takeout_main "$@"; fi
