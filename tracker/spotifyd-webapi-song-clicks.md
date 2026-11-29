# HA Spotify card: song clicks fail with "403 Restriction violated"
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** 1 evening (done); switching back to a release is minutes

#### Open items
- [ ] **Claude:** when a spotifyd release ships with librespot's Web API fix (PR #1875 / #1870 merged), put the official binary back on xero and drop `build_spotifyd_webapi_fix.sh` - releases only from then on (user, 2026-11-29)

**Why:** clicking a song in HA's Spotify card (`media_player.spotify_pramod`, Liked Songs → song) failed with `Failed to perform the action media_player/play_media. Player command failed: Restriction violated`. Playing a whole playlist or Liked Songs still worked.
**Code:** `projects/spotifyd/` - trap and rollback in its README.

#### Cause
- HA plays a single song as a Web API play with `uris: [track]`. Spotify hands the device a `spotify:webapi:<id>` context.
- librespot 0.8.0 (inside spotifyd 0.4.2, the newest release) tries to resolve that context, gets 400, and the play fails. Spotify reports it to HA as 403.
- Not the songs (all playable in IN), not a stale session (a restart did not help).

#### Fix (2026-11-29)
| Step | What |
|---|---|
| Build | `build_spotifyd_webapi_fix.sh`: spotifyd 0.4.2 + PR #1875's one-line change to librespot-connect, one core, 85°C guard; 11 min, peak 67°C (Prometheus) |
| Install | `install_spotifyd_xero.sh`; official build kept at `~/.local/bin/spotifyd.prev` |
| Verified | a bare `uris: [track]` Web API play to xero loaded the track (was failing before) |
| Not done | the Pi still runs the official build, so song clicks played to it still fail |

#### Log
- **2026-11-29:** diagnosed, patched build installed on xero and verified with a direct Web API play. User accepted the unreviewed patch this once; future upgrades use released versions only.
- **2026-11-29:** user confirmed clicking a song in HA's Spotify card now plays on xero.
