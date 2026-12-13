# Label Claude Code's token counts with the client and task, taken from the
# folder it is started in: ~/code/techspian/<client>/<task>/...
# Installed to ~/.claude/work-labels.zsh by services/claude-usage/setup-mac.sh;
# edit the copy in the repo. It only sets a variable, so it works with any
# claude() wrapper (two of those in one shell clash).
_claude_work_labels() {
  local root=${CLAUDE_WORK_ROOT:-$HOME/code/techspian} rest client task
  # Only ever touch a value this function set
  [[ -z $OTEL_RESOURCE_ATTRIBUTES || $OTEL_RESOURCE_ATTRIBUTES == client=* ]] || return 0
  if [[ $PWD == $root/* ]]; then
    rest=${PWD#$root/}
    client=${rest%%/*}
    [[ $rest == */* ]] && { task=${rest#*/}; task=${task%%/*}; }
    export OTEL_RESOURCE_ATTRIBUTES="client=${client//[^A-Za-z0-9._-]/-}${task:+,task=${task//[^A-Za-z0-9._-]/-}}"
  else
    unset OTEL_RESOURCE_ATTRIBUTES
  fi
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
