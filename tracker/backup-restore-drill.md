# Backup restore drill
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening

#### Open items
- [ ] **Pramod:** copy the secrets onto paper, HA's backup encryption key first (it is only on xero): [`paper-recovery-sheet.md`](../projects/certs-backup/paper-recovery-sheet.md)
- [ ] **Pramod:** decide whether to move the HA upload from 03:00 to after HA's ~05:00 backup (Dropbox is a day behind)
- [ ] **Claude:** set Status to Done once the two items above are settled

**Why:** Vaultwarden and HA config are backed up daily to Dropbox via rclone, but the restore path has never actually been tested - only that the upload step succeeds. "Untested backups aren't backups."
**State:** both backups restored from Dropbox and verified on 2026-12-29. Two follow-up decisions are left. Never restore over production. How to run it: [`projects/certs-backup/README.md`](../projects/certs-backup/README.md).

#### Findings
- **Two secrets, not one:** `BACKUP_PASSPHRASE` opens the Vaultwarden backup only. HA encrypts its own backups with its own key; without that key the HA backup is useless.
- **HA in Dropbox is always about a day old:** the upload runs at 03:00, HA makes its backup around 05:00.
- **HA's backup is not self-contained:** `configuration.yaml` needs `/voice_clips`, which `docker-compose.yml` mounts from `~/voice-clips`. Without it HA starts in recovery mode. Restore this repo and its compose file first, then HA.
- **Harmless leftover:** an empty `.storage/tmp86h9en3g` (2026-09-11) is in the live config and so in every backup.

#### Log
- 2026-12-29: wrote `restore_drill.sh` (Dropbox download, decrypt, database checks, boot in network-less containers) and `test_restore_drill.sh`. Fake-backup tests pass.
- 2026-12-29: first real run. Vaultwarden (2026-12-29 backup) passed: database intact, 1 user, 135 items, boots. HA (2026-12-28 backup) decrypted, recorder intact, 29 config entries / 41 devices / 577 entities, but two checks failed, both drill gaps: no `/voice_clips` in the throwaway container, and the empty temp file counted as bad JSON. Fixed both; a scratch copy of the live YAML boots without recovery mode.
- 2026-12-29: HA re-run passed every check (2026-12-28 backup): restored with HA's own code, config and recorder intact, boots without recovery mode and serves its web UI. Integrations that need the network were not tested.
- 2026-12-29: HA's backup key confirmed to be only on xero (`.env` and HA itself). Wrote the list of secrets to put on paper.
