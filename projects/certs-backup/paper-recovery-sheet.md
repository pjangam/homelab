# What to write on paper

If xero dies or is stolen, the backups survive, but the secrets that open them are mostly on xero. This is the list to copy out by hand.

**Write the values on paper only. Never type them into this file:** it is in git and on GitHub.

## Write these down

Tick a row here when it is on paper.

| On paper? | Secret | Opens | Where it is now |
|---|---|---|---|
| [ ] | HA backup encryption key | Home Assistant backups | `.env`, `HA_BACKUP_ENCRYPTION_KEY`; also HA: Settings > System > Backups |
| [ ] | `BACKUP_PASSPHRASE` | Vaultwarden, documents, `hardware.md` and Immich archive backups | your memory, and `.env.backup` |
| [ ] | Vaultwarden master password | every other password, once Vaultwarden is restored | your memory |
| [ ] | Vaultwarden 2FA recovery code | the same, if 2FA is on | Vaultwarden web vault: Settings > Security |
| [ ] | Dropbox login + 2FA recovery code | the place the backups are stored | your Dropbox account settings |
| [ ] | Email login + 2FA recovery code | password resets for everything here | your Google account settings |
| [ ] | GitHub login + 2FA recovery code | this repo: compose file and restore scripts | your GitHub account settings |
| [ ] | AWS login + 2FA recovery | the Immich photo archive (xero's own key cannot restore it) | your AWS account |
| [ ] | HDD pool passphrase | the USB backup disk, `projects/hdd-backup/` | your memory, Vaultwarden, and `/etc/zfs/keys/backup.key` (root only) |

Do the first two first: without them the backups are unreadable, and nobody can reset them.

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
