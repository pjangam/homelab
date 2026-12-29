# Backup restore drill
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening

#### Open items
- [ ] **Pramod:** run `./projects/certs-backup/restore_drill.sh` in a real terminal on xero (needs the backup passphrase and HA's backup encryption key)
- [ ] **Pramod:** confirm HA's backup encryption key is saved somewhere that survives losing xero
- [ ] **Pramod:** decide whether to move the HA upload from 03:00 to after HA's ~05:00 backup (Dropbox is a day behind)
- [ ] **Claude:** read `restore-drill.log` after the run, record the result here and close

**Why:** Vaultwarden and HA config are backed up daily to Dropbox via rclone, but the restore path has never actually been tested - only that the upload step succeeds. "Untested backups aren't backups."
**State:** drill script built and tested on fake backups; the real backups are not restored yet. Never restore over production. How to run it: [`projects/certs-backup/README.md`](../projects/certs-backup/README.md).

#### Findings
- **Two secrets, not one:** `BACKUP_PASSPHRASE` opens the Vaultwarden backup only. HA encrypts its own backups with its own key; without that key the HA backup is useless.
- **HA in Dropbox is always about a day old:** the upload runs at 03:00, HA makes its backup around 05:00.

#### Log
- 2026-12-29: wrote `restore_drill.sh` (Dropbox download, decrypt, database checks, boot in network-less containers) and `test_restore_drill.sh`. Fake-backup tests pass.
