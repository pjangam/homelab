#!/usr/bin/env bash
# Is xero's Bluetooth chip stuck in its crash loop, or has it already taken the
# USB controller down? Prints one problem (headline + indented details) for
# healthcheck.sh, or nothing. Background: projects/spotifyd/README.md (Traps).
#
# 2026-12-27: the chip dropped off USB every 2.1s for 46 min, then the whole
# controller died and the backup HDD went with it. Nothing said so until the
# next backup failed, two hours later.
#
#   - Looping: >= MIN_EVENTS in the last WINDOW_MIN. A loop makes ~85 in 3 min.
#     Single drops, and short bouts that recover by themselves, stay quiet.
#     Command timeouts count too: in November it hung without dropping off.
#   - Controller dead: checked first, because the drops stop when it dies and
#     the loop alone would then read as "all clear". A controller registered
#     after the death (driver re-bound) clears it, as does a reboot.
#
# Port 1-1 is the built-in chip only; a USB dongle would be on another port.
# Test: test_bluetooth_drops.sh
set -uo pipefail
JOURNALCTL=${JOURNALCTL:-journalctl}
WINDOW_MIN=3
MIN_EVENTS=5

last_hc=$("$JOURNALCTL" -k -b -r -n 1 -o cat --no-pager -g 'HC died|xHCI Host Controller' 2>/dev/null | tail -1)
if [[ "$last_hc" == *"HC died"* ]]; then
  echo "🔥🔌 URGENT xero's USB controller died"
  echo "  Everything on USB is gone, backup HDD included."
  echo "  Fix: sudo shutdown -h now, unplug xero (not the UPS) for 10s, start it."
  echo "  Usually the stuck Bluetooth chip: projects/spotifyd/README.md (Traps)"
  exit 0
fi

events=$("$JOURNALCTL" -k -b -o cat --no-pager --since "-${WINDOW_MIN}min" 2>/dev/null \
  | grep -cE 'usb 1-1: USB disconnect|Bluetooth: hci[0-9]+: command .* tx timeout')
if [ "$events" -ge "$MIN_EVENTS" ]; then
  echo "🔥📶 URGENT xero's Bluetooth chip is crash-looping"
  echo "  $events drops or hangs in the last ${WINDOW_MIN} min. It can take all USB down, backup HDD included."
  echo "  Now: echo 1 | sudo tee /sys/bus/usb/devices/1-0:1.0/usb1-port1/disable"
  echo "  Then, when it suits: sudo shutdown -h now, unplug xero (not the UPS) for 10s, start it. projects/spotifyd/README.md (Traps)"
fi
