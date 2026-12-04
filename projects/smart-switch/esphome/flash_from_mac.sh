#!/usr/bin/env bash
# Build the smart switch firmware on the Mac and flash it to the kandil board.
#   ./flash_from_mac.sh
# Board on this Mac's USB -> flashed over USB. Already on WiFi -> flashed OTA.
# Over USB it checks the board's MAC first, so a voice satellite that happens to
# be plugged in is never overwritten. BOARD_MAC=<mac> picks a different ESP32.
# Ends in live logs; Ctrl-C leaves them (the board keeps running).
#
# ESPHome lives in the same venv as projects/voice-assistant/esphome/build_on_mac.sh.
# secrets.yaml (gitignored) is copied from xero each run; XERO_SSH overrides the
# ssh target (default pramod@xero).
set -euo pipefail
cd "$(dirname "$0")"

ESPHOME_VERSION=2026.9.1
CONFIG=smart-switch-bench.yaml
BOARD_MAC="${BOARD_MAC:-b0:3f:d3:51:77:ec}"
XERO="${XERO_SSH:-pramod@xero}"
VENV="$HOME/.cache/esphome-venv-$ESPHOME_VERSION"
DEVICE_IP=$(sed -n 's/^  static_ip: *//p' "$CONFIG" | head -1)

[ "$(uname)" = Darwin ] || { echo "Run this on the Mac (on xero use esphome.sh)" >&2; exit 1; }

if scp -q -o ConnectTimeout=5 "$XERO:code/homelab/projects/smart-switch/esphome/secrets.yaml" secrets.yaml.new; then
  mv secrets.yaml.new secrets.yaml; chmod 600 secrets.yaml
elif [ -f secrets.yaml ]; then
  echo "== Could not copy secrets.yaml from $XERO; using the local copy"
else
  echo "secrets.yaml missing and $XERO unreachable" >&2; exit 1
fi

if [ ! -x "$VENV/bin/esphome" ]; then
  echo "== Installing ESPHome $ESPHOME_VERSION into $VENV"
  py=
  for c in python3.13 python3.12 python3.11 python3; do
    if command -v "$c" >/dev/null && "$c" -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then
      py=$c; break
    fi
  done
  [ -n "$py" ] || { echo "Need Python 3.11+: brew install python@3.12" >&2; exit 1; }
  "$py" -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --upgrade pip
  # cbor2 6.x has no Intel Mac wheel and would need Rust to build.
  "$VENV/bin/pip" install --quiet "cbor2==5.7.1" "esphome==$ESPHOME_VERSION"
fi

# Find the board before the long compile, not after it.
target=
for port in /dev/cu.usbserial-* /dev/cu.SLAB_USBtoUART* /dev/cu.wchusbserial*; do
  [ -e "$port" ] || continue
  out=$("$VENV/bin/esptool" --port "$port" read-mac 2>&1 || true)
  if grep -qi "$BOARD_MAC" <<<"$out"; then target=$port; break; fi
  echo "== $port is not the kandil board ($BOARD_MAC), skipping it:"
  tail -3 <<<"$out"
done
if [ -z "$target" ] && nc -z -G 3 "$DEVICE_IP" 6053 2>/dev/null; then target=$DEVICE_IP; fi
if [ -z "$target" ]; then
  echo "Kandil board not found on USB or at $DEVICE_IP. Plug it into this Mac with a data cable" >&2
  echo "(some are charge-only), mains side disconnected, and run this again." >&2
  exit 1
fi

echo "== Building, then flashing to $target (a first build can take 10+ minutes)"
exec "$VENV/bin/esphome" run "$CONFIG" --device "$target"
