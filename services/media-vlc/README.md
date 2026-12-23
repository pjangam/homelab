# media-vlc (xero speaker in Home Assistant)

An always-running VLC on xero that Home Assistant drives as a media player, so the Media panel (Radio Browser, voice clips, local media) can play out of xero's Bluetooth speaker. Spotify there still goes through spotifyd; this is for everything that is not Spotify.

| What | Where |
|---|---|
| Host | **xero** |
| Runs as | `systemd --user` unit `media-vlc` (linger on), `Restart=always` |
| Chain | HA VLC integration (`vlc_telnet`) -> telnet `127.0.0.1:4212` -> `cvlc` -> PipeWire default sink -> Portronics Apollo One (Bluetooth) |
| HA entity | `media_player.xero_speaker`, "xero speaker", area Living Room; card in the Home dashboard's Media players view |
| Secret | `~/.config/media-vlc.env` (`VLC_TELNET_PASSWORD`, 600, made by `install.sh`); the same password is in HA's VLC config entry |
| After a change | `services/media-vlc/install.sh` (copies the unit, restarts it). New password: delete the env file, re-run, then re-enter it in HA (Settings > Devices > VLC > Reconfigure) |

| File | What |
|---|---|
| `media-vlc.service` | the unit; installed copy in `~/.config/systemd/user/` |
| `run.sh` | the `cvlc` command line (the unit runs it from the repo path) |
| `install.sh` | installs/updates the unit, creates the password file the first time |

#### Traps

- **`-I telnet` binds 0.0.0.0:** VLC 3.0.20's telnet wrapper ignores `--telnet-host`, and once `--lua-config` is given it also drops `--telnet-password`. `run.sh` uses `-I cli --lua-config "cli={host='telnet://127.0.0.1:4212',password=...}"` instead. Check with `ss -ltn | grep 4212`: it must say `127.0.0.1`.
- **Nested quotes in the unit:** systemd strips `\"` inside `ExecStart`, which broke the Lua config ("Error while parsing lua-config"). That is why the command lives in `run.sh`.
- **Speaker off = silent but "playing":** HA still shows the player when the Apollo is off or disconnected; `job-bt-speaker-reconnect` brings it back within a minute.
- **Voice replies do not pause it:** a spoken reply (`voice-reply-vlc`, a separate VLC) plays over the radio.
- **Moving this folder** breaks the installed unit's `ExecStart` path: re-run `install.sh` from the new place.
