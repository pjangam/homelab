#!/usr/bin/env bash
# Times a post-detection re-check (bench_wake_recheck.py) on saved wake clips,
# inside the openwakeword container. Loads the CPU briefly; changes nothing live.
#   projects/voice-assistant/bench_wake_recheck.sh ~/voice-clips/<day>/*-1-wake-*.wav
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
trap 'docker exec openwakeword rm -rf /tmp/bench' EXIT
docker exec openwakeword sh -c 'rm -rf /tmp/bench; mkdir /tmp/bench'
args=()
for f in "$@"; do docker cp "$f" openwakeword:/tmp/bench/ >/dev/null; args+=("/tmp/bench/$(basename "$f")"); done
docker cp "$here/bench_wake_recheck.py" openwakeword:/tmp/bench/ >/dev/null
docker exec openwakeword /usr/src/.venv/bin/python /tmp/bench/bench_wake_recheck.py "${args[@]}"
