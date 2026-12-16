# HDD backup

Local backup of xero's `datapool` (one SSD, no mirror) to a USB hard disk, as an
encrypted ZFS pool named `backup`. Plan and Log: `tracker/datapool-headroom.md`. What is left, in order: [`next-steps.md`](next-steps.md).

**State (2026-12-14):** pool created; running; first full copy and scrub clean.

| | |
|---|---|
| **Host** | xero |
| **Disk** | WD My Passport 4TB, USB (`docs/hardware.md`) |
| **Started by** | system timers `hdd-backup.timer` (hourly at :40) and `hdd-backup-scrub.timer` (20th, 05:45). System, not `--user`: ZFS needs root |
| **Log** | `hdd-backup.log` in the repo root |
| **State** | `/var/lib/hdd-backup/` (last snapshot sent per dataset) |
| **Alerts** | ntfy `homelab-health`, at most once a day while broken. systemd's `OnFailure=` covers crashes and the 6 h limit (`hdd-backup-alert@.service`) |
| **Passphrase** | in Pramod's memory, in Vaultwarden (which runs on xero too, so also keep it on paper), and `/etc/zfs/keys/backup.key` (root only) for unattended runs. Never in this repo |
| **Other copies** | live data on `datapool`; Immich originals in S3 (`projects/immich-backup/`) |

## Set up the disk (once, erases it)

From a real terminal, not Claude's `!`:

```bash
lsblk                                              # find the disk's letter
sudo projects/hdd-backup/create_pool.sh /dev/sdX
```

## Install or update the job

```bash
sudo projects/hdd-backup/install.sh                # starts a run at once
tail -f hdd-backup.log
```

Editing `hdd_backup.sh` needs nothing re-run; editing a unit file needs `install.sh` again. After a change: `projects/hdd-backup/test_hdd_backup.sh` (no root, no disk).

## What it copies

| Dataset | When | |
|---|---|---|
| `immich-upload`, `albums`, `documents`, `phone-uploads` | hourly, only if changed | |
| `immich-db` | every 6 hours | |
| `encoded-video`, thumbnails | never | Immich recreates them |

- **Kept on the HDD:** every snapshot for 7 days, one a day for 90 days, one a month for 2 years.
- **Kept on the SSD:** 3 days of `@bk-` snapshots, so deleted files free their space after that.
- **Each run:** snapshot, import the pool, send, export, spin the disk down. Nothing changed means the disk is not woken.
- **Capped at 100 MB/s**, because long full-speed reads overheat the Kingston.

## Open it on another machine

Needs the disk, the passphrase and Ubuntu 22.04 or later (a live USB is fine).

```bash
sudo apt install zfsutils-linux
sudo zpool import -f -N -o readonly=on -R /mnt backup
sudo zfs load-key -L prompt backup
zfs list -r backup                                 # then mount the dataset you need
```

## Park rarely opened files on it

```bash
sudo projects/hdd-backup/move_to_hdd.sh <file>...  # copy, read back, then delete the original
```

- They land in `backup/archive` (`/mnt/hdd-archive`, mounted only while in use).
- **They are then only on the HDD**: nothing backs it up.

## Metrics and alerts

Read every 30 s while the job runs (the disk sleeps otherwise), into `services/node-exporter/textfile/hdd_*.prom`. Panels: Grafana **Hosts**; temperature also on **Jobs**.

| Metric | Alert | Sent by |
|---|---|---|
| Pending or uncorrectable sectors | above 0 | the job, once a day |
| Reallocated sectors | when the count rises | the job |
| Space used | 80% | the job, once a day |
| Last successful backup / scrub | older than 30 h / 35 days | `projects/healthcheck/healthcheck.sh` |
| Temperature | 55°C, once a day; at 60°C a running scrub is also stopped | the job |
| ZFS read, write and checksum errors of the last run | pool not healthy | the job |
| Load cycles, unsafe power-offs, interface errors | none, graph only | |

## Traps

- **Export the pool after using it by hand** (`sudo zpool export backup`). The job refuses to run, and alerts, while it is imported.
- **Never destroy the newest `@bk-` snapshot** on either side: the next incremental starts from it.
- **macOS and Windows offer to erase or initialise the disk.** Always refuse.
- **`zpool list` does not show the pool** between runs: it is kept exported.
- **No WD software or WD password** on the disk: it would lock it outside ZFS.
- **Created with ZFS 2.1 features only**, so older systems can open it. Do not turn the `compatibility` property off and `zpool upgrade` it.
