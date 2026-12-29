# xero's built-in Bluetooth chip hung and took USB (and the backup HDD) down

**Date:** 2026-12-27 14:43 IST; Bluetooth faults since 2026-11-20, last hang 2026-12-28
**Symptom:** push alert "could not import the HDD pool"; `lsblk` showed no backup disk.
**State now (2026-12-29):** the chip is kept off at every boot, the backup HDD is
safe, xero's sound goes to the USB audio adapter (AUX).
**Root cause:** not proven. The chip or its firmware hangs; Linux may be what triggers it.

## How it is wired

| Device | Connection |
|---|---|
| Intel Wireless-AC 7265, Wi-Fi half | PCIe `02:00.0`, unused (xero is on Ethernet) |
| Intel Wireless-AC 7265, Bluetooth half | USB `8087:0a2a`, `usb 1-1`, port `usb1-port1` |
| Backup HDD (WD My Passport 4TB) | USB, `usb 2-1` |
| Keyboard/mouse receivers, audio adapter | USB |

- **xero has one USB controller** (`0000:00:14.0`) for all of it, so one bad device can take the rest down.
- **The 7265 is soldered** (M.2 1216 module, `docs/images/xero/board-underside.jpg`, below the fan). It cannot be swapped.

## Timeline

| When | What |
|---|---|
| 2026-11-14 | Speaker moved from AUX to xero's Bluetooth. No faults until 11-20 |
| 2026-11-18 | Speaker's audio stream set to never suspend |
| 2026-11-20 | First drop off USB |
| 2026-11-21 to 22 | Hang: ~26,800 command timeouts. Survived a restart and 24 s off, gone after ~2 min off |
| 2026-11-23, 12-03, 12-04 | Short drops, recovered |
| 2026-12-13 | Backup HDD plugged in |
| 2026-12-17, 12-20, 12-21 | One short drop each, recovered |
| 2026-12-24 | Kernel 7.0.0-44 -> 7.0.0-56 |
| 2026-12-27 12:54 | Short drop |
| 2026-12-27 13:57 | Loop starts: resets every ~2 s, ~1,300 times |
| 2026-12-27 14:43:43 | `xhci_hcd ... HC died`: every USB device gone, HDD included |
| 2026-12-27 18:31-18:41 | 10 min shutdown: HDD back, chip still looping from boot. Port turned off 18:57 |
| 2026-12-27 ~19:07 | Unplugged ~10 s: chip clean, speaker connected 19:43 |
| 2026-12-28 05:31, 14:51 | Short drop, then hung again (~20 h after the unplug). USB survived |
| 2026-12-29 21:16-21:42 | Port off/on did not free it, it looped again. `builtin-bluetooth-off.service` installed |

## Suspects

| Suspect | Verdict | Evidence |
|---|---|---|
| Chip or its firmware | **Most likely** | Stays stuck through restarts and 10 min off; only cutting power clears it. Gave USB errors at boot (`device descriptor read/64, error -71`) before `btusb` was talking to it |
| Kernel 7.0.0-56 | Possible for the worsening, **not the start** | -44: 25 days, only short drops. -56: 4 faults in 5 days, two of them severe. But the 11-21 hang was on -42. `btusb`, `bluetooth` and USB code differ between -44 and -56; nothing in the changelog is aimed at this chip |
| Weak power supply | Open, **not checked yet** | xero has run on the router's mini UPS since October because its own (12V 3A) died. The mini UPS's rating is not recorded, and the backup HDD draws from xero too since 12-13. Linux logs over-current, not a sagging supply |
| Heat damage or a tired solder joint | Open, cannot be seen from Linux | The module sits beside the CPU cooler; xero reached 103°C on 2026-10-08 and the fan was dusty. Would fit "got worse over time" |
| All of kernel 7.0 | Open | The speaker has only ever been used on 7.0.0-42, -43, -44 and -56, so these logs cannot clear the series |
| Always-open audio stream | Open | Faults began 2 days after it was set. Not tested |
| Backup HDD | Not the start; cannot rule out a small effect | 5 faults before it arrived. 1 of 7 since came within a minute of a backup. No over-current logged |
| HA's Bluetooth scan | **Not needed** | Chip failed with it disabled |
| `bt_speaker_reconnect.sh` every minute | **No** | Asks bluetoothd for status in ~0.06 s, does not touch the chip when connected (checked at 9 drops) |
| USB power saving (autosuspend) | **Very unlikely** | `btusb` asks for it by default (`enable_autosuspend=Y`), but since 2026-06-11 `/etc/udev/rules.d/50-usb-autosuspend.rules` sets every USB device's delay to -1, which blocks it (all present devices read -1000 on 12-29; the chip itself was off by then). Audio was streaming at 9 of 10 drops, so it was not idle either |
| Wi-Fi power saving, move to Ethernet | Unlikely | The Ethernet-first setup (`99-wifi-failover`) dates from 2026-07-22, four months before the first fault. `wifi.powersave = 3` is Ubuntu's default from 2022 and only covers the Wi-Fi half |
| Overheating at the moment of failure | Unlikely | 55°C at the first drop on 12-27, no throttling logged |

**Separate and unexplained:** the speaker itself reconnected 571 times on 2026-12-06 and
12-07 (`bt-speaker-reconnect.log`) with no fault logged on xero's chip.

## Community reports (searched 2026-12-29)

No report found of 7.0.0-56 breaking Bluetooth. Closest, none an exact match:

| Report | Relevance |
|---|---|
| [kernel.org 221840](https://bugzilla.kernel.org/show_bug.cgi?id=221840) | Intel `8087:0aaa` reset loop on 7.0.12, works on 6.17.10. Different chip |
| [Proxmox forum](https://forum.proxmox.com/threads/intel-integrated-bluetooth-8087-0a2a-not-working.121333/) | Same `8087:0a2a`, `0x0c03 tx timeout` loop. Older, not 7.0 |
| [Launchpad 2164852](https://bugs.launchpad.net/ubuntu/+source/linux-hwe-7.0/+bug/2164852) | Bluetooth broke in 7.0.0-30, one version back fixed it. MediaTek chip |
| [Red Hat 2521504](https://bugzilla.redhat.com/show_bug.cgi?id=2521504) | TP-Link UB500 (RTL8761BU) dongle in a USB reset loop. Fix is in Ubuntu's 7.0.0-42 and later |

## Would a newer Ubuntu help? (checked 2026-12-29)

| | xero, 24.04 | 26.04 LTS | 26.10 |
|---|---|---|---|
| Kernel | 7.0.0-56 | 7.0.0-56, the same | 7.3 |
| This chip's firmware | newest upstream (`ibt-hw-37.8.10`, release `BT_StonePeak_D1_REL_67_1278`, same hash) | nothing newer exists | nothing newer exists |

- **26.04: no reason to expect a change.** Only BlueZ and PipeWire are newer, and they do not run the chip's reset.
- **26.10: could differ,** but it is a short-support release and there is no report of 7.3 fixing this chip.
- The wider upgrade decision (stay on 24.04) is in [`tracker/xero-os-version.md`](../../tracker/xero-os-version.md).

## What was tried

| Tried | Result |
|---|---|
| Restart | No |
| 10 min shutdown, still plugged in | No |
| Turning the port off and on | No |
| HA's Bluetooth integration disabled | No (left disabled, nothing used it) |
| Unplugging xero ~10 s | Yes, for ~20 h |
| Turning the port off | Stops the loop, protects the HDD |

## Decisions (user, 2026-12-29)

- **The backup HDD's USB matters more than Bluetooth.** Built-in Bluetooth stays off.
- **No going back to 7.0.0-44:** it lacks at least 13 security fixes.
- **Not chosen:** kernel 6.8 (still patched, but not checked against the ZFS pool); a USB dongle (works, but shares the one controller with the HDD).

## If it happens again

1. **Turn the port off** (protects the HDD, no restart needed):
   ```bash
   echo 1 | sudo tee /sys/bus/usb/devices/1-0:1.0/usb1-port1/disable
   ```
2. **HDD already gone?** Shut down, unplug xero itself (not the UPS) for ~10 s, start it.
3. **Keep it off for good:**
   ```bash
   sudo ~/code/homelab/projects/spotifyd/install_builtin_bluetooth_off.sh
   ```

- **Alert:** `projects/healthcheck/check_bluetooth_drops.sh`, every 15 min: urgent on 5+ drops or hangs in 3 min, or a dead controller. It misses a chip that hangs and then goes quiet (12-28).

**Faults per day,** to compare after any change:
```bash
journalctl _TRANSPORT=kernel --no-pager -o short-iso --since 2026-11-01 \
  | grep -E 'usb 1-1: USB disconnect|hci[0-9]: command .*tx timeout' \
  | cut -c1-10 | sort | uniq -c
```
`journalctl -k` only shows the current boot; use `_TRANSPORT=kernel` for older ones.

## When to try the built-in chip again

- **Trigger:** a kernel or firmware update that names this chip (7265, `8087:0a2a`) or an Intel Bluetooth reset loop.
- **First build a cut-off** that turns the port off within seconds of a loop (not built). Add `options btusb enable_autosuspend=n` in `/etc/modprobe.d/btusb.conf` too: free, though probably redundant here. Then `install_builtin_bluetooth_off.sh --undo`, unplug xero ~10 s, and watch for 2-3 weeks: faults have been up to 13 days apart.
