# Power watchdog (clean shutdown on extended outage)

One script, `watchdog_power.sh`, run every 5 minutes by a systemd --user timer (`jobs.toml`). It is **armed**: on a
real extended outage it shuts xero down rather than only logging.


**Why:** this server runs on its own UPS battery (separate from the router's). If the battery fully drains before mains returns, the server crashes uncontrolled - the likely cause of ZFS corruption found in `datapool` on 2026-07-12. `watchdog_power.sh` shuts the server down cleanly well before that happens instead.

**How it works:**
1. Every 5 minutes (timer `job-power-watchdog`) it checks two outage signals; **either one** starts the clock:
   - **Carrier loss** on `enp1s0` (`/sys/class/net/enp1s0/carrier`): xero is cabled to the router, and the router has no UPS, so it drops with mains.
   - **Every ping host silent** (since 2026-11-29): `PING_HOSTS` in the script, 3 pings each. The hosts are mains-only devices with no battery: the TP-Link extender `192.168.1.7` and the living-room voice satellite `192.168.1.126`. This is what still works once the router is back on a UPS and the carrier stays up through a cut.
   - **Not the wol Pi** as a ping host: it reaches the LAN through the extender, so an extender crash alone would silence both.
   - **Trap:** the extender's backhaul and the satellite are both on the router's WiFi. A WiFi-only router failure longer than the threshold looks like a power cut and shuts xero down.
   - **Trap:** if either device gets a new IP or is retired, update `PING_HOSTS`. Both IPs are static, set on the device, outside the router's DHCP pool.
2. On either signal, starts a clock in `~/.cache/power-watchdog/down-since`.
3. Once down for **10 minutes** (`DOWN_THRESHOLD_MIN` in the script), runs `sudo /usr/sbin/shutdown -h now`. It was 200 minutes, from a live outage test on 2026-07-31 (~288 minutes real runtime on xero's own UPS); cut to 10 on 2026-10-08 when that UPS died and power cuts became frequent. Raise it again once a replacement UPS's runtime is measured.
4. All actions logged via `logger -t power-watchdog` (`journalctl -t power-watchdog`) and to `power-watchdog.log` in the repo root.

**Currently armed** - this will actually shut the server down on a real extended outage, not just log.

**Arm / disarm** (no need to touch the timer):
```bash
touch ~/.power-watchdog-armed        # arm (enables the real shutdown)
rm ~/.power-watchdog-armed           # disarm (back to dry-run/logging only)
touch ~/.power-watchdog-disabled     # fully disable (skips the check entirely)
rm ~/.power-watchdog-disabled        # re-enable
```

Arming for the first time also requires a one-time sudoers setup (installed by `new_machine_setup.sh`) granting passwordless sudo for `/usr/sbin/shutdown -h now` only, since the watchdog runs unattended from a timer.

**Known gap:** a graceful shutdown here doesn't automatically solve "how does the server turn back on" once mains returns - since the UPS keeps the server's PSU continuously powered throughout (before, during, and after the shutdown), the BIOS's "Restore on AC Power Loss" setting never actually triggers (it only fires on a genuine AC-loss-then-restore event at the PSU, which doesn't happen here). See the "Power-outage watchdog" entry in `PROJECTS.md` for the current plan (Wake-on-LAN via a mains-powered ESP32, in progress under `esp32/wol_on_boot/`).

**Test:** `projects/power-watchdog/test_watchdog_power.sh` - fake carrier and ping in a throwaway HOME; no alerts, no real state, never shuts down.

**Schedule:** `job-power-watchdog` in `projects/jobs-dashboard/jobs.toml` (systemd --user timer every 5 min since 2026-11-19, was cron), log `power-watchdog.log`.

