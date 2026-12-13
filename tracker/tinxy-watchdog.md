# Tinxy watchdog: two-tier recovery + entity-based down-detection
**Status:** Done

**Why:** the 2026-07-27 ISP outage exposed two gaps in `watchdog_tinxy.sh`.
**Outcome:** both gaps fixed - entity-availability detection added alongside the log grep, and recovery now reloads the config entry before escalating to a full restart. All three tiers (start watch, reload, escalate to restart) tested live against the real script and real data, including one real end-to-end restart.

#### The two gaps and fixes
- **(1) Detection only grepped MQTT connect/disconnect log lines** - blind to a stalled integration setup that logged nothing distinctive after one of the watchdog's own restarts. Fixed by adding a second signal: querying actual Tinxy entity availability via the HA API, tripping at >=90% unavailable (had to be that high since ~60% of registered entities are *always* unavailable already, from old/decommissioned devices - see the backlog item for those).
- **(2) Recovery jumped straight to a full `docker restart homeassistant`** - now tries a lighter config-entry reload first (what actually fixed the outage) at 20min, only escalating to a full restart at 35min if that doesn't clear it.

#### Log
- 2026-12-07: HA 2026.12.0 (auto-updated 2026-12-06) stopped loading every Tinxy entity (int `sw_version`); the watchdog restarted HA every ~40 min overnight. Fixed by installing ha-tinxy-cloud 5.2 by hand; trap and fix in the project README.
- 2026-12-13: alert added: Tinxy still down 10 min after the HA restart with the internet up now shows in the health check (ntfy), and only then is Claude triage called. 12 stubbed tests.
