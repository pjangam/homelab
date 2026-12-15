# Label Claude Code's token counts with this Mac's own name, and with the client
# and task taken from the folder it is started in:
# ~/code/techspian/<client>/<task>/...
# The name, because the hostname Claude sends follows the network on macOS (a
# work Mac showed up as ip-192-168-0-59.ec2.internal, 2026-12-15).
# Installed to ~/.claude/work-labels.zsh by services/claude-usage/setup-mac.sh;
# edit the copy in the repo. It only sets a variable, so it works with any
# claude() wrapper (two of those in one shell clash).
typeset -g _claude_machine="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
_claude_machine=${_claude_machine//[^A-Za-z0-9._-]/-}
_claude_work_labels() {
  local root=${CLAUDE_WORK_ROOT:-$HOME/code/techspian} rest client task labels="machine=$_claude_machine"
  # Only ever touch a value this function set
  [[ -z $OTEL_RESOURCE_ATTRIBUTES || $OTEL_RESOURCE_ATTRIBUTES == (machine|client)=* ]] || return 0
  if [[ $PWD == $root/* ]]; then
    rest=${PWD#$root/}
    client=${rest%%/*}
    [[ $rest == */* ]] && { task=${rest#*/}; task=${task%%/*}; }
    labels+=",client=${client//[^A-Za-z0-9._-]/-}${task:+,task=${task//[^A-Za-z0-9._-]/-}}"
  fi
  export OTEL_RESOURCE_ATTRIBUTES=$labels
  return 0
}
autoload -Uz add-zsh-hook && add-zsh-hook chpwd _claude_work_labels
_claude_work_labels
# A claude started directly by `tmux new-session` gets tmux's environment, not
# this shell's, unless tmux is told to copy the variable.
if command -v tmux >/dev/null && tmux show -gv update-environment 2>/dev/null | grep -v OTEL_RESOURCE_ATTRIBUTES >/dev/null &&
  ! tmux show -gv update-environment 2>/dev/null | grep OTEL_RESOURCE_ATTRIBUTES >/dev/null; then
  tmux set -ga update-environment OTEL_RESOURCE_ATTRIBUTES 2>/dev/null
fi
true
