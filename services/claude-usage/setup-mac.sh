#!/bin/bash
# Make Claude Code on this Mac report its token counts to xero, for the
# "Claude usage" Grafana dashboard (services/claude-usage/README.md).
# Run on the Mac, with Tailscale connected (xero serves this file and fills in
# its own address):
#   curl -fsS https://xero.<tailnet>/claude-usage/setup-mac.sh | bash
#   ... | bash -s -- --off          stop reporting
# Adds (or removes) its own lines in ~/.claude/settings.json, keeping the old
# file as settings.json.bak-usage, and one line in ~/.zshrc that loads
# ~/.claude/work-labels.zsh (client and task from ~/code/techspian/<client>/<task>).
# Sends counts, repository, client and task names, the machine name and the
# Claude account's email; never prompts or code. Safe to run again.
set -euo pipefail
main() {
  local base='https://xero.@@env "TAILNET_SUFFIX"@@/claude-usage' mode=on
  case "${1:-}" in
    "") ;;
    --off) mode=off ;;
    *) echo "unknown option: $1"; exit 2 ;;
  esac
  case "$base" in *.ts.net/*) ;; *) echo "Run the copy xero serves (see the top of this file), not the one in git."; exit 2 ;; esac
  python3 -c '' 2>/dev/null || { echo "python3 is missing. Run: xcode-select --install"; exit 1; }
  if [ "$mode" != off ]; then
    local code
    code=$(curl -s -o /dev/null -w '%{http_code}' -m 10 -X POST -H 'Content-Type: application/json' \
      -d '{"resourceMetrics":[]}' "$base/v1/metrics" || true)
    [ "$code" = 200 ] || { echo "xero did not accept a test message (HTTP $code). Is Tailscale connected? Nothing was changed."; exit 1; }
  fi
  python3 - "$base" "$mode" <<'PY'
import json, os, shutil, sys
base, mode = sys.argv[1:]
path = os.path.expanduser("~/.claude/settings.json")
os.makedirs(os.path.dirname(path), exist_ok=True)
settings = {}
if os.path.exists(path):
    try:
        with open(path) as f:
            settings = json.loads(f.read().strip() or "{}")
    except ValueError as e:
        sys.exit(f"{path} is not valid JSON ({e}). Nothing was changed.")
ours = {
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
    "OTEL_METRICS_EXPORTER": "otlp",
    "OTEL_EXPORTER_OTLP_PROTOCOL": "http/protobuf",
    "OTEL_EXPORTER_OTLP_METRICS_ENDPOINT": f"{base}/v1/metrics",
    "OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE": "cumulative",
    "OTEL_METRICS_INCLUDE_REPOSITORY": "true",
    "OTEL_RESOURCE_INCLUDE_HOST": "1",
    "OTEL_METRICS_INCLUDE_ACCOUNT_UUID": "false",
}
env = settings.get("env") or {}
theirs = env.get("OTEL_EXPORTER_OTLP_METRICS_ENDPOINT") or env.get("OTEL_EXPORTER_OTLP_ENDPOINT")
if theirs and not theirs.startswith(base):
    sys.exit(f"Claude here already reports to {theirs}. Nothing was changed.")
env = {k: v for k, v in env.items() if k not in ours}
if mode != "off":
    env.update(ours)
if env:
    settings["env"] = env
else:
    settings.pop("env", None)
if os.path.exists(path):
    shutil.copy2(path, path + ".bak-usage")
with open(path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
PY
  local rc="$HOME/.zshrc" labels="$HOME/.claude/work-labels.zsh"
  local line='[[ -r ~/.claude/work-labels.zsh ]] && source ~/.claude/work-labels.zsh  # homelab: claude-usage'
  if [ "$mode" = off ]; then
    rm -f "$labels" # the ~/.zshrc line does nothing without it
    echo "Done: new Claude sessions on this Mac no longer report."
    return
  fi
  curl -fsS -m 10 -o "$labels" "$base/work-labels.zsh"
  grep -qF 'work-labels.zsh' "$rc" 2>/dev/null || printf '\n%s\n' "$line" >> "$rc"
  echo "Labels in a new terminal tab:"
  (cd "$HOME" && zsh -ic 'print -r -- "  ${OTEL_RESOURCE_ATTRIBUTES:-NONE - ~/.zshrc did not load ~/.claude/work-labels.zsh}"' </dev/null 2>/dev/null | tail -1) || true
  echo "Done. Open a new terminal tab and start a new Claude session there; open ones don't report."
}
main "$@"
