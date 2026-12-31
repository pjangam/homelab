#!/usr/bin/env bash
# Build the room sensor's firmware on the 2019 MacBook and flash it.
#   ./flash_from_mac.sh
# First time: plug the spare ESP32 into this Mac. It shows the board's MAC and
# asks before erasing it, and refuses the boards already in use elsewhere.
# Later: with nothing plugged in it flashes over WiFi.
# Ends in live logs; Ctrl-C leaves them (the board keeps running).
# secrets.yaml (gitignored) is copied from xero; XERO_SSH overrides the target.
set -euo pipefail
cd "$(dirname "$0")"

ESPHOME_VERSION=2026.12.3
CONFIG=room-sensor-living.yaml
XERO="${XERO_SSH:-pramod@xero}"
VENV="$HOME/.cache/esphome-venv-$ESPHOME_VERSION"
DEVICE_IP=$(sed -n 's/^  static_ip: *//p' "$CONFIG" | head -1)

in_use() {  # the bedroom satellite's MAC is not recorded, hence the prompt too
  case "$1" in
    30:76:f5:e7:5e:54) echo "the Diwali WLED board (only copy of its presets)" ;;
    d8:bf:c0:97:53:10) echo "the living room voice satellite" ;;
    b0:3f:d3:51:77:ec) echo "the smart-switch bench board" ;;
  esac
}

[ "$(uname)" = Darwin ] || { echo "Run this on the Mac" >&2; exit 1; }

if scp -q -o ConnectTimeout=5 "$XERO:code/homelab/projects/wifi-person-detector/esphome/secrets.yaml" secrets.yaml.new; then
  mv secrets.yaml.new secrets.yaml; chmod 600 secrets.yaml
elif [ -f secrets.yaml ]; then
  echo "== Could not copy secrets.yaml from $XERO; using the local copy"
else
  echo "secrets.yaml missing and $XERO unreachable" >&2; exit 1
fi

if [ ! -x "$VENV/bin/esphome" ]; then
  echo "== Installing ESPHome $ESPHOME_VERSION into $VENV"
  py=
  for c in python3.13 python3.12 python3.14 python3; do
    if command -v "$c" >/dev/null && "$c" -c 'import sys; sys.exit(not (3,12) <= sys.version_info < (3,16))'; then
      py=$c; break
    fi
  done
  [ -n "$py" ] || { echo "Need Python 3.12+: brew install python@3.12" >&2; exit 1; }
  rm -rf "$VENV"
  "$py" -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --upgrade pip
  # cbor2 6.x has no Intel Mac wheel and would need Rust to build.
  "$VENV/bin/pip" install --quiet "cbor2==5.7.1" "esphome==$ESPHOME_VERSION"
fi

target=
for port in /dev/cu.usbserial-* /dev/cu.SLAB_USBtoUART* /dev/cu.wchusbserial*; do
  [ -e "$port" ] || continue
  mac=$("$VENV/bin/esptool" --port "$port" read-mac 2>/dev/null |
    grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1 | tr 'A-F' 'a-f' || true)
  [ -n "$mac" ] || { echo "== $port: no ESP32 answered, skipping"; continue; }
  used=$(in_use "$mac")
  if [ -n "$used" ]; then echo "== $port is $used, skipping"; continue; fi
  read -r -p "ESP32 $mac on $port: erase it and make it the room sensor? [y/N] " a
  if [ "$a" = y ]; then target=$port; break; fi
done
if [ -z "$target" ] && nc -z -G 3 "$DEVICE_IP" 6053 2>/dev/null; then target=$DEVICE_IP; fi
if [ -z "$target" ]; then
  echo "No board chosen on USB and none at $DEVICE_IP. Use a data cable (some only charge)." >&2
  exit 1
fi

echo "== Building, then flashing to $target (a first build can take 10+ minutes)"
exec "$VENV/bin/esphome" run "$CONFIG" --device "$target"
