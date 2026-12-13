# HDD backup

Local backup of xero's `datapool` (one SSD, no mirror) to a USB hard disk, as an
encrypted ZFS pool named `backup`. Plan and Log: `tracker/datapool-headroom.md`.

**State (2026-12-13):** pool setup script written; the backup job is not built yet.

| | |
|---|---|
| **Host** | xero |
| **Disk** | WD My Passport 4TB, USB (`docs/hardware.md`) |
| **Started by** | nothing yet; scheduled `zfs send` planned |
| **Passphrase** | in Pramod's memory, and `/etc/zfs/keys/backup.key` (root only) for unattended runs. Never in this repo |
| **Other copies** | live data on `datapool`; Immich originals in S3 (`projects/immich-backup/`) |

## Set up the disk (once, erases it)

From a real terminal, not Claude's `!`:

```bash
lsblk                                              # find the disk's letter
sudo projects/hdd-backup/create_pool.sh /dev/sdX
```

## Open it on another machine

Needs the disk, the passphrase and Ubuntu 22.04 or later (a live USB is fine).

```bash
sudo apt install zfsutils-linux
sudo zpool import -f -N -o readonly=on -R /mnt backup
sudo zfs load-key -L prompt backup
zfs list -r backup                                 # then mount the dataset you need
```

## Traps

- **macOS and Windows offer to erase or initialise the disk.** Always refuse.
- **`zpool list` does not show the pool** between runs: it is kept exported.
- **No WD software or WD password** on the disk: it would lock it outside ZFS.
- **Created with ZFS 2.1 features only**, so older systems can open it. Do not turn the `compatibility` property off and `zpool upgrade` it.
