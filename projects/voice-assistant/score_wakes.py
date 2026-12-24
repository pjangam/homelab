#!/usr/bin/env python3
"""Score saved wake recordings with the live wake model, frame by frame (80ms).
Runs inside the openwakeword container, see score_wakes.sh. Prints one line per
run, for 8 frame alignments, sorted: the peak score, and how many frames in a
row pass 0.5
(ROW_AT=0.9 to count a different level). <name>-wake.wav is the audio up to the wake, <name>-stt.wav what came
straight after; they are joined, because a wake file stops at the first frame
that passed.
"""
import os
import sys
import wave
from pathlib import Path

from pyopen_wakeword import Model, OpenWakeWord, OpenWakeWordFeatures


def pcm(path):
    with wave.open(str(path)) as w:
        return w.readframes(w.getnframes())


def scores(audio):
    feats, model, out = OpenWakeWordFeatures.from_builtin(), OpenWakeWord.from_builtin(Model.HEY_JARVIS), []
    for i in range(0, len(audio), 2048):
        for f in feats.process_streaming(audio[i:i + 2048]):
            out += list(model.process_streaming(f))
    return out


def run_length(s, t):
    best = cur = 0
    for p in s:
        cur = cur + 1 if p > t else 0
        best = max(best, cur)
    return best


for wake in sorted(Path(sys.argv[1]).glob("*-wake.wav")):
    name = wake.name[:-9]
    stt = wake.with_name(name + "-stt.wav")
    audio = pcm(wake)[-5 * 32000:] + (pcm(stt)[:2 * 32000] if stt.exists() else b"")
    # The score depends on where the 80ms frames start, so try 8 starts.
    runs = [scores(audio[o * 2:]) for o in range(0, 1280, 160)]
    peaks = sorted(max(r) for r in runs)
    t = float(os.environ.get("ROW_AT", ".5"))
    rows = sorted(run_length(r, t) for r in runs)
    print(f"{name}\tpeaks " + " ".join(f"{p:.2f}" for p in peaks) + f"\trow>{t} " + " ".join(map(str, rows)), flush=True)
