# What to write on paper

If xero dies or is stolen, the backups survive, but the secrets that open them are mostly on xero. This is the list to copy out by hand.

**Write the values on paper only. Never type them into this file:** it is in git and on GitHub.

## Write these down

Tick each one when it is on paper. The first two matter most: without them the backups are unreadable, and nobody can reset them.

- [ ] **HA backup encryption key**
  - Opens: Home Assistant backups
  - Now in: `.env` as `HA_BACKUP_ENCRYPTION_KEY`; also HA: Settings > System > Backups
- [ ] **`BACKUP_PASSPHRASE`**
  - Opens: Vaultwarden, documents, `hardware.md` and Immich archive backups
  - Now in: your memory, and `.env.backup`
- [ ] **Hard disk (HDD pool) passphrase**
  - Opens: the USB backup disk, `projects/hdd-backup/`
  - Now in: your memory, Vaultwarden, and `/etc/zfs/keys/backup.key` (root only)
- [ ] **Vaultwarden master password**
  - Opens: every other password, once Vaultwarden is restored
  - Now in: your memory
- [ ] **Vaultwarden 2FA recovery code** (if 2FA is on)
  - Opens: Vaultwarden without your phone
  - Now in: Vaultwarden web vault, Settings > Security
- [ ] **Dropbox login + 2FA recovery code**
  - Opens: the place the backups are stored
  - Now in: your Dropbox account settings
- [ ] **AWS login + 2FA recovery**
  - Opens: the Immich photo archive (xero's own key cannot restore it)
  - Now in: your AWS account
- [ ] **Email login + 2FA recovery code**
  - Opens: password resets for everything here
  - Now in: your Google account settings
- [ ] **GitHub login + 2FA recovery code**
  - Opens: this repo: compose file and restore scripts
  - Now in: your GitHub account settings
- [ ] **Password for the Vaultwarden export** (the USB copy below)
  - Opens: the exported vault file, without needing a Vaultwarden server
  - Now in: nowhere yet; you choose it when you export

## Make these too

- [ ] **Vaultwarden export on two USB sticks:** web vault, Tools > Export vault, format `.json (Encrypted)`, type **Password protected**. The "Account restricted" type only opens in the same account, so it is no use here. Export again now and then: it does not update itself.
- [ ] **Paper checked** with the restore drill (step 4 below)
- [ ] **Second paper copy** made and kept in another building

## Not needed on paper

- **Tailscale keys, API tokens, MQTT, Grafana, Samba and Pi-hole passwords:** you make new ones on the new machine.

## Steps

1. On xero, open the file in `vi` and copy the value by hand: `vi -n -R .env`, then `/HA_BACKUP` (`-n` leaves no swap file, `-R` is read-only).
2. Write clearly: mark `0`/`O`, `1`/`l`/`I`, capitals and dashes.
3. Add the date, and what each secret opens.
4. **Check the paper, not your memory:** run the drill and type both secrets from the sheet.
   ```bash
   cd ~/code/homelab
   ./projects/certs-backup/restore_drill.sh
   ```
5. Make a second copy. Keep one at home away from xero and the USB disk, and one in another building.
6. When a secret changes, rewrite both sheets.

## Using the sheet after losing xero

1. Log in to GitHub and clone this repo.
2. Log in to Dropbox and download the newest files from `vaultwarden/` and `homeassistant/`.
3. Restore Vaultwarden with `BACKUP_PASSPHRASE`, then log in with the master password.
4. Bring HA up through this repo's `docker-compose.yml` and restore its backup with the HA key.
