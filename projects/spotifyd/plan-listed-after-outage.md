# Plan: restart the speakers right after an internet outage

**Status:** **built 2026-12-13** (user: start). Defaults chosen: grace 0, a 60-minute window, ping `1.1.1.1` / `8.8.8.8` (`NET_HOSTS`, `OUTAGE_WINDOW_MIN` to change). Tests: `test_watchdog_spotify_listed.sh`.

**Why:** after an ISP outage, spotifyd on xero and the wol Pi stays logged in to a dead session. Spotify drops both from its device list, and they do not come back on their own. `watchdog_spotify_listed.sh` restarts them only after 15 minutes of "missing", so voice "play song" fails in that window.

**The incident (2026-12-13, IST):**

| Time | What happened |
|---|---|
| ~09:10-10:40 | Internet down (Pi-hole upstream DNS failing) |
| 10:40 | tinxy-watchdog restarted HA; spotcast setup hung for a while |
| 11:15 | first readable "missing" for both speakers: the watch started |
| 11:25 | voice "play song" failed: `Could not find media_player.xero_..._spotcast` |
| 11:30 | the 15-minute grace ran out: both spotifyd restarted, listed again by 11:32 |

## Flow

![spotify-listed-watchdog with the outage rule](listed_after_outage.svg)

Source: `listed_after_outage.puml`; re-render with `render_diagrams.sh` and commit the SVG.

## The change (all in `watchdog_spotify_listed.sh`)

- **Internet check on every run:** ping two public resolvers. If neither answers, write `internet-down-at` to the state dir and skip the hosts this run (Spotify cannot be reached anyway).
- **Outage end:** the first run that reaches the internet after an outage writes `internet-up-at`.
- **Grace:** `0` when `internet-up-at` is within the last 30 minutes, because a session that went stale in an outage will not heal. Otherwise 15 minutes, as today.
- **Unchanged:**
  - "can't tell" (HA or spotcast down) neither starts nor clears a countdown;
  - one restart per host per 60 minutes;
  - healthcheck.sh still alerts if a speaker stays missing.

## Decisions (as built)

- **Grace after an outage: 0** - restart on the first "missing" reading (11:15 on 2026-12-13).
- **Outage window: 60 minutes** - HA's spotcast sensor came back ~35 minutes after the internet that day, behind an HA restart, so 30 was too short.
- **Internet check: ping** `1.1.1.1` / `8.8.8.8`. A lookup through the Pi-hole was rejected: it answers from its cache while the upstream is down.

- **Playing music wins over both graces** (2026-12-18): a host that is playing is not restarted until the music stops, 60 minutes at most.

## Tests

- `test_watchdog_spotify_listed.sh` (stubs the check, the restart, the internet check and `logger`):
  - no internet: nothing restarted, no watch started, outage recorded;
  - internet back, then "missing": restarts at once;
  - the cooldown still holds after an outage restart;
  - an outage over 60 minutes ago: back to the 15-minute grace.
