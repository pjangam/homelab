# Tinxy watchdog (ISP-outage auto-restart)

One script, `watchdog_tinxy.sh`, run every 5 minutes by a `systemd --user` timer. A bandage for a
flaky ISP, meant to be removed once the line is stable - not permanent
infrastructure.


**Why:** a flood damaged nearby ISP infra, causing frequent connectivity drops. Tinxy is cloud-push (MQTT to `mqtt.tinxy.in`), so every ISP blip makes all Tinxy devices show "unavailable" in HA until the MQTT client reconnects on its own. `watchdog_tinxy.sh` restarts the `homeassistant` container only if that reconnect doesn't happen — it's a bandage for the ISP issue, meant to be disabled once it's resolved.

**How it works:**
1. Every 5 minutes (cron), the script tails `HOMEASSISTANT_CONFIG/home-assistant.log` for the Tinxy coordinator's own signal lines: `Tinxy: MQTT disconnected – marking all N relays offline` (down) vs `Tinxy MQTT: connected to ...` (up).
2. If the most recent of those two lines is a "disconnected", it starts a clock in `~/.cache/tinxy-watchdog/down-since`.
3. Only after **20 continuous minutes** of disconnection does it run `docker restart homeassistant` — short blips (the common case with a flaky ISP) resolve on their own and never trigger a restart. After restarting, it resets the clock so it won't restart again for another 20 minutes if the ISP is still down.
4. All actions are logged via `logger -t tinxy-watchdog` (`journalctl -t tinxy-watchdog`) and to `tinxy-watchdog.log` in the repo root.

**Disable / re-enable** (no need to touch cron):
```bash
touch ~/.tinxy-watchdog-disabled   # disable
rm ~/.tinxy-watchdog-disabled      # re-enable
```

**Schedule:** every 5 minutes as the `systemd --user` timer `job-tinxy-watchdog` (since 2026-11-18, was cron), defined in `projects/jobs-dashboard/jobs.toml`. `systemctl --user list-timers job-tinxy-watchdog` shows the next run.


**When the HA restart doesn't help (since 2026-12-13):** Tinxy still down 10+ min after it, with the internet up for 10+ min. Once per incident it:
- **Alerts you:** writes `~/.cache/tinxy-watchdog/fix-failed-since`; the health check then sends "🔌 Tinxy switches down" on ntfy, until Tinxy recovers. Before this it only wrote to the journal.
- **Asks Claude:** `projects/claude-auto-remediation/triage.sh tinxy-down ...`, a read-only diagnosis posted in Discord `#incidents`. A no-op until triage is armed ([README](../claude-auto-remediation/README.md)).
- **Carries on** with its reload and restart cycle as before.
- **Test:** `projects/tinxy-watchdog/test_watchdog_tinxy.sh` (everything stubbed).

**Trap: an HA update can break the Tinxy integration itself, and then this watchdog restarts HA every ~40 min** (2026-12-07).
- **What happened:** HA 2026.12.0 (auto-updated 2026-12-06) rejects an integer `sw_version`; `ha-tinxy-cloud` passed the firmware version as an int, so every Tinxy entity failed to load (`Device registry field sw_version must be a string, got int` in `docker logs homeassistant`). Restarts cannot fix that, so the watchdog looped: reload at 20 min, restart at 35 min, repeat.
- **Check first:** `journalctl -t tinxy-watchdog` restarting on a schedule, while the internet is fine, means the integration is broken, not MQTT.
- **Fix:** the integration is installed by hand (not via the Marketplace), in `HOMEASSISTANT_CONFIG/custom_components/tinxy/` (gitignored, root-owned). Update it from the [releases](https://github.com/arevindh/ha-tinxy-cloud/releases) with `docker cp` into the `homeassistant` container, then `docker restart homeassistant`. Release 5.2 fixed this one; the manifest still says 5.0.0, and the old file is kept as `tinxycloud.py.bak-5.0.0`.
- **Always unavailable is normal** for the old Tinxy devices (Bedroom, MasterBedroom and the two bulbs); only the living room and bedroom 4-node switches are in use.
