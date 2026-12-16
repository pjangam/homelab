#!/usr/bin/env bash
# Runs hdd_backup.sh against fake zfs/zpool commands; no root, no disk touched.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/fs" "$T/prom"; export T PATH="$T/bin:$PATH"
export HDD_BACKUP_RETRY=0 HDD_BACKUP_STATE=$T/state HDD_BACKUP_LOCK=$T/lock HDD_BACKUP_PROM_DIR=$T/prom
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=1; fi; }

# A dataset is a file of "name<TAB>epoch" lines; $T/written/<ds> holds its "written".
cat >"$T/bin/zfs" <<'Z'
#!/usr/bin/env bash
f() { echo "$T/fs/${1//\//_}"; }
echo "zfs $*" >>"$T/calls"
case $1 in
  list) if [[ $* == *used,avail* ]]; then printf "%s\t100\n" "$(cat "$T/used" 2>/dev/null || echo 10)"; exit 0; fi
        d=${*: -1}; [ -f "$(f "$d")" ] || exit 1; [[ $* == *snapshot* ]] && sed "s|^|$d@|" "$(f "$d")"; exit 0 ;;
  get) cat "$T/written_$(basename "${*: -1}")" 2>/dev/null || echo 0 ;;
  snapshot) shift; for s; do printf '%s\t%s\n' "${s#*@}" "$(date +%s)" >>"$(f "${s%@*}")"; done ;;
  send) l=${*: -1}; if [[ $* == *-I* ]]; then sed "0,/^${4#@}\t/d" "$(f "${l%@*}")"; else tail -1 "$(f "${l%@*}")"; fi ;;
  receive) [ ! -e "$T/break" ] || { cat >/dev/null; exit 1; }; cat >>"$(f "${*: -1}")" ;;
  destroy) sed -i "/^${2#*@}\t/d" "$(f "${2%@*}")" ;;
esac
Z
cat >"$T/bin/zpool" <<'Z'
#!/usr/bin/env bash
echo "zpool $*" >>"$T/calls"
case $1 in
  list) [ -e "$T/imported" ] || exit 1; [[ $* != *-vHP* ]] || printf '\t/dev/fake1\t1\n' ;;
  import) if [ -s "$T/slow" ]; then sed -i 1d "$T/slow"; exit 1; fi
          [ ! -e "$T/unplugged" ] && touch "$T/imported" ;;
  get) printf 'fake1\tread_errors\t0\t-\nfake1\twrite_errors\t0\t-\nfake1\tchecksum_errors\t2\t-\n' ;;
  export) rm -f "$T/imported" ;;
  scrub) if [ "$2" = -s ]; then touch "$T/stopped"; elif [ -e "$T/hot" ]; then sleep 1; fi ;;
  status) echo "pool 'backup' is healthy"
          if [ -e "$T/stopped" ]; then echo "  scan: scrub canceled"; else echo "  scan: scrub repaired 0B"; fi ;;
esac
Z
printf '#!/bin/sh\ncat\n' >"$T/bin/pv"
printf '#!/bin/sh\n:\n' >"$T/bin/sdparm"
cp "$T/bin/sdparm" "$T/bin/curl"          # no real alerts from the test
printf '#!/bin/sh\necho /dev/fake\n' >"$T/bin/lsblk"
cat >"$T/bin/smartctl" <<'Z'
#!/bin/sh
echo "  5 Reallocated_Sector_Ct 0x0033 200 200 140 Pre-fail Always - 0"
echo "194 Temperature_Celsius 0x0022 112 111 000 Old_age Always - $(cat "$T/hot" 2>/dev/null || echo 40)"
echo "197 Current_Pending_Sector 0x0032 200 200 000 Old_age Always - $(cat "$T/pending" 2>/dev/null || echo 0)"
Z
chmod +x "$T"/bin/*
run() { "$HERE/hdd_backup.sh" "$@" >"$T/out" 2>&1; }
for d in albums documents phone-uploads immich-upload immich-db; do : >"$T/fs/datapool_$d"; done

run; ok "first run succeeds" "[ $? = 0 ]"
ok "all five datasets copied" '[ "$(cat "$T"/fs/backup_* | wc -l)" = 5 ]'
ok "disk temperature exported" 'grep -q "^homelab_hdd_temp_celsius{.*} 40$" "$T/prom/hdd_smart.prom"'
ok "ZFS error counts exported" 'grep -qx "homelab_hdd_zfs_errors{type=\"checksum\"} 2" "$T/prom/hdd_errors.prom"'
ok "pool exported afterwards" '[ ! -e "$T/imported" ]'
: >"$T/calls"; run
ok "nothing changed: disk left alone" '! grep -q "zpool import" "$T/calls"'
sleep 1; echo 5 >"$T/written_albums"; echo 5 >"$T/written_immich-db"; run
ok "only the changed dataset is sent" '[ "$(wc -l <"$T/fs/backup_albums")" = 2 ] && [ "$(wc -l <"$T/fs/backup_documents")" = 1 ]'
ok "immich-db waits its 6 hours" '[ "$(wc -l <"$T/fs/backup_immich-db")" = 1 ]'
sleep 1; touch "$T/unplugged"; run; ok "unplugged disk fails the run" "[ $? != 0 ]"
ok "and alerts" '[ -e "$T/state/alerted-backup" ]'
sleep 1; rm "$T/unplugged"; touch "$T/break"; run; ok "failed receive fails the run" "[ $? != 0 ]"
ok "pool exported after a failure" '[ ! -e "$T/imported" ]'
rm "$T/break"; echo 0 >"$T/written_albums"; run; ok "next run recovers" "[ $? = 0 ]"
ok "and catches up on every snapshot" 'cmp -s "$T/fs/datapool_albums" "$T/fs/backup_albums"'
touch "$T/imported"; echo 5 >"$T/written_albums"; sleep 1; run
ok "leaves a hand-imported pool alone" "[ $? != 0 ] && [ -e '$T/imported' ]"
rm "$T/imported"; run scrub; ok "scrub succeeds" "[ $? = 0 ]"
ok "and records what it verified" 'cmp -s "$T/state/scrubbed" "$T/state/immich-upload.sent"'
ok "no disk alert while healthy" '[ ! -e "$T/state/alerted-disk" ]'
ok "success times exported" 'grep -q "} [0-9]" "$T/prom/hdd_backup.prom" && grep -q "} [0-9]" "$T/prom/hdd_scrub.prom"'
echo 3 >"$T/pending"; run scrub; ok "pending sectors alert" '[ -e "$T/state/alerted-disk" ] && grep -q "3 pending" "$T/out"'
rm "$T/pending" "$T/state/alerted-disk"; echo 900 >"$T/used"; run scrub; ok "nearly full alerts" 'grep -q "90% full" "$T/out"'
rm "$T/used" "$T/prom/hdd_scrub.prom"; ok "no temperature alert at 40C" '[ ! -e "$T/state/alerted-temp" ]'
echo 56 >"$T/hot"; run scrub; ok "56C alerts, scrub goes on" "[ $? = 0 ] && grep -q 'HDD is at 56C' '$T/out' && [ ! -e '$T/stopped' ]"
rm "$T/prom/hdd_scrub.prom"; echo 61 >"$T/hot"; run scrub; ok "61C stops the scrub, not counted as clean" "[ $? != 0 ] && [ -e '$T/stopped' ] && [ ! -e '$T/prom/hdd_scrub.prom' ]"
rm "$T/hot" "$T/stopped" "$T/state/alerted-scrub"
printf 'x\nx\n' >"$T/slow"; run scrub; ok "a disk that needs three tries still works" "[ $? = 0 ]"
run crashed hdd-backup-scrub; ok "a crash alerts" '[ -e "$T/state/alerted-scrub" ]'

# move_to_hdd.sh, with a plain folder as the mounted HDD
printf '#!/bin/sh\n:\n' >"$T/bin/mountpoint"; chmod +x "$T/bin/mountpoint"
mkdir "$T/hdd"; export ARCHIVE_TO=$T/hdd
move() { (source "$HERE/move_to_hdd.sh"; move_files "$@") >"$T/out" 2>&1; }
echo data >"$T/a b.zip"; move "$T/a b.zip"
ok "move_to_hdd moves a file" "[ $? = 0 ] && [ ! -e '$T/a b.zip' ] && [ \"\$(cat '$T/hdd/a b.zip')\" = data ] && [ ! -e '$T/imported' ]"
echo other >"$T/a b.zip"; move "$T/a b.zip"
ok "never overwrites, keeps the original" "[ $? != 0 ] && [ -e '$T/a b.zip' ] && [ \"\$(cat '$T/hdd/a b.zip')\" = data ] && [ ! -e '$T/imported' ]"
printf '#!/bin/sh\nhead -c 2\n' >"$T/bin/pv"; echo data >"$T/c.zip"; move "$T/c.zip"
ok "a short copy keeps the original" "[ $? != 0 ] && [ -e '$T/c.zip' ]"

source "$HERE/hdd_backup.sh"
now=$(date -d '2027-06-15 12:00' +%s)
for ((h = 24 * 800; h >= 0; h -= 6)); do printf 's%s\t%s\n' "$h" $((now - h * 3600)); done >"$T/all"
prune_hdd "$now" <"$T/all" >"$T/gone"
left=$(($(wc -l <"$T/all") - $(wc -l <"$T/gone")))
ok "prune keeps ~28 recent + ~83 daily + ~21 monthly (got $left)" "[ $left -ge 125 ] && [ $left -le 140 ]"
ok "prune never drops the newest" '! grep -qx s0 "$T/gone"'
exit $fails
