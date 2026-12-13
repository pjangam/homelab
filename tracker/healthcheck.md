# Synthetic healthcheck + email/heartbeat notifications
**Status:** Done

**Why:** problems on xero needed to be noticed without someone looking, including a total machine freeze.
**Outcome:** `healthcheck.sh` (cron, every 15 min) checks Docker containers, `systemctl --user`/system failed units, ZFS pool health, disk space, and linger, alerts by email, and pings a healthchecks.io dead-man's-switch every run.

#### Design
- Alerts via Gmail SMTP to the user's own email (HA mobile push doesn't work without a Nabu Casa subscription - confirmed by testing), with state-based dedup so an unresolved problem alerts once, not every run.
- The healthchecks.io dead-man's-switch catches a total machine freeze that a script running on the machine itself could never detect about itself.
- Caught a real bug in its own construction: `systemctl --user` fails silently under cron's stripped environment without `XDG_RUNTIME_DIR` set.

#### Log
- 2026-12-13: Tailscale login expiry added (user: "setup ntfy for login expiry"): xero's login ran out 2026-12-09 and its tailnet pages were down four days unnoticed. Alerts 14 and 3 days before and on expiry, Linux nodes only. Next due: ha 2027-02-22, ntfy 2027-03-03, albums 2027-03-28, webhook-test 2027-04-12, vault 2027-05-29, xero 2027-06-11.
- 2026-12-13: Tinxy switches added: alerts when tinxy-watchdog's reload and HA restart did not bring them back. Until now that was only in the journal.
