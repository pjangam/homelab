# Immich

Self-hosted photos at `http://192.168.1.123:2283` on the LAN, and
`https://photos.<tailnet>/` over Tailscale (the `photos-tailscale` sidecar,
since 2026-10-18; tailnet only, no Funnel). The compose
block is the `### photos servers` section of the root `docker-compose.yml`;
the version is pinned in `.env` as `IMMICH_VERSION`.

- Library: `datapool/immich-upload` (`copies=1` since 2026-12-14, with an hourly copy on the USB HDD, `projects/hdd-backup/`; before that `copies=2`; the June 2026 import was
  rewritten with `services/samba/rewrite_for_copies.sh` on 2026-10-09 so it is
  really stored twice). Database: `datapool/immich-db`.
- The library is mounted at `/usr/src/app/upload`, not upstream's newer
  `/data`: the database records that path (`system_metadata.MediaLocation`)
  and every `asset.originalPath` starts with it. Do not "fix" the mount to
  match upstream's compose.
- External library (2026-10-18): the public album's folder,
  `datapool/albums/ojaswi-1st-birthday`, is mounted read-only at
  `/mnt/albums/ojaswi-1st-birthday` and added under Administration ->
  External Libraries, so Immich and the albums gallery (`services/albums/`)
  share one copy. Favourites, faces and albums live in Immich's DB and work;
  deleting such an asset in Immich never touches the file. Approved family
  uploads land in the same folder and appear on the next library scan.
- Video transcoding runs on the N5105's iGPU through **VAAPI** (`/dev/dri`
  passed to `immich_server`; set in Administration -> Settings -> Video
  Transcoding -> Hardware Acceleration). Tested 2026-10-09 inside the
  container: H.264 and VP9 sources to 720p H.264 in about a second per 30s of
  video; Jasper Lake only has the low-power encoder (`EncSliceLP`) and ffmpeg
  picks it by itself. QSV failed (`h264_qsv` error -22) - use VAAPI.
- `immich_machine_learning` is capped at `cpus: 2` so the ML backlog cannot
  pin all four N5105 cores (xero has reached 103°C under full load). It was
  `cpus: 1` from 2026-10-16, when face detection on a 37-photo upload took
  xero to 89°C, to 2026-10-30, when the throttled backlog run held 70-74°C on
  one core and went back to two for speed.
- **Integrity checks run at 03:00 IST and checksum 15% of the library a
  night** (set 2026-10-28; Administration -> Settings -> Integrity, stored in
  `system_metadata.system-config`). v3's default is `0 3 * * *` in the
  container's clock, which is UTC (no `TZ` on `immich_server`), i.e. 08:30 IST,
  and a checksum of 100% of the assets: an ~80GB read at ~190MB/s for 8
  minutes that took the Kingston to 75°C every morning. Now all three jobs
  (missing, untracked, checksum) are `30 21 * * *` UTC and the checksum
  `percentageLimit` is 0.15. It resumes from a checkpoint, so the whole
  library is still covered about once a week, in ~1-minute bursts.

## Load guard

`load_guard.sh`, run by the systemd --user unit `immich-load-guard.service`
(installed copy in `~/.config/systemd/user/`), stops every `immich_*`
container if xero holds `x86_pkg_temp` >= 93°C for a minute, has under 1.5GB
available memory for a minute, or sits at >= 95% CPU for 10 minutes. It sends
an urgent ntfy push and keeps Immich stopped, across reboots, until re-armed:

    services/immich/load_guard.sh --reset && docker compose up -d

Watch it with `journalctl --user -u immich-load-guard -f`. `test_load_guard.sh`
runs it against fake readings and a fake docker.

## API keys

No scheduled job uses one, so none is kept for your account (since 2026-12-29). For a one-off run of `ml_backlog.sh`, `remote_ml.sh`, `collage.py`, `upload_files.sh` or `upload_from_takeout.sh`:

1. Immich -> Account Settings -> API Keys: make a key with only the permissions the script needs.
2. Add it to `.env` as `IMMICH_API_KEY=...`.
3. Run the script, then delete the key in Immich and the line in `.env`.

Without it these scripts stop or are refused (401). Per-user import keys (`IMMICH_API_KEY_<USER>`) follow the same rule: delete once that import is checked.

## ML backlog

Immich runs face detection and smart search on new uploads by itself, but
assets that were already there need the "Missing" jobs queued by hand.
`ml_backlog.sh` does that with the load kept down: concurrency 2, 20-minute
batches with 10-minute rests, and a pause whenever `x86_pkg_temp` >= 85°C or
the Kingston >= 70°C (its rating), until both are back under 70°C / 62°C. Face detection
first, then smart search. Run it detached:

    systemd-run --user --unit immich-ml-backlog services/immich/ml_backlog.sh
    journalctl --user -u immich-ml-backlog -f

Remote ML on the 2019 MacBook clears it several times faster. On the Mac, from
its clone of this repo (needs Docker Desktop or OrbStack; the version must
match xero's):

    services/immich/remote_ml_mac.sh v4.0.0    # starts the container, keeps the Mac awake

then on xero `services/immich/remote_ml.sh on` (Mac first, xero's own ML as the
fallback, concurrency 6), `status` to check, and `off` plus
`remote_ml_mac.sh stop` when done.

First run, 2026-10-30: ~270 assets/min face detection and ~620/min smart search
on the Mac, against ~21/min on xero's 2 cores; the Kingston's 70°C pause was
the only limit. Lessons:
- **Check the Mac's link first.** Through the TP-Link extender it did ~250KB/s
  even on the LAN, which caps remote ML near one asset a second whatever the
  CPU. On the router directly (its 2.4GHz SSID; the 5GHz one gives xero no LAN
  access to the Mac) it did ~7.3MB/s. Use the Mac's tailnet address: its LAN IP
  is DHCP with a randomised MAC and changes on reassociation.
- **Fastest setting found (2026-12-15): `CPUS=10` on the Mac with 8 parallel jobs**
  (`CPUS=10 remote_ml_mac.sh vX.Y.Z`, `REMOTE_CONCURRENCY=8 remote_ml.sh on`).
  More jobs do not help once the container's CPU cap is reached. Quit the Mac's
  browsers first: faces went from 155 to 279/min when Vivaldi was closed.

  At that setting smart search did ~830/min and OCR ~60/min (so ~6 h for 22.8k).
  `remote_ml.sh off` does not reset OCR's concurrency: put it back to 2 by hand.

  | Mac CPU cap | Parallel jobs | Faces/min |
  |---|---|---|
  | 6 | 6 | 212-245 |
  | 6 | 10-14 | 195-241 |
  | 10 | 12 | 332 |
  | 10 | **8** | **429** |
- **If ghcr pulls truncate** ("failed to read expected number of bytes:
  unexpected EOF"), side-load the image from xero, which already has it:
  `docker save -o <tmp>/ml.tar ghcr.io/immich-app/immich-machine-learning:vX.Y.Z`
  (no gzip, the layers are compressed already; ~270MB), serve it on the LAN
  for a while (`timeout 3600 python3 -m http.server 8765 --bind 192.168.1.123`,
  no resume support), then `docker load -i` on the Mac and run
  `remote_ml_mac.sh`, which uses the local image.

Stopping it leaves the current queue paused (new uploads get no ML until it
is resumed); run it again to continue. The Kingston's reading jumps with
activity: 63°C under load, 51°C fifteen seconds after a pause.

## Upgrading

- **Never go back to `IMMICH_VERSION=release`:** once, a plain pull of the floating tag put 3.x on a 2.x database.
- **You hear about new releases from Diun:** a notification on ntfy `homelab-updates` (`services/container-updates/`).
- **Steps** (from a real terminal, because the snapshot needs sudo):
  1. `services/immich/upgrade.sh --check` lists the releases in between with links, diffs upstream `docker-compose.yml` and `example.env`, and pulls the images. It changes nothing.
  2. Read the releases it lists. Copy into our `docker-compose.yml` / `.env` whatever from the upstream diff applies to us.
  3. `services/immich/upgrade.sh` (latest) or `upgrade.sh vX.Y.Z`. It asks for `yes`, then stops server and ML, snapshots both datasets as `@pre-vX.Y.Z`, sets `.env`, starts server, ML and redis, waits for healthy and prints the migration lines. If healthy, it deletes every older `@pre-*` snapshot (since 2026-11-19) and images older than the previous version.
  4. Check the web UI and the phone app, and add a line below. Keep `@pre-vX.Y.Z` until the next upgrade, which replaces it.
     - **Deleting snapshots by hand:** `zfs destroy` takes one argument per dataset; list snapshots with commas: `sudo zfs destroy -nv datapool/immich-upload@pre-vA,pre-vB` (dry run), then without `-nv`.
     - **`dataset is busy`:** `immich_server` can hold a snapshot auto-mounted inside its container (`grep @pre- /proc/*/mountinfo`; the host's `mount` does not show it). `docker restart immich_server`, then destroy straight away (2026-11-19).

### Postgres 14 -> 19

`upgrade_pg.sh` moves the database to Postgres 19 with upstream's `-upgrade` image ([v4 migration guide](https://immich.app/blog/v4-migration)). Optional in v4, recommended: 14 is end-of-life, and v5 deprecates anything older than 18.

- **Order:** Immich v4 first (`upgrade.sh`), checked in the web UI and the phone app. The script refuses on v3, which does not know VectorChord 1.5.
- **Steps**, from a real terminal (sudo):
  1. `services/immich/upgrade_pg.sh --check` shows the state and pulls both images. It changes nothing.
  2. `services/immich/upgrade_pg.sh run` asks for `yes`, stops Immich, snapshots `datapool/immich-db@pre-pg19`, switches compose to the `-upgrade` image, waits for Postgres 19, then starts server and ML.
  3. Spot-check: timeline, a few photos, smart search, people, phone app.
  4. `services/immich/upgrade_pg.sh finish` pins the plain `19-vectorchord1.5.0` image (upstream's digest), offers to delete `14.bak` and removes the old images. Commit `docker-compose.yml`.
  5. Problem at any point: `services/immich/upgrade_pg.sh rollback`.
- **What the `-upgrade` image does** (its `major-upgrade.sh`, read 2026-12-21):
  - The compose volume stays at the pre-18 path `/var/lib/postgresql/data`, so the new cluster goes in `/datapool/immich-db/19`. The plain 19 image finds it there too. Do not change the mount line.
  - It drops `vchord` from the old cluster, runs `pg_upgrade`, then moves the old files into `/datapool/immich-db/14.bak`. Immich v4 recreates the extension and rebuilds the vector indexes on start.
- **Traps:**
  - **`14.bak` is not a rollback:** its vector extension has been dropped. `@pre-pg19` is the rollback.
  - **Rollback copies the snapshot back, not `zfs rollback -r`:** `-r` would destroy the newer `@bk-*` snapshots that `projects/hdd-backup/` sends from.
  - **Stop Postgres cleanly first** (hit on 2026-12-21). Compose's default 10s stop killed Postgres 14. The `-upgrade` image then had to replay ~40 min of WAL (v4's `InlineVectors` migration) before upgrading, gave up after `pg_ctl`'s 60s, and the container restart-looped, each retry starting the replay over.
    - **Fix:** stop the loop (`docker compose stop database`), run the 14 image once on the dataset with `--network none` until `pg_isready` (~140s here), `docker stop -t 300` it, then `docker compose up -d database`.
    - **Prevention:** the script now stops the database with `-t 180`, and compose has `stop_grace_period: 3m` on it.
    - **No harm done:** nothing upgrades until the old cluster starts.
  - **The next `upgrade.sh` deletes `@pre-pg19`** along with the other `@pre-*` snapshots. That is fine once 19 has run for a while.

2026-10-09: 2.7.5 -> 3.3.1 went through 2.7.5 on the
`ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0` image first,
because 3.0 dropped pgvecto.rs; the 2.7.5 server migrated the indexes to
VectorChord on its first start. Snapshots `@pre-v3` were taken before it.

2026-10-21: 3.3.1 -> 3.3.4 with `upgrade.sh` (snapshots `@pre-v3.3.4`). No
compose or `example.env` changes; one migration, `AddAssetFaceAssetState`
(denormalised owner/visibility columns on `asset_face`), ran in about a second.

2026-10-30: 3.3.4 -> 3.3.5 with `upgrade.sh` (snapshots `@pre-v3.3.5`), in the
middle of the ML backlog run; the queue sat in Redis and carried on. The
`@pre-v3` and `@pre-v3.3.4` snapshots were deleted the same day (~32G).

2026-11-14: 3.3.5 -> 3.4.1 with the new `upgrade.sh` (snapshots `@pre-v3.4.1`). Three
migrations (`AddPasskeyTable`, `AddUpdateIdIndexes`, `AddAssetOwnerIdUpdateIdIndex`) in
about a second. Copied upstream's valkey digest; **not** upstream's new
`MACHINE_LEARNING_MODEL_REVISION: v2` on the ML service (it downloads new model
files; untested whether search/face results stay compatible or the ML backlog reruns).
3.4 adds built-in backups (`futo-backups`, "Yucca"): it generates a key on start,
nothing is configured.

2026-11-19: 3.4.1 -> 3.4.2 with `upgrade.sh` (snapshots `@pre-v3.4.2`). Bug fixes only;
no compose or `example.env` changes, no new migrations. The ML image pull hit a ghcr
rate limit during `--check`; a retry a few seconds later went through.

2026-12-21: 3.4.3 -> 4.0.0 with `upgrade.sh` (snapshots `@pre-v4.0.0`).
- **Migrations:** 13 in about a second, including `KeepClipModelForExistingInstances` (smart search stays on `ViT-B-32__openai`) and `InlineVectors`.
- **ML models kept on `main`:** `MACHINE_LEARNING_MODEL_REVISION=main` in `.env`, because v4 defaults to `v2`.
  - v2 is faster and uses less memory, but for `ViT-B-32__openai` its embeddings differ from v1's ([immich#33286](https://github.com/immich-app/immich/issues/33286), open), so switching means a full Smart Search re-run (MacBook, ~30-60 min).
  - Revisit when that issue is closed. `remote_ml_mac.sh` passes the same revision (`MODEL_REVISION=` to override).
- **Not taken from upstream's compose:**
  - the `./cache:/cache` server mount (unused so far; reverse geocoding later)
  - the valkey digest bump
- **Postgres:** stayed on 14 for this step; moved to 19 separately (see "Postgres 14 -> 19").

2026-12-21: Postgres 14 -> 19 with `upgrade_pg.sh` (snapshot `@pre-pg19`; `14.bak` deleted).
- **Now:** `postgres:19-vectorchord1.5.0` (upstream's v4.0.0 digest), `vchord` 1.5.0, `vector` 0.8.1.
- **Indexes:** v4 rebuilt `clip_index` (39,645 rows) and `face_index` (69,986) on start; the server took ~3.5 min to turn healthy.
- **Hiccup:** the first `run` restart-looped on crash recovery (see the "Stop Postgres cleanly first" trap); recovered by hand, no data lost.
- **Harmless v4 log error:** `duplicate key ... plugin_name_uq` (`immich-plugin-core`) at every start, before and after the move; a startup race between v4's API and microservices workers.
- **Script fixes:** `collage.py --upload` no longer sends `deviceAssetId`/`deviceId`, which v4 removed.
- **Helmet headers on by default:** they block embedding Immich in a frame on another origin and custom map styles. We use neither.

**v3 needs video metadata re-extracted.** 3.x stores video stream details in
a new `asset_video` table, filled by metadata extraction. Videos extracted
under 2.x have `asset_job_status."metadataExtractedAt"` set but no
`asset_video` row, so Extract Metadata -> Missing skips them, and thumbnail
generation ("Missing video metadata") and transcoding skip them too - VP9
videos then do not play on iPhones. Fixed 2026-10-12 for 953 videos by
clearing `metadataExtractedAt` for videos with no `asset_video` row, then
Extract Metadata -> Missing, Generate Thumbnails -> Missing, Transcode
Videos -> Missing.

## Importing a Google Takeout export

`takeout_download.sh` downloads the zips straight to xero instead of through a
browser, because Google allows 5 download attempts per part and the 2026-06
admin export lost part 019 to broken browser downloads
(`docs/google_takeout_missing.md`). It asks Takeout for each part once, resumes
against the signed storage URL it gets back, tests every zip with `unzip -tq`,
skips parts already done, and logs each Takeout request to
`takeout-asks.log`. Usage and inputs are in the script's header;
`test_takeout_download.sh` runs it against a fake Takeout.

When exporting, pick **.zip**. **Part size:** 50GB means fewer Takeout requests
and cookie refreshes; 10GB makes a part that fails its zip test cheaper to
re-fetch.

| Script | Use it for |
|---|---|
| `takeout_browser.sh` | A temporary Chromium on xero, viewed over an SSH tunnel, to download an export straight to `datapool` |
| `watch_takeout.sh` | Waits on the browser's downloads and exits at the first finished, failed or stalled part, so a background Claude session can notify and re-run it |
| `test_takeout_zips.sh` | `unzip -tq` on every zip in a Takeout folder, pausing when the datapool SSD passes 65C; logs to `<dir>/zip-test.log` so a re-run skips parts already ok |
| `import_takeout.py` | A user's whole export, into that user's library |
| `verify_takeout.py` | Checking the import by SHA-1 afterwards |
| `upload_from_takeout.sh` | Topping up a few rows from `verify_takeout.py`, from zips directly in `/datapool/google-takeout/` |

Not immich-go: 0.32 (the latest release) cannot read Immich 3.3's asset list
(simulot/immich-go#1442).

### Running a whole-library import

Run on xero, from the repo root, in tmux. `<user>` is a folder name you pick;
`<email>` is the Immich login of the person whose photos these are.

1. Have that person make an API key in Immich (Account Settings -> API Keys,
   logged in as them, all permissions). Add it to `.env`:
   `IMMICH_API_KEY_<USER>=...`
2. Download through a browser running on xero. `takeout_download.sh` does not
   work against real Google: on 2026-11-08 it was sent to the interactive
   sign-in page even with cookies from `takeout` and `accounts.google.com`.
   ```
   services/immich/takeout_browser.sh start <user>
   ```
   On the Mac run `ssh -N -L 3001:127.0.0.1:3001 pramod@xero`, open
   https://localhost:3001, sign in as that person and click Download on about
   5 parts at a time. When all are in, test them and remove the browser and
   its signed-in profile:
   ```
   for z in /datapool/google-takeout/<user>/*.zip; do unzip -tq "$z" || echo "BAD $z"; done
   services/immich/takeout_browser.sh stop
   ```
3. Look at what is in the zips (albums, counts, files with no JSON):
   ```
   python3 -I services/immich/import_takeout.py /datapool/google-takeout/<user> --dry-run
   ```
4. Try a handful, then look at them in Immich (dates, names, that they are in
   the right library):
   ```
   python3 -I services/immich/import_takeout.py /datapool/google-takeout/<user> --key-var IMMICH_API_KEY_<USER> --as <email> --limit 5
   ```
5. Run it all. It carries on from step 4, and can be re-run after any stop:
   ```
   python3 -I services/immich/import_takeout.py /datapool/google-takeout/<user> --key-var IMMICH_API_KEY_<USER> --as <email>
   ```
6. Check it (see below), then delete `~/cookies.txt`, the zips and the `.env` key.

**What the importer does and does not carry over**

- **Carried over:** capture date for files with no EXIF date, favourites,
  archived state, original filename, albums.
- **Left out:** photos in Google's bin; descriptions; locations added in
  Google Photos (GPS in the file's own EXIF still works).
- **Live Photos:** the still and video go up as separate files; Immich pairs
  them from their metadata.

**Traps**

- **Wrong library:** `--as` stops the run if the key is not that person's.
  A photo both people have is deliberately imported into both libraries.
- **Heat:** capped at 12 MB/s (`--max-mb-per-s`), pauses at SSD 60°C (`SSD_HOT`) or CPU
  80°C (`CPU_HOT`) until 62°C / 70°C. Stops at 50 GB free on the pool.
- **Immich down:** it waits for Immich to come back, e.g. after the load guard
  has stopped it. A tripped guard needs clearing by hand (see "Load guard").
- **Failures:** listed in `<dir>/import-failures.tsv` and retried on the next
  run. `<dir>/import-state.jsonl` is what makes re-runs safe: keep it until
  the zips go.
- **After a big import:** thumbnails, transcodes and ML catch up in the
  background. See "ML backlog".

`test_import_takeout.py` runs the importer against a fake Immich and a made-up
export.

### Checking an import is complete

`verify_takeout.py` hashes every photo and video in the zips and looks each
SHA-1 up in `asset.checksum`; `compare_takeout_dates.py` settles the rows
where Immich has a file of the same name but other bytes, by capture time.
For a whole-library import, pass the folder and the owner, or a photo already
in someone else's library counts as imported:

```
nice -n 19 ionice -c3 python3 -I services/immich/verify_takeout.py ~/takeout-verify.tsv --dir /datapool/google-takeout/<user> --owner <email>
```

Photos Google had in the bin show up as missing; that is expected. For anything
else, re-run `import_takeout.py`. For the admin zips directly in
`/datapool/google-takeout/`, upload what is really missing with
`upload_from_takeout.sh rows.tsv`.

2026-10-22, admin's June export: 13,237 unique files, 12,906 already in
Immich. 282 same-name rows were the same photos (time matched to the second;
Takeout's copies smaller). 13 were really missing - the import's 90
"pending": GoPro videos GOPR0103/0274/0300 and 10 photos from January 2018 -
and were uploaded, as were the 26 Google "-edited" copies. Never uploaded:
10 GoPro `.THM`/`.LRV` side files. `Photos from 2023/IMG_4352.MOV`, damaged in
the zip (bad CRC), was re-downloaded from Google Photos by hand (link from
`takeout_photo_url.sh`) and uploaded the same day. The zips were deleted
that evening; these scripts need a fresh export to run again.

## Originals at copies=1

`rewrite_single_copy.sh` (2026-12-14) rewrites `datapool/immich-upload` as single copies with `zfs send`/`receive`. Test it first with `sudo test_rewrite_single_copy.sh` (real ZFS on throwaway file pools). Steps: `projects/hdd-backup/next-steps.md`, stage 3.

## Transcodes and thumbnails at copies=1

`split_regenerable.sh` (2026-11-02, done 2026-11-10) moves `encoded-video/` and
`thumbs/` into child datasets of `datapool/immich-upload` with `copies=1`:
both are regenerable, and at `copies=2` they took ~124G of the Kingston for
~62G of data. Same paths, so compose does not change. `sudo ... check` first;
`run` stops Immich, copies paced by SSD temperature, verifies and restarts;
`finish` deletes the `.old` copies after a spot-check; `rollback` undoes it.
See "datapool storage headroom" in PROJECTS.md.

When you decide to run it:

```
sudo services/immich/split_regenerable.sh check
sudo services/immich/split_regenerable.sh run
```

Then spot-check Immich in the browser: thumbnails load, a few videos play, and a new upload gets a thumbnail. After that:

```
sudo services/immich/split_regenerable.sh finish
```

If anything looks wrong before `finish`, `rollback` puts everything back as it was:

```
sudo services/immich/split_regenerable.sh rollback
```

## Moving thumbnails between the boot disk and datapool

`move_thumbs_to_boot.sh` moves `thumbs/` either way, through a bind mount in `docker-compose.yml`.

| Date | Move | Why |
|---|---|---|
| 2026-11-10 | datapool to `/var/lib/immich-thumbs` (5.7G) | the SSD was short of space |
| 2026-12-16 | back to datapool (13G) | boot disk at 87%, SSD had 450G free |

- **Where they are now:** `grep IMMICH_THUMBS_LOCATION .env`. Line present: boot disk. No line: datapool.
- **Dry test:** `services/immich/test_move_thumbs.sh`.

Back to datapool:

1. `sudo services/immich/move_thumbs_to_boot.sh back` (about 10 minutes; Immich stops only briefly at the end)
2. Spot-check: thumbnails load in the timeline, a new upload gets one.
3. `sudo services/immich/move_thumbs_to_boot.sh clean` deletes the boot disk copy.

To the boot disk: `check`, `run`, spot-check, then `finish` (before it, `rollback` undoes the move).

Traps:

- **Own dataset on datapool:** `back` creates `datapool/immich-upload/thumbs`. In a plain folder, thumbnails would go into the HDD backup's snapshots of `immich-upload`.
- **Space:** thumbnails take ~3G per 10,000 photos. `run` refuses if the boot disk would drop under 20G free.
- **`.env` line lost while on the boot disk:** Immich would mount an empty folder on datapool and fail its storage check. Put the line back.

## Hardware requirements


Immich + its ML container + Postgres + Redis + the rest of the stack causes kernel panics on 8 GB RAM due to memory exhaustion. **Immich is disabled in docker-compose.yml until hardware is upgraded.**

Data is safe on the ZFS pool: `datapool/immich-upload` (15 GB), `datapool/immich-db` (133 MB).

To re-enable, uncomment the `immich-server`, `immich-machine-learning`, `redis`, `database` services in `docker-compose.yml` (the ML models are in `/datapool/immich-ml-cache` since 2026-12-16).

Options to bring Immich back:
- **Add RAM to this machine** — 16 GB minimum recommended
- **Dedicated machine** — run Immich on a separate device (Raspberry Pi 5 with 8 GB works)
- **Disable ML only** — comment out just `immich-machine-learning`; server runs with much less RAM but no face/object recognition
