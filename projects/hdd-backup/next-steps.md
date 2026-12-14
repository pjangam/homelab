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
- **Trap for stage 5:** the hourly backup refuses to run, and alerts, while the HDD pool is open for the import. Stop `hdd-backup.timer` for it, and start it again after.

## 5. Import into Bhakti's account

Before:
- [ ] **Together:** the SATA extension cable fitted and tested (`tracker/datapool-ssd-external.md`)
- [ ] **Claude:** write the open/close commands for the zips on the HDD (`backup/takeout-bhakti`, mounts at `/mnt/hdd-takeout`)
- [x] API key in `.env` as `IMMICH_API_KEY_BHAKTI` (made 2026-11-08; tested 2026-12-14: her account, all permissions)
- [x] **Pramod:** her name in Immich is fixed (`Bhakti`, checked 2026-12-14)
- [ ] **Claude:** boot disk has room for ~7G of thumbnails (22G free on 2026-12-13, was 34G in November: find what grew)

Then, in tmux from the repo root (`<zips>` = where stage 4 put them, `<email>` = her Immich login):

```bash
python3 -I services/immich/import_takeout.py <zips> --dry-run
python3 -I services/immich/import_takeout.py <zips> --key-var IMMICH_API_KEY_BHAKTI --as <email> --limit 5
# look at those 5 in her account: dates, names, right library
python3 -I services/immich/import_takeout.py <zips> --key-var IMMICH_API_KEY_BHAKTI --as <email>
```

- Expect 23,236 files, 266 GB. It can be stopped and re-run.
- Video conversion and face detection go on long after the upload; watch temperatures.

## 6. Verify, back up, clean up

```bash
nice -n 19 ionice -c3 python3 -I services/immich/verify_takeout.py ~/takeout-verify.tsv --dir <zips> --owner <email>
```

- [ ] Nothing missing except the 57 files from Google's bin
- [ ] `hdd-backup.timer` running again, and a backup `done` since the import
- [ ] Her photos are in the monthly S3 archive (1st, 04:00)
- [ ] Re-measure `datapool`
- [ ] Only then: delete the zips and the `.env` key, and decide on her Google One plan

## Separate, any time

- [ ] Passphrases on paper, away from xero and the disk: HDD pool, `BACKUP_PASSPHRASE`, Vaultwarden master password, Dropbox and AWS logins with 2FA recovery codes
- [ ] HDD serial on WD's warranty page
- [ ] Practice restore from the HDD on another machine
