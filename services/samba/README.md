# Samba - `phone-uploads` share

A plain SMB file drop on xero. It was set up so videos could come off the
iPhone while Immich is disabled, and it is now the easy way to move any file
from the phone or a laptop onto xero. It is not photo management: nothing
indexes, dedupes or backs up what lands here.

- **Container:** `samba` (`crazymax/samba:latest`), defined in `docker-compose.yml`; Watchtower keeps it current.
- **Config:** `config.yml` here holds users, options and shares; the container writes its `smb.conf` from it at every start. Passwords come from `.env`.
- **After a change:** `services/samba/test_samba.sh`, then `docker compose up -d --force-recreate samba`.
- **History:** replaced `dperson/samba` (last built July 2020) on 2026-12-29.

| File | What |
|---|---|
| `config.yml` | users, global options, shares |
| `test_samba.sh` | tests `config.yml` in a throwaway container on port 1445; touches nothing live |
| `add_user.sh` | adds a user (below) |
| `rewrite_for_copies.sh` | one-off from 2026-09-21, see Durability |

## Basics

| | |
|---|---|
| **Share name** | `phone-uploads` |
| **Username** | `phoneupload` (`SAMBA_USER` in `.env`) |
| **Password** | `SAMBA_PASSWORD` in `.env`, and in Vaultwarden. Never in git. |
| **Directory on xero** | `/datapool/phone-uploads` (`PHONE_UPLOADS_LOCATION` in `.env`), mounted as `/share` in the container |
| **Storage** | its own ZFS dataset `datapool/phone-uploads`, compression on, no quota. It is kept separate from Immich's datasets on purpose. |
| **Redundancy** | `copies=2` on a **single-disk** pool: two copies on one disk, no mirror. See [Durability](#durability) below. |
| **File ownership** | every file lands owned by `pramod` (uid/gid 1000), whoever logged in. That is `force user` in `config.yml`. |
| **Permissions** | read-write, no guest access. Valid users: `phoneupload` and `bhakti` on `phone-uploads` and `documents`; `phoneupload` only on `albums`. |
| **Ports** | 445, on every interface. Only private and tailnet addresses are let in (`SAMBA_HOSTS_ALLOW` in the compose file). |

`vids/` holds Dropbox's old `vids` folder (25 files, 1.09 GiB, mostly GoPro
clips), moved here 2026-10-09: hash-checked against Dropbox with
`rclone check`, then deleted from Dropbox to free space. xero is now the only
copy, apart from Dropbox's deleted-files trash, which lasts about 30 days.

## Connecting

The same login works at every address below. All three were checked
(2026-09-21) by listing the share with `smbclient`, run on xero itself.

| From | Address |
|---|---|
| Home LAN | `smb://192.168.1.123/phone-uploads` |
| Tailnet, MagicDNS | `smb://xero.<tailnet>.ts.net/phone-uploads` |
| Tailnet, by IP | `smb://100.70.215.25/phone-uploads` |

Over the tailnet it also works away from home, carried inside Tailscale, so
there is no need to open port 445 to the internet.

- **iPhone:** Files app → `...` → Connect to Server → the bare server
  address (`smb://192.168.1.123` or `smb://xero.<tailnet>.ts.net`, no share
  name) → Registered User. That shows every share as a folder. An address
  with a share on the end opens only that share (see Gotchas).
- **Android (SambaLite, Material Files):** each connection is one share, so
  the Share field is required (`phone-uploads`, `documents`) - a blank share
  fails with just "connection failed". Server is the bare address
  (`192.168.1.123` or `xero.<tailnet>.ts.net`), no `smb://`, domain blank.
  Add one connection per share.
- **Mac:** Finder → Go → Connect to Server (Cmd-K).
- **Linux:** `smbclient //192.168.1.123/phone-uploads -U phoneupload`, or
  mount it with `cifs-utils`.

## Durability

Checked 2026-09-21 with `zpool status` and `zfs get`.

| | |
|---|---|
| **Pool layout** | `datapool` is a single disk (`sda`, a Kingston SA400 960GB). There is no mirror and no raidz. |
| **`copies`** | `2`, set on this dataset (it is not inherited from the pool). ZFS stores every block twice on the same disk. |
| **`sync`** | `always`. Every write is committed to disk before it is acknowledged, which costs speed but guards against power loss. |
| **Snapshots** | none |
| **Scrub** | monthly, on the second Sunday (the stock `zfsutils-linux` cron job). The last one found 0 errors. |
| **Off-machine backup** | none. It is not in the Dropbox rclone jobs. |

What that adds up to:

- **Protected against:** bit rot and isolated bad sectors. When a checksum
  fails, ZFS repairs the block from its second copy, and the scrub finds such
  errors before a read does.
- **Not protected against:** losing the disk. Both copies are on `sda`, so if
  that SSD dies, the whole share goes with it. Accidental deletes are not
  covered either, because there are no snapshots. Treat the share as a staging
  area and keep anything irreplaceable somewhere else too.
- **Every file has two copies (since 2026-09-21).** `copies` only applies to
  blocks written after it is set, and the videos from July were written
  before, so `used` equalled `logicalused` (11.6G each).
  `rewrite_for_copies.sh` rewrote them all, and `used` is now 23.2G for 11.6G
  of data. To check it again:
  `zfs get -H -o property,value used,logicalused,copies datapool/phone-uploads`.
  About 2x means two copies; about equal means one.
- **Rewriting a file needs `dd`, not `cp` or `cat`.** The pool has block
  cloning enabled, and `cp` (and `cat`, since coreutils 9) copy through
  `copy_file_range`, which ZFS turns into a clone of the same blocks. The copy
  then keeps however many copies the original had. The first attempt at the
  rewrite used `cat` and changed nothing.

## Checking it from xero

xero has no `smbclient` installed, but the container image does:

```sh
set -a; . ./.env; set +a
docker run --rm --network host --entrypoint smbclient crazymax/samba \
  //192.168.1.123/phone-uploads -U "$SAMBA_USER%$SAMBA_PASSWORD" -c ls
```

To see the share config the container generated:
`docker exec samba sed -n '/\[phone-uploads\]/,$p' /etc/samba/smb.conf`.

## Users

Users live in `config.yml`, not in the container: it rebuilds them on every
start and keeps nothing (`/data` is a tmpfs). Anything done with
`docker exec samba smbpasswd ...` is lost on the next start.

**Adding a user - the quick way:**

```sh
services/samba/add_user.sh alice                 # read-write on phone-uploads
services/samba/add_user.sh alice other-share     # or on another share
NO_APPLY=1 services/samba/add_user.sh alice      # edit the files, don't restart
```

The script generates a password, appends `SAMBA_PASSWORD_ALICE` to `.env`,
adds the user to `config.yml` and `docker-compose.yml` as described below, recreates the
container, checks the new login with `smbclient`, and prints the password once
so you can put it in Vaultwarden. Commit both changed files
afterwards. Recreating the container drops any SMB connections that are open,
so do it when nothing is uploading.

**Adding a user by hand** (this is what the script does):

1. Add `SAMBA_PASSWORD_ALICE=<a long random one>` to `.env` (gitignored), and store it in Vaultwarden.
2. In `docker-compose.yml`, pass it through under the samba service's `environment:`
   (`SAMBA_PASSWORD_ALICE: ${SAMBA_PASSWORD_ALICE}`).
3. In `config.yml`, add the user under `auth:` with a new uid and `gid: 1000`, and add the name to
   `validusers` of each share (separated by spaces). The uid only has to be unique: `force user`
   makes every file land as uid 1000.
4. `docker compose up -d --force-recreate samba`, then check the login with the `smbclient` command above.
   `docker exec samba pdbedit -L` lists the users.

| To | Do |
|---|---|
| Make a user read-only | keep them in `validusers`, set the share's `readonly: yes`, and list the writers in `writelist:` |
| Add a share | a new entry under `share:` and a bind mount in `docker-compose.yml`. Give it its own ZFS dataset with `copies=2` if it matters |
| Change a password | edit `.env`, `docker compose up -d samba`, update Vaultwarden |
| Remove a user | delete them from `auth:` and every `validusers`, recreate the container |

## `documents` share

Added 2026-10-09 for scans, PDFs and other paperwork. Same login as
`phone-uploads` (`phoneupload`), same ports and addresses, just a different
share name: `smb://192.168.1.123/documents` or
`smb://xero.<tailnet>.ts.net/documents`.

| | |
|---|---|
| **Directory on xero** | `/datapool/documents` (`DOCUMENTS_LOCATION` in `.env`), mounted as `/documents` in the container |
| **Storage** | its own ZFS dataset `datapool/documents`, `copies=2`, `sync=always`, lz4 |
| **Durability** | one disk and no snapshots, as [above](#durability). Unlike the other shares it **has an off-machine backup**: see below. |
| **Backup** | `projects/certs-backup/backup_documents.sh`, cron 03:45 daily: one GPG (AES-256, `BACKUP_PASSPHRASE` from `.env.backup`) tar of the whole share to `backup:documents-encrypted` in Dropbox. Uploads only when a file changed, and keeps the newest 2, because Dropbox has about 1 GiB free. `.deleted/` is left out. |

Restore (checked 2026-10-09: all 203 files identical to the share):

```sh
rclone cat backup:documents-encrypted/<newest> | gpg -d | tar -xC <dir>
```

The passphrase must also live somewhere other than xero. A copy inside
Vaultwarden is not enough: Vaultwarden runs on xero, and its own backup is
encrypted with the same passphrase.

Seeded 2026-10-09 with one-time copies from Dropbox, each checked against
the source afterwards: the contents of `docs` (114 files, 203 MiB) at the
share's top level, and `Career` (89 files, 15 MiB) as `Career/`:

```sh
rclone copy backup:docs /datapool/documents
rclone check backup:docs /datapool/documents --one-way
rclone copy backup:Career /datapool/documents/Career
rclone check backup:Career /datapool/documents/Career --one-way
```

These are copies, not syncs. Dropbox still has the originals, and from here
on the two are edited separately.

Created with:

```sh
sudo zfs create -o copies=2 -o sync=always -o compression=lz4 datapool/documents
sudo chown pramod: /datapool/documents
```

The dataset has to exist before `docker compose up -d samba`: otherwise
Docker creates `/datapool/documents` as a plain root-owned directory on the
pool's root dataset, and `zfs create` then refuses to mount over it.

## Gotchas

- **`smbd` crash-loops with `mkdir failed on directory /var/lib/samba/private/msg.sock`:** the image creates its
  state folders only on a container's first start, and every restart empties the `/data` tmpfs. The `entrypoint`
  in `docker-compose.yml` recreates the folder; do not drop it. Broke on the 2027-01-01 reboot;
  `test_samba.sh` now restarts its container to cover this.
- **Tailnet refused, LAN fine:** `SAMBA_HOSTS_ALLOW` lost `100.64.0.0/10`. The image's own default leaves it out.
- **A share "looks empty" on the iPhone.** A server saved in Files with a
  share in its address (`smb://…/phone-uploads`) only ever opens that share.
  To reach another one, connect to `smb://…/<share>`, or to the bare server
  address `smb://192.168.1.123` to pick from the list.
  `docker exec samba smbstatus` shows which share each client is really on.
- **HEIC photos.** The iPhone uploads photos as `.heic`, which GitHub and most
  browsers will not display. Convert them on xero with ImageMagick. It has
  HEIC support, while `ffmpeg` and `heif-convert` are not installed.
  `-strip` removes EXIF data, including any GPS location:
  `convert IMG_1234.heic -auto-orient -resize '1600x1600>' -strip -quality 82 out.jpg`
