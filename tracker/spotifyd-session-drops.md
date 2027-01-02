# spotifyd loses its Spotify session; the watchdog's restart cut the music
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** 1 evening (done); moving to a fixed release is minutes

#### Open items
- [ ] **Claude:** after the next real drop during music, check the log shows the watchdog waiting and then restarting (`journalctl -t spotifyd-watchdog | grep waiting`)
- [ ] **Claude:** when a spotifyd release ships with librespot's reconnect fix (PR #1871 merged), install it on xero and the Pi and check the drops no longer need a restart
- [ ] **Pramod:** say when to turn the Pi's spotifyd back on (off since 2027-01-02; steps in `projects/spotifyd/README.md`)

**Why:** on 2026-12-18 a 17-minute song on xero stopped partway.
**State:** both watchdogs now wait for the music to stop, on xero and the Pi. The drops themselves continue until upstream ships a fix.
**Code:** `projects/spotifyd/` - trap and details in its README.

#### Cause
| Step | What happened |
|---|---|
| 19:30:33 | Spotify's server closed the connection at librespot's 60-second keep-alive (20 of 20 drops on xero were a whole number of minutes after login) |
| after that | librespot 0.8.0 did not notice, so spotifyd never logged back in |
| 19:40:01 | `spotifyd-watchdog` restarted it. HA showed `playing` until 19:39:56, so the restart most likely cut the song |

- **Ruled out:** the patched build on xero (the Pi's official build drops too), xero's network link. HA and Spotcast are not involved.

#### Decisions
- **Wait while playing, 60 minutes at most** (user, 2026-12-18: needs a time limit so a stuck player can't block the restart).
- **"Playing" is read from the audio output,** not from Spotify, whose view is stale once the session is dead.
- **Released versions only:** wait for a release rather than build PR #1871.

#### Log
- **2026-12-18:** diagnosed; `spotifyd_playing.sh` added and used by both watchdogs; deployed to the Pi. Stubbed tests pass; the playing check was tried on both hosts with a silent stream. Not yet seen in a real drop.
- **2027-01-02:** the Pi's spotifyd turned off for some time (user: music started by accident, several false triggers); xero's stays on. Undo steps in the project README.
