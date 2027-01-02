# Synthetic healthcheck

The homelab's one alarm clock. `healthcheck.sh` runs every 15 minutes from a systemd --user
timer (`job-healthcheck` in `projects/jobs-dashboard/jobs.toml`, cron until 2026-11-19), checks the things whose failure is otherwise silent, and is
**quiet when healthy** - it emails and pushes only on a real problem, so that
an arriving alert always means something.

What it checks: containers, systemd units, `systemd --user` linger (the gotcha
that broke white noise), ZFS pool health, disk space, backup freshness, CPU and
SSD temperature, TLS cert expiry
([`projects/certs-backup/check_certs.sh`](../certs-backup/README.md)), Tailscale login expiry on
the servers (`check_tailscale_expiry.py`: alerts 14 days before, 3 days before and on expiry; since 2026-12-13), Tinxy switches still down after
[tinxy-watchdog](../tinxy-watchdog/README.md) restarted Home Assistant (since 2026-12-13) and
whether xero's Bluetooth chip is crash-looping or has taken the USB controller down (`check_bluetooth_drops.sh`, urgent; since 2026-12-27),
whether each room's spoken voice-reply bridge is online (more than 15 min off alerts, [`projects/voice-assistant/`](../voice-assistant/README.md#spoken-replies-and-play-button-since-2026-11-18)),
whether the white noise and volume MQTT bridges are online (retained `whitenoise/available`, `volume/available` on the wol Pi, `volume_xero/available` on xero, read from the broker; tile "Homelab Audio Bridges", alert after two runs offline or missing; since 2026-11-28), and
whether the MirAIe AC is actually usable (only while the "AC health alerts" switch in HA is on)
([`projects/miraie-ac/`](../miraie-ac/README.md)) - which it also auto-fixes
once per outage.

**Containers stopped on purpose** go in `STOPPED_ON_PURPOSE` in `healthcheck.sh` (now `openclaw-gateway`,
`openclaw-tailscale`): no alert while stopped, normal health checks once started again.

| | |
|---|---|
| `healthcheck.sh` | the check itself (cron, */15) |
| `publish_healthcheck_mqtt.py` | one-shot publisher - results to MQTT with HA discovery, for the Stats dashboard |
| `healthcheck_last_run.sh` | when did it last actually complete? Reads the retained `last_check`, because a healthy run writes nothing to the log |
| `verify_healthcheck_entities.sh` | does HA really hold what we published? Closes the "a monitor that cannot report its own failure" gap |
| `add_stats_dashboard_tile.py` | add a tile over HA's websocket API, no HA restart (idempotent, snapshots the dashboard first) |
| `check_tailscale_expiry.py` | Linux tailnet nodes whose 180-day login is running out, or xero itself logged out. Run it by hand any time; `TS_WARN_DAYS=100` looks further ahead. Nodes with key expiry disabled never show. Tests: `test_tailscale_expiry.py` |
| `check_bluetooth_drops.sh` | alerts on 5+ Bluetooth drops or hangs in 3 min, or a dead USB controller, with the command that protects the backup HDD. Single drops stay quiet. Run it by hand any time: no output means healthy. Tests: `test_bluetooth_drops.sh` |
| `test_cpu_temp_check.sh`, `test_ssd_temp_check.sh`, `test_healthcheck_dashboard_verify.sh` | tests |
| `test_alert_offline.sh` | tests that an alert raised with no internet is held and sent by the next online run (since 2027-01-02; before, it was marked sent and lost) |
| `test_audio_bridges_check.sh` | runs the audio-bridge block alone against the live broker; `--fake` proves the alarm path on throwaway topics (no mail, real bridges untouched) |

Alert routing (email + ntfy, and which topic) is in
[`services/ntfy/README.md`](../../services/ntfy/README.md).
