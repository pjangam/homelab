#!/usr/bin/env bash
# Should healthcheck.sh watch the AC? Exit 1 only when the "AC health alerts"
# switch in HA (input_boolean.ac_health_alerts) is off - winter. On, missing or
# HA not answering = exit 0: the check itself copes with HA being down.
set -uo pipefail
REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
[ -n "${HA_TOKEN:-}" ] || HA_TOKEN=$(grep -m1 '^HA_TOKEN=' "$REPO/.env.healthcheck" | cut -d= -f2- | tr -d '"')
state=$(curl -s --max-time 10 -H "Authorization: Bearer $HA_TOKEN" \
  http://localhost:8123/api/states/input_boolean.ac_health_alerts | jq -r '.state // empty' 2>/dev/null)
[ "$state" != off ]
