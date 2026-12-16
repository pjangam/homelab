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
PROM_DIR=${HDD_BACKUP_PROM_DIR:-$REPO/services/node-exporter/textfile}
DB_EVERY=$((6 * 3600 - 600))    # immich-db always changes; every 6 hours is enough
RATE=100m                       # bytes/s: a full-speed read overheats the Kingston
HOT_ALERT=55 HOT_STOP=60         # HDD, °C; scrub peaks are in the README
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

# Metrics for Grafana and healthcheck.sh, through node-exporter's textfile folder.
write_prom() { cat >"$PROM_DIR/$1.tmp" && chmod 644 "$PROM_DIR/$1.tmp" && mv "$PROM_DIR/$1.tmp" "$PROM_DIR/$1"; }

# The USB bridge hides the disk from node-exporter's sensors, so the job reads
# SMART while the disk is awake anyway. The timestamp lets Grafana drop old temperatures.
sample_smart() {
  local out
  out=$(smartctl -d sat -A "$DISK" | awk '
    BEGIN { split("5 reallocated 9 power_on_hours 192 unsafe_poweroffs 193 load_cycles 197 pending 198 uncorrectable 199 interface_crc_errors", a, " ")
            for (i=1; i in a; i+=2) name[a[i]]=a[i+1] }
    $1==194 && $10 ~ /^[0-9]+$/ { print "homelab_hdd_temp_celsius{disk=\"backup-hdd\"} " $10; ok=1 }
    ($1 in name) && $10 ~ /^[0-9]+$/ { print "homelab_hdd_smart_raw{disk=\"backup-hdd\",attr=\"" name[$1] "\"} " $10 }
    END { exit !ok }') || return 0
  printf '%s\nhomelab_hdd_temp_timestamp_seconds{disk="backup-hdd"} %s\n' "$out" "$(date +%s)" | write_prom hdd_smart.prom
}

# ZFS's error counts for this run; exporting the pool resets them.
export_errors() {
  local out
  out=$(zpool get -Hp read_errors,write_errors,checksum_errors "$POOL" all-vdevs 2>/dev/null | awk '
    $3 ~ /^[0-9]+$/ { sub(/_errors$/, "", $2); n[$2] += $3 }
    END { for (t in n) print "homelab_hdd_zfs_errors{type=\"" t "\"} " n[t] }')
  [ -z "$out" ] || echo "$out" | write_prom hdd_errors.prom
}

# Alert when hot; past HOT_STOP also cancel a scrub (the only long job, and
# harmless to repeat). A backup is left to finish: it is short.
check_temp() {
  local MODE=temp t
  t=$(sed -n 's/^homelab_hdd_temp_celsius.* //p' "$PROM_DIR/hdd_smart.prom" 2>/dev/null)
  [ "${t:-0}" -ge "$HOT_ALERT" ] || return 0
  alert "HDD is at ${t}C"
  if [ "$t" -ge "$HOT_STOP" ] && [ "$1" = scrub ]; then
    log "HDD at ${t}C, stopping the scrub"; zpool scrub -s "$POOL"
  fi
}

smart_value() { sed -n "s/.*attr=\"$1\"} //p" "$PROM_DIR/hdd_smart.prom" 2>/dev/null; }

# Early warnings while the backup itself still works. Own stamp, so a good run
# does not reset it and repeat the alert every hour.
check_disk() {
  local MODE=disk n old used avail pct
  for n in pending uncorrectable; do
    if [ "$(smart_value $n)" -gt 0 ] 2>/dev/null; then alert "HDD has $(smart_value $n) $n sectors: it may be failing"; fi
  done
  n=$(smart_value reallocated); old=$(cat "$STATE/reallocated" 2>/dev/null || echo 0)
  if [ "${n:-0}" -gt "$old" ]; then alert "HDD reallocated sectors went from $old to $n: it may be failing"; echo "$n" >"$STATE/reallocated"; fi
  read -r used avail < <(zfs list -Hp -o used,avail "$POOL" 2>/dev/null) || return 0
  [ "$((used + avail))" -gt 0 ] 2>/dev/null || return 0
  pct=$((100 * used / (used + avail)))
  printf 'homelab_hdd_used_bytes %s\nhomelab_hdd_avail_bytes %s\n' "$used" "$avail" | write_prom hdd_space.prom
  if [ "$pct" -ge 80 ]; then alert "HDD is ${pct}% full"; fi
}

succeeded() { # healthcheck.sh alerts when these get old, which covers a dead timer
  echo "homelab_hdd_last_success_timestamp_seconds{run=\"$1\"} $(date +%s)" | write_prom "hdd_$1.prom"
}

open_pool() {
  if zpool list "$POOL" >/dev/null 2>&1; then
    alert "pool $POOL is already imported (by hand?); export it: sudo zpool export $POOL"; return 1
  fi
  # Several tries: a disk just told to stop needs ~5 s to spin up, and its
  # partition links vanish for a moment after an export (2026-12-14).
  local try
  for try in 1 2 3 4 5 6; do
    udevadm settle 2>/dev/null
    zpool import -N -o cachefile=none -d "$BYID" "$POOL" && break
    [ "$try" = 6 ] || sleep "${HDD_BACKUP_RETRY:-10}"
  done
  if ! zpool list "$POOL" >/dev/null 2>&1; then
    alert "could not import the HDD pool; is the disk plugged in?"; return 1
  fi
  trap close_pool EXIT
  DISK=$(zpool list -vHP "$POOL" | grep -o '/dev/[^[:space:]]*' | head -1)
  DISK=$(lsblk -nrpo PKNAME "$DISK" 2>/dev/null | head -1)
  SAMPLER=
  if [ -n "$DISK" ]; then
    (exec 9>&-; while sample_smart; do check_temp "$MODE"; sleep 30; done) &
    SAMPLER=$!
  fi
  zfs load-key "$POOL" || { alert "could not unlock the HDD pool"; return 1; }
}

close_pool() {
  trap - EXIT
  if [ -n "$SAMPLER" ]; then kill "$SAMPLER"; wait "$SAMPLER" 2>/dev/null; sample_smart; fi
  check_disk
  export_errors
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
  if [ ${#todo[@]} = 0 ]; then succeeded backup; log "nothing changed"; return 0; fi

  open_pool || return 1
  for ds in "${todo[@]}"; do send_one "$ds" || failed+=("$ds"); done
  pool_healthy || return 1
  if [ ${#failed[@]} -gt 0 ]; then alert "not backed up: ${failed[*]}"; return 1; fi
  close_pool || return 1
  rm -f "$STATE/alerted-backup"
  succeeded backup
  log "done: ${todo[*]}"
}

scrub() {
  open_pool || return 1
  log "scrub started"
  zpool scrub -w "$POOL" || { alert "scrub did not run"; return 1; }
  zpool status "$POOL" | grep -E 'scan:|errors:'
  zpool status "$POOL" | grep -q 'scrub repaired' || { alert "scrub was stopped before the end"; return 1; }
  pool_healthy || return 1
  close_pool || return 1
  # What was on the HDD when it was verified; rewrite_single_copy.sh finish reads it.
  cp "$STATE/immich-upload.sent" "$STATE/scrubbed"
  rm -f "$STATE/alerted-scrub"
  succeeded scrub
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
