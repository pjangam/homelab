#!/usr/bin/env bash
# ESPHome in docker on xero, for checking and watching - not for building:
# builds run on the Mac (flash_from_mac.sh), xero gets too hot.
#   esphome.sh config                          # validate the YAML
#   esphome.sh logs --device 192.168.1.129
# Pinned, because ESPectre needs 2026.10+ and :stable here is older. Keep the
# version the same as in flash_from_mac.sh and movement_test.sh.
set -euo pipefail
cd "$(dirname "$0")"
cmd="$1"; shift
tty=(); [ -t 0 ] && tty=(-t)
exec docker run --rm -i "${tty[@]}" --net host -v "$PWD":/config \
  -v esphome-build:/config/.esphome \
  ghcr.io/esphome/esphome:2026.12.3 "$cmd" "${CONFIG:-room-sensor-living.yaml}" "$@"
