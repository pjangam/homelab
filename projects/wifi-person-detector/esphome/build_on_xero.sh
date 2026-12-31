#!/usr/bin/env bash
# Build the firmware on xero, gently: 2 CPU cores, low priority, and stopped if
# the CPU stays at MAX_C (default 85) for 15s. Then flash_from_xero.sh.
set -euo pipefail
cd "$(dirname "$0")"
MAX_C="${MAX_C:-85}"
name=esphome-room-sensor-build
cpu_c() {  # hottest coretemp/k10temp reading, whole degrees
  local h f t max=0
  for h in /sys/class/hwmon/hwmon*; do
    case "$(cat "$h/name")" in coretemp|k10temp) ;; *) continue ;; esac
    for f in "$h"/temp*_input; do t=$(cat "$f"); [ "$t" -gt "$max" ] && max=$t; done
  done
  echo $((max / 1000))
}
[ "$(cpu_c)" -gt 0 ] || { echo "cannot read the CPU temperature, not building" >&2; exit 1; }
docker run --rm --name "$name" --cpus 2 --cpu-shares 256 --memory 4g --net host \
  -v "$PWD":/config -v esphome-build:/config/.esphome \
  ghcr.io/esphome/esphome:2026.12.3 compile room-sensor-living.yaml &
pid=$!
trap 'docker stop -t 5 "$name" >/dev/null 2>&1 || true' INT TERM
hot=0; peak=0
while kill -0 "$pid" 2>/dev/null; do
  t=$(cpu_c); [ "$t" -gt "$peak" ] && peak=$t
  if [ "$t" -ge "$MAX_C" ]; then hot=$((hot + 1)); else hot=0; fi
  if [ "$hot" -ge 3 ]; then echo "== ${t}C for 15s, stopping the build"; docker stop -t 5 "$name" >/dev/null || true; break; fi
  sleep 5
done
rc=0; wait "$pid" || rc=$?
echo "== build exit $rc, CPU peaked at ${peak}C"
exit "$rc"
