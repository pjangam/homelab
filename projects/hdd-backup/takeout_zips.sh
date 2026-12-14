#!/usr/bin/env bash
# Opens Bhakti's zips on the backup HDD for the import, and closes them after.
#
#   sudo projects/hdd-backup/takeout_zips.sh open
#   sudo projects/hdd-backup/takeout_zips.sh close
#
# "open" starts the unit takeout-open, which mounts the zips read-only at
# /mnt/hdd-takeout and links them into /datapool/google-takeout/bhakti, where the
# importer also keeps its progress. It holds the backup's lock, so hourly backups
# skip themselves meanwhile, and it goes on sampling the HDD's temperature.
# A reboot closes it too; just open it again.
source "$(dirname "$(readlink -f "$0")")/move_takeout.sh"
OPEN_UNIT=takeout-open

hold() {
  MODE=takeout NOW=$(date +%s)
  exec 9>"$LOCK"
  flock -w 7200 9 || fail "the backup never finished"
  trap 'exit 0' TERM INT
  open_pool || exit 1            # its EXIT trap exports the pool again
  zfs set readonly=on "$DS" || fail "no $DS on the HDD"
  mount_takeout || fail "could not mount $DS"
  log "zips open at $TO"
  while :; do sleep 60 9>&- & wait $!; done
}

zips_main() {
  [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
  case "${1:-}" in
    open)
      if ! systemctl is-active -q $OPEN_UNIT; then
        systemctl reset-failed $OPEN_UNIT 2>/dev/null
        systemd-run --quiet --unit=$OPEN_UNIT -p KillMode=mixed -p TimeoutStopSec=90 \
          -p "StandardOutput=append:$REPO/$UNIT.log" -p StandardError=inherit "$HERE/takeout_zips.sh" hold || exit 1
      fi
      for _ in $(seq 60); do mountpoint -q "$TO" && break; sleep 2; done
      mountpoint -q "$TO" || { echo "not open after 2 minutes: tail $REPO/$UNIT.log" >&2; exit 1; }
      for z in "$TO"/*.zip; do ln -sfn "$z" "$FROM/"; done
      chown -h "${SUDO_USER:-root}:" "$FROM"/*.zip
      echo "Open: $(find "$FROM" -name '*.zip' | wc -l) zips in $FROM" ;;
    close)
      if fuser -sm "$TO"; then echo "still in use, stop the import first:" >&2; fuser -vm "$TO"; exit 1; fi
      systemctl stop $OPEN_UNIT
      find "$FROM" -maxdepth 1 -type l -delete
      if zpool list "$POOL" >/dev/null 2>&1; then echo "the pool is still imported: tail $REPO/$UNIT.log" >&2; exit 1; fi
      echo "Closed. Hourly backups go on." ;;
    hold) hold ;;
    *) sed -n '2,12p' "$0"; exit 2 ;;
  esac
}
zips_main "$@"
