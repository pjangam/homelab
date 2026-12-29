# Backup restore drill
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening

#### Open items
- [ ] **Pramod:** copy the secrets onto paper, HA's backup encryption key first (it is only on xero): [`paper-recovery-sheet.md`](../projects/certs-backup/paper-recovery-sheet.md)
- [ ] **Claude:** set Status to Done once the secrets are on paper

**Why:** Vaultwarden and HA config are backed up daily to Dropbox via rclone, but the restore path has never actually been tested - only that the upload step succeeds. "Untested backups aren't backups."
**State:** both backups restored from Dropbox and verified on 2026-12-29. Left: the secrets on paper. Never restore over production. How to run it: [`projects/certs-backup/README.md`](../projects/certs-backup/README.md).

#### Findings
- **Two secrets, not one:** `BACKUP_PASSPHRASE` opens the Vaultwarden backup only. HA encrypts its own backups with its own key; without that key the HA backup is useless.
- **HA in Dropbox was always about a day old:** the upload ran at 03:00, HA makes its backup around 05:00. Upload moved to 06:00 on 2026-12-29.
- **HA's backup is not self-contained:** `configuration.yaml` needs `/voice_clips`, which `docker-compose.yml` mounts from `~/voice-clips`. Without it HA starts in recovery mode. Restore this repo and its compose file first, then HA.
- **Harmless leftover:** an empty `.storage/tmp86h9en3g` (2026-09-11) is in the live config and so in every backup.

#### Log
- 2026-12-29: wrote `restore_drill.sh` (Dropbox download, decrypt, database checks, boot in network-less containers) and `test_restore_drill.sh`. Fake-backup tests pass.
- 2026-12-29: first real run. Vaultwarden (2026-12-29 backup) passed: database intact, 1 user, 135 items, boots. HA (2026-12-28 backup) decrypted, recorder intact, 29 config entries / 41 devices / 577 entities, but two checks failed, both drill gaps: no `/voice_clips` in the throwaway container, and the empty temp file counted as bad JSON. Fixed both; a scratch copy of the live YAML boots without recovery mode.
- 2026-12-29: HA re-run passed every check (2026-12-28 backup): restored with HA's own code, config and recorder intact, boots without recovery mode and serves its web UI. Integrations that need the network were not tested.
- 2026-12-29: HA's backup key confirmed to be only on xero (`.env` and HA itself). Wrote the list of secrets to put on paper.
- 2026-12-29: moved `backup-homeassistant` from 03:00 to 06:00 daily (`jobs.toml`, `new_machine_setup.sh`). Restarting the timer ran it once at 13:05, so that day's HA backup is in Dropbox too.
