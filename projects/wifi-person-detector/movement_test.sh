#!/usr/bin/env bash
# Runs movement_test.py inside the ESPHome image, which has the board's API
# library. Run on xero:  ./movement_test.sh record fan-off-empty 30
#                        ./movement_test.sh report
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results
tty=(); [ -t 0 ] && tty=(-t)
exec docker run --rm -i "${tty[@]}" --net host --user "$(id -u):$(id -g)" \
  -e TZ=Asia/Kolkata -v "$PWD":/work -w /work --entrypoint python3 \
  ghcr.io/esphome/esphome:2026.12.3 movement_test.py "$@"
