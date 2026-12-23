# media-vlc (room speakers in Home Assistant)

An always-running VLC on xero and on the wol Pi that Home Assistant drives as media players, so the Media panel (Radio Browser, voice clips, local media) can play out of either room's speaker. Spotify still goes through spotifyd; this is for everything that is not Spotify.

| | xero (living room) | wol Pi (bedroom) |
|---|---|---|
| HA entity | `media_player.xero_speaker`, "xero speaker", area Living Room | `media_player.bedroom_speaker`, "bedroom speaker", area Bedroom |
| Telnet | `127.0.0.1:4212` (HA is on xero) | `192.168.1.124:4212` (LAN) |
| Output | PipeWire default sink: Portronics Apollo One (Bluetooth) | ALSA `default:CARD=Headphones` (dmix: mixes with spotifyd and voice replies) |
| `run.sh` from | the repo, `~/code/homelab/services/media-vlc/` | a copy in `~/homelab/services/media-vlc/` |

- **Runs as:** `systemd --user` unit `media-vlc` on each host (linger on), `Restart=always`.
- **Chain:** HA VLC integration (`vlc_telnet`) -> telnet -> `cvlc` -> the speaker. Media-panel items are fetched by VLC from HA's signed URLs.
- **Settings and secret:** `~/.config/media-vlc.env` on each host (`VLC_TELNET_PASSWORD`, `VLC_TELNET_HOST`, `VLC_OUTPUT`; 600, made by `install.sh` the first time). Each password is also in that host's HA VLC config entry.
- **Cards:** Home dashboard > Media players, under each room's heading.
- **After a change:** on xero, `services/media-vlc/install.sh xero` and `services/media-vlc/install.sh pi`. New password: delete the env file, re-run, then re-enter it in HA (Settings > Devices > VLC > Reconfigure).

| File | What |
|---|---|
| `media-vlc.service` | the unit; installed copy in `~/.config/systemd/user/` |
| `run.sh` | the `cvlc` command line (the unit runs it from the repo path) |
| `install.sh` | `xero` or `pi`: installs/updates the unit (the Pi over ssh), creates the env file the first time |

#### Traps

- **`-I telnet` binds 0.0.0.0:** VLC 3.0.20's telnet wrapper ignores `--telnet-host`, and once `--lua-config` is given it also drops `--telnet-password`. `run.sh` uses `-I cli --lua-config "cli={host='telnet://127.0.0.1:4212',password=...}"` instead. Check with `ss -ltn | grep 4212`: `127.0.0.1` on xero, `192.168.1.124` on the Pi, never `0.0.0.0`.
- **Nested quotes in the unit:** systemd strips `\"` inside `ExecStart`, which broke the Lua config ("Error while parsing lua-config"). That is why the command lives in `run.sh`.
- **Speaker off = silent but "playing":** HA still shows the player when the Apollo is off or disconnected; `job-bt-speaker-reconnect` brings it back within a minute.
- **Pi port is on the LAN:** password only, VLC cannot limit clients by address. `run.sh` waits up to 2 min for `192.168.1.124` at boot, else VLC would run with no telnet port.
- **Bedroom volume:** HA's slider is VLC's own volume, on top of the jack's ALSA `PCM` level (91%, `number.server_volume`). White noise is a separate stream; radio plays over it.
- **Voice replies do not pause it:** a spoken reply (`voice-reply-vlc`, a separate VLC) plays over the radio.
- **Moving this folder** breaks the installed unit's `ExecStart` path: re-run `install.sh` from the new place.
