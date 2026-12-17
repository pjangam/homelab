#!/usr/bin/env bash
# Tests reply_triage.sh with a stubbed claude: a thread with a session is
# resumed, one without gets a fresh run with the incident post in the prompt,
# a session Claude no longer has falls back to fresh, the new session is
# saved, the daily cap holds, bad input still answers. Starts no Claude run.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; fails=0
mkdir -p "$T/bin"; printf '#!/bin/sh\n' > "$T/bin/logger"
# Stub claude: logs argv and stdin; "--resume gone" = a pruned session (no result).
cat > "$T/claude" <<S
#!/bin/bash
echo "\$*" >> $T/argv; cat > $T/stdin
case "\$*" in *"--resume gone"*) echo "No conversation found" >&2; exit 1 ;; esac
echo '{"type":"result","subtype":"success","result":"answer here","session_id":"new-sess","total_cost_usd":0.1}'
S
chmod +x "$T/bin/logger" "$T/claude"; export PATH="$T/bin:$PATH"
export TRIAGE_STATE_DIR="$T/state" TRIAGE_CLAUDE="$T/claude"
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }
ask() { jq -nc --arg t "$1" --arg r "$2" --arg c "${3:-}" '{thread: $t, reply: $r, context: $c}' | "$HERE/reply_triage.sh"; }
threads="$T/state/threads"

out=$(ask 111 "why?" "**triage: x**")
expect "fresh: answers" "$(jq -r .text <<<"$out")" "answer here"
expect "fresh: ok" "$(jq -r .ok <<<"$out")" true
expect "fresh: no --resume" "$(grep -c -- --resume "$T/argv")" 0
expect "fresh: post in the prompt" "$(grep -c 'triage: x' "$T/stdin")" 1
expect "fresh: session saved" "$(jq -r .session "$threads/111.json")" new-sess
expect "fresh: still read-only fence" "$(grep -c -- '--permission-mode dontAsk' "$T/argv")" 1

mkdir -p "$threads"; echo '{"session":"old-sess","key":"spotify-x"}' > "$threads/222.json"; : > "$T/argv"
ask 222 "check the Pi" >/dev/null
expect "resume: uses the session" "$(grep -c -- '--resume old-sess' "$T/argv")" 1
expect "resume: reply in the prompt" "$(grep -c 'check the Pi' "$T/stdin")" 1
expect "resume: key kept" "$(jq -r .key "$threads/222.json")" spotify-x
expect "resume: session updated" "$(jq -r .session "$threads/222.json")" new-sess

echo '{"session":"gone","key":"k"}' > "$threads/333.json"; : > "$T/argv"
out=$(ask 333 "why?" "post")
expect "pruned session: two runs" "$(grep -c "^-p --model" "$T/argv")" 2
expect "pruned session: fresh answer" "$(jq -r .text <<<"$out")" "answer here"

out=$(echo '{"thread":"x; rm -rf /","reply":"a"}' | "$HERE/reply_triage.sh"); rc=$?
expect "bad thread id: refused" "$(jq -r .ok <<<"$out")" false
expect "bad thread id: exit 0" "$rc" 0

echo 20 > "$T/state/replies-$(date +%F)"; : > "$T/argv"
out=$(ask 111 "again")
expect "cap: refused" "$(jq -r .ok <<<"$out")" false
expect "cap: no run" "$(grep -c "^-p --model" "$T/argv")" 0

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
