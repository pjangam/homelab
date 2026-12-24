#!/usr/bin/env python3
"""Train the "Hey Jarvis" verifier (wake_verifier.py) from this house's own data.
Runs inside the openwakeword container (numpy only), see train_verifier.sh.

Data:
- Window log (/windows/<day>.f32 + .csv): every frame the live server scored
  above 0.3, with the exact 16x96 embedding window the wake model saw.
- verifier_labels.txt: time ranges of real "Hey Jarvis" ("positive") or audio
  to leave out ("skip"). Everything else is a negative, except the frames
  around a wake whose command clip was a real command (real use: left out).
- Optional negative clips (saved false wakes): scored offline at 4 alignments.

Frames are grouped into events (a gap over 1.5 s splits them). Logistic
regression, class-balanced, L2. 5-fold cross-validation by event picks the
verifier threshold: the highest that still accepts >= 95% of real events.
Prints the report; writes the model JSON only with --out.
"""
import argparse
import json
import re
import sys
import wave
from datetime import datetime
from pathlib import Path

import numpy as np

DIM = 16 * 96
GAP = 1.5  # seconds between frames that start a new event
NOT_REAL = {"nothing", "nevermind", "unknown", ""}


def parse_labels(path):
    out = []
    for line in Path(path).read_text().splitlines():
        line = line.split("#", 1)[0].split()
        if len(line) == 3:
            out.append((line[0], datetime.fromisoformat(line[1]), datetime.fromisoformat(line[2])))
    return out


def real_use_times(clip_names):
    """Times of wakes followed by a real command: '<day>/<HHMMSS>-2-command-<slug>.wav'."""
    out = []
    for n in clip_names:
        m = re.match(r"(\d{4}-\d\d-\d\d)/(\d{6})-2-command-(.*)\.wav$", n.strip())
        if m and m.group(3) not in NOT_REAL:
            out.append(datetime.strptime(m.group(1) + m.group(2), "%Y-%m-%d%H%M%S"))
    return out


def load_windows(wdir, labels, real_uses, min_prob):
    rows = []  # (time, prob, label, window)
    for csv in sorted(Path(wdir).glob("*.csv")):
        f32 = csv.with_suffix(".f32")
        lines = csv.read_text().splitlines()
        data = np.fromfile(f32, dtype=np.float32)
        n = min(len(lines), len(data) // DIM)
        data = data[:n * DIM].reshape(n, DIM)
        for line, win in zip(lines[:n], data):
            t, wake, prob, _v, _d = line.split(",")
            if wake != "hey_jarvis" or float(prob) <= min_prob:
                continue
            t = datetime.fromisoformat(t).replace(tzinfo=None)
            label = 0
            for kind, a, b in labels:
                if a <= t <= b:
                    label = 1 if kind == "positive" else None
            if label == 0 and any(-30 <= (u - t).total_seconds() <= 30 for u in real_uses):
                label = None
            if label is not None:
                rows.append((t, float(prob), label, win))
    rows.sort(key=lambda r: r[0])
    events, last = [], None
    for t, p, label, win in rows:
        if last is None or (t - last).total_seconds() > GAP or events[-1]["label"] != label:
            events.append({"label": label, "probs": [], "wins": [], "name": t.isoformat(timespec="seconds")})
        events[-1]["probs"].append(p)
        events[-1]["wins"].append(win)
        last = t
    return events


def clip_events(cdir, min_prob):
    from pyopen_wakeword import Model, OpenWakeWord, OpenWakeWordFeatures
    events = []
    for path in sorted(Path(cdir).glob("*.wav")):
        with wave.open(str(path)) as w:
            audio = w.readframes(w.getnframes())
        ev = {"label": 0, "probs": [], "wins": [], "name": path.name}
        for off in range(0, 1280, 320):  # 4 alignments
            feats, model = OpenWakeWordFeatures.from_builtin(), OpenWakeWord.from_builtin(Model.HEY_JARVIS)
            a = audio[off * 2:]
            for i in range(0, len(a), 2048):
                for f in feats.process_streaming(a[i:i + 2048]):
                    for p in model.process_streaming(f):
                        if p > min_prob:
                            s = len(model.embeddings) - (model.new_embeddings + 1)
                            ev["probs"].append(p)
                            ev["wins"].append(model.embeddings[s:s + model.input_windows].reshape(-1).copy())
        if ev["probs"]:
            events.append(ev)
    return events


def fit(X, y, l2=1.0, iters=400, lr=0.05):
    mean, scale = X.mean(0), X.std(0) + 1e-3
    Z = (X - mean) / scale
    w, b = np.zeros(Z.shape[1], np.float32), 0.0
    cw = np.where(y == 1, 0.5 / max(y.mean(), 1e-9), 0.5 / max(1 - y.mean(), 1e-9))
    m, v, mb, vb = np.zeros_like(w), np.zeros_like(w), 0.0, 0.0
    for i in range(1, iters + 1):  # Adam on weighted log loss + L2
        p = 1 / (1 + np.exp(-(Z @ w + b)))
        g = cw * (p - y)
        gw = Z.T @ g / len(y) + l2 * w / len(y)
        gb = g.mean()
        m, v = 0.9 * m + 0.1 * gw, 0.999 * v + 0.001 * gw * gw
        mb, vb = 0.9 * mb + 0.1 * gb, 0.999 * vb + 0.001 * gb * gb
        w -= lr * (m / (1 - 0.9 ** i)) / (np.sqrt(v / (1 - 0.999 ** i)) + 1e-8)
        b -= lr * (mb / (1 - 0.9 ** i)) / (np.sqrt(vb / (1 - 0.999 ** i)) + 1e-8)
    return {"mean": mean, "scale": scale, "w": w, "b": b}


def score(model, X):
    Z = (X - model["mean"]) / model["scale"]
    return 1 / (1 + np.exp(-(Z @ model["w"] + model["b"])))


def stack(events):
    X = np.array([w for e in events for w in e["wins"]], np.float32)
    y = np.array([e["label"] for e in events for _ in e["wins"]], np.float32)
    return X, y


def event_scores(model, events, wake_thr):
    """Per event: best verifier score over frames that pass the wake threshold
    (None if no frame passes: the wake model alone already ignores it)."""
    out = []
    for e in events:
        keep = [w for w, p in zip(e["wins"], e["probs"]) if p > wake_thr]
        out.append(float(score(model, np.array(keep)).max()) if keep else None)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--windows", default="/windows")
    ap.add_argument("--labels", required=True)
    ap.add_argument("--clip-names", help="file listing ~/voice-clips as <day>/<file>")
    ap.add_argument("--neg-clips", help="folder of false-wake clips to add as negatives")
    ap.add_argument("--wake-threshold", type=float, default=0.8,
                    help="openwakeword --threshold the verifier will sit behind")
    ap.add_argument("--min-recall", type=float, default=0.95)
    ap.add_argument("--out")
    a = ap.parse_args()

    real_uses = real_use_times(Path(a.clip_names).read_text().splitlines()) if a.clip_names else []
    events = load_windows(a.windows, parse_labels(a.labels), real_uses, 0.5)
    if a.neg_clips:
        events += clip_events(a.neg_clips, 0.5)
    pos = [e for e in events if e["label"] == 1]
    neg = [e for e in events if e["label"] == 0]
    print(f"events: {len(pos)} real, {len(neg)} other "
          f"({sum(len(e['wins']) for e in pos)} / {sum(len(e['wins']) for e in neg)} frames)")
    if len(pos) < 10 or len(neg) < 10:
        sys.exit("need at least 10 real and 10 other events: record more, or label them")

    rng = np.random.default_rng(0)
    fold = {id(e): i % 5 for i, e in enumerate(rng.permutation(np.array(events, dtype=object)))}
    held = [None] * len(events)
    for k in range(5):
        train = [e for e in events if fold[id(e)] != k]
        model = fit(*stack(train))
        test_idx = [i for i, e in enumerate(events) if fold[id(e)] == k]
        for i, s in zip(test_idx, event_scores(model, [events[i] for i in test_idx], a.wake_threshold)):
            held[i] = s

    gated = [(s, e) for s, e in zip(held, events) if s is not None]
    P = [s for s, e in gated if e["label"] == 1]
    N = [s for s, e in gated if e["label"] == 0]
    print(f"cross-validated, events passing wake threshold {a.wake_threshold}: {len(P)} real, {len(N)} other")
    print("verifier-threshold  real-accepted  other-accepted")
    best = None
    for t in np.arange(0.05, 1.0, 0.05):
        r = sum(s >= t for s in P) / max(len(P), 1)
        f = sum(s >= t for s in N)
        print(f"  {t:.2f}              {r:6.0%}         {f}/{len(N)}")
        if r >= a.min_recall:
            best = float(t)
    if best is None:
        sys.exit("no threshold keeps enough real wakes; not writing a model")
    for s, e in sorted(gated, key=lambda x: -x[0]):
        if e["label"] == 0 and s >= best:
            print(f"  still accepted: {e['name']} ({s:.2f})")
    for s, e in sorted(gated, key=lambda x: x[0]):
        if e["label"] == 1 and s < best:
            print(f"  real one rejected: {e['name']} ({s:.2f})")
    print(f"chosen verifier threshold {best:.2f}")

    if a.out:
        model = fit(*stack(events))
        Path(a.out).write_text(json.dumps({
            "wake_word": "hey_jarvis", "threshold": best, "wake_threshold": a.wake_threshold,
            "trained": datetime.now().isoformat(timespec="seconds"),
            "real_events": len(pos), "other_events": len(neg),
            "mean": model["mean"].round(5).tolist(), "scale": model["scale"].round(5).tolist(),
            "w": model["w"].round(6).tolist(), "b": float(model["b"]),
        }))
        print(f"wrote {a.out}")


if __name__ == "__main__":
    main()
