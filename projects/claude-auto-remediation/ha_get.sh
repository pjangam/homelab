#!/usr/bin/env bash
# Read-only Home Assistant API GET for the triage agent. The agent may run this
# but may not read .env* files, so the token stays out of its context: this
# script reads HA_TOKEN itself and prints only the response body.
#
#   projects/claude-auto-remediation/ha_get.sh states/sensor.foo
#   projects/claude-auto-remediation/ha_get.sh config/config_entries/entry
#   projects/claude-auto-remediation/ha_get.sh error_log
#
# GET only, loopback only, a path under /api/ of plain characters (no "..",
# no scheme, no spaces). Output capped at 200 KB.
set -uo pipefail

path="${1:?usage: $0 <api path after /api/, e.g. states/sensor.x>}"
path="${path#/}"; path="${path#api/}"
if [[ ! "$path" =~ ^[A-Za-z0-9_./?=\&:,-]*$ ]] || [[ "$path" == *..* ]]; then
  echo "ha_get: refused path '$path' (plain API paths only)" >&2
  exit 2
fi

REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
token="${HA_TOKEN:-}"
if [ -z "$token" ] && [ -f "$REPO/.env.healthcheck" ]; then
  token=$(grep -m1 '^HA_TOKEN=' "$REPO/.env.healthcheck" | cut -d= -f2- | tr -d '"')
fi
# /api/config is the home's location and settings: nothing a diagnosis needs.
if [ "$path" = "config" ] || [ "$path" = "config/" ]; then
  echo "ha_get: refused 'config' (home location); use config/config_entries/entry" >&2
  exit 2
fi
[ -n "$token" ] || { echo "ha_get: no HA_TOKEN available" >&2; exit 2; }

curl -sS -m 15 -X GET -H "Authorization: Bearer $token" \
  "http://localhost:8123/api/$path" | head -c 200000
echo
