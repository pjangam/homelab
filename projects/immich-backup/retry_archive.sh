#!/usr/bin/env bash
# The 2nd of the month, 04:00 (job-glacier-archive-retry): starts the monthly
# Immich archive again unless it completed this month. It starts the normal
# job, so log, lock, alerts and dashboard history are that job's; if that is
# still running from the 1st, systemd does not start it twice.
#   retry_archive.sh [--dry-run]
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
UNIT=job-glacier-archive.service
LOG=${ARCHIVE_LOG:-$REPO/backup.log}
log() { echo "[$(date)] Immich archive retry: $*"; }

ts=$(grep -aF "Immich archive complete:" "$LOG" | tail -1 | grep -oP '^\[\K[^]]+' || true)
done_at=0
[[ -n $ts ]] && done_at=$(date -d "$ts" +%s)
if [[ $done_at -ge $(date -d "$(date +%Y-%m-01)" +%s) ]]; then
  log "not needed, completed $ts"; exit 0
fi
active=${ARCHIVE_ACTIVE:-$(systemctl --user is-active "$UNIT" || true)}
case $active in active|activating) log "not needed, a run is in progress"; exit 0 ;; esac
log "no completed run this month, starting $UNIT"
[[ ${1:-} == --dry-run ]] || systemctl --user start --no-block "$UNIT"
