#!/usr/bin/env bash
# Score saved wake-ups with the live "Hey Jarvis" model, to pick --threshold
# (docker-compose.yml, openwakeword). Changes nothing live. ~2s per clip.
#   projects/voice-assistant/score_wakes.sh [folder]
# Folder: pairs of <name>-wake.wav and <name>-stt.wav, default
# ~/archive/wake-tuning-2026-12 (copies: ~/voice-recordings is pruned at 3 days).
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
dir="${1:-$HOME/archive/wake-tuning-2026-12}"
trap 'docker exec openwakeword rm -rf /tmp/score' EXIT
docker exec openwakeword sh -c 'rm -rf /tmp/score /tmp/w; mkdir /tmp/score'
docker cp "$dir" openwakeword:/tmp/score/clips >/dev/null
docker cp "$here/score_wakes.py" openwakeword:/tmp/score/ >/dev/null
docker exec -e ROW_AT="${ROW_AT:-.5}" openwakeword nice -n 15 /usr/src/.venv/bin/python /tmp/score/score_wakes.py /tmp/score/clips
