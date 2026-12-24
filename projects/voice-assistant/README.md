# Voice assistant (HA Assist, local)

Voice control for lights, white noise, fans and the AC through Home
Assistant's built-in **Assist**. Fully local, not "smart": speech is matched
against a fixed set of commands for the entities exposed to Assist.

HA here is a plain Docker container, not HA OS, so voice add-ons cannot be
installed. That is very likely why an earlier attempt at a voice plugin never
worked. Each voice piece runs as its own container in `docker-compose.yml`,
connected to HA through the Wyoming integration.

## Architecture

Every part and what talks to what (source `architecture.puml`):

![Voice assistant architecture](architecture.svg)

Every decision one command passes through - which of the three handlers (4a/4b/4c above) runs, and where a command can end early (source `intent_routing.puml`):

![One voice command - every decision](intent_routing.svg)

One "Hey Jarvis, play faint" in the bedroom, step by step (source `sequence_play_song.puml`):

![Play a song, end to end](sequence_play_song.svg)

Edit the `.puml`, then run `render_architecture.sh` (PlantUML in Docker) and commit the `.svg`/`.png` with it.

## Pieces

| Piece | Where |
|---|---|
| Speech-to-text | `stt-fallback` container on `127.0.0.1:10300` (what HA's `stt.speech_to_phrase` points at) -> `speech-to-phrase` container (`127.0.0.1:10301` for direct tests). Legacy v1.4 (Kaldi) image: the newer Speech-to-Phrase ships only as an HA OS app. Why this one: "Choosing the speech-to-text" below; the proxy: "Marathi fallback" below. |
| Command matching | HA's own conversation agent (`prefer_local_intents` on), plus `packages/voice_commands.yaml` for what its built-in sentences do not cover |
| Text-to-speech | `piper` container, `127.0.0.1:10200`, voice `en_US-lessac-medium`. **Required, not optional** - see Gotchas. |
| Spoken replies | No speaker on the satellites: replies play on the room's own speaker (Pi jack / xero Bluetooth) through the `voice-reply` bridge, and music is paused at the wake word and resumed after - "Spoken replies and play button" below |
| Pipeline | The preferred "Home Assistant" Assist pipeline: `stt.speech_to_phrase` + `tts.piper` |
| Mic | Two ESP32 + INMP441 satellites on ESPHome (Voice Satellite in the bedroom, Voice Living Room), streaming audio to HA all the time; wake word **"Hey Jarvis"** (Dumbledore was live 2026-11-16 to 2026-12-07, dropped for false wakes, see "Two wake words") in the `openwakeword` container on xero, reached through `wake-proxy` (the boards are original ESP32s, no on-device wake word: see "Why the wake word runs on xero"). Also the HA phone app's Assist button. Wiring: `wiring.html` |

## Choosing the speech-to-text

**Speech-to-Phrase** has been in use since 2026-10-05 and was confirmed for songs on 2026-11-04. Whisper was benchmarked but never deployed. Constraints:
- **Free:** no paid or cloud speech-to-text (user, 2026-11-04).
- **Hardware:** xero's N5105 CPU, no GPU.
- **Speed:** a reply within about a second.

Timing per request on xero, using clean Google TTS clips of 1.4-2.8s. Real satellite audio does worse. Scripts: `bench_whisper.sh`, `bench_moonshine.sh`.

| Engine | Time per request | English song titles | Marathi ("aggobai dhaggobai") | Verdict |
|---|---|---|---|---|
| **Speech-to-Phrase** (Kaldi, closed vocabulary) | **~0.5s** | 15/16 random titles from the library | only through hand-made aliases ("ago by dhago by"), borderline with real voice | **in use**: fast, and it never invents a command |
| Whisper `tiny.en` | ~1.5s | wrong ("papercut" -> "people good") | garbled | too inaccurate |
| Whisper `base.en` | ~3s | mostly right ("papercut" -> "people gut") | garbled | slow, and still misses some |
| Whisper `small.en` / `distil-small.en` | 10-15s / ~9.5s | all right | garbled | far too slow |
| Moonshine `tiny` / `base` | 0.2-0.4s / 0.5-0.9s | like Whisper base | garbled | fast, but not accurate enough on its own |
| IndicConformer Marathi (AI4Bharat, int8 ONNX) | p50 0.7s, p95 1.4s | not meant for English (non-songs come out as nothing) | **28/30 right, 0 wrong** (Marathi and English TTS voices) | **fallback** for Marathi titles, live since 2026-11-15 (below) |

Why Speech-to-Phrase:
- **Speed:** it is the only accurate option fast enough on the N5105.
- **No made-up commands:** it can only return a phrase it was trained on (or nothing), so noise never becomes a wrong command. The cost is that it can't hear anything it wasn't trained on: every song title must be in the trained list, and Marathi needs aliases.
- **The English model fails on Marathi pronunciation.** Speech-to-Phrase uses Rhasspy's English Kaldi model (2021). Google's Marathi voice failed on every clip; real voice sits in between.

## Two wake words (`wake-proxy`, since 2026-11-16)

"Hey Jarvis" wakes both satellites (Dumbledore dropped 2026-12-07: 17 false wakes in one night, Hey Jarvis none; `EXTRA_WAKE_WORDS` is empty, the proxy stays so a word can be added back). No flashing: the boards only stream audio; wake words are detected on xero.

| Piece | What |
|---|---|
| `wake-proxy` container, `127.0.0.1:10400` (what HA's openWakeWord integration points at) | `wake_proxy.py`: HA asks for one wake word (the pipeline's `hey_jarvis`); the proxy adds `EXTRA_WAKE_WORDS` (empty since 2026-12-07) to the request and reports a Dumbledore detection back as `hey_jarvis`, which HA would otherwise drop ("Expected wake word ... skipping") |
| `openwakeword` container, `127.0.0.1:10401` | the detector; an extra word must be in its `--preload-model` list |
| Logs | `docker logs wake-proxy`: one line per detection with the word really heard - use it to count false wakes per word |
| Test | `wyoming_wake.py 127.0.0.1:10400 hey_jarvis clip.wav` (through the proxy) or `:10401` (direct) |

- **Tested 2026-11-16 with TTS clips:** "hey jarvis" detected; "dumbledore" detected for 2 of 6 synthetic voices (Google en-GB, Piper), none for the others - real voice is the test. "turn on the fan" not detected. Both satellites reconnected through the proxy; openwakeword CPU unchanged (~39% of one core), proxy ~6%.
- **Add or drop a word:** `EXTRA_WAKE_WORDS` in `docker-compose.yml` (and `--preload-model`), `docker compose up -d wake-proxy`.
- **Rollback:** point openwakeword back at `127.0.0.1:10400:10400` and remove `wake-proxy`.
- More wake words = more false wakes (each adds its own).
- **Threshold 0.9** (`--threshold` on `openwakeword`, default 0.5) since 2026-12-23, a trial: the 10:58 false wake that day peaked 0.89 (`score_wakes.sh`: 0.39-0.89 across alignments, 3 of 8 over 0.8). 0.8 from 2026-12-16, 0.6 from 2026-12-12, after false wakes started music in both rooms. One setting for both rooms (one detector).
  - **If real wakes get missed at 0.9:** back to 0.8. The real fix is the verifier below; once it is on, the threshold goes back to 0.8.
  - **Why 0.8:** 27 saved wakes (2026-12-13 to 16) were scored with `score_wakes.sh` and transcribed. Only 3 clearly contain "Hey Jarvis", and those pass 0.8 at every frame alignment; at 0.85 one starts to slip. It should cut false wakes by about a third, not stop them.
  - **Re-checking at 8 alignments is too slow on xero** (6-12 s, 2026-12-16), so a live check on that is not usable. Re-measured 2026-12-23 with `bench_wake_recheck.sh`, models kept loaded: the wake model is ~0.01 s, the shared feature extractor (melspectrogram + embedding) ~0.8 s per alignment for 2 s of audio, whatever the tail length - so even one extra alignment adds ~1 s to every real wake, 4 add ~3.5 s. Run `score_wakes.sh` when nobody is using voice: it loads the CPU.
  - **The score depends on where the 80ms frames start:** the same clip can peak at 0.4 or 0.95, which is why a higher threshold alone cannot separate them. False wakes usually pass at only some alignments, real ones at all, and needing all 8 alignments kept the 3 real ones and stopped 23 of the other 24 offline, at 0.7.
  - **Do not use `--trigger-level=2`:** the detector never resets its count, so two lookalike frames hours apart still add up to a wake.

### Wake verifier (built 2026-12-24, waiting for training samples)

False wakes keep coming from conversation and phone media with no "Hey Jarvis" in them, and they score as high as real ones (4 of 5 on 2026-12-23/24 peaked 0.92-1.00), so no threshold separates them. openWakeWord's answer is a per-home **verifier**: a logistic regression on the same 16x96 embedding window the wake model just scored, trained on this house's real "Hey Jarvis" vs its false wakes. It runs on embeddings already computed: no added delay.

| Piece | What |
|---|---|
| `wake_verifier.py` | `openwakeword`'s entrypoint (compose `entrypoint:`): the image's stock server, its handler subclassed. Checks each wake against `wakewords/verifiers/<word>.json`, and logs every frame scoring over 0.3 |
| `~/voice-windows/<day>.f32` + `.csv` | that log: the exact window (1536 float32) + time, score, verifier score, decision (`below`, `pass`, `verified`, `rejected`, `would-reject`). Kept 60 days, capped 20k rows a day. The training data |
| `mark_training.sh start "who" / stop` | brackets a session of real "Hey Jarvis"; `stop` appends a `positive` range to `verifier_labels.txt` |
| `verifier_labels.txt` | real ("positive") and "skip" time ranges. Everything else counts as not-real, except wakes followed by a real command clip (left out) |
| `train_verifier.sh [--write]` | trains in the container, prints a cross-validated report (real accepted / false accepted per verifier threshold); `--write` installs the model and restarts `openwakeword` |

Steps (in order):
1. Record: `mark_training.sh start "<who>, <room>"`, each person says "Hey Jarvis" ~20 times near the satellite, a few seconds apart, from different spots and volumes, then `mark_training.sh stop`.
2. `train_verifier.sh`: read the report. It needs 10+ real events; it picks the highest verifier threshold that keeps 95% of real ones and lists the false wakes it would still let through.
3. `train_verifier.sh --write`; check `docker logs openwakeword | grep verifier` shows it loaded.
4. Watch a few days (`grep -c rejected ~/voice-windows/*.csv`, real wakes in `~/voice-clips`), then lower `--threshold` back to 0.8 and retrain with `WAKE_THRESHOLD=0.8` (the default).

- **Shadow mode:** `VERIFY_MODE=log` in compose logs `would-reject` without blocking.
- **Off:** delete `wakewords/verifiers/hey_jarvis.json` and `docker restart openwakeword` (stock behaviour); or remove the compose `entrypoint:` for the stock server.
- **Someone gets ignored:** another session for them (step 1), retrain.
- **Image updates:** the entrypoint imports the stock handler; if `docker logs openwakeword` shows an import error after an update, remove `entrypoint:` until fixed.
- **Bootstrap negatives:** the 2026-12 archive (minus the 12-16 18:4x test session, mixed real and test) and the false wakes in `~/voice-clips` before the log began, scored offline at 4 alignments.

### Unrelated talk starts a song (open, 2026-12-16)

- **Why:** Speech-to-Phrase knows only our commands and ~550 song titles and returns the closest one, so talk after a wake can come out as "play <title>". Seen: a cut-off "hey jarvis" -> "play ayyayyo", conversation -> "play hey you".
- **Done:** "hey jarvis" is itself a phrase that does nothing (`voice_wake_word_repeated`). Catches a clean repeat only.
- **Idea:** before a "play ..." runs, have `stt_fallback.py` confirm it with its second recogniser (IndicConformer). Adds ~1-3 s to songs only.

### Voice clips (since 2026-12-23) - use these first

| What | Where |
|---|---|
| Saved by | `wake_proxy.py` (the 10s before each detection) and `stt_fallback.py` (each command), through `clips.py` - they see every byte HA sends to openwakeword and Speech-to-Phrase |
| Files | `~/voice-clips/<YYYY-MM-DD>/<HHMMSS>-1-wake-<word>.wav` and `<HHMMSS>-2-command-<transcript>.wav` on **xero**, local time |
| Kept | 3 days (`CLIPS_KEEP_DAYS`), pruned by the proxies on each save. In no backup |
| Satellite | not in the name: match the time to `tools/ha-diag/pipeline_runs.py` (`satellite_id`) |
| Play | HA: Stats dashboard > **Voice clips** button (Media panel, `media_dirs: voice_clips` in `configuration.yaml`, read-only mount in `docker-compose.yml`), plays in the browser/phone. On xero's speaker: `pw-play ~/voice-clips/<day>/<file>.wav` |

- **Why not HA's recording:** HA's writer thread quits for good after 5s with no audio (`queue.get(timeout=5)`, `assist_pipeline/run.py`). One WiFi hiccup and the rest of the run, wake and command included, is never written; the cleanup then deletes the half-run. That lost the 2026-12-23 10:21 false wake ("play lagi aaj sawan ki").
- **A clip never blocks the pipeline:** saved after the answer is forwarded; a failed save is only logged.

### Debug recordings (on since 2026-12-12; lossy, see above)

| What | Where |
|---|---|
| Recording | HA `assist_pipeline: debug_recording_dir: /voice_recordings` in `HOMEASSISTANT_CONFIG/configuration.yaml` (untracked) |
| Files | `~/voice-recordings/<device id>/Home Assistant/<run>/` on **xero** - both satellites stream to HA, the Pi only plays sound. `00_wake-*.wav` = the 10s before the wake word fired, `01_stt-*.wav` = the command |
| Device ids | living room `081d56f0816eaa3a2c13c881fd1d3684`, bedroom `f201def98beb10329a75b755eccf06a6` |
| Pruning | job `voice-recordings-prune` every 5 min: `prune_recordings.sh` runs `prune_recordings.py` **inside the `homeassistant` container**, because HA writes the files as root (run as pramod, every delete failed until 2026-12-13): deletes runs with no wake, trims wake files to their last 10s, deletes runs older than 3 days |
| Find one | `ls -lt ~/voice-recordings/*/*/` and match the time to `docker logs wake-proxy` / `tools/ha-diag/pipeline_runs.py` |

- **Kept out of `HOMEASSISTANT_CONFIG` on purpose:** in 2026-10 the folder sat there, every daily HA backup carried it (0.04 -> 2.8GB in three days) and it filled Dropbox. `~/voice-recordings` is in no backup.
- **A live run's wake file grows** ~32 KB/s (16 kHz mono) until the wake word fires; the pruner leaves files written to in the last 2 min alone.
- **Turn off:** remove the `assist_pipeline:` block, restart HA; the job then finds nothing to do.

### Why the wake word runs on xero (checked 2026-11-19)

- **openWakeWord cannot run on an ESP32** - it is a Python/ONNX model. The on-device engine is **microWakeWord**, a different project.
- **microWakeWord needs an ESP32-S3 with PSRAM.** Both satellites are original ESP32s, which ESPHome does not support for it.
- **What on-device would gain:** the board streams audio only after the wake word (less WiFi traffic, less load on xero). It would not help the bedroom white-noise problem: the hiss masks the voice at the mic either way.
- **What it would cost:** two ESP32-S3 boards, re-wiring the mics, a reflash, and "Dumbledore" (only the wake-proxy offers it; microWakeWord ships okay nabu, hey jarvis, alexa).
- **Decision:** stay on xero; revisit only if the boards are replaced for another reason.

## Marathi fallback (`stt-fallback`, since 2026-11-15)

A Wyoming proxy (`stt_fallback.py`) in front of Speech-to-Phrase. Built 2026-11-15 after Marathi titles kept coming back "No text recognized".

| Step | What happens |
|---|---|
| 1 | HA sends the audio to `127.0.0.1:10300`, the proxy, as it did to Speech-to-Phrase before - HA's config did not change |
| 2 | The proxy passes it to `speech-to-phrase:10300` and returns its answer unchanged |
| 3 | **Only if that answer is empty:** the same audio goes through IndicConformer (Marathi, ~1s), which writes Devanagari |
| 4 | `devanagari_match.py`: to rough Latin -> fuzzy match against our song titles (needs a clear winner), else Spotify search top 3 if the track is in our library |
| 5 | A song -> the transcript becomes `play <spoken title>` and the usual "play {song}" automation plays it. No song -> stays empty, as before |

- **Logs:** `docker logs stt-fallback` - one line per fallback: what it heard in Devanagari, the song or "nothing", the time.
- **Cost:** only failed commands get slower (~1s). Working commands pass through untouched.
- **Fails safe:** model not loaded, an error, Spotify down -> the empty answer goes through as before. If the container itself is down, voice is down: `docker compose up -d stt-fallback`, or point HA at 10301.
- **Image:** `indicconformer` is local (Immich's ML image + onnx-asr), built by `build_indicconformer_image.sh`; watchtower skips it. Model in the `indicconformer-cache` volume (downloaded on first start).
- **Song list:** re-read whenever the nightly sync rewrites `packages/spotify_songs.yaml`; no restart needed. Code is bind-mounted: `docker restart stt-fallback` after editing it.
- **Fallback, not parallel** (measured 2026-11-15, `bench_stt_parallel.sh`): starting IndicConformer alongside Speech-to-Phrase on every request saves ~0.6-0.9s on a Marathi miss, but slows **every** English command by ~0.4-0.6s (2 threads) or up to ~1.2s (all 4 cores) on xero's CPU. English commands are far more common, so it stays a fallback. `PARALLEL=1` / `IC_THREADS=2` in the container's environment switch it on if that changes.
- **Test without HA:** `wyoming_transcribe.py 127.0.0.1:10300 clip.wav` (proxy) vs `127.0.0.1:10301` (Speech-to-Phrase alone).

## Spoken replies and play button (since 2026-11-18)

The satellites have no speaker, so HA's spoken reply goes to the speaker already in each room. Plan, decisions and reviews: `plan-room-replies.md`.

| Piece | Where |
|---|---|
| Reply bridge | `voice_reply_mqtt.py` as `voice-reply.service` + an always-running VLC `voice-reply-vlc.service` (systemd --user) on the **Pi** (bedroom, jack) and **xero** (living room, Bluetooth). Install / update: `install_voice_reply.sh pi` / `xero` (run on xero) |
| HA | `packages/voice_replies.yaml` (helpers, `voice_reply`, `voice_resume`, `voice_start_music`, wake-word pause, event handlers, safety net), `packages/night_quiet.yaml` (night window, shared), `packages/play_button.yaml` |
| Firmware | `esphome/voice-satellite-common.yaml`: events `esphome.voice_reply {url}`, `voice_tone {gap_ms}`, `voice_end`; play button GPIO23 -> `esphome.play_button` |
| Gate | `input_boolean.voice_replies_enabled` ("Voice replies" tile, Bedroom view). **On since 2026-11-18**, when both boards were flashed with the events. Off -> the wake word pauses nothing and no reply plays; resume and the safety net keep running |
| Presets | Reply volume tiles: bedroom 93, bedroom at night (22:00-07:00) by ear, living room 35. The Pi's `%` is linear in dB: 40 there is ~-60 dB, inaudible |
| Health | `binary_sensor.bedroom_voice_replies` / `living_room_voice_replies` (online while VLC answers); `healthcheck.sh` alerts after 15 min off |

How a command goes:
1. Wake word -> this room's music pauses (`voice_paused_<room>`).
2. HA runs the command; the board fires `voice_reply` with Piper's URL; the bridge sets the preset, plays it, restores the volume, answers `done`.
3. `voice_resume` restarts the music (it waits while a reply plays or a new command is under way).

Rules:
- **Bedroom:** no replies while white noise is on (also "play X" is refused then); at night no tone and the night preset.
- **No reply when music starts** ("play X", "next song", "resume the music" that worked): the music is the answer. A failure says "Couldn't ...".
- **Failure tone** (spoke, nothing recognised): only if the speech lasted `voice_tone_min_s`-`voice_tone_max_s` (2-12s); tune on those sliders, no reflash.
- **Bluetooth not connected** (living room): the reply is dropped, nothing waits.
- **"Done" instead of HA's chime** (since 2026-11-18): when every device a command touched is in the satellite's room, HA sends its acknowledge chime instead of the answer (hard-coded in `assist_pipeline`, no setting). The bridge spots the chime by its hash and plays `done.mp3` ("Done.", Piper lessac) instead. An HA update that changes `acknowledge.mp3` brings the chime back: add its hash to `ACK_SHA256`.
- **Short replies clipped to a blip** (living room, fixed 2026-11-18): the Bluetooth speaker drops the start of a sound after a quiet spell. On xero the bridge plays `~/.local/state/voice-reply/lead-in.wav` (0.8s of faint noise) before every reply and tone; xero's WirePlumber also never suspends the output (`projects/spotifyd/install_wireplumber_bt.sh`).
- **Play button:** plays the house playlist from its first track in that board's room, every press; 3s per press. Same script as the "Play Bedroom Track" / "Play playlist" tiles.

Test without a satellite (the commands really run):
- `docker exec mosquitto mosquitto_pub -u ... -t voice_reply/xero/play -m '{"id":"t","sound":"tone","volume":35}'`
- `say.py living_room "next song"` (HA_TOKEN from `.env.healthcheck`)
- fire `esphome.play_button` with a board's `device_id` from Developer Tools.

Logs: `journalctl --user -u voice-reply` (xero); `ssh pramod@192.168.1.124 'journalctl _SYSTEMD_USER_UNIT=voice-reply.service'` (Pi).

## Commands

Built in (HA + Speech-to-Phrase): `turn on/off <name>` for any exposed light,
switch, fan or media player; `activate <scene> scene`; `run <script> script`;
timers; `what time is it`.

Added in `packages/voice_commands.yaml` (sentence-trigger automations):
- `turn on/off the AC`, `set the AC to 24 [degrees]`, `AC 24 degrees` (16-30)
- `[set the] [bedroom] fan [to] high|fast|medium|low|slow` (bare "fan" = bedroom)
- `hall fan fast`, `living room fan low`, ...

### Spotify (added 2026-11-04)

Commands to try on either satellite:
- "Play \<song title\>", "play \<title\> by \<artist\>" or "play the song \<title\>": works for any of your liked songs and the playlists in `PLAYLISTS` (546 songs on 2026-11-07) and plays that exact track - on the Pi's speaker when the bedroom satellite heard it, on xero's otherwise (`SPEAKERS` in `spotify_library.py`). It never searches Spotify, so it can't pick the wrong song.
  - **xero's speaker is Bluetooth (2026-11-14):** before playing there, the automation asks xero over MQTT (`bt_speaker_xero/connect`) to reconnect the speaker and waits up to 25s for the answer; ~5s when it was disconnected. See `projects/spotifyd/README.md`.
- "Pause the music" or "stop the music"; "resume the music". **Room guard (2026-11-18):** said on a satellite, these and next/previous/volume act only on the music in that room, else "The music is in the bedroom". Only multi-word forms - bare "pause"/"next" wait for a day of debug recordings; Spotify is meant to be hidden from HA's built-ins (open item).
- "Next song" or "skip this song"; "previous song" (the first time restarts the song, which is Spotify's normal behaviour, so say it twice to go back a song).
- "Music volume up/down", "turn the music up/down", "set the music volume to 40".

Notes:
- Titles are as spoken: suffixes like "- Remastered 2011" and "(feat. X)" are
  dropped. The list is synced nightly from the liked songs and `PLAYLISTS`
  (see the files below), so it grows as songs are liked or added.
- **Misheard titles:** the recogniser always returns the closest phrase in its
  list, so a short title can come out as another ("in the end" was heard as
  "billie jean", 2026-11-07). Saying "\<title\> by \<artist\>" gives it more to
  go on. For Marathi titles the bare title works better.
- **A title that never matches:** look up the pronunciation Speech-to-Phrase
  guessed: `docker exec speech-to-phrase grep -i '^<word>' /train/en_US-rhasspy/missing_words_dictionary.txt`.
  It reads the spelling as English ("aggobai" -> AG-uh-bye), so add an `ALIASES`
  entry spelled with English words that sound right ("ago bye the go bye").
- **Marathi-voice test:** `TTS_LANG=mr projects/voice-assistant/test_stt.sh "प्ले ..."`.
  It fails even for titles that work by voice, so treat it as a worst case.
- **Add a playlist:** put its id (from the share link, after `/playlist/`) in
  `PLAYLISTS` in `spotify_library.py`, then run `sync_spotify_songs.sh`.
- Marathi/Hindi titles in Latin script are recognised when Speech-to-Phrase
  guesses their pronunciation well enough, and fail otherwise (user's call).
  A title that matters and fails gets an entry in `ALIASES` in
  `spotify_library.py`.

Names and aliases come from `setup_assist.py`: bedroom light / tube light,
bedroom bulb, balcony light, bedroom fan, hall light, shelf light, hall fan,
white noise, AC.

## Files

- `voice_reply_mqtt.py`, `voice-reply.service`, `voice-reply-vlc.service`, `install_voice_reply.sh` - the spoken-reply bridge on the Pi and xero (above).
- `say.py` - run sentences through HA as a satellite (they really run).
- `setup_assist.py` - idempotent: which entities are exposed (and the stale
  Tinxy duplicates that are not), aliases, device areas, the Wyoming entry and
  the pipeline's STT. Edit the lists at its top, re-run, then restart
  `speech-to-phrase`.
- `packages/` - bind-mounted to `/config/packages`; loaded by
  `homeassistant: packages: !include_dir_named packages` in the gitignored
  `HOMEASSISTANT_CONFIG/configuration.yaml` (added 2026-10-05). Reload with
  `automation.reload` after editing.
- `custom_sentences/en/` - lists for `{wildcards}` in the sentence triggers
  (Speech-to-Phrase cannot hear a wildcard without one).
- `spotify_library.py` - writes the two gitignored generated files behind
  "play <song>": `custom_sentences/en/songs.yaml` (the list Speech-to-Phrase
  trains on) and `packages/spotify_songs.yaml` (the HA automation, title ->
  track URI). Reads the token HA's Spotify integration keeps in
  `.storage/core.config_entries`, read-only; it never refreshes it.
- `sync_spotify_songs.sh` - timer `job-spotify-songs-sync`, daily 04:30: runs the above and, only if the
  list changed, reloads automations and restarts speech-to-phrase (~30s of
  training for ~500 titles, when the satellites hear nothing). Log
  `spotify-songs.log`. Run by hand after liking a song you want now.
- `prune_recordings.py` - timer `job-voice-recordings-prune`, every 5 min: keeps HA's debug recordings to the wake word's last 10s + the command, 3 days ("Debug recordings" above). `replay_recordings.sh` re-runs saved commands through STT.
- `bench_whisper.sh`, `bench_moonshine.sh` - timing of free-form STT on xero
  for a future "play anything" (results: "Choosing the speech-to-text" above).
- `spotify_devanagari_search.py` - does Spotify search find our Marathi songs
  from Devanagari titles (read-only; 2026-11-15: 21/27).
- `stt_fallback.py` - the `stt-fallback` Wyoming proxy ("Marathi fallback" above); saves command clips.
- `devanagari_match.py` - Devanagari transcript -> one of our songs, or nothing.
- `Dockerfile.indicconformer` + `build_indicconformer_image.sh` - the local
  `indicconformer` image (stt-fallback and the bench).
- `bench_indicconformer.sh` - IndicConformer timing and matches on TTS clips
  (results: "Choosing the speech-to-text" above).
- `wyoming_transcribe.py` - send a WAV straight to a Wyoming STT port.
- `bench_stt_parallel.sh` - fallback vs parallel timing of the proxy (test copy on :10302).
- `architecture.puml`, `intent_routing.puml`, `sequence_play_song.puml` + `render_architecture.sh` - the diagrams above (renders `.svg`/`.png`)
- `ha_ws.py` - tiny HA websocket client used by the above.
- `test_pipeline_ws.py file.wav [end_stage]` - runs the pipeline over the
  websocket exactly as the phone app does for voice (binary audio frames).
  `end_stage tts` reproduces the app's request.
- `watch_assist.sh` - live view of voice runs stage by stage, HA log and
  speech-to-phrase log, for "the client does nothing" debugging.
- `esphome/` - the ESP32 satellites: `voice-satellite-common.yaml` (shared), one small file per board - `voice-satellite.yaml` (first board, .125, HA area Bedroom) and `voice-living-room.yaml` (.126, waiting on a second INMP441) - `build_on_mac.sh [living]`, `esphome.sh`
  (ESPHome in docker: `compile`, `run --device /dev/ttyUSB0`, later OTA to
  192.168.1.125), and the gitignored `secrets.yaml` (Wi-Fi, API key, OTA
  password). **Prefer xero over the Mac for a first build (2026-10-24):** `build_on_mac.sh`
  could not fetch ESPHome's ESP-IDF tarball - GitHub release assets came down at
  7-9 KB/s, so the download timed out. **This comes and goes:** the same
  TCP-and-TLS-fine-but-no-data symptom hit PyPI and `deb.debian.org` from xero
  and the Pi on 2026-10-22 and cleared within the hour (`PROJECTS.md`, LAN
  gateway Log). So the Mac path may work again; test it with a quick
  `curl -r 0-2000000 -w '%{speed_download}'` against the tarball URL before
  committing to it. Compile on xero
  instead, where ESP-IDF 5.5.5 is already cached in the `esphome-build` volume:
  `CONFIG=voice-living-room.yaml esphome.sh compile`, then either flash there
  (`esphome.sh flash-bin`) or pull `firmware.factory.bin` out of the volume
  (`docker run --rm -v esphome-build:/v alpine cat /v/build/<name>/build/firmware.factory.bin`)
  and write it from the Mac with `esptool --port /dev/cu.usbserial-0001 --baud 460800 write-flash 0x0 <bin>`.
  An already-flashed board takes an **OTA** instead, which needs none of this.
  If the Mac venv ever has to be rebuilt, pin `cbor2==5.7.1`: cbor2 6.x ships
  macOS wheels for arm64 only and this MacBook is Intel. `check_usb_serial.sh`
  diagnoses a board that does not appear on USB (two of three cables were
  charge-only on 2026-10-24).
  **The old caveat, still true:** the RAM is replaced and cleared
  (2026-10-09), but a full-core build still runs xero in the 90s°C on its
  pegboard until "xero cooling" in PROJECTS.md is done. Build on the Mac instead: `esphome/build_on_mac.sh` from a
  clone (venv, no Docker) flashes over USB on the Mac, OTA, or copies the
  `.bin` to xero for `esphome.sh flash-bin`.
- `wakewords/` - custom openWakeWord models, mounted into the `openwakeword`
  container (`127.0.0.1:10401` direct, `10400` through `wake-proxy`; preloads `hey_jarvis`, the wake word since 2026-10-08, `okay_nabu` before).
  `andromeda.tflite` and `dumbledore.tflite` (from the community collection,
  https://github.com/fwartner/home-assistant-wakewords-collection, 2026-10-11)
  are preloaded too; dumbledore was live next to hey_jarvis 2026-11-16 to 2026-12-07 (dropped for false wakes)
  (see "Two wake words"). The pipeline's `WAKE_WORD_ID` in `setup_assist.py`
  stays `hey_jarvis`; add `--debug` to openwakeword to see detections.
- `wake_proxy.py` - the `wake-proxy` container: several wake words live at once; saves wake clips.
- `clips.py` - saves wake/command clips to `~/voice-clips`, 3 days ("Voice clips" above).
- `wyoming_wake.py` - streams a WAV to a Wyoming wake-word server, prints what it detects.
- `wake_verifier.py`, `train_verifier.sh` + `.py`, `mark_training.sh`, `verifier_labels.txt` - the wake verifier ("Wake verifier" above).
- `bench_wake_recheck.sh` + `.py` - times re-scoring a saved wake clip at several frame offsets (the post-detection check idea), inside the openwakeword container.
- `check_stt.sh` + `stt_probe.wav` - sends a saved "turn off the AC" clip
  (Piper's voice) through speech-to-text. Run every 15 min by
  `projects/healthcheck/healthcheck.sh`, which restarts speech-to-phrase
  when it fails (it trains on HA's custom sentences only at start, and can
  start before HA has loaded them after a boot), pushes a low-priority ntfy,
  and raises a problem only if the restart did not help. Restarts are logged
  in `~/.cache/healthcheck/stt-restarts.log`.
- `test_stt.sh` - synthesises phrases with HA's Google TTS and posts them to
  the STT API; transcription check only, executes nothing.
- `watch_satellite_power.sh [minutes] [ip] [entity]` - after changing a
  satellite's power supply, prints each change in its HA state and API port
  (default: living room, 15 min). **Give each satellite its own single-port
  charger:** on 2026-11-07 a spare port on a multi-port GaN charger, shared
  with a Mac sitting at 99%, kept knocking the living room board off HA.
  To read a board's serial log from xero (no pyserial on the host):
  `docker run --rm --device /dev/ttyUSB0 -v $PWD/tools/esp32-tools:/t:ro --entrypoint python3 ghcr.io/esphome/esphome:stable /t/read-esp32-serial.py --no-reset`.

```sh
set -a; . ./.env.healthcheck; set +a      # HA_TOKEN for the scripts
projects/voice-assistant/setup_assist.py
docker restart speech-to-phrase          # retrain on new names/sentences
projects/voice-assistant/test_stt.sh "turn on white noise"
```

The container's own HA token is `HA_TOKEN_SPEECH_TO_PHRASE` in `.env`
(long-lived token "speech-to-phrase" in HA's profile page).

## Claude pipeline and the "Ask home" Shortcut (car)

**Removed from HA 2026-12-13** (user: not needed now): the Anthropic integration (its key was failing with 401) and the "Claude" pipeline. `setup_claude_pipeline.py` recreates both; the notes below describe the setup it makes.

Hands-free questions while driving, home or general: "Hey Siri, ask home".
Separate from everything above: the phone's Siri does the speech-to-text and
speaks the reply, so Speech-to-Phrase and Piper are not involved, and the
preferred "Home Assistant" pipeline and the satellites are unchanged.

- **Agent:** HA's Anthropic integration ("Claude"), model `claude-haiku-5-5`
  (fastest), web search on, replies capped short, instructions written for
  being heard in a car. It sees only the entities exposed to Assist.
- **Pipeline "Claude":** that agent with "prefer handling commands locally"
  on, so "turn off the hall fan" is still handled by HA itself (instant, free)
  and only the rest goes to Claude (paid per use on the API key).
- **Shortcut "Ask home"** on the iPhone: Dictate Text -> Home Assistant
  "Assist" action (pipeline "Claude", text = Dictated Text) -> Speak Text.

Set up, from the repo root (asks for the API key the first time; HA keeps it):

```sh
set -a; . ./.env.healthcheck; set +a
projects/voice-assistant/setup_claude_pipeline.py
```

Re-run it after changing the prompt or model at the top of the script
(`CLAUDE_MODEL=claude-sonnet-5-5 ...` to try a bigger model). It ends by
asking one home and one general question and printing Claude's answers.

Building the Shortcut (Shortcuts app on the iPhone, new Shortcut):
1. Add **Dictate Text** (Stop Listening: After Pause).
2. Add the Home Assistant app's **Assist** action; pick the server, set the
   pipeline to **Claude**, and the text to *Dictated Text*.
3. Add **Speak Text** with the Assist action's result.
4. Name it **Ask home**. Test on the phone ("Hey Siri, ask home"), then in
   the car through CarPlay.

If the Assist action has no pipeline choice: replace step 2 with **Get
Contents of URL**, POST `https://<HA tailnet URL>/api/conversation/process`,
header `Authorization: Bearer <long-lived token "car-shortcut">`, JSON body
`text` = Dictated Text, `agent_id` = the agent entity the script printed;
then **Get Dictionary Value** `response.speech.plain.speech` into Speak Text.
That skips prefer-local, so Claude handles home commands too (slower, works).

## Gotchas

- **The phone app's voice mode needs a TTS engine on the pipeline.** It always
  asks for `end_stage: tts`; without TTS, HA rejects the run with
  `validation-error: the pipeline does not support text-to-speech` before any
  audio is sent. The app shows nothing at all, typing still works, and the
  pipeline debug view lists the run with **zero events**. Cost an evening on
  2026-10-05 before `test_pipeline_ws.py ... tts` reproduced it.
- **Speech-to-Phrase spells initialisms out:** "AC" is transcribed "A C", and
  HA's matcher then knows no device called "A C". The sentence triggers list
  `(AC|A C|air conditioner)` for that reason. Do the same for any new
  initialism in a sentence trigger.
- **Retraining is only on start.** A newly exposed entity, a new alias or a new
  sentence trigger cannot be recognised until `docker restart speech-to-phrase`.
- **HA's alias list holds a `None`** as the slot for the entity's own name; keep
  it when editing aliases through the websocket API.
- Speech-to-Phrase only ever returns a sentence from its grammar, so a mumble
  can come back as the *nearest* command rather than nothing. Watch for false
  activations once a mic is always listening.
