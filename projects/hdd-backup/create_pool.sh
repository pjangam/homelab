#!/usr/bin/env bash
# One-time: turn the new USB HDD into the encrypted ZFS pool "backup".
# ERASES THE DISK. Run from a real terminal (it asks for the passphrase):
#
#   sudo projects/hdd-backup/create_pool.sh /dev/sdX
#
# The passphrase is saved in /etc/zfs/keys/backup.key (root only) so the backups
# run unattended. Typing it is enough to open the disk on any other machine.
set -euo pipefail

POOL=backup
KEYDIR=/etc/zfs/keys
KEY=$KEYDIR/$POOL.key
die() { echo "FAIL: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run with sudo"
[ -t 0 ] || die "needs a real terminal"
REAL=$(readlink -f "${1:?usage: sudo $0 /dev/sdX}")
[ "$(lsblk -dno TYPE,TRAN "$REAL" | xargs)" = "disk usb" ] || die "$REAL is not a whole USB disk"
[ -z "$(lsblk -no MOUNTPOINTS "$REAL" | tr -d '[:space:]')" ] || die "$REAL is mounted"
if lsblk -no FSTYPE "$REAL" | grep -q zfs_member; then die "$REAL already holds a ZFS pool"; fi
if zpool list "$POOL" >/dev/null 2>&1; then die "pool $POOL already exists"; fi
if systemctl is-active -q new-hdd-longtest new-hdd-surface; then die "a disk test is still running"; fi
[ ! -e "$KEY" ] || die "$KEY already exists; it may belong to an existing backup disk"
DEV=
for l in /dev/disk/by-id/usb-*; do
  if [ "$(readlink -f "$l")" = "$REAL" ]; then DEV=$l; fi
done
[ -n "$DEV" ] || die "no by-id link for $REAL"

lsblk -o NAME,SIZE,MODEL,FSTYPE,LABEL "$REAL"
read -rp "Everything on this disk will be ERASED. Type ERASE to go on: " a
[ "$a" = ERASE ] || die "stopped, nothing changed"

while :; do
  read -rsp "Passphrase (12+ characters): " p1; echo
  read -rsp "Again: " p2; echo
  [ "$p1" = "$p2" ] || { echo "They differ, try again."; continue; }
  [ "${#p1}" -ge 12 ] || { echo "Too short, try again."; continue; }
  break
done

install -d -m 700 "$KEYDIR"
(umask 077; printf '%s\n' "$p1" >"$KEY")
unset p1 p2
# Until the pool exists the key file is worthless; drop it so a rerun can start clean.
trap 'rm -f "$KEY"' EXIT

for part in $(lsblk -lnpo NAME,TYPE "$REAL" | awk '$2=="part"{print $1}'); do wipefs -aq "$part"; done
wipefs -aq "$REAL"
udevadm settle

# 2.1 features only, so any Ubuntu 22.04+ live USB can open the disk.
# Nothing mounts by itself: the backup job imports, sends and exports.
zpool create -o ashift=12 -o compatibility=openzfs-2.1-linux -o cachefile=none \
  -O encryption=aes-256-gcm -O keyformat=passphrase -O "keylocation=file://$KEY" \
  -O compression=lz4 -O atime=off -O xattr=sa -O acltype=posixacl \
  -O mountpoint=none -O canmount=off \
  "$POOL" "$DEV"
trap - EXIT

# Prove the two ways in: typed passphrase (another machine) and key file (the job).
zpool export "$POOL"
zpool import -N -o cachefile=none -d /dev/disk/by-id "$POOL"
echo "Pool created. Type the passphrase once more, as you would on another machine."
ok=
for _ in 1 2 3; do
  if zfs load-key -n -L prompt "$POOL"; then ok=1; break; fi
done
[ -n "$ok" ] || die "typed passphrase does not open the pool. Nothing is on it yet: sudo zpool destroy $POOL; sudo rm $KEY; run this again"
zfs load-key "$POOL"

zpool status "$POOL"
zfs get -H -o property,value encryption,keystatus,available "$POOL"
zpool export "$POOL"
sdparm --quiet --command=stop "$DEV" || echo "note: could not spin the disk down"
echo "DONE: pool '$POOL' is ready and exported (it will not show in zpool list)."
