# Projects

**Generated from `tracker/` by `tools/repo-tools/tracker.py index` - do not edit by hand.** One file per project lives in [`tracker/`](tracker/); how they work is in [`tracker/README.md`](tracker/README.md). The dashboard: `https://xero.<tailnet>/projects`.

## 🟢 Active (27) · ₹20,239-₹27,319 + 5 unbudgeted

| Project | Priority | Cost | Effort |
|---|---|---|---|
| [Bedroom remote and satellite buttons (media, volume, white noise, oju sleep, talk)](tracker/scene-remote.md) | P1 | ₹200-1,500 | ~4 evenings + 2-3 weekends (30-40h) |
| [Move xero's datapool SSD out of the case](tracker/datapool-ssd-external.md) | P1 | ₹100-900 (zip ties or hooks; upper end with a USB fan, estimate) | ~1 evening |
| [xero's UPS (CRU12V3A) dead - xero off until it is replaced](tracker/xero-ups-replacement.md) | P1 | ₹0 (warranty repair; a new one would be ~₹2-3k if refused) | ~1 evening (reply to Resonate, re-fit, re-measure runtime and raise the watchdog threshold) |
| [Claude triage agent: watchdogs escalate to a headless Claude that diagnoses and posts the fix in Discord](tracker/claude-auto-remediation.md) | P2 | ₹0 (runs on the Claude subscription; each run spends plan allowance) | ~3 evenings (7-9h) left: phase 1, then phase 2's "apply" step; phase 0 done 2026-12-13, phase 2 replies 2026-12-17 |
| [Discord idea bot: send ideas to idea-dump from the phone](tracker/idea-bot.md) | P2 | ₹0 | ~1 evening (2-3h) |
| [Hands-free Claude in the car (Siri -> HA Assist -> Claude)](tracker/car-claude.md) | P2 | ~₹500 API credit to start (pay per use; short spoken questions are cheap) | 1 evening (credit, re-run the setup script, build and test the Shortcut) |
| [Jobs dashboard in Grafana](tracker/jobs-dashboard.md) | P2 | ₹0 (software only) | ~3 evenings left (scrub/TRIM, phases 2-4) |
| [Baby-cry alert via ntfy (replace SMS Shortcut)](tracker/baby-cry-alert.md) | P3 | ? | ? |
| [Backup restore drill](tracker/backup-restore-drill.md) | P3 | ₹0 | ~1 evening |
| [Bhakti's Google Takeout into Immich](tracker/bhakti-takeout-immich.md) | P3 | ₹0 (disk counted in datapool storage headroom) | ~10 minutes left, after the S3 run |
| [Claude Code token use: see what uses it, then use less](tracker/claude-token-usage.md) | P3 | ₹0 | ~1 evening (2-3h) |
| [Claw Light (clawlight.dev) - agent status indicator, software-only version](tracker/clawlight.md) | P3 | ₹0 | ~1 evening |
| [Clawlight jump-to-console from the iPhone (Termius -> ssh -> tmux attach)](tracker/clawlight-iphone-console.md) | P3 | ? | ? |
| [Clock light (light the analog wall clock so it reads at night)](tracker/clock-light.md) | P3 | ₹0-600 | ~1-3 evenings (2-8h) |
| [datapool storage headroom](tracker/datapool-headroom.md) | P3 | ₹16,999 (the backup HDD, bought) | ~2 weekends (HDD pool + syncoid, then the `copies=1` rewrite) |
| [Door rim lock whose spring latch sticks on the way out](tracker/door-latch-repair.md) | P3 | ₹100-1,700 | ~1 evening (1-3h) |
| [Fable as the advisor model in Claude Code, on the work Mac](tracker/claude-fable-advisor.md) | P3 | ₹0 (assumes the work Claude account pays, see Cost detail) | ~1 evening (under 1h), spread over a week of normal use |
| [HA Spotify card: song clicks fail with "403 Restriction violated"](tracker/spotifyd-webapi-song-clicks.md) | P3 | ₹0 | 1 evening (done); switching back to a release is minutes |
| [Home power audit - smart/network devices + major appliances](tracker/home-power-audit.md) | P3 | ? | ? |
| [Humidity-triggered AC dry mode and mister (temperature/humidity sensor on an ESP32)](tracker/humidity-dry-mode.md) | P3 | ₹300-500 | ~2 evenings (4-6h) |
| [Kitchen exhaust fan on stove heat and smoke (IR thermometer + PM2.5, ESP32)](tracker/kitchen-exhaust-fan.md) | P3 | ₹2,000-4,500 | ~1 weekend (8-12h) + 2-3 evenings tuning thresholds |
| [OpenClaw (self-hosted always-on AI agent) - fenced trial](tracker/openclaw.md) | P3 | ₹0 if the claude-cli route counts as the Claude plan; otherwise extra usage (kept off, so the trial stops instead) | ~1 evening (3-4h) for a read-only trial |
| [Peer-to-peer sensitive document sync (Syncthing) - Dropbox replacement](tracker/syncthing-doc-sync.md) | P3 | ? | ? |
| [PR watch (Discord post when my GitHub PRs change)](tracker/pr-watch.md) | P3 | ₹0 | ~1-2 evenings (built 2026-11-30, running since 2026-12-01; questions added 2026-12-16) |
| [spotifyd loses its Spotify session; the watchdog's restart cut the music](tracker/spotifyd-session-drops.md) | P3 | ₹0 | 1 evening (done); moving to a fixed release is minutes |
| [Use xero's spare RAM](tracker/xero-spare-ram.md) | P3 | ? | ? |
| [Voice assistant (HA Assist): Spotify, room replies, wake word](tracker/voice-assistant.md) | P3 | ₹40-120 (bedroom button) | ~1 evening |

## 🟡 Parked (4) · ₹5,800-₹13,300 + 2 unbudgeted

| Project | Priority | Cost | Effort |
|---|---|---|---|
| [Pegboard backlight as the clawlight (leftover WS2812B on Pi GPIO13)](tracker/pegboard-backlight-clawlight.md) | P3 | ? | ? |
| [Pigeon deterrent: camera that recognises pigeons and squirts water (balcony railing/parapet)](tracker/pigeon-deterrent.md) | P3 | ₹800-5,300 (₹1,400-3,000 with the recommended ESP32-CAM sending photos) | ~3-4 weekends (20-30h) |
| [xero OS: stay on Ubuntu 24.04 LTS, no 26.04 upgrade yet](tracker/xero-os-version.md) | P3 | ? | ? |
| [ZFS mirror (real redundancy for datapool)](tracker/zfs-mirror.md) | P3 | ₹5,000-8,000 (second SSD) | ~1 evening |

## 💡 Backlog ideas (44) · 18 unbudgeted

| Project | Priority | Cost | Effort |
|---|---|---|---|
| [Automatic plant watering (balcony)](tracker/plant-watering.md) | P1 | ? | ? |
| [Remote controlled curtains](tracker/curtains.md) | P1 | ₹1,800-8,200 | ~2 weekends (10-14h) |
| [Clawlight: review what a message can do, then decide on sender tokens](tracker/clawlight-message-review.md) | P2 | ₹0 | ~2 evenings (4-6h); ~1 weekend more (6-10h) only if tokens are wanted |
| [Speaker power slider: servo to switch the Apollo One on and off](tracker/speaker-power-servo.md) | P2 | ₹200-300 | ~2-3 evenings (4-7h) |
| [xero cooling on the Skadis pegboard](tracker/xero-pegboard-cooling.md) | P2 | ? | ? |
| [xero's speaker over Bluetooth instead of AUX](tracker/xero-bluetooth-speaker.md) | P2 | ₹0 | ~1 evening |
| [Automatic pour-over coffee (dose by weight, timed spiral pour, bell at the end)](tracker/pour-over-coffee.md) | P3 | ₹3,500-6,500 | ~4-6 weekends (30-45h) |
| [Big wall display (HUB75 LED matrix) - clock, and whatever else is worth a glance](tracker/hub75-wall-display.md) | P3 | ? | ? |
| [Charge-limit the baby monitor iPhone SE with the smart plug](tracker/baby-monitor-charge-limit.md) | P3 | ₹50-400 (a socket for the box, a USB adapter if none spare) | ~2 evenings (box rewire, Shortcuts + HA watchdog, one timed discharge) |
| [Claude usage: a second check on which devices can send counts](tracker/claude-usage-sender-check.md) | P3 | ₹0 | ~1 evening (2-3h) |
| [Clawlight small low-power display (reuse of the Pi clock screensaver)](tracker/clawlight-small-display.md) | P3 | ? | ? |
| [Clawlight: a bootstrap script for a machine that has no hooks yet](tracker/clawlight-bootstrap.md) | P3 | ? | ? |
| [Door open/close and lock status (main, safety, balcony)](tracker/door-status.md) | P3 | ? | ? |
| [ESP32 UPS LED monitor](tracker/esp32-ups-led-monitor.md) | P3 | ? | ? |
| [Ganapati 2027: counter-rotating spiral discs (kinetic backdrop)](tracker/ganapati-2027-spiral-discs.md) | P3 | ? | ? |
| [Ganapati 2027: solar system / general relativity decoration](tracker/ganapati-2027-solar-system.md) | P3 | ? | ? |
| [Google Cloud: understand what we use, how billing works and what is exposed](tracker/google-cloud-audit.md) | P3 | ₹0 | ~1 evening (1-2h) |
| [Homelab health LED (Pi GPIO) - the whole healthcheck as one light](tracker/health-led.md) | P3 | ? | ? |
| [Immich upkeep after the v4 upgrade](tracker/immich-upkeep.md) | P3 | ₹0 | ~1 evening (3-4h, most of it the Smart Search re-run on the MacBook) |
| [In-wall smart switch (Tinxy replacement, phase 2)](tracker/smart-switch-in-wall.md) | P3 | ₹0-1,700 (reflash an installed Tinxy ₹0, test unit ~₹1,200; DIY 4-switch board ~₹1,600-1,700) | ~1 evening (reflash test) to ~2 weekends (DIY box) |
| [Let Claude read Instagram reels (idea bot) and Reddit reviews (decisions) - Agent Reach for Reddit only](tracker/agent-reach.md) | P3 | ₹0 (yt-dlp, ffmpeg, Whisper and Agent Reach are free; throwaway Instagram and Reddit accounts) | ~3 evenings (6-9h): reels ~2 evenings (4-6h), Reddit ~1 evening (2-3h) |
| [Local character chat (a character.ai of our own, no cloud LLM)](tracker/local-character-chat.md) | P3 | ₹0 (trial on the Mac we have; a GPU box later is budgeted in machine-upgrades) | ~2 evenings (4-6h) |
| [Local Qwen (Ollama) delegation experiment](tracker/local-qwen-delegation.md) | P3 | ? | ? |
| [Machine upgrades (whole-house UPS/inverter, second SSD, better machine)](tracker/machine-upgrades.md) | P3 | ₹20,000-70,000 (the machine only, from the table below; UPS/inverter not priced) | ~2 weekends (rough: move xero over and test) |
| [Minecraft server on xero (family world, local and over Tailscale)](tracker/minecraft-server.md) | P3 | ₹0 | ~2 evenings (4-6h) |
| [Miraie AC self-healing](tracker/miraie-ac-self-healing.md) | P3 | ₹0 | ~1 evening |
| [Mosquito net over the bed, quick to open and close](tracker/mosquito-net.md) | P3 | ₹900-3,000 | ~2 weekends (8-14h) |
| [Move the Airtel router to a central spot (retire the Wi-Fi extender)](tracker/router-central-spot.md) | P3 | ? | ? |
| [Move WoL to an ESP32, put the Pi on the UPS (post-Ganapati)](tracker/wol-to-esp32.md) | P3 | ₹0-500 (₹0 on the bedroom satellite; a dedicated ESP32 otherwise) | ~1-2 evenings (firmware with the WiFi-wait fix, an outage test) |
| [Network device + access map](tracker/network-map.md) | P3 | ? | ? |
| [Old duplicity backup in Google Drive - keep or delete](tracker/old-duplicity-backup.md) | P3 | ? | ? |
| [On-demand Bluetooth for xero's speaker (after the servo)](tracker/bt-speaker-on-demand.md) | P3 | ₹0 | ~1 evening (3-4h), after the servo build |
| [Photo requests from a session to the phone, through the Discord idea-bot](tracker/phone-photo-requests.md) | P3 | ₹0 | ~1-2 evenings (4-7h) |
| [Replace Alfred Camera with a free, local baby monitor on the iPhone SE](tracker/baby-monitor-local.md) | P3 | ? | ? |
| [Room presence sensor (ThirdReality R2, or an LD2410C radar on a voice satellite)](tracker/presence-sensor.md) | P3 | ₹500-700 (LD2410C on a satellite already in the room; the R2 itself would be ~₹8,500-11,000 with import and a Zigbee coordinator) | ~3 evenings (5-8h) |
| [Shopping list display (touchscreen e-ink)](tracker/shopping-list-display.md) | P3 | ? | ? |
| [Small talk with the voice satellites, in English and Marathi (LLM-answered)](tracker/voice-conversation.md) | P3 | ₹0-500 (₹500 API credit shared with car-claude; then ~₹25-150/month) | ~5 evenings (14-18h) |
| [Tinxy: remove stale/decommissioned devices from account](tracker/tinxy-stale-devices.md) | P3 | ? | ? |
| [USB charge switch (MOSFET): ATtiny85 + current sensor, silent P-channel switch](tracker/usb-charge-switch-mosfet.md) | P3 | ₹50-100 | ~1 evening (2-3h), after the relay build |
| [USB charge switch (relay): ATtiny85 + current sensor to stop charging when full](tracker/usb-charge-switch-relay.md) | P3 | ₹700-1,100 | ~2-3 evenings (5-8h) |
| [Weather forecast cloud (WLED in a fibre-fill cloud, colour from HA's forecast)](tracker/weather-cloud.md) | P3 | ₹300-1,200 | ~3 evenings (7-10h) |
| [WiFi-based person detector (ESPectre: WiFi signal changes read by an ESP32)](tracker/wifi-person-detector.md) | P3 | ₹0-1,000 (₹0 to test on the spare Diwali ESP32; up to ₹1,000 for a board, charger and box of its own) | ~2 evenings (4-6h) for the test; ~2 more (3-5h) to place and tune it if it passes |
| [Wired Ethernet dongle for the MacBooks](tracker/macbook-ethernet-dongle.md) | P3 | ? | ? |
| [Workbench stock: jumper wires and project boxes](tracker/workbench-stock.md) | P3 | ₹4,800-7,000 (sum of the parts list; optional micro-USB pairs not included) | ~1 evening (one shop trip) |

## ⚪ Closed (not acting) (5)

| Project | Actual cost |
|---|---|
| [WiFi-synced analog clock (ESP32 retrofit of a quartz movement)](tracker/wifi-analog-clock.md) | - |
| [Airtel: download throughput is unstable, upload is not - diagnosed, not reported](tracker/airtel-download-unstable.md) | - |
| [Fibre or Cat6 from the router to the desk](tracker/router-to-desk-cable.md) | - |
| [Kubernetes (k3s / minikube) instead of Docker Compose](tracker/kubernetes.md) | - |
| [MacBook DNS keeps breaking - root cause closed out (OpenVPN Connect, at connect); no client-side cure](tracker/macbook-dns.md) | - |

## ✅ Done (60)

| Project | Actual cost |
|---|---|
| [Diwali lights 2026](tracker/diwali-lights.md) | - |
| [datapool SSD temperature guard](tracker/ssd-temp-guard.md) | - |
| [Check RAM in Lenovo Flex](tracker/lenovo-flex-ram.md) | - |
| [Grafana for all stats](tracker/grafana.md) | - |
| [Pi audio move follow-ups: monitoring, xero cleanup, then xero to the router](tracker/pi-audio-move-followups.md) | - |
| [Vaultwarden on its own hostname (vault.<tailnet>)](tracker/vaultwarden-own-hostname.md) | - |
| [Wishlist page (expensive purchases)](tracker/wishlist.md) | - |
| [xero stats as percentiles (xero-stats)](tracker/xero-stats.md) | - |
| [A clean HA dashboard, next to Overview rather than instead of it](tracker/ha-dashboard.md) | - |
| [A flashy colour for the toddler when she makes a noise](tracker/toddler-noise-colour.md) | - |
| [Check if server RAM is expandable](tracker/xero-ram-expandable.md) | - |
| [Claude Code and new iTerm tabs always land inside tmux](tracker/iterm-tabs-in-tmux.md) | - |
| [Clawlight in CarPlay (HA sensor)](tracker/clawlight-carplay.md) | - |
| [Clawlight physical LED (Pi GPIO)](tracker/clawlight-pi-led.md) | - |
| [Clean dust with a blower](tracker/dust-cleaning.md) | - |
| [Consolidated status dashboard](tracker/status-dashboard.md) | - |
| [Docker/Tailscale CVE patching + auto-update](tracker/container-updates.md) | - |
| [Expose Home Assistant via Tailscale with its own clean hostname](tracker/ha-tailscale-hostname.md) | - |
| [getty@tty1 crash-loop](tracker/getty-crash-loop.md) | - |
| [Git hooks: pre-commit PII/public-IP/PCI scan, reproducible hook install](tracker/git-hooks-pii-scan.md) | - |
| [Home Wi-Fi: evening 2.4GHz drops](tracker/wifi-evening-drops.md) | - |
| [Immich Glacier archive: 2026-11-01 upload failed (S3 403 Forbidden)](tracker/immich-glacier-403.md) | - |
| [Immich ML backlog](tracker/immich-ml-backlog.md) | - |
| [Immich re-enablement](tracker/immich-reenable.md) | - |
| [Immich: lost original IMG-20191013-WA0002.jpg](tracker/immich-lost-original.md) | - |
| [In-house smart switch to replace Tinxy](tracker/smart-switch.md) | - |
| [iOS push notifications via self-hosted ntfy (clawlight, and reusable for other alerts)](tracker/ntfy-push.md) | - |
| [iPhone → ZFS video uploads via local SMB share](tracker/iphone-smb-uploads.md) | - |
| [LAN time server on xero, so the wol Pi's clock survives an ISP outage](tracker/lan-time-server.md) | - |
| [Local voice control (HA Assist)](tracker/voice-control.md) | - |
| [Monitor for silent backup failures](tracker/backup-failure-monitor.md) | - |
| [Move some load to the Raspberry Pi](tracker/pi-load-migration.md) | - |
| [Move white noise and spotifyd from xero to the wol Pi](tracker/pi-audio-move.md) | - |
| [Network/security audit across all containers (Mosquitto auth, SSH, rpcbind)](tracker/security-audit-2026-08.md) | - |
| [Offsite backup for Immich photo data](tracker/immich-backup.md) | - |
| [Offsite copy of docs/hardware.md (Dropbox, encrypted)](tracker/hardware-md-offsite.md) | - |
| [One page listing every endpoint we serve](tracker/endpoints.md) | - |
| [Per-device network usage monitoring](tracker/lan-gateway.md) | - |
| [Per-project READMEs: the root Readme split, and a rule that keeps it](tracker/per-project-readmes.md) | - |
| [Physical GPIO buttons (wol-sender Pi) - white noise start/stop + oju sleep/awake scenes](tracker/pi-gpio-buttons.md) | - |
| [Power-outage watchdog - real UPS runtime measured, threshold updated, armed](tracker/power-watchdog.md) | - |
| [Project tracker: one file per project in tracker/ (PROJECTS.md split)](tracker/tracker-split.md) | - |
| [Public photo album for Ojaswi's 1st birthday (Tailscale Funnel)](tracker/birthday-photo-album.md) | - |
| [scripts/ split into one folder per project](tracker/scripts-split.md) | - |
| [Secondary Pi-hole on the wol Pi](tracker/pihole-secondary.md) | - |
| [Sound-reactive aarti lights (Ganapati decoration)](tracker/aarti-lights.md) | - |
| [Spotcast fix (v4 -> v6 reinstall) + spotifyd zeroconf bug found and fixed](tracker/spotcast-v6.md) | - |
| [spotifyd stopped advertising as a Connect device - boot race, not the old Docker-network bug](tracker/spotifyd-boot-race.md) | - |
| [Synthetic healthcheck + email/heartbeat notifications](tracker/healthcheck.md) | - |
| [Tailscale on the wol Pi, as the tailnet's second DNS server](tracker/pi-tailscale-dns.md) | - |
| [Tinxy watchdog: two-tier recovery + entity-based down-detection](tracker/tinxy-watchdog.md) | - |
| [UI to visualize PROJECTS.md](tracker/projects-ui.md) | - |
| [White noise: HTTP polling → MQTT + systemd linger fix](tracker/white-noise.md) | - |
| [wol Pi clock screensaver (analog clock + weather + clawlight sessions)](tracker/pi-clock-screensaver.md) | - |
| [wol Pi health monitoring](tracker/pi-health.md) | - |
| [wol Pi under-voltage: official 5.1V supply](tracker/pi-under-voltage.md) | - |
| [xero boot SSD health check](tracker/xero-boot-ssd-health.md) | - |
| [ZFS `copies=2` on Immich datasets](tracker/zfs-copies-2.md) | - |
| [ZFS `sync=always` on Immich datasets](tracker/zfs-sync-always.md) | - |
| [ZFS corruption on `datapool` fully resolved](tracker/zfs-datapool-corruption.md) | - |
