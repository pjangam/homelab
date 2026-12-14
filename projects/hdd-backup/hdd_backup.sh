#!/usr/bin/env bash
# Backs datapool up to the encrypted USB HDD pool "backup" (README.md).
#   hdd_backup.sh          snapshot what changed, send it, prune, spin down
#   hdd_backup.sh scrub    read back and verify everything on the HDD
# Runs as root from hdd-backup.timer / hdd-backup-scrub.timer.
set -uo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)
SRC=datapool
POOL=backup
STATE=${HDD_BACKUP_STATE:-/var/lib/hdd-backup}   # <dataset>.sent = last snapshot on the HDD
LOCK=${HDD_BACKUP_LOCK:-/run/hdd-backup.lock}
BYID=${HDD_BACKUP_BYID:-/dev/disk/by-id}
DATASETS=(albums documents phone-uploads immich-upload immich-db)  # encoded-video: regenerable
PROM=${HDD_BACKUP_PROM:-$REPO/services/node-exporter/textfile/hdd_temp.prom}
DB_EVERY=$((6 * 3600 - 600))    # immich-db always changes; every 6 hours is enough
RATE=100m                       # bytes/s: a full-speed read overheats the Kingston
SSD_KEEP_DAYS=3                 # snapshots on the SSD only bridge runs; history is on the HDD

log() { echo "[$(date '+%F %T')] $*"; }

alert() { # once a day while broken, not every hour
  log "FAIL: $*"
  local stamp=$STATE/alerted-$MODE
  [ -z "$(find "$stamp" -mmin -1400 2>/dev/null)" ] || return 0
  touch "$stamp"
  # shellcheck disable=SC1091
  if [ -f "$REPO/.env.ntfy" ]; then source "$REPO/.env.ntfy"; fi
  source "$REPO/tools/notify/push_ntfy.sh"
  push_ntfy "xero: HDD backup failed" "$*. Log: hdd-backup.log"
}

snaps() { zfs list -H -p -t snapshot -d 1 -s creation -o name,creation "$1" 2>/dev/null | grep '@bk-' | sed 's/^[^@]*@//'; }

# stdin: "name<TAB>epoch", oldest first. stdout: names to destroy.
# Keep all for 7 days, the last of each day for 90, the last of each month for
# 2 years. The newest is always kept: the next incremental needs it.
prune_hdd() {
  tac | awk -F'\t' -v now="$1" '{
    age=(now-$2)/86400; day=strftime("%Y%m%d",$2); mon=strftime("%Y%m",$2)
    keep = NR==1 || age<7 || (age<90 && !(day in d)) || (age<730 && !(mon in m))
    d[day]=1; m[mon]=1
    if (!keep) print $1 }'
}

# The USB bridge hides the disk from node-exporter's sensors, so the job reads
# SMART while the disk is awake anyway. The timestamp lets Grafana drop old samples.
sample_temp() {
  local t
  t=$(smartctl -d sat -A "$DISK" | awk '$1==194 {print $10; exit}')
  [[ $t =~ ^[0-9]+$ ]] || return 0
  printf '%s\n' '# TYPE homelab_hdd_temp_celsius gauge' "homelab_hdd_temp_celsius{disk=\"backup-hdd\"} $t" \
    '# TYPE homelab_hdd_temp_timestamp_seconds gauge' \
    "homelab_hdd_temp_timestamp_seconds{disk=\"backup-hdd\"} $(date +%s)" >"$PROM.tmp" && mv "$PROM.tmp" "$PROM"
}

open_pool() {
  if zpool list "$POOL" >/dev/null 2>&1; then
    alert "pool $POOL is already imported (by hand?); export it: sudo zpool export $POOL"; return 1
  fi
  if ! zpool import -N -o cachefile=none -d "$BYID" "$POOL"; then
    alert "could not import the HDD pool; is the disk plugged in?"; return 1
  fi
  trap close_pool EXIT
  DISK=$(zpool list -vHP "$POOL" | grep -o '/dev/[^[:space:]]*' | head -1)
  DISK=$(lsblk -nrpo PKNAME "$DISK" 2>/dev/null | head -1)
  SAMPLER=
  if [ -n "$DISK" ]; then
    (exec 9>&-; while sample_temp; do sleep 30; done) &
    SAMPLER=$!
  fi
  zfs load-key "$POOL" || { alert "could not unlock the HDD pool"; return 1; }
}

close_pool() {
  trap - EXIT
  if [ -n "$SAMPLER" ]; then kill "$SAMPLER"; wait "$SAMPLER" 2>/dev/null; sample_temp; fi
  zpool export "$POOL" || { alert "could not export the HDD pool"; return 1; }
  # Park the heads now, so a power cut finds the disk stopped.
  if [ -n "$DISK" ]; then sdparm --quiet --command=stop "$DISK" || log "could not spin down $DISK"; fi
}

pool_healthy() {
  local s
  s=$(zpool status -x "$POOL" 2>&1)
  grep -q "is healthy" <<<"$s" && return 0
  log "$s"; alert "HDD pool has errors (zpool status in the log)"; return 1
}

changed() { # dataset: anything new since its last backup snapshot?
  local last when written
  IFS=$'\t' read -r last when < <(snaps "$SRC/$1" | tail -1)
  [ -n "${last:-}" ] || return 0
  if [ "$1" = immich-db ] && [ $((NOW - when)) -lt "$DB_EVERY" ]; then return 1; fi
  written=$(zfs get -Hp -o value "written@$last" "$SRC/$1") || return 0
  [ "$written" != 0 ]
}

send_one() { # dataset
  local ds=$1 new base
  new=$(snaps "$SRC/$ds" | tail -1 | cut -f1)
  if zfs list "$POOL/$ds" >/dev/null 2>&1; then
    base=$(snaps "$POOL/$ds" | tail -1 | cut -f1)
    [ -n "$base" ] || { log "$ds: no backup snapshot on the HDD"; return 1; }
    if [ "$base" != "$new" ]; then
      log "$ds: $base -> $new"
      zfs send -c -I "@$base" "$SRC/$ds@$new" | pv -q -L "$RATE" | zfs receive -u "$POOL/$ds" || return 1
    fi
  else
    log "$ds: first full copy, $new"
    zfs send -c "$SRC/$ds@$new" | pv -q -L "$RATE" | zfs receive -u "$POOL/$ds" || return 1
  fi
  [ "$(snaps "$POOL/$ds" | tail -1 | cut -f1)" = "$new" ] || { log "$ds: $new did not arrive"; return 1; }
  echo "$new" >"$STATE/$ds.sent"

  local s
  snaps "$POOL/$ds" | prune_hdd "$NOW" | while read -r s; do zfs destroy "$POOL/$ds@$s"; done
  # On the SSD keep the one just sent (base of the next run), drop the old ones.
  snaps "$SRC/$ds" | awk -F'\t' -v cut=$((NOW - SSD_KEEP_DAYS * 86400)) -v new="$new" \
    '$2<cut && $1!=new {print $1}' | while read -r s; do zfs destroy "$SRC/$ds@$s"; done
}

backup() {
  local ds due=() todo=() failed=()
  for ds in "${DATASETS[@]}"; do changed "$ds" && due+=("$SRC/$ds@bk-$STAMP"); done
  if [ ${#due[@]} -gt 0 ]; then   # one command, so all are the same instant
    zfs snapshot "${due[@]}" || { alert "could not take snapshots"; return 1; }
  fi
  # Includes snapshots an earlier failed run could not send.
  for ds in "${DATASETS[@]}"; do
    [ "$(snaps "$SRC/$ds" | tail -1 | cut -f1)" = "$(cat "$STATE/$ds.sent" 2>/dev/null)" ] || todo+=("$ds")
  done
  if [ ${#todo[@]} = 0 ]; then log "nothing changed"; return 0; fi

  open_pool || return 1
  for ds in "${todo[@]}"; do send_one "$ds" || failed+=("$ds"); done
  pool_healthy || return 1
  if [ ${#failed[@]} -gt 0 ]; then alert "not backed up: ${failed[*]}"; return 1; fi
  close_pool || return 1
  rm -f "$STATE/alerted-backup"
  log "done: ${todo[*]}"
}

scrub() {
  open_pool || return 1
  log "scrub started"
  zpool scrub -w "$POOL" || { alert "scrub did not run"; return 1; }
  zpool status "$POOL" | grep -E 'scan:|errors:'
  pool_healthy || return 1
  close_pool || return 1
  # What was on the HDD when it was verified; rewrite_single_copy.sh finish reads it.
  cp "$STATE/immich-upload.sent" "$STATE/scrubbed"
  rm -f "$STATE/alerted-scrub"
  log "scrub clean"
}

main() {
  mkdir -p "$STATE"
  NOW=$(date +%s) STAMP=$(date +%Y%m%d-%H%M%S)
  MODE=${1:-backup}
  if [ "$MODE" = crashed ]; then  # from hdd-backup-alert@.service; quiet if already alerted
    if [ "${2:-}" = hdd-backup-scrub ]; then MODE=scrub; else MODE=backup; fi
    alert "$2 ended with: $(systemctl show -p Result --value "$2.service")"; return 0
  fi
  exec 9>"$LOCK"
  case "$MODE" in
    backup) flock -n 9 || { log "a backup or scrub is already running, skipped"; return 0; }; backup ;;
    scrub) flock -w 14400 9 || { alert "scrub: a backup run never finished"; return 1; }; scrub ;;
    *) echo "usage: $0 [backup|scrub]" >&2; return 2 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
