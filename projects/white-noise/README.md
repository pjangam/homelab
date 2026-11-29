# White noise (Home Assistant switch)

A `sox`-generated brown-noise track for the bedroom, exposed to HA as
`switch.white_noise` over MQTT. The switch, its MQTT bridge and the volume
bridge are `systemd --user` units; the physical buttons that also drive it are
in [`scripts/pi-buttons/`](../../scripts/pi-buttons/README.md).

> **Spoken voice replies share the Pi's volume control (since 2026-11-18):** the
> reply bridge (`projects/voice-assistant/voice_reply_mqtt.py`) sets `PCM` to a
> preset for each bedroom reply and restores it. It never plays while
> `white-noise` is active, activating or deactivating, and if white noise
> started during a reply it puts PCM at `WHITE_NOISE_LEVEL` instead of the
> saved level. "Play X" said in the bedroom is refused while white noise is on.

> **Host:** the wol-sender Pi (`192.168.1.124`) since 2026-09-24, installed
> by `deploy_audio_pi.sh` (run on xero). xero's disabled copies of the two
> white-noise units were removed on 2026-11-29; xero keeps only its own
> `volume-mqtt` (xero speaker slider) and `spotifyd`.

| | |
|---|---|
| **HA entity** | `switch.white_noise` (MQTT discovery, no YAML) |
| **Topics** | `whitenoise/set`, `whitenoise/state`, `whitenoise/available` (retained) |
| **Bridge** | `white-noise-mqtt.py` + `.service` (`uv run --script`) |
| **Player** | `white-noise.service` - `sox` brown noise with a 60s software fade. The repo copy carries xero's old `card 1 Speaker 59%`; `deploy_audio_pi.sh` rewrites it for the Pi (`Headphones` / `PCM` / 91%) |
| **Volume (Pi)** | `volume-mqtt.py` + `.service` -> `number.server_volume`, topics `volume/*`, the Pi's 3.5mm jack (drop-in written by `deploy_audio_pi.sh`) |
| **Volume (xero)** | same script + `volume-mqtt-xero.conf` drop-in -> `number.xero_speaker_volume`, topics `volume_xero/*`, xero's speaker (card 1 `Speaker`). Since 2026-11-07; install steps in the conf's header |
| **Skip tonight's auto-off** | `skip_white_noise_auto_off_tonight.sh` |
| **Deploy to the Pi** | `deploy_audio_pi.sh`, `install_audio_packages_pi.sh` |


How the HA white noise switch works, end to end:

1. **HA MQTT switch** — `switch.white_noise` is created via MQTT discovery (no YAML entity config needed); toggling it publishes `ON`/`OFF` to `whitenoise/set` on Mosquitto on xero (`192.168.1.123:1883`, container `mosquitto`); the Pi's bridges reach it through `MQTT_HOST`, written by `deploy_audio_pi.sh`
2. **MQTT bridge** (`projects/white-noise/white-noise-mqtt.py`) — a `uv run --script` (deps declared inline, no venv to manage) that subscribes to `whitenoise/set`, translates it into systemctl calls, and publishes retained state/availability back to `whitenoise/state` / `whitenoise/available` so HA reflects reality instantly instead of polling (`projects/white-noise/white-noise-mqtt.service`)
3. **systemctl** — starts/stops the `white-noise` user service (`projects/white-noise/white-noise.service`), which runs `sox` (`play -n -q synth brownnoise fade t 60`, `sudo apt install sox`) directly. SoX's own `fade` effect ramps volume in over ~60s in software — no wrapper script needed. The unit's `ExecStartPre`/`ExecStop` pin the Pi's ALSA `PCM` control (card `Headphones`, the 3.5mm jack into the speaker's AUX) to a fixed 91% (about 63 dB at the bed; the jack clips past ~97%, see the header of `deploy_audio_pi.sh` for the level and fade steps) and do a quick ~1.2s ALSA ramp-down before killing the process on stop, so it doesn't cut out abruptly. This is the point to tune if you want a different fade timing or volume range. It also pauses Spotify first with `playerctl -p spotifyd pause` (`sudo apt install playerctl`) so white noise never starts over music; when spotifyd has no active Connect session it has no MPRIS player to pause, and the journal's "No players found" from that line is expected. `projects/white-noise/test_white_noise_pauses_spotify.sh` checks it end to end with a real playing track (it makes sound for ~20s).

Both `white-noise.service` and `white-noise-mqtt.service` are `systemd --user` units, so linger must be on for `pramod` on the Pi (it is) — otherwise they die whenever the login session they started under ends, and the HA switch silently stops responding (this bit us once: see git history).

**Install / reinstall** (run on xero; copies the units to the Pi and rewrites the paths and ALSA lines):
```bash
projects/white-noise/deploy_audio_pi.sh            # headphones jack (current)
ssh pramod@192.168.1.124 'systemctl --user enable --now white-noise-mqtt volume-mqtt'
```

**Starting/stopping directly (bypassing HA/MQTT):**
```bash
ssh pramod@192.168.1.124 'systemctl --user start white-noise'   # fades in, pins volume to 91%
ssh pramod@192.168.1.124 'systemctl --user stop  white-noise'   # fades out, kills sox, resets volume to 91%
```
Always go through `systemctl`, never run the `ExecStartPre`/`ExecStop` lines from `white-noise.service` by hand — `kill $MAINPID` in the `ExecStop` line only works because systemd injects `$MAINPID` when it runs that line as part of stopping the unit. Run standalone in a shell, `$MAINPID` is empty, so `kill ""` silently no-ops and `sox` keeps playing — it looks like the stop "didn't take" or "restarted" when really it just never stopped.

**Debugging the HA switch:**
```bash
ssh pramod@192.168.1.124 'systemctl --user status white-noise white-noise-mqtt'   # bridge active; player active only while on
ssh pramod@192.168.1.124 'journalctl --user -u white-noise-mqtt -n 50'             # bridge logs (if the Pi keeps a user journal)
docker exec mosquitto mosquitto_sub -h localhost -p 1883 \
  -u homelab -P "$(grep MQTT_PASSWORD .env.mqtt | cut -d= -f2)" -t 'whitenoise/#' -v
```
The last command (on xero) should show one retained `whitenoise/available online` and one `whitenoise/state ON`/`OFF` — if `available` keeps flapping `offline`/`online` every few seconds, HA will show the switch as unavailable on and off, and presses made during an "offline" blip get dropped. That flapping is exactly the same reconnect-loop bug documented for `toggle-button-mqtt.py` in [`scripts/pi-buttons/README.md`](../../scripts/pi-buttons/README.md) (found again in `white-noise-mqtt.py` on 2026-08-31 and fixed the same way).

