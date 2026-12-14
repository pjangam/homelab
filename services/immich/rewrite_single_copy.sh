#!/usr/bin/env bash
# Rewrites Immich's originals (datapool/immich-upload, copies=2) as single
# copies, freeing ~80G. Why and when: projects/hdd-backup/next-steps.md stage 3.
#
#   sudo services/immich/rewrite_single_copy.sh copy       # Immich keeps running
#   sudo services/immich/rewrite_single_copy.sh switch     # Immich down for minutes
#   sudo services/immich/rewrite_single_copy.sh rollback   # undo switch (before finish)
#   sudo services/immich/rewrite_single_copy.sh finish     # deletes the old dataset, no way back
#        services/immich/rewrite_single_copy.sh status
#
# Uses zfs send/receive, not rsync: every block is checksummed on the way, and
# snapshots keep their GUIDs, so the HDD backup goes on incrementally from the
# rewritten dataset. encoded-video is already copies=1 and is only moved over.
# Interrupted? copy and switch can be run again; rollback works from any point.
set -euo pipefail

POOL=${POOL:-datapool}
LIVE=$POOL/immich-upload NEW=$POOL/immich-upload-new OLD=$POOL/immich-upload-old
CHILD=encoded-video
STATE=${HDD_BACKUP_STATE:-/var/lib/hdd-backup}
LOCK=${HDD_BACKUP_LOCK:-/run/hdd-backup.lock}
RATE=${RATE:-25m}        # read + write on one SSD; 60m took it to 70°C in 7 min (2026-12-14)
REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)
COMPOSE=${COMPOSE:-docker compose --project-directory $REPO}
PING=${PING:-docker exec immich_server curl -fsS http://localhost:2283/api/server/ping}

log() { echo "$(date '+%F %T') $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
has() { zfs list -H -o name "$1" >/dev/null 2>&1; }
mnt() { zfs get -H -o value mountpoint "$1"; }
last_bk() { zfs list -H -t snapshot -d 1 -s creation -o name "$1" | sed 's/.*@//' | grep '^bk-' | tail -1 || true; }
listing() { (cd "$(mnt "$1")" && find . -xdev -path ./$CHILD -prune -o -type f -printf '%p\t%s\t%T@\n' | LC_ALL=C sort); }

stop_immich() { log "stopping Immich"; $COMPOSE stop immich-server immich-machine-learning; }
start_immich() {
  log "starting Immich"
  $COMPOSE start immich-machine-learning immich-server
  for _ in $(seq 60); do if $PING >/dev/null 2>&1; then log "Immich answers"; return 0; fi; sleep 2; done
  echo "WARNING: Immich does not answer after 2 minutes: docker logs --tail 30 immich_server" >&2
  return 1
}

# Back to the original layout from wherever the renames stopped.
restore_layout() {
  if has "$OLD"; then
    if has "$LIVE/$CHILD"; then zfs rename "$LIVE/$CHILD" "$OLD/$CHILD"; fi
    if has "$LIVE"; then zfs rename "$LIVE" "$NEW"; zfs set canmount=off "$NEW"; fi
    zfs inherit readonly "$OLD"
    zfs rename "$OLD" "$LIVE"
  fi
  mount_ds "$LIVE"; mount_ds "$LIVE/$CHILD"
}
mount_ds() { [ "$(zfs get -H -o value mounted "$1")" = yes ] || zfs mount "$1"; }

cmd_copy() {
  local snap need avail
  has "$OLD" && die "already switched"
  if has "$NEW"; then log "already copied; switch sends whatever is new"; return; fi
  snap=$(last_bk "$LIVE"); [ -n "$snap" ] || die "no @bk- snapshot; run the HDD backup first"
  need=$(zfs get -Hp -o value logicalreferenced "$LIVE"); avail=$(zfs get -Hp -o value available "$POOL")
  [ "$avail" -gt $((need * 5 / 4)) ] || die "not enough free space"
  log "copying $LIVE@$snap, ~$((need >> 30))G at $RATE/s"
  # copies is not in the stream, so the new dataset gets the pool's default (1).
  # Never mounted until the switch: any change would break the next increment.
  zfs send "$LIVE@$snap" | pv -f -i 30 -L "$RATE" | zfs receive -u -o canmount=off "$NEW"
  zfs list -o name,used,logicalused,copies "$LIVE" "$NEW"
  log "copied. Next: $0 switch"
}

cmd_switch() {
  local base final
  has "$OLD" && die "already switched, or a switch was cut short: rollback, then switch again"
  has "$NEW" || die "run copy first"
  base=$(last_bk "$NEW")
  has "$LIVE@$base" || die "@$base is gone from $LIVE; destroy $NEW and copy again"
  # EXIT, not ERR: ERR does not fire for a failure inside a called function.
  # If restore_layout itself fails, set -e stops here and Immich stays down.
  trap 'trap - EXIT; echo "FAILED, putting the original layout back" >&2; restore_layout; start_immich; exit 1' EXIT
  stop_immich
  final=bk-$(date +%Y%m%d-%H%M%S)
  zfs snapshot "$LIVE@$final"
  log "sending what changed since $base"
  zfs send -I "@$base" "$LIVE@$final" | pv -q -L "$RATE" | zfs receive -u -F "$NEW"   # -F: drop changes left by a rolled-back switch

  zfs rename "$LIVE" "$OLD"
  zfs set readonly=on "$OLD"
  zfs rename "$NEW" "$LIVE"
  zfs set copies=1 sync=always canmount=on homelab:switched="$final" "$LIVE"
  mount_ds "$LIVE"
  zfs rename "$OLD/$CHILD" "$LIVE/$CHILD"
  mount_ds "$OLD"; mount_ds "$LIVE/$CHILD"

  log "comparing every file's name, size and time"
  cmp <(listing "$OLD") <(listing "$LIVE")
  log "same: $(listing "$LIVE" | wc -l) files"
  trap - EXIT
  start_immich || true
  echo
  echo "Switched. Check old and new photos, and play a video, in Immich."
  echo "If anything is off: sudo $0 rollback"
  echo "If all is well: let the hourly HDD backup run, scrub the HDD, then: sudo $0 finish"
}

cmd_rollback() {
  local a
  if has "$OLD" && has "$LIVE"; then
    echo "Photos uploaded since the switch would be missing from Immich (they stay in $NEW until the next switch)."
    read -rp "Type ROLLBACK to go on: " a; [ "$a" = ROLLBACK ] || die "stopped, nothing changed"
  fi
  stop_immich; restore_layout; start_immich
  echo "Back on the original. If the HDD backup ran since the switch, its next run will"
  echo "fail for immich-upload: ask Claude before doing anything else."
}

cmd_finish() {
  local final a
  has "$OLD" && has "$LIVE/$CHILD" || die "nothing to finish: not switched"
  has "$OLD/$CHILD" && die "$OLD still has $CHILD"
  final=$(zfs get -H -o value homelab:switched "$LIVE")
  [[ $final == bk-* ]] || die "no switch recorded on $LIVE"
  # Names are timestamps, so they sort by time.
  [[ ! $(cat "$STATE/immich-upload.sent" 2>/dev/null) < $final ]] || die "the rewritten dataset is not on the HDD yet; wait for the hourly backup"
  [[ ! $(cat "$STATE/scrubbed" 2>/dev/null) < $final ]] || die "the HDD has not been scrubbed since: sudo systemctl start hdd-backup-scrub.service"
  zfs destroy -rnv "$OLD"
  read -rp "This cannot be undone. Type DELETE to go on: " a; [ "$a" = DELETE ] || die "stopped, nothing deleted"
  zfs destroy -r "$OLD"
  zfs inherit homelab:switched "$LIVE"
  log "old dataset deleted; ZFS gives the space back over the next minutes"
  zfs list -o name,used,avail "$POOL"
}

case "${1:-}" in
  status) zfs list -r -o name,used,logicalused,copies,mounted,homelab:switched "$POOL" | grep -E 'NAME|immich-upload'; exit ;;
  copy | switch | rollback | finish) ;;
  *) sed -n '2,15p' "$0"; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || die "run with sudo"
command -v pv >/dev/null || die "pv is missing (projects/hdd-backup/install.sh installs it)"
exec 9>"$LOCK"
flock -n 9 || die "the HDD backup or scrub is running; try again when it is done"
"cmd_$1"
