#!/usr/bin/env bash
# End-to-end check of the offline copy (public/sw.js) in headless Chromium.
# Runs a throwaway copy of the built image on 127.0.0.1:$PORT (localhost is a
# secure context, so the service worker registers), loads it once live, then
# makes xero "unreachable" two ways and reloads each time:
#   - container paused (docker pause)   - connects, never answers: the 3s timeout
#   - container stopped (docker stop)   - connection refused
# and once more live in between, to check no banner shows when it answers.
# The live projects-ui container is not touched. Build first:
#   docker compose build projects-ui
#
# Usage: offline-check.sh [OUT_DIR]
#        offline-check.sh --live URL    # just load the real site: no banner, no errors
set -euo pipefail

PLAYWRIGHT=1.55.0
HERE=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" = "--live" ]; then
  exec docker run --rm --network host --ipc host \
    -v "$HERE/offline-check.mjs:/work/offline-check.mjs:ro" -e URL="$2" -e LIVE=1 \
    "mcr.microsoft.com/playwright:v${PLAYWRIGHT}-noble" \
    sh -c "cd /tmp && npm init -y >/dev/null && npm i --silent playwright@${PLAYWRIGHT} >/dev/null \
           && cp /work/offline-check.mjs . && node offline-check.mjs"
fi

OUT_DIR=$(realpath -m "${1:-./projects-ui-offline}")
PORT=${PORT:-8139}
NAME=projects-ui-offline-check
IMAGE=${IMAGE:-homelab-projects-ui}
REPO=$(cd "$HERE/../../.." && pwd)

rm -rf "$OUT_DIR" && mkdir -p "$OUT_DIR"
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" -p "127.0.0.1:$PORT:80" -v "$REPO/tracker:/data/tracker:ro" "$IMAGE" >/dev/null
cleanup() { docker unpause "$NAME" >/dev/null 2>&1 || true; docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# The browser script writes /out/want-<step> and waits for /out/go-<step>.
handshake() {
  local step=$1; shift
  while [ ! -e "$OUT_DIR/want-$step" ]; do
    docker ps -q -f name=projects-ui-offline-browser | grep -q . || return 1
    sleep 0.5
  done
  "$@" >/dev/null
  touch "$OUT_DIR/go-$step"
}

docker run --rm -d --name projects-ui-offline-browser --network host --ipc host \
  -v "$HERE/offline-check.mjs:/work/offline-check.mjs:ro" \
  -v "$OUT_DIR:/out" \
  -e URL="http://localhost:$PORT/projects/" \
  "mcr.microsoft.com/playwright:v${PLAYWRIGHT}-noble" \
  sh -c "cd /tmp && npm init -y >/dev/null && npm i --silent playwright@${PLAYWRIGHT} >/dev/null \
         && cp /work/offline-check.mjs . && node offline-check.mjs > /out/log.txt 2>&1; echo \$? > /out/exit" >/dev/null

handshake pause docker pause "$NAME"
handshake unpause docker unpause "$NAME"
handshake stop docker stop "$NAME"
while [ ! -e "$OUT_DIR/exit" ]; do sleep 0.5; done

cat "$OUT_DIR/log.txt"
rm -f "$OUT_DIR"/want-* "$OUT_DIR"/go-*
exit "$(cat "$OUT_DIR/exit")"
