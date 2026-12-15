# Next steps: backup HDD -> single-copy originals -> Bhakti's import

Written 2026-12-14. Do the stages in order; each has a check to pass before the next. Delete this file when all are done.
Background: `tracker/datapool-headroom.md` (space), `tracker/bhakti-takeout-immich.md` (import).

**Run `sudo` commands from a real terminal, not Claude's `!`.**

| # | Stage | Who | Status |
|---|---|---|---|
| 1 | First full backup to the HDD | runs by itself | **done** 2026-12-14, 16 min |
| 2 | Scrub the HDD | Pramod | **done** 2026-12-14, 0 errors |
| 3 | Rewrite Immich originals at `copies=1` | Pramod | **done** 2026-12-14, 88G freed |
| 4 | Move Bhakti's zips to the HDD | Pramod | **done** 2026-12-14, 279G freed |
| 5 | Import Bhakti's photos | Together | |
| 6 | Verify, back up, clean up | Together | |

## 1. First full backup

```bash
tail hdd-backup.log
```

- [x] Last line is `done: albums documents phone-uploads immich-upload immich-db`
- [x] No `FAIL` line; Claude checks SSD temperature and the kernel log

## 2. Scrub

```bash
sudo systemctl start --no-block hdd-backup-scrub.service
tail -f hdd-backup.log
```

- [x] Log ends in `scrub clean`

## 3. Originals at `copies=1` (frees ~80G)

Only `datapool/immich-upload`. Albums, documents, phone uploads and the database stay at `copies=2`.

```bash
sudo services/immich/test_rewrite_single_copy.sh   # throwaway pools; must end ALL TESTS PASSED
sudo services/immich/rewrite_single_copy.sh copy   # ~25 min, Immich keeps running
sudo services/immich/rewrite_single_copy.sh switch # Immich down for minutes
# check Immich, let the hourly backup run, then:
sudo systemctl start --no-block hdd-backup-scrub.service
sudo services/immich/rewrite_single_copy.sh finish # cannot be undone; asks first
```

- **If Immich looks wrong after the switch:** `sudo services/immich/rewrite_single_copy.sh rollback`.
- **No second full copy to the HDD:** `zfs send` keeps the snapshots' identity, so the backup goes on incrementally.
- `copy` and `switch` hold the backup's lock; an hourly backup meanwhile skips itself.

- [x] Immich looks right after the switch
- [x] Hourly backup `done`, and `scrub clean`, before `finish`
- [x] `zpool list datapool` shows ~80G more free

## 4. Bhakti's zips to the HDD (frees 279G)

```bash
sudo projects/hdd-backup/move_takeout.sh copy     # copy, then read back from the disk; ~1.5 h in the background
tail -f takeout-move.log                          # must end in VERIFIED
sudo projects/hdd-backup/move_takeout.sh delete   # deletes the SSD copy; asks first
```

- They land in their own dataset, `backup/takeout-bhakti`, mounted at `/mnt/hdd-takeout` only while in use.
- Interrupted? Run `copy` again; finished files are skipped.
- Hourly backups skip themselves meanwhile.
- The HDD copy is then the only one on xero. Bhakti keeps Google Photos until stage 6.

- [x] Log ends in `VERIFIED 35 files`
- [x] SSD copy deleted
- While the zips are open, `takeout_zips.sh` holds the backup's lock: hourly backups skip themselves instead of failing.

## 5. Import into Bhakti's account

Before:
- [x] API key in `.env` as `IMMICH_API_KEY_BHAKTI` (tested 2026-12-14: her account, all permissions)
- [x] Her name in Immich is fixed
- [x] Boot disk: 22G free, she needs ~7G for thumbnails (Docker holds 27G of unused images if it gets tight)
- The SATA extension cable is not needed first (user, 2026-12-14). Nobody touches the SSD while this runs.

```bash
sudo projects/hdd-backup/takeout_zips.sh open      # mounts the zips read-only, pauses the hourly backups
D=/datapool/google-takeout/bhakti                  # links to the zips, and the import's own progress files
python3 -I services/immich/import_takeout.py $D --dry-run
python3 -I services/immich/import_takeout.py $D --key-var IMMICH_API_KEY_BHAKTI --as Bhakti --limit 5
# look at those 5 in her account: dates, names, right library
python3 -I services/immich/import_takeout.py $D --key-var IMMICH_API_KEY_BHAKTI --as Bhakti
sudo projects/hdd-backup/takeout_zips.sh close     # after stage 6's verify; backups go on
```

- **Running since 2026-12-14 19:37** as the user unit `takeout-import`, log `takeout-import.log` in the repo root. 5 test files checked first (owner, dates, sizes). After a reboot: `takeout_zips.sh open`, then start the import again; it carries on.
- **Paused in Immich while it uploads:** smart search, face detection, facial recognition, OCR, video conversion, duplicate detection. With them running, the CPU sat at 95-99% and the load guard would have stopped Immich after 10 minutes. This affects Pramod's new photos too. After the upload, the ML queues (faces, smart search, OCR) run on the 2019 Intel MacBook (`services/immich/README.md`, "ML backlog"; user, 2026-12-14); video conversion, facial recognition and duplicates stay on xero.
- Expect 23,236 files, 266 GB. It can be stopped and re-run.
- Video conversion and face detection go on long after the upload; watch temperatures.

## 6. Verify, back up, clean up

```bash
nice -n 19 ionice -c3 python3 -I services/immich/verify_takeout.py ~/takeout-verify.tsv --dir /datapool/google-takeout/bhakti --owner <her Immich login>
```

- [x] Nothing missing except the 57 files from Google's bin (2026-12-15)
- [x] `hdd-backup.timer` running again, and a backup `done` since the import (2026-12-15 16:30)
- [ ] Her photos are in the monthly S3 archive (1st, 04:00)
- [ ] Re-measure `datapool`
- [ ] Only then: delete the zips and the `.env` key, and decide on her Google One plan

## Separate, any time

- [ ] Passphrases on paper, away from xero and the disk: HDD pool, `BACKUP_PASSPHRASE`, Vaultwarden master password, Dropbox and AWS logins with 2FA recovery codes
- [ ] HDD serial on WD's warranty page
- [ ] Practice restore from the HDD on another machine
