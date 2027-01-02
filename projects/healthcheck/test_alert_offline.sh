#!/usr/bin/env bash
# Runs healthcheck.sh's sending block alone, with curl and the senders stubbed:
# an alert raised offline must be held and sent by the next online run.
set -uo pipefail
cd "$(dirname "$0")/../.."
block=$(sed -n '/^STATE_FILE="\$SCRIPT_DIR\/.healthcheck_state"/,$p' projects/healthcheck/healthcheck.sh)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail=0
go() {  # net up|down, problem text or ''
  ( SCRIPT_DIR=$t net=$1; problems=(); [ -n "$2" ] && problems=("$2")
    curl() { [ "$net" = up ]; }
    send_email() { echo "MAIL $1"; }; push_ntfy() { echo "PUSH $1"; }
    eval "$block" )
}
want() { if grep -q "$2" <<< "$3"; then echo "ok   $1"; else echo "FAIL $1: got '$3'"; fail=1; fi; }
P="🗄️ Immich photo backup to S3 failed (1 Jan 06:29)"$'\n'"  exit 1"
want "offline: held" "alert held" "$(go down "$P")"
want "offline: nothing marked sent" "^no$" "$([ -e "$t/.healthcheck_state" ] && echo yes || echo no)"
want "back online: sent" "PUSH .*failed" "$(go up "$P")"
want "same problem again: not repeated" "^none$" "$(r=$(go up "$P"); echo "${r:-none}")"
want "resolved offline: held" "alert held" "$(go down "")"
want "resolved online: all clear" "PUSH .*all clear" "$(go up "")"
exit $fail
