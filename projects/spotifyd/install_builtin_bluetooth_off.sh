#!/usr/bin/env bash
# Turn xero's faulty built-in Bluetooth chip off, now and at every boot.
#   sudo projects/spotifyd/install_builtin_bluetooth_off.sh          # off for good
#   sudo projects/spotifyd/install_builtin_bluetooth_off.sh --undo   # back on
set -euo pipefail
UNIT=builtin-bluetooth-off.service
PORT=/sys/bus/usb/devices/1-0:1.0/usb1-port1/disable
[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
if [ "${1:-}" = --undo ]; then
  systemctl disable --now "$UNIT" || true
  rm -f "/etc/systemd/system/$UNIT"; systemctl daemon-reload
  echo 0 > "$PORT"; echo "Built-in Bluetooth is back on."; exit 0
fi
install -m 644 "$(dirname "$(readlink -f "$0")")/$UNIT" /etc/systemd/system/
systemctl daemon-reload
systemctl enable "$UNIT"
systemctl restart "$UNIT"
sleep 2
[ "$(cat "$PORT")" = 1 ] || { echo "FAILED: the port is still on" >&2; exit 1; }
echo "Built-in Bluetooth is off, now and at every boot."
