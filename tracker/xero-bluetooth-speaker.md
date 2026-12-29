# xero's speaker over Bluetooth instead of AUX
**Status:** Backlog
**Priority:** P2
**Cost:** ₹0
**Effort:** ~1 evening

#### Open items
- [ ] **Pramod:** move things so the AUX cable reaches from xero's audio adapter to the speaker, then say "start the AUX setup". If xero itself has to move, shut it down first (its SSD is loose)
- [ ] **Pramod:** read the output rating on the mini UPS that powers xero (volts and amps) and tell Claude; below 12V 3A makes weak power a real suspect for the Bluetooth and USB faults
- [ ] **Claude, once the cable is in place:** build the AUX plan below
- [ ] **Together, after it is built:** put the speaker on AUX once, leave it a night with no music, check it is still awake. If it slept: Bluetooth transmitter on the audio adapter (not priced)
- [ ] **Claude, after xero's next restart:** check `builtin-bluetooth-off.service` ran at boot

**Why:** xero's speaker (Portronics Apollo One) kept going silent while spotifyd "played", and the fix each time was reseating its AUX cable by hand. The user wanted no buttons or cables. The speaker boots into Bluetooth mode, and AUX comes back only with its M button or a replug.
**State:** reopened 2026-12-29. xero's Bluetooth chip is faulty and kept off ([incident](../docs/incidents/2026-12-27-xero-bluetooth-chip-took-usb-down.md)), so the speaker is back to AUX and its old problem: it sleeps when idle and needs a hand to wake.
**First outcome:** 2026-11-14 - xero plays to it over its own Bluetooth instead. Details and traps: `projects/spotifyd/README.md`.

#### What changed
| Piece | What |
|---|---|
| Pairing | Apollo One `0D:67:1F:80:92:22` paired and trusted on xero's `hci0`; PipeWire default sink |
| Reconnect (cron, every minute) | `projects/spotifyd/bt_speaker_reconnect.sh` |
| Reconnect on voice "play" | `bt-speaker-mqtt.service` on xero + a step in `spotify_library.py`'s generated automation (MQTT `bt_speaker_xero/connect` -> `/state`) |
| HA slider "xero Speaker Volume" | `volume-mqtt` drop-in now `VOLUME_DEVICE=pipewire` (follows the default sink, not USB card 1) |

#### AUX plan (not started)
| Piece | Today | Change |
|---|---|---|
| Keep the speaker awake | Nothing; it sleeps when idle | A very faint sound on the USB adapter all the time. Unknown whether the speaker counts it as a signal |
| Voice "play", living room | `spotify_library.py` waits for Bluetooth, then says "The living room speaker isn't connected" | Drop the wait; regenerate `packages/spotify_songs.yaml` |
| Play button, living room | `packages/play_button.yaml` waits for Bluetooth, then stops silently | Drop the wait |
| Spoken replies | `voice_reply_mqtt.py` `speaker_ready()` drops them unless the Bluetooth speaker is the default sink | Leave `BT_SPEAKER_MAC` unset on xero (`install_voice_reply.sh`) |
| Reconnect | `job-bt-speaker-reconnect` every minute, `bt-speaker-mqtt.service` | Stop both; update `endpoints.toml`, `jobs.toml`, `docs/hardware.md` |

- **Accepted with AUX:** xero cannot tell whether the speaker is on or set to AUX, so a "play" can run silently.

#### Log
- 2026-11-14: a tone on the AUX line was not heard: the speaker was in Bluetooth mode, and signal does not switch it. Found it advertising over Bluetooth from xero, paired it; tone and Spotify (via spotcast) played on it. Volume 18%.
- 2026-11-14: tested by disconnecting on purpose: the script reconnects in ~4s and restores the default sink; a typed "play sasa to sasa ki kapoos jasa" reconnected and played in ~5s (20s before replacing `bluetoothctl --timeout` with polling). HA slider reads the Bluetooth volume (18).
- 2026-11-18: the speaker "kept disconnecting": WirePlumber 0.4's `with-logind` dropped Bluetooth audio at every ssh logout and brought it back at the next login (the 19:00 voice "play" started music before the speaker was back). Turned it off: `projects/spotifyd/install_wireplumber_bt.sh`. The user plans to replace the Apollo One with a wired speaker soon.
- 2026-12-29: built-in Bluetooth given up: it hung again 20 h after an unplug fixed it, and on 12-27 it took the backup HDD's USB down. The user put the HDD first and ruled out an older kernel (security fixes). Findings: [incident 2026-12-27](../docs/incidents/2026-12-27-xero-bluetooth-chip-took-usb-down.md).
- 2026-12-29: user chose AUX for now, to be built later. Plan written from the current code; nothing changed on xero.
- 2026-12-29: could something other than xero play to the speaker? **Bedroom Pi 3B:** sees the Apollo One, but at -87 to -92 dBm, too weak for music (scan only, not connected; its Bluetooth put back off). **Own ESP32s:** WROOM-32, no PSRAM, cannot run squeezelite-esp32. **Pi Zero 2 W next to the speaker** (₹1,500 at Silverline, plus an SD card; the spare Pi supply fits) would run the same spotifyd off xero's USB: an option, not decided.
