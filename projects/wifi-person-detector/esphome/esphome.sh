#!/usr/bin/env bash
# ESPHome in docker on xero, for checking, watching and updating over WiFi.
# Not for compiling: build_on_xero.sh does that with a CPU limit.
#   esphome.sh config                          # validate the YAML
#   esphome.sh logs --device 192.168.1.129
#   esphome.sh upload --device 192.168.1.129   # what build_on_xero.sh built
# Pinned, because ESPectre needs 2026.10+ and :stable here is older. Keep the
# version the same as in flash_from_mac.sh and movement_test.sh.
set -euo pipefail
cd "$(dirname "$0")"
cmd="$1"; shift
tty=(); [ -t 0 ] && tty=(-t)
exec docker run --rm -i "${tty[@]}" --net host -v "$PWD":/config \
  -v esphome-build:/config/.esphome \
  ghcr.io/esphome/esphome:2026.12.3 "$cmd" "${CONFIG:-room-sensor-living.yaml}" "$@"
