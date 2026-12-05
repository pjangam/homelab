#!/usr/bin/env bash
# Applies services/openclaw/policy.json to the openclaw-gateway's config
# (/home/node/.openclaw/openclaw.json in the openclaw-home volume).
#
# The policy lives in the repo, not only in the volume, so a reset volume or a
# setting changed from the web UI can be put back by re-running this.
# Safe to re-run. Restarts the gateway, then runs `openclaw security audit` so the result is visible.
#
# Usage: services/openclaw/apply_config.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

# Only the one variable we need from the root .env - never source the whole file.
tailnet=$(grep -E '^TAILNET_SUFFIX=' .env | cut -d= -f2- | tr -d '"'"'")
[ -n "$tailnet" ] || { echo "TAILNET_SUFFIX missing from .env" >&2; exit 1; }

batch=$(sed "s/{tailnet}/$tailnet/g" services/openclaw/policy.json | python3 -c 'import sys,json;print(json.dumps(json.load(sys.stdin)))')

docker compose --profile cli run --rm -T openclaw-cli config set --batch-json "$batch"
# Some paths (browser, elevated) only apply on restart; always restart, it's cheap.
docker restart openclaw-gateway >/dev/null
until [ "$(docker inspect -f '{{.State.Health.Status}}' openclaw-gateway)" = healthy ]; do sleep 5; done
docker compose --profile cli run --rm -T openclaw-cli security audit || true
