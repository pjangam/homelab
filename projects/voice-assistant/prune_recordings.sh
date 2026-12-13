#!/usr/bin/env bash
# Runs prune_recordings.py inside the homeassistant container. HA writes the
# recordings as root, so run as pramod every delete failed with EACCES
# (2026-12-12 to 12-13, 1.9GB piled up). In the container the script is root
# but sees only what HA sees. HA not running = nothing recording: skip.
#   projects/voice-assistant/prune_recordings.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
[ "$(docker inspect -f '{{.State.Running}}' homeassistant 2>/dev/null)" = true ] || { echo "homeassistant not running - skipped"; exit 0; }
exec docker exec -i -e RECORDINGS=/voice_recordings homeassistant python3 - < prune_recordings.py
