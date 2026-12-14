#!/usr/bin/env bash
# Tests move_takeout.sh's copy, read-back and delete on small files; no root, no disk.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/from" "$T/to" "$T/state" "$T/prom" "$T/from/sub"
export TAKEOUT_FROM=$T/from TAKEOUT_TO=$T/to HDD_BACKUP_STATE=$T/state HDD_BACKUP_PROM_DIR=$T/prom HDD_BACKUP_LOCK=$T/lock
source "$HERE/move_takeout.sh"
open_pool() { :; }; close_pool() { :; }; mount_takeout() { :; }; alert() { echo "ALERT $*"; }; zfs() { :; }
pv() { cat "${@: -1}"; }
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=1; fi; }
for i in 1 2 3; do head -c 3M /dev/urandom >"$T/from/takeout-2-00$i.zip"; done; echo r >"$T/from/sub/dry run.txt"

(run_delete <<<DELETE) >/dev/null 2>&1; ok "delete refused before a copy" "[ $? != 0 ] && [ -e '$T/from/takeout-2-001.zip' ]"
(run_copy) >"$T/out"; ok "copy and read-back" "[ $? = 0 ] && grep -q 'VERIFIED 4 files' '$T/out'"
ok "identical" 'diff -r "$T/from" "$T/to"'
(run_copy) >"$T/out"; ok "a second run copies nothing" '! grep -q "copying" "$T/out"'
printf X | dd of="$T/to/takeout-2-002.zip" bs=1 seek=999 conv=notrunc 2>/dev/null
(run_copy) >"$T/out"; ok "a bad read-back is caught" "[ $? != 0 ] && grep -q 'MISMATCH takeout-2-002.zip' '$T/out'"
(run_delete <<<DELETE) >/dev/null 2>&1; ok "and blocks delete" "[ $? != 0 ] && [ -e '$T/from/takeout-2-002.zip' ]"
rm "$T/to/takeout-2-002.zip"; (run_copy) >"$T/out"; ok "copy again repairs it" "[ $? = 0 ]"
echo new >"$T/from/new.zip"; (run_delete <<<DELETE) >/dev/null 2>&1; ok "delete refused if the SSD folder changed" "[ $? != 0 ] && [ -e '$T/from/takeout-2-001.zip' ]"
rm "$T/from/new.zip"; (run_delete <<<no) >/dev/null 2>&1; ok "delete needs DELETE" "[ -e '$T/from/takeout-2-001.zip' ]"
(run_delete <<<DELETE) >/dev/null 2>&1; ok "delete removes the SSD copy only" '[ -z "$(find "$T/from" -type f)" ] && [ "$(find "$T/to" -type f | wc -l)" = 4 ]'
exit $fails
