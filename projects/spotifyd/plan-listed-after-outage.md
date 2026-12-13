# Plan: restart the speakers right after an internet outage

**Status:** proposed 2026-12-13, **not built** - waiting for Pramod's review. Tracked in `tracker/claude-auto-remediation.md` (Open items).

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

## Decisions for the review

- **Grace after an outage:** 0 (restart on the first "missing" reading) or a short wait such as 5 minutes. 0 would have restarted at 11:15 on 2026-12-13, 5 at about 11:20.
- **Outage window:** 30 minutes after the internet returns. HA's spotcast sensor came back about 35 minutes after the internet that day, behind an HA restart, so 45-60 minutes may be safer.
- **Internet check targets:** `1.1.1.1` and `8.8.8.8` by ping, or a DNS lookup through the Pi-hole (it also catches "DNS down, ping fine").

## Tests (when built)

- Extend `test_watchdog_spotify_listed.sh`:
  - an outage, then "missing": restarts at once;
  - "missing" with no recent outage: still waits 15 minutes;
  - the cooldown still holds after an outage restart.
