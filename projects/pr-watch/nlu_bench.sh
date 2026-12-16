#!/usr/bin/env bash
# Run nlu_bench.py with uv, gently. A systemd --user timer has no ~/.local/bin
# on its PATH, so the script's own `uv run` shebang fails there.
#   projects/pr-watch/nlu_bench.sh run|report|phrasings|correct ...
set -euo pipefail
export HF_HUB_DISABLE_TELEMETRY=1 HF_HUB_DISABLE_PROGRESS_BARS=1 TRANSFORMERS_VERBOSITY=error
export UV_HTTP_TIMEOUT=120
export OMP_NUM_THREADS=2   # half of xero's cores: less heat, HA stays quick
exec nice -n 10 "$HOME/.local/bin/uv" run --quiet --script "$(dirname "$(readlink -f "$0")")/nlu_bench.py" "$@"
