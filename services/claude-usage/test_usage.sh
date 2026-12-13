#!/usr/bin/env bash
# End-to-end check: one tiny real Claude run (Haiku, under a cent at list
# price), then compare its own token count with what the store got.
#   services/claude-usage/test_usage.sh
# Shows up on the dashboard as purpose "usage-test".
set -euo pipefail
cd "$(dirname "$0")"
out=$(OTEL_RESOURCE_ATTRIBUTES=purpose=usage-test claude -p --model haiku --output-format json "Reply with the word ok" </dev/null)
sid=$(jq -r .session_id <<<"$out")
want=$(jq '[.modelUsage[] | .inputTokens + .outputTokens + .cacheReadInputTokens + .cacheCreationInputTokens] | add' <<<"$out")
sleep 3
got=$(curl -fsS http://127.0.0.1:9092/api/v1/query --data-urlencode \
  "query=sum(increase(claude_code_token_usage_tokens_total{session_id=\"$sid\",purpose=\"usage-test\"}[10m] anchored))" |
  jq -r '.data.result[0].value[1] // "nothing"')
echo "Claude says $want tokens, the store says $got"
[ "$got" = "$want" ] && echo "ok" || { echo "MISMATCH"; exit 1; }
