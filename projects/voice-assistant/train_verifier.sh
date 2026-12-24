#!/usr/bin/env bash
# Train the "Hey Jarvis" verifier from ~/voice-windows + verifier_labels.txt, inside
# the openwakeword container (numpy, same model as live). Prints a cross-validated
# report; changes nothing unless --write.
#   projects/voice-assistant/train_verifier.sh            # report only
#   projects/voice-assistant/train_verifier.sh --write    # also install the model:
#       writes wakewords/verifiers/hey_jarvis.json and restarts openwakeword
# Extra negatives: false wakes saved before the window log began (archive of
# 2026-12 minus the 12-16 18:4x test session, and ~/voice-clips wakes with no command
# before 2026-12-24 11:45). Env WAKE_THRESHOLD (0.8): the --threshold it will sit behind.
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
write=""; [ "${1:-}" = --write ] && write=1
tmp=$(mktemp -d); trap 'rm -rf "$tmp"; docker exec openwakeword rm -rf /tmp/train' EXIT
mkdir "$tmp/neg"
for f in "$HOME"/archive/wake-tuning-2026-12/*-wake.wav; do
  case "$(basename "$f")" in 1216-18[45]*) continue;; esac
  cp "$f" "$tmp/neg/"
done
( cd "$HOME/voice-clips" && ls -1 */*.wav ) > "$tmp/clip-names.txt" || true
python3 - "$HOME/voice-clips" "$tmp/neg" <<'PY'
import re, shutil, sys
from pathlib import Path
clips, neg = Path(sys.argv[1]), Path(sys.argv[2])
for day in sorted(clips.glob("2026-*")):
    files = sorted(p.name for p in day.glob("*.wav"))
    for i, f in enumerate(files):
        if "-1-wake-" not in f or (day.name + f[:6]) >= "2026-12-24114500":
            continue
        nxt = next((g for g in files[i + 1:] if "-2-command-" in g), "")
        if re.search(r"-2-command-(nothing|nevermind)\.wav$", nxt):
            shutil.copy(day / f, neg / f"{day.name}-{f}")
PY
docker exec openwakeword sh -c 'rm -rf /tmp/train; mkdir /tmp/train'
docker cp "$tmp/." openwakeword:/tmp/train/ >/dev/null
docker cp "$here/train_verifier.py" openwakeword:/tmp/train/ >/dev/null
docker cp "$here/verifier_labels.txt" openwakeword:/tmp/train/ >/dev/null
out=(); [ -n "$write" ] && out=(--out /tmp/train/hey_jarvis.json)
docker exec openwakeword nice -n 15 /usr/src/.venv/bin/python /tmp/train/train_verifier.py \
  --labels /tmp/train/verifier_labels.txt --clip-names /tmp/train/clip-names.txt \
  --neg-clips /tmp/train/neg --wake-threshold "${WAKE_THRESHOLD:-0.8}" "${out[@]}"
if [ -n "$write" ]; then
  mkdir -p "$here/wakewords/verifiers"
  docker cp openwakeword:/tmp/train/hey_jarvis.json "$here/wakewords/verifiers/hey_jarvis.json" >/dev/null
  docker restart openwakeword >/dev/null
  echo "installed; openwakeword restarted. Check: docker logs openwakeword | grep verifier"
fi
