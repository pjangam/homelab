#!/usr/bin/env bash
# Tests check_archive.sh and retry_archive.sh on made-up logs. Starts nothing.
set -uo pipefail
cd "$(dirname "$0")"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export ARCHIVE_LOG=$t/log ARCHIVE_RUN=$t/run ARCHIVE_ACTIVE=inactive
fail=0
line() { echo "[$(date -d "@$1")] $2" >> "$t/log"; }
run() { echo "$1 1 1.0 $2 1" > "$t/run"; }
reset() { : > "$t/log"; rm -f "$t/run"; ARCHIVE_ACTIVE=inactive; }
want() {  # label, pattern ('' = no output), actual
  if { [ -z "$2" ] && [ -z "$3" ]; } || { [ -n "$2" ] && grep -q "$2" <<< "$3"; }; then echo "ok   $1"
  else echo "FAIL $1: got '$3'"; fail=1; fi
}
S="5 originals to archive (10 MB), 0 paths"; D="Immich archive complete: 2 objects uploaded"
now=$(date +%s); m1=$(date -d "$(date +%Y-%m-01)" +%s); old=$((m1 - 86400 * 20))

reset; line $old "$S"; line $((old+60)) "$D"; run $((old+61)) 0
want "last run fine: quiet" "" "$(./check_archive.sh)"
want "retry: none this month, starts" "starting job-glacier" "$(./retry_archive.sh --dry-run)"
line $((m1+10)) "$S"; run $((m1+20)) 1
want "failed run: listed" "failed (.*exit 1" "$(./check_archive.sh | tr '\n' ' ')"
want "retry after a failure: starts" "starting job-glacier" "$(./retry_archive.sh --dry-run)"
ARCHIVE_ACTIVE=activating
want "retry in progress: still listed" "in progress now" "$(./check_archive.sh)"
want "retry while running: skips" "in progress" "$(./retry_archive.sh --dry-run)"
ARCHIVE_ACTIVE=inactive; line $((m1+30)) "$D"; run $((m1+31)) 0
want "retry succeeded: quiet" "" "$(./check_archive.sh)"
want "completed this month: skips" "not needed, completed" "$(./retry_archive.sh --dry-run)"
reset; line $old "$D"; run $old 0; line $((old+100)) "$S"
want "hard power cut: listed" "never finished" "$(./check_archive.sh)"
ARCHIVE_ACTIVE=activating; want "first run in progress: quiet" "" "$(./check_archive.sh)"
reset; line $old "$D"; run $((old+50)) TERM
want "killed by shutdown: listed" "exit TERM" "$(./check_archive.sh)"
reset; want "no history: quiet" "" "$(./check_archive.sh)"
exit $fail
