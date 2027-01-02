#!/usr/bin/env bash
# Prints a problem (emoji headline + indented details) while the last run of
# the Immich Glacier archive is a failed one; prints nothing when it is fine.
# healthcheck.sh runs it every 15 min, so a failure stays listed until a run
# succeeds: the script's own one-off alert is lost if the network is down when
# it fails (2027-01-01: link dropped, upload failed, email and push both lost).
#
# A failed run is either of:
#   - record_run.sh saved a non-zero exit (or a signal) for the job's last run
#   - backup.log has a run that began after the last completed one, and the job
#     is not running now (a hard power cut, where nothing recorded the exit)
# The headline carries the failure's time, so a failed retry alerts afresh and
# a retry in progress does not read as "all clear".
# ARCHIVE_LOG / ARCHIVE_RUN / ARCHIVE_ACTIVE stand in for the real ones in tests.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
UNIT=job-glacier-archive.service
LOG=${ARCHIVE_LOG:-$REPO/backup.log}
RUN=${ARCHIVE_RUN:-${XDG_STATE_HOME:-$HOME/.local/state}/jobs-dashboard/$UNIT.run}

epoch_of_last() {  # epoch of the last log line holding $1, 0 if none
  local ts
  ts=$(grep -aF "$1" "$LOG" 2>/dev/null | tail -1 | grep -oP '^\[\K[^]]+')
  [ -n "$ts" ] && date -d "$ts" +%s 2>/dev/null || echo 0
}
active=${ARCHIVE_ACTIVE:-$(systemctl --user is-active "$UNIT" 2>/dev/null)}
running=false
case "$active" in active|activating|deactivating) running=true ;; esac

done_at=$(epoch_of_last "Immich archive complete:")
began_at=$(epoch_of_last "originals to archive (")
ended_at=0; status=0
[ -r "$RUN" ] && read -r ended_at _ _ status _ < "$RUN"

failed_at=0
if [ "$status" != 0 ] && [ "$ended_at" -gt "$done_at" ]; then
  failed_at=$ended_at; why="exit $status"
fi
if ! $running && [ "$began_at" -gt "$done_at" ] && [ "$began_at" -gt "$failed_at" ]; then
  failed_at=$began_at; why="began then and never finished"
fi
[ "$failed_at" -gt 0 ] || exit 0

echo "🗄️ Immich photo backup to S3 failed ($(date -d "@$failed_at" '+%-d %b %H:%M'))"
echo "  $why; see backup.log. Finished bundles are kept"
if $running; then
  echo "  another run is in progress now"
elif [ "$(date +%F_%H)" \< "$(date +%Y-%m)-02_04" ]; then
  echo "  retries by itself on the 2nd at 04:00"
else
  echo "  rerun on xero: systemctl --user start --no-block $UNIT"
fi
