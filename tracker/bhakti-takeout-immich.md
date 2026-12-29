# Bhakti's Google Takeout into Immich
**Status:** Active
**Priority:** P3
**Cost:** ₹0 (disk counted in datapool storage headroom)
**Effort:** ~10 minutes left, after the S3 run

#### Open items
- [ ] **Pramod:** delete the Mac copies of `-2-001`/`-2-002` (both tested ok on xero 2026-11-14)
- [ ] **Pramod:** `services/immich/remote_ml_mac.sh stop` on the Mac (its work is done)
- [ ] **Claude, on 2027-01-01/02:** confirm her photos reached the S3 archive (monthly, 1st, 04:00)
- [ ] **Pramod:** delete her Immich API key `googletakeout` (logged in as her); the import no longer needs it. **Then Claude:** remove `IMMICH_API_KEY_BHAKTI` from `.env`
- [ ] **Pramod:** only after the S3 copy is confirmed, delete her Google Photos copy / decide on Google One; then delete the zips on the HDD

**Why:** Bhakti's photos live in Google Photos on her account, on the Rs 150/month Google One plan. Moving them into Immich (and so into the Deep Archive copy) is the precondition for dropping that plan; see the cost note under "Offsite backup for Immich photo data".
**State:** imported 2026-12-15 and checked against the export (22,839 of 22,896 unique files; the other 57 are in Google's bin). Bhakti has checked her photos in Immich. On xero and the backup HDD; not in the S3 archive until the monthly run on 2027-01-01. The archive dedupes photos shared between the two libraries by SHA-1.

#### Log
- 2026-12-29: Bhakti has verified her photos in Immich (user). State line corrected: it still said the import was waiting.
- 2026-10-30: entry created, split out of "Immich re-enablement".
- 2026-11-08: export started with 10 GB parts. Wrote `import_takeout.py`, because `upload_from_takeout.sh` was built for small top-ups (skips repeated filenames, extracts everything first, reads no JSON) and immich-go is still broken on Immich 3.3. `verify_takeout.py` gained `--dir` and `--owner`: without an owner, a photo already in Pramod's library counted as imported. Tested against a fake Immich, and on the live 3.3.5 server with a photo already in Pramod's library (answered "duplicate", nothing stored). Album creation has only run against the fake.
- 2026-11-08: export is 279.36 GB in 32 parts. Worst case on disk at `copies=2` is ~558G of originals plus ~400G of transcodes against 555G free, and the zips need up to 279G more while importing. Decided: download now so the links do not lapse, import after storage is sorted. Bhakti keeps Google Photos and Google One until the import is verified.
- 2026-11-08: `takeout_download.sh` failed against real Google: exported cookies, even with `accounts.google.com`'s, end at the interactive sign-in page. Replaced by `takeout_browser.sh`, a Chromium container on xero viewed over an SSH tunnel; she signs in there and files save straight to `datapool`. Zips are on the single-copy root dataset, at the user's request.
- 2026-11-10: 30 parts downloaded through the xero browser, 5-8 at a time at ~4.8 MB/s total; `watch_takeout.sh` reported each finish, `test_takeout_zips.sh` tested all 30 ok (paced by SSD temperature, peaked ~61C). No part needed a second attempt except `-2-003`, whose first try stalled on 2026-11-08.
- 2026-11-14: `-2-001`/`-2-002` copied from the Intel Mac (landed in `~/Downloads`, moved to datapool), both ok. Ran `takeout_browser.sh stop` (her signed-in profile deleted) and removed `~/takeout-url.txt`.
- 2026-11-14: dry run (report kept next to the zips, not in git): 23,236 files to import, 266.1 GB; 57 in Google's bin left out; 194 favourites, 1,723 archived, 11 albums; every file matched its JSON. By extension: 22,380 photos = 24.4 GiB, 913 videos = 223.4 GiB, so transcodes depend on her video codecs. Thumbnails ~7G on the boot disk (34G free).
- 2026-12-14: her API key (made 2026-11-08) tested: works, all permissions. Her zips are being moved to the backup HDD.
- 2026-12-14: zips now only on the backup HDD (`backup/takeout-bhakti`), verified; originals are at `copies=1`, so storage is sorted. Google Photos stays until the import is verified.
- 2026-12-14: full import started 19:37 from the HDD, 23,236 files (266 GB), 12 MB/s, pausing at SSD 60°C. Not waiting for the SATA cable (user). Immich's AI and video queues paused until it ends, to keep clear of the load guard.
- 2026-12-15: import finished 14:07: 22,828 created, 403 already there, 0 failed, all 11 albums. `verify_takeout.py` against her library: 22,839 of 22,896 unique files present; the 57 missing are all in Google's bin (left out on purpose), 0 damaged. CPU cap lifted.
- 2026-12-15: zips closed 15:00; hourly HDD backups running again.
- 2026-12-15: her photos are on the backup HDD: the 15:40 backup sent `immich-upload` (incl. hers) and `immich-db`, done 16:30, no SATA errors.
- 2026-12-16: ML done on the Mac at 06:17: faces (429/min at best), smart search (~830/min), OCR (~60/min), nothing left over. Immich back on xero's own ML.
- 2026-12-16: **all Immich jobs done by 06:57**: 38k faces grouped, duplicates checked, 905 videos converted (a few needed a software retry, none failed). Boot disk at 89%, 13G free after the new thumbnails. Pool 46% full.
