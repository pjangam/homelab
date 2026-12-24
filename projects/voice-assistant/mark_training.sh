#!/usr/bin/env bash
# Mark a "Hey Jarvis" recording session for the wake verifier (train_verifier.sh):
# everything said between start and stop is labelled a real "Hey Jarvis".
#   projects/voice-assistant/mark_training.sh start "family, living room"
#   ... everyone says "Hey Jarvis" ~20 times, a few seconds apart ...
#   projects/voice-assistant/mark_training.sh stop
# stop appends a "positive" line to verifier_labels.txt and says how many tries
# the satellites heard. Only say "Hey Jarvis" during the session: other talk near
# the satellite is fine, but no TV/phone audio with a lookalike in it.
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
state="$HOME/.cache/verifier-session"
case "${1:-}" in
  start)
    [ -f "$state" ] && { echo "a session is already open since $(cut -f1 "$state"); run: $0 stop"; exit 1; }
    mkdir -p "$(dirname "$state")"
    printf '%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "${2:-unnamed}" > "$state"
    echo "Session started $(date +%H:%M:%S). Say \"Hey Jarvis\" ~20 times, a few seconds apart, then: $0 stop"
    ;;
  stop)
    [ -f "$state" ] || { echo "no open session; run: $0 start \"who, where\""; exit 1; }
    IFS=$'\t' read -r from note < "$state"
    to=$(date +%Y-%m-%dT%H:%M:%S)
    echo "positive  $from  $to  # $note" >> "$here/verifier_labels.txt"
    rm "$state"
    # Heard = separate bursts of frames scoring over 0.5 in the window log.
    heard=$( (cat "$HOME"/voice-windows/*.csv 2>/dev/null || true) | python3 -c '
import sys
from datetime import datetime
a, b = datetime.fromisoformat(sys.argv[1]), datetime.fromisoformat(sys.argv[2])
last, n = None, 0
for line in sys.stdin:
    t, wake, p, _v, d = line.strip().split(",")
    t = datetime.fromisoformat(t).replace(tzinfo=None)
    if wake != "hey_jarvis" or not (a <= t <= b) or float(p) <= 0.5:
        continue
    if last is None or (t - last).total_seconds() > 1.5:
        n += 1
    last = t
print(n)' "$from" "$to")
    echo "Session $from -> $to labelled ($note): the satellites heard about $heard tries."
    echo "Added to $here/verifier_labels.txt. Tell Claude, or run train_verifier.sh."
    ;;
  status)
    [ -f "$state" ] && echo "open since $(cut -f1 "$state") ($(cut -f2 "$state"))" || echo "no open session"
    ;;
  *) echo "usage: $0 start \"who, where\" | stop | status"; exit 2 ;;
esac
