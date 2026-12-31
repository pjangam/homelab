#!/usr/bin/env bash
# Flash the built firmware to the spare ESP32 on xero's USB.
#   ./flash_from_xero.sh          # list the ESP32s plugged in, writes nothing
#   ./flash_from_xero.sh <mac>    # erase that board and make it the room sensor
# Later updates go over WiFi: esphome.sh upload --device 192.168.1.129
# Listing resets each board it reads. Boards in use elsewhere are refused.
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=ghcr.io/esphome/esphome:2026.12.3
want=$(printf '%s' "${1:-}" | tr 'A-F' 'a-f')
in_use() {  # same list as flash_from_mac.sh; the bedroom satellite's MAC is unknown
  case "$1" in
    d8:bf:c0:97:53:10) echo "the living room voice satellite" ;;
    b0:3f:d3:51:77:ec) echo "the smart-switch bench board" ;;
  esac
}
target=
for port in /dev/ttyUSB* /dev/ttyACM*; do
  [ -e "$port" ] || continue
  mac=$(docker run --rm --device "$port" --entrypoint esptool "$IMAGE" --port "$port" read-mac 2>/dev/null |
    grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1 | tr 'A-F' 'a-f' || true)
  used=$(in_use "$mac")
  echo "$port: ${mac:-no ESP32 answered}${used:+ - $used, refused}"
  if [ -n "$mac" ] && [ -z "$used" ] && [ "$mac" = "$want" ]; then target=$port; fi
done
[ -n "$want" ] || exit 0
[ -n "$target" ] || { echo "$want not found, or refused" >&2; exit 1; }
exec docker run --rm --device "$target" -v "$PWD":/config -v esphome-build:/config/.esphome \
  "$IMAGE" upload room-sensor-living.yaml --device "$target"
