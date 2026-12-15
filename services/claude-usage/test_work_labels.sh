#!/usr/bin/env bash
# Tests work-labels.zsh: labels from the folder, and that they reach a claude
# started directly by tmux on an already running server. Uses a private tmux
# socket and a fake folder tree; needs zsh and tmux.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; fails=0
export TMUX_TMPDIR="$T" CLAUDE_WORK_ROOT="$T/techspian"; unset TMUX OTEL_RESOURCE_ATTRIBUTES
trap 'tmux kill-server 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/techspian/hotelplanner/postbooking/api" "$T/techspian/acme/odd name" "$T/home" "$T/bin"
printf '#!/bin/sh\necho "Test Mac"\n' > "$T/bin/scutil"; chmod +x "$T/bin/scutil"; export PATH="$T/bin:$PATH"; M=machine=Test-Mac
expect() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: got '$2', want '$3'"; fails=$((fails+1)); }; }
z() { zsh -fc "$1; source $HERE/work-labels.zsh; $2; print -r -- \"\$OTEL_RESOURCE_ATTRIBUTES\""; }
W="$T/techspian"
expect "client and task" "$(z "cd $W/hotelplanner/postbooking" :)" $M,client=hotelplanner,task=postbooking
expect "deeper folder, same task" "$(z "cd $W/hotelplanner/postbooking/api" :)" $M,client=hotelplanner,task=postbooking
expect "client only" "$(z "cd $W/hotelplanner" :)" $M,client=hotelplanner
expect "elsewhere: machine only" "$(z "cd $T/home" :)" $M
expect "follows cd" "$(z "cd $T/home" "cd '$W/acme/odd name'")" $M,client=acme,task=odd-name
expect "cleared on leaving" "$(z "cd $W/hotelplanner/postbooking" "cd $T/home")" $M
expect "someone else's value kept" "$(z "export OTEL_RESOURCE_ATTRIBUTES=purpose=x; cd $W/acme" :)" purpose=x
tmux -f /dev/null new-session -d -s old -c "$T/home" "sleep 60"
zsh -fc "cd $W/hotelplanner/postbooking; source $HERE/work-labels.zsh; source $HERE/work-labels.zsh; tmux new-session -d -s new 'printenv OTEL_RESOURCE_ATTRIBUTES > $T/out'"
sleep 1
expect "reaches a command tmux starts" "$(cat "$T/out" 2>/dev/null)" $M,client=hotelplanner,task=postbooking
expect "tmux option added once" "$(tmux show -gv update-environment | grep -c OTEL)" 1
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
