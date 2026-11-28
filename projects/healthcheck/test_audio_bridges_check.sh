#!/bin/bash
# Runs healthcheck.sh's audio-bridge block on its own against the live
# broker, so the alarm path can be seen without stopping a real bridge or
# sending mail. Run on xero:
#   projects/healthcheck/test_audio_bridges_check.sh          # real topics, should be green
#   projects/healthcheck/test_audio_bridges_check.sh --fake   # fake topics: missing + offline, two runs
# --fake publishes a retained "offline" on healthcheck-test/offline/available
# and clears it on exit; healthcheck-test/missing/available is never published.
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; source .env.mqtt; set +a

block=$(sed -n '/^# Audio MQTT bridges/,/^# MirAIe AC: is the climate/p' projects/healthcheck/healthcheck.sh | sed '$d')
tmp=$(mktemp -d)
cleanup() {
  rm -rf "$tmp"
  [ -n "${fake:-}" ] && docker exec mosquitto mosquitto_pub -h localhost -u "$MQTT_USERNAME" -P "$MQTT_PASSWORD" \
    -t healthcheck-test/offline/available -r -n 2>/dev/null
}
trap cleanup EXIT
block=${block//'$HOME/.cache/healthcheck'/$tmp}

run() {
  problems=(); eval "$block"
  echo "tile problem: $audio_bridges_problem_bool  states: $audio_bridges_states"
  if [ ${#problems[@]} -gt 0 ]; then printf 'ALERT: %s\n' "${problems[@]}"; else echo "alert: (none)"; fi
}

fake=""
if [ "${1:-}" = --fake ]; then
  fake=1
  docker exec mosquitto mosquitto_pub -h localhost -u "$MQTT_USERNAME" -P "$MQTT_PASSWORD" \
    -t healthcheck-test/offline/available -r -m offline
  export AUDIO_BRIDGE_TOPICS="whitenoise/available|wol Pi|real one, stays online
healthcheck-test/offline/available|test|fake, retained offline
healthcheck-test/missing/available|test|fake, never published"
  echo "--- run 1 (tile red, no alert yet):"; run
  echo "--- run 2 (alert):"; run
  export AUDIO_BRIDGE_TOPICS="whitenoise/available|wol Pi|real one"
  echo "--- run 3 (recovered, countdown cleared):"; run
  [ -e "$tmp/audio-bridges-failing-since" ] && echo "FAIL: countdown file left behind" || echo "countdown file cleared"
else
  run
fi
