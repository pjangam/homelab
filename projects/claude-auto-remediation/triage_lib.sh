#!/usr/bin/env bash
# Shared by run_triage.sh (a new diagnosis) and reply_triage.sh (a reply in
# its Discord thread): the one read-only fence and the one way to start
# `claude -p`, so a reply can never get more tools than the diagnosis had.
# Source it; it defines ALLOWED_TOOLS, DISALLOWED_TOOLS and run_claude.

TRIAGE_HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
REPO="$(cd "$TRIAGE_HERE/../.." && pwd)"
STATE_DIR="${TRIAGE_STATE_DIR:-$HOME/.local/state/claude-triage}"
CLAUDE="${TRIAGE_CLAUDE:-$HOME/.local/bin/claude}"
MODEL="${TRIAGE_MODEL:-sonnet}"
TIMEOUT_S="${TRIAGE_TIMEOUT_S:-600}"
BUDGET_USD="${TRIAGE_BUDGET_USD:-3}"
THREADS_DIR="$STATE_DIR/threads"   # <discord thread id>.json -> session, key
LOG_TAG="claude-triage"

# Read-only allowlist. Bash entries are prefix matches; there is no cat,
# grep, tail or ssh in Bash because those could read files the Read deny
# rules protect. The HA token is injected by ha_get.sh, never seen here.
H=projects/claude-auto-remediation; S=projects/spotifyd
ALLOWED_TOOLS=(
  "Read" "Grep" "Glob"
  "Bash(docker ps:*)" "Bash(docker logs:*)" "Bash(docker stats --no-stream:*)"
  "Bash(journalctl:*)"
  "Bash(systemctl --user status:*)" "Bash(systemctl --user list-timers:*)"
  "Bash(systemctl --user is-active:*)" "Bash(systemctl --user is-failed:*)"
  "Bash(tailscale status:*)" "Bash(ping -c:*)" "Bash(uptime)" "Bash(df -h:*)" "Bash(free -m)"
  "Bash($H/ha_get.sh:*)" "Bash(./$H/ha_get.sh:*)" "Bash($REPO/$H/ha_get.sh:*)"
  "Bash($S/check_spotify_listed.sh:*)" "Bash(./$S/check_spotify_listed.sh:*)" "Bash($REPO/$S/check_spotify_listed.sh:*)"
  "Bash($S/check_pi_spotifyd.sh)" "Bash(./$S/check_pi_spotifyd.sh)" "Bash($REPO/$S/check_pi_spotifyd.sh)"
)
DISALLOWED_TOOLS=(
  "Edit" "Write" "NotebookEdit" "WebFetch" "WebSearch" "Task" "Agent" "Bash(git:*)"
  "Read(**/.env*)" "Read(~/.config/**/env)" "Read(~/.config/**/*.env)"
  "Read(~/.config/spotifyd/**)" "Read(~/.config/gh/**)" "Read(~/.config/rclone/**)"
  "Read(~/.config/Bitwarden CLI/**)" "Read(~/.config/google-chrome/**)"
  "Read(~/.ssh/**)" "Read(~/.aws/**)" "Read(~/.gnupg/**)" "Read(~/.claude/.credentials.json)"
  "Read(./vw-data/**)" "Read(./certs/**)" "Read(./backups/**)" "Read(./postgres/**)"
  "Read(**/secrets.yaml)" "Read(**/secrets.h)" "Read(./services/mosquitto/passwd)"
  "Read(./services/albums/accounts.conf)" "Read(./services/tailscale/albums/**)"
  "Read(./docs/security_findings*)" "Read(~/.*_history)"
  "Read(./HOMEASSISTANT_CONFIG/secrets.yaml)" "Read(./HOMEASSISTANT_CONFIG/.storage/**)"
)

# run_claude <transcript> <prompt> [claude args...]
# One headless run with a clean environment: the calling watchdog may have
# exported HA_TOKEN or ntfy tokens (set -a; source .env.*), and the bot holds
# the Discord token. The prompt goes on stdin because the variadic tool flags
# would swallow a trailing argument. Returns claude's exit code (124: timeout).
run_claude() {
  local transcript="$1" prompt="$2"; shift 2
  (cd "$REPO" && env -i HOME="$HOME" USER="$USER" LANG="${LANG:-C.UTF-8}" TERM=dumb \
    OTEL_RESOURCE_ATTRIBUTES=purpose=incidents \
    PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin" \
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
    DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
    timeout "$TIMEOUT_S" "$CLAUDE" -p --model "$MODEL" \
      --output-format stream-json --verbose \
      --max-budget-usd "$BUDGET_USD" \
      --permission-mode dontAsk \
      --append-system-prompt "$(cat "$TRIAGE_HERE/prompt.md")" \
      "$@" \
      --allowedTools "${ALLOWED_TOOLS[@]}" \
      --disallowedTools "${DISALLOWED_TOOLS[@]}" \
      <<<"$prompt" > "$transcript" 2>"$transcript.err")
  local rc=$?
  [ -s "$transcript.err" ] || rm -f "$transcript.err"
  return $rc
}

# result_field <transcript> <jq expr>: a field of the run's final result line.
result_field() {
  grep '"type":"result"' "$1" | tail -1 | jq -r "$2 // empty" 2>/dev/null
}

# save_thread <thread id> <session id> <key>: so a reply resumes this session.
save_thread() {
  [ -n "$1" ] && [ -n "$2" ] || return 0
  mkdir -p "$THREADS_DIR"
  jq -nc --arg s "$2" --arg k "$3" --arg t "$(date -Iseconds)" \
    '{session: $s, key: $k, updated: $t}' > "$THREADS_DIR/$1.json.tmp" \
    && mv "$THREADS_DIR/$1.json.tmp" "$THREADS_DIR/$1.json"
}
