#!/usr/bin/env python3
"""How fast can the wake proxy re-check a detection at several frame offsets?
Runs inside the openwakeword container (bench_wake_recheck.sh). For each clip
(a saved 1-wake clip: audio up to the detection) and each tail length, scores
the last N seconds at K offsets and prints peaks and wall time. The models are
loaded once and reset between offsets, as the proxy would keep them.
"""
import sys
import time
import wave

from pyopen_wakeword import Model, OpenWakeWord, OpenWakeWordFeatures


t0 = time.time()
FEATS, MODEL = OpenWakeWordFeatures.from_builtin(), OpenWakeWord.from_builtin(Model.HEY_JARVIS)
print(f"models loaded once in {time.time() - t0:.2f}s", flush=True)


def scores(audio):
    FEATS.reset()
    MODEL.reset()
    feats, model, out = FEATS, MODEL, []
    for i in range(0, len(audio), 2048):
        for f in feats.process_streaming(audio[i:i + 2048]):
            out += list(model.process_streaming(f))
    return out


for path in sys.argv[1:]:
    with wave.open(path) as w:
        pcm = w.readframes(w.getnframes())
    for secs in (2.0, 2.5, 3.0):
        for k in (4, 8):
            tail = pcm[-int(secs * 32000):]
            t = time.time()
            peaks = sorted(max(scores(tail[o * 2:]) or [0]) for o in range(0, 1280, 1280 // k))
            print(f"{path.rsplit('/', 1)[-1]}\t{secs}s x{k}\t{time.time() - t:.2f}s\t" + " ".join(f"{p:.2f}" for p in peaks), flush=True)
