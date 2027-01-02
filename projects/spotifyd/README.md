# spotifyd (headless Spotify Connect)

Spotify Connect with no GUI, so HA scripts and the phone can play to the
bedroom speaker. It runs on **both** hosts: the wol-sender Pi (`raspberrypi`,
the bedroom speaker, since the 2026-09-24 audio move; Play Bedroom Track
targets it; **off since 2027-01-02**, below) and xero (`xero`, enabled again
since 2026-10-27). The setup below is xero's, which is where it was first built.

| | |
|---|---|
| **Unit** | `spotifyd.service` (`systemd --user`, needs `loginctl enable-linger`) |
| **Boot race guard** | `wait_for_network.sh` (`-` prefixed in the unit, so a missed copy is silent) |
| **Login keeper (xero)** | `keep_login.sh`, second `ExecStartPre`: copies `~/.cache/spotifyd/zeroconf/credentials.json` to `~/.config/spotifyd/login-backup/` when it changes, restores it when missing. Cannot help when Spotify revoked the login |
| **Watchdog** | `watchdog_spotifyd.sh`, */5 on the Pi via `deploy_watchdog_pi.sh` |
| **Is it playing?** | `spotifyd_playing.sh [pid]`: exit 0 while spotifyd has an audio stream open (ALSA device or PipeWire stream), 1 = no or can't tell. Both watchdogs ask it before a restart; on the Pi it is installed by `deploy_watchdog_pi.sh` |
| **Is it advertising?** | `check_spotifyd_advertising.sh` (avahi over the LAN; `8 raspberrypi --remote` watches the Pi from xero) |
| **Does Spotify still list it?** | `check_spotify_listed.sh <name>` (HA's spotcast devices sensor - catches the dead-websocket state where it advertises but the app can't see it) |
| **Listed watchdog (xero cron, */5)** | `watchdog_spotify_listed.sh`: restarts xero's or the Pi's (over ssh) spotifyd when Spotify has lost it for 15min - **at once within 60min of the internet coming back** (since 2026-12-13; runs without internet are skipped) - once an hour at most; tested by `test_watchdog_spotify_listed.sh` The outage rule: `plan-listed-after-outage.md` (flow diagram `listed_after_outage.svg`, rendered by `render_diagrams.sh`). Since 2026-12-13 it escalates to `projects/claude-auto-remediation/triage.sh` when a restart fails, or when a device is still missing after an earlier restart (read-only Claude diagnosis in Discord `#incidents`; no-op if disarmed) - not when xero is logged out of Spotify, where the health check alert already gives the fix. |
| **Is xero logged in to Spotify?** | `check_spotifyd_logged_in.sh` (exit 1 = logged out since spotifyd started); used by the health check and the listed watchdog |
| **Pi in the healthcheck** | `check_pi_spotifyd.sh`, called by `healthcheck.sh` for the "Homelab Spotifyd (wol Pi)" tile |
| **Dashboard tile** | `apply_spotifyd_advertising_dashboard_tile.sh` |
| **xero's speaker: Bluetooth reconnect (cron, every minute)** | `bt_speaker_reconnect.sh`: connects the Portronics Apollo One if it is not, and makes it PipeWire's default output; `--dry-run` reports only. Log: `~/code/homelab/bt-speaker-reconnect.log` |
| **xero's speaker: reconnect on voice play** | `bt_speaker_mqtt.py` as `bt-speaker-mqtt.service` (`systemd --user`): HA publishes `bt_speaker_xero/connect`, it reconnects and answers on `bt_speaker_xero/state` |
| **Build for the Pi** | `build_spotifyd_arm64.sh`, `build_spotifyd_on_pi.sh`, `install_raspotify_pi.sh` |
| **xero: patched build for HA song clicks** | `build_spotifyd_webapi_fix.sh` (one core, stops at 85°C) then `install_spotifyd_xero.sh` (keeps `~/.local/bin/spotifyd.prev`) |

### The Pi's spotifyd is off (2027-01-02)

- **Why:** music kept starting by accident (user). Off for some time, not for good. xero's is unchanged.
- **What is off:** the Pi's `spotifyd.service` (disabled), its watchdog cron line (commented out), and xero's restarts and alerts for it (the file `pi_spotifyd_off`).
- **Does not work meanwhile:** anything that plays Spotify in the bedroom, such as Play Bedroom Track. White noise is separate and still works.
- **The "Homelab Spotifyd (wol Pi)" tile** reads OK while it is off; it is not being checked.

Turn it back on, from xero:
1. `ssh 192.168.1.124 'systemctl --user enable --now spotifyd'`
2. `ssh 192.168.1.124 crontab -e` and uncomment the `watchdog_spotifyd.sh` line
3. `git rm projects/spotifyd/pi_spotifyd_off` and commit

### Trap: the connection to Spotify drops, and the watchdog's restart cut the song (2026-12-18)

- **Symptom:** `Connection to server closed` in the log, then no new `Authenticated as`. Several times a day, on both hosts.
- **Cause:** Spotify's server hangs up at librespot's 60-second keep-alive (20 of 20 drops on xero came a whole number of minutes after login). librespot 0.8.0 only notices when some event wakes its control loop, so it often never logs back in. Upstream: librespot PR [#1871](https://github.com/librespot-org/librespot/pull/1871), unmerged as of 2026-12-18. Not the network, not HA, not Spotcast.
- **What cut the music:** most likely `watchdog_spotifyd.sh`, restarting a spotifyd that was still playing.
- **Rule since then:** neither watchdog restarts a spotifyd that is playing. They re-check every 5 min and restart once the music stops or is paused, or after 60 min of waiting (`PLAYING_MAX_MIN`).
- **While waiting:** app controls may not respond, the next song may not load, and after 30 min `healthcheck.sh` can alert "Spotify has forgotten ..." although no restart was tried yet.
- **See it:** `journalctl -t spotifyd-watchdog -t spotify-listed-watchdog | grep waiting`
- **After changing** `watchdog_spotifyd.sh` or `spotifyd_playing.sh`: run `deploy_watchdog_pi.sh`. xero runs them from the repo.

### Trap: clicking a song in HA's Spotify card gives "403 Restriction violated" (2026-11-29)

- **Symptom:** `Failed to perform the action media_player/play_media. Player command failed: Restriction violated`. Playlists, albums and Liked Songs as a whole still play.
- **Cause:** HA plays a single song as a Web API play with `uris: [track]`. Spotify sends the device a `spotify:webapi:<id>` context, librespot 0.8.0 (in spotifyd 0.4.2, the newest release) tries to resolve it, gets 400 and fails. spotifyd logs `Client specified an invalid argument { 400 }` then `failed to handle request: Invalid state { context is not available. type: Default }`. A restart does not help.
- **Not it:** the songs (Spotify reports them playable in IN) or a stale session. The `couldn't load context info` warning alone is harmless - it also appears on plays that work.
- **Fix:** librespot PR [#1875](https://github.com/librespot-org/librespot/pull/1875) (also #1870), unmerged as of 2026-11-29. `build_spotifyd_webapi_fix.sh` builds 0.4.2 with it. Drop the patched build once a spotifyd release includes it.
- **Rollback:** `install -m 755 ~/.local/bin/spotifyd.prev ~/.local/bin/spotifyd && systemctl --user restart spotifyd`
- **The Pi** still runs the unpatched build; song clicks played to it fail the same way.


Running spotifyd as a Spotify Connect daemon — no GUI needed.

### xero's speaker over Bluetooth (2026-11-14 to 2026-12-28, off since)

**Off now:** xero's Bluetooth chip is faulty and kept off, so sound goes to the USB audio adapter (AUX). Why, and what was tried: [incident 2026-12-27](../../docs/incidents/2026-12-27-xero-bluetooth-chip-took-usb-down.md). The setup below is how it worked, and applies again if Bluetooth returns.

| | |
|---|---|
| **Speaker** | Portronics Apollo One, `0D:67:1F:80:92:22`, paired and trusted on xero's Intel Bluetooth (`hci0`) |
| **Why not AUX** | It boots into Bluetooth mode. AUX comes back only with its M button or a cable reseat; audio on the line does not switch it (tested 2026-11-14), so "plays but silent" needed a hand every time |
| **Path** | spotifyd -> ALSA `default` -> PipeWire (pipewire-alsa) -> default sink = the Apollo One |
| **Volume** | `wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.18`, or HA's "xero Speaker Volume" slider (`volume-mqtt` with `VOLUME_DEVICE=pipewire`) |
| **Fallback** | When the speaker is away, PipeWire falls back to the USB adapter (card 1); the reconnect script sets the speaker back as default |

Install on xero (already done 2026-11-14):
1. `bluetoothctl pair 0D:67:1F:80:92:22 && bluetoothctl trust 0D:67:1F:80:92:22` (speaker on, in Bluetooth mode)
2. Every minute: `job-bt-speaker-reconnect` in `projects/jobs-dashboard/jobs.toml` (cron until 2026-11-19), log `bt-speaker-reconnect.log`
3. `cp projects/spotifyd/bt-speaker-mqtt.service ~/.config/systemd/user/ && systemctl --user daemon-reload && systemctl --user enable --now bt-speaker-mqtt`
4. `projects/spotifyd/install_wireplumber_bt.sh` (since 2026-11-18): turns off WirePlumber's `with-logind`, so Bluetooth audio stays up with nobody logged in, and never suspends the speaker's output

**Rule: nothing scheduled touches playback** (user, 2026-12-11). One Spotify account plays in one place, so a pause, play or transfer from a job would stop music on the phone or in the car. A person's command at home (satellite, play button, tile) may take the music over - that is accepted. Jobs and watchdogs may only read Spotify's device list, restart spotifyd on their own host, or reconnect Bluetooth. Checked 2026-12-11:
- `bt_speaker_reconnect.sh`, `watchdog_spotifyd.sh`, `watchdog_spotify_listed.sh`, `keep_login.sh`, `healthcheck.sh`, `sync_spotify_songs.sh`: no play/pause/transfer calls. A restart only stops music that was playing on that spotifyd itself.
- "White noise auto-off at night" only stops white noise; white noise's own `playerctl -p spotifyd pause` acts only when that host's spotifyd is the active device.

Traps:
- **WirePlumber dropped Bluetooth at every ssh logout** (until 2026-11-18): with `with-logind` on (the default) it runs the Bluetooth monitor only while a login session is active. The speaker "kept disconnecting" and only came back at the next ssh login; reconnect tries failed with `a2dp-sink profile connect failed ... Protocol not available`, and a voice "play" started music with no speaker. Fixed by step 4.
- **xero's built-in Bluetooth chip is faulty: keep it off, use AUX** (Intel 7265, USB `8087:0a2a`). It hangs and drops off USB since 2026-11-20. On 2026-12-27 its reset loop ran 46 min and took the whole USB controller down (`HC died`), backup HDD included.
  - **Off for good:** `sudo projects/spotifyd/install_builtin_bluetooth_off.sh` (`builtin-bluetooth-off.service` turns off only the chip's port, at every boot). `--undo` turns it back on. If some other device ever appears on that port, the unit fails on purpose instead of switching it off: run `--undo`.
  - **It cannot be replaced:** the module is soldered to the board (M.2 1216, see `docs/images/xero/board-underside.jpg`).
  - **The speaker is on AUX;** xero falls back to its USB audio adapter by itself. A USB dongle would work but shares xero's only USB controller with the backup HDD, which matters more (user, 2026-12-29).
  - **Suspects, what was tried, community reports, when to try again:** [incident 2026-12-27](../../docs/incidents/2026-12-27-xero-bluetooth-chip-took-usb-down.md). Only unplugging xero ~10s freed the chip, for ~20 hours.
  - **Looping now?** The health check alerts within ~15 min (`projects/healthcheck/check_bluetooth_drops.sh`; run it by hand, no output = healthy). It does not notice a chip that hangs and goes quiet.
  - **HA's Bluetooth integration is disabled** (2026-12-27): it scanned for BLE devices nonstop on `hci0` and nothing in HA used it. Not the cause, the chip hung again without it, but leave it off: it would do the same to a dongle.
- **Short sounds were swallowed** (until 2026-11-18): PipeWire suspends an idle sink after 5s, and waking the Bluetooth stream ate the first ~1-2s, so a spoken reply came out as a blip. Step 4's file also sets `session.suspend-timeout-seconds = 0` on `bluez_output.*`. Check: `pw-dump <sink id> | grep '"state"'` reads `idle` (not `suspended`) after the first sound.
- **Connected but silent: restart the speaker** (seen 2026-11-25): a voice "play" started music, but the speaker made no sound. xero saw nothing wrong: A2DP connected, default sink 76%, not muted, the stream running in `pw-top`, and even a tone sent straight to the speaker was silent. Dropping and reconnecting from xero (`bluetoothctl disconnect` / `connect`) did not help; power-cycling the speaker did. Nothing on xero can detect this, so `bt_speaker_reconnect.sh` won't catch it. If it keeps happening, suspect the speaker's auto-off or power saving. The fix from xero's side is the power servo, [`tracker/speaker-power-servo.md`](../../tracker/speaker-power-servo.md) (P2 since 2026-11-25).
- **`bluetoothctl --timeout N connect` always takes N seconds**, even after connecting. The script polls `bluetoothctl info` instead; with the timeout a voice "play" took 20s, now ~5s.
- **cron has no session env**: `wpctl` needs `XDG_RUNTIME_DIR`, which the script sets.
- **One source at a time**: while xero holds the speaker, the phone cannot pair to it directly. Play to `xero` from the Spotify app instead.

### Original AUX setup (2026-08, superseded on xero)

The speaker used to be on the USB adapter's headphone jack (USB Audio Device / C-Media chip, card 1).

**Install:**
```bash
# download spotifyd binary from https://github.com/Spotifyd/spotifyd/releases
mkdir -p ~/.local/bin
mv spotifyd ~/.local/bin/spotifyd
chmod +x ~/.local/bin/spotifyd
```

**Config:** `~/.config/spotifyd/spotifyd.conf`
```toml
[global]
username = "your-spotify-email"
password = "your-spotify-password"
device_name = "xero"
device_type = "computer"
backend = "alsa"
device = "default"
volume_controller = "softvol"
bitrate = 320
cache_path = "/home/pramod/.cache/spotifyd"
no_audio_cache = true   # never false with max_cache_size: the limiter prunes all of cache_path, login included
```

**ALSA routing** (`~/.asoundrc`) — points `default` to card 1 (headphone jack):
```
defaults.pcm.card 1
defaults.ctl.card 1
```

**Systemd user service:** `~/.config/systemd/user/spotifyd.service`
```ini
[Unit]
Description=Spotifyd - Spotify Connect daemon
After=network-online.target sound.target

[Service]
ExecStart=/home/pramod/.local/bin/spotifyd --no-daemon
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
```

**Enable:**
```bash
sudo usermod -aG audio pramod   # required — without this ALSA sees no devices
# log out and back in (or reboot) for group to take effect
systemctl --user enable --now spotifyd
```

**Usage:** "xero" appears as a Spotify Connect device in the Spotify app. Select it to play through the speakers.

**Volume:** see the Bluetooth table above (`wpctl`, or the HA slider).

**Troubleshooting:**
- **"xero" missing from Spotify, log never says `Authenticated as` after a restart** (2026-12-07 to 12-11) - spotifyd lost its saved login, `~/.cache/spotifyd/zeroconf/credentials.json` (a good start logs `Restoring previous login`). It still advertises on the LAN, but the hourly restarts from `watchdog_spotify_listed.sh` can't log it in; voice play fails with `Could not find media_player.xero_..._spotcast in the managed integrations`.
  - **Cause:** `max_cache_size` (added 2026-11-16). spotifyd 0.4.2 uses `cache_path` itself as librespot's audio folder, and the size limiter scans it recursively and deletes the oldest file first - the login, read only at startup, was the oldest. Fixed 2026-12-11: `no_audio_cache = true`, cap removed, plus `keep_login.sh`.
  - **If it still happens** (Spotify revoked the login): in the Spotify app on home Wi-Fi, pick **xero** once, then reload the spotcast config entry. The healthcheck says "xero logged out of Spotify" for this case.
  - **HA's own Spotify login** can be revoked too (refresh token `400`, 2026-12-08): Settings > Devices & services > Spotify > Re-authenticate. The healthcheck alerts "HA's Spotify login broken" after 30m.
- **Stuck "active" but throwing 429/websocket errors** - just restart it: `systemctl --user restart spotifyd`.
- **"xero" doesn't show up as a Connect device in the Spotify app** - check for a zeroconf/mDNS failure: `journalctl --user -u spotifyd -b | grep libmdns`. An `Setting up dns-sd failed: No such device (os error 19)` line means spotifyd's mDNS advertisement is silently failing on every startup (it logs this and keeps running normally otherwise, so nothing else looks wrong). Root cause found 2026-09-02: an orphaned Docker network interface (`docker network ls`, look for a bridge with 0 containers) broke libmdns's interface enumeration entirely. Remove the orphaned network (`docker network rm <name>`) and `systemctl --user restart spotifyd` - see `docs/incidents/2026-09-02-spotifyd-zeroconf-broken-by-orphaned-docker-network.md`.


## Plans

| File | What | Status |
|---|---|---|
| `plan-multiroom.md` | the same music in the bedroom and living room in sync (Snapcast + a second spotifyd "Everywhere") | proposed 2026-11-16, not built |
