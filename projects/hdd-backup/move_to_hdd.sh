#!/usr/bin/env bash
# Moves files you rarely open to the backup HDD (dataset backup/archive).
#
#   sudo projects/hdd-backup/move_to_hdd.sh <file>...
#
# Copies, disconnects and reconnects the HDD so the read-back comes from the disk
# and not from memory, compares checksums, and only then deletes the originals.
# The moved files then exist ONLY on the HDD: nothing backs the HDD up.
source "$(dirname "$(readlink -f "$0")")/hdd_backup.sh"   # open_pool, close_pool, alert, the lock

DS=$POOL/archive
TO=${ARCHIVE_TO:-/mnt/hdd-archive}

fail() { log "FAIL: $*; originals kept"; exit 1; }
mount_archive() {
  zfs list "$DS" >/dev/null 2>&1 || zfs create -o canmount=noauto -o mountpoint="$TO" "$DS" || return 1
  zfs mount "$DS" && mountpoint -q "$TO"   # else the copy would fill the boot disk
}

move_files() {
  local f name sum sums=() files=()
  MODE=archive NOW=$(date +%s)
  mkdir -p "$STATE"
  for f; do [ -f "$f" ] && [ ! -L "$f" ] || fail "not a regular file: $f"; files+=("$(readlink -f "$f")"); done
  exec 9>"$LOCK"
  flock -w 7200 9 || fail "the backup never finished"
  open_pool || exit 1
  mount_archive || fail "could not mount $DS"
  for f in "${files[@]}"; do
    name=$(basename "$f")
    [ ! -e "$TO/$name" ] || fail "$name is already on the HDD"
  done
  for f in "${files[@]}"; do
    name=$(basename "$f")
    log "copying $name"
    sum=$(pv -q -L "$RATE" <"$f" | tee "$TO/$name.part" | sha256sum) || fail "copy of $name"
    sums+=("${sum%% *}")
    # -n: two files of the same name in one call must not overwrite each other
    mv -n "$TO/$name.part" "$TO/$name" && [ ! -e "$TO/$name.part" ] || fail "rename of $name"
  done
  close_pool || exit 1
  open_pool || exit 1
  mount_archive || fail "could not mount $DS"
  local i
  for i in "${!files[@]}"; do
    name=$(basename "${files[$i]}")
    [ "$(sha256sum <"$TO/$name" | cut -d' ' -f1)" = "${sums[$i]}" ] || fail "$name reads back differently"
    [ "$(sha256sum <"${files[$i]}" | cut -d' ' -f1)" = "${sums[$i]}" ] || fail "$name changed during the move"
  done
  close_pool || exit 1
  for f in "${files[@]}"; do rm -- "$f" && log "moved $f"; done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  [ $# -gt 0 ] || { sed -n '2,8p' "$0"; exit 2; }
  [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
  move_files "$@"
fi
