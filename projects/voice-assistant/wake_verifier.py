#!/usr/bin/env python3
"""The openwakeword container's entrypoint: the stock wyoming-openwakeword server,
plus a second check ("verifier") on every wake and a log of near-miss windows.

Why: the "Hey Jarvis" model's score alone cannot tell our house's conversation and
phone media from a real "Hey Jarvis" (false wakes scored 0.92-1.00, 2026-12-23).
openWakeWord's answer is a small per-home verifier: logistic regression on the
same 16x96 embedding window the wake model just scored, trained on this house's
real wakes vs its false ones (train_verifier.sh). It runs on embeddings the
server already computed, so it adds no delay.

- Every frame scoring above WINDOW_LOG_ABOVE (0.3) is appended to
  WINDOW_LOG_DIR/<day>.f32 (1536 float32 per row) with a row in <day>.csv: the
  training data, aligned exactly as live. Kept WINDOW_KEEP_DAYS (60).
- A wake word with VERIFIER_DIR/<name>.json is checked: a frame that passes
  --threshold but scores under the verifier's threshold is turned into 0, so the
  stock handler does not fire. VERIFY_MODE=log only logs what it would do.
- No verifier file: stock behaviour.

Runs the image's own released code: the stock handler is subclassed, not copied,
so check this still imports after an image update (docker logs openwakeword).
"""
import json
import logging
import os
import time
from datetime import datetime
from pathlib import Path

import numpy as np
import wyoming_openwakeword.__main__ as oww_main
from wyoming.wake import Detect
from wyoming_openwakeword.handler import OpenWakeWordEventHandler

log = logging.getLogger("verifier")
VERIFIER_DIR = Path(os.environ.get("VERIFIER_DIR", "/custom/verifiers"))
MODE = os.environ.get("VERIFY_MODE", "on")
LOG_DIR = Path(os.environ.get("WINDOW_LOG_DIR", "/windows"))
LOG_ABOVE = float(os.environ.get("WINDOW_LOG_ABOVE", "0.3"))
KEEP_DAYS = int(os.environ.get("WINDOW_KEEP_DAYS", "60"))
MAX_ROWS_PER_DAY = int(os.environ.get("WINDOW_MAX_ROWS_PER_DAY", "20000"))  # ~120 MB
OWNER = os.environ.get("WINDOW_OWNER", "")  # uid:gid for the files, e.g. 1000:1000


class Verifier:
    def __init__(self, path):
        d = json.loads(path.read_text())
        self.mean = np.asarray(d["mean"], np.float32)
        self.scale = np.asarray(d["scale"], np.float32)
        self.w = np.asarray(d["w"], np.float32)
        self.b = float(d["b"])
        self.threshold = float(d["threshold"])

    def score(self, window):
        x = (window.reshape(-1) - self.mean) / self.scale
        return float(1 / (1 + np.exp(-(x @ self.w + self.b))))


def load_verifiers():
    out = {}
    for p in sorted(VERIFIER_DIR.glob("*.json")):
        try:
            out[p.stem] = Verifier(p)
            log.info("verifier for %s: %s (threshold %.2f, mode %s)", p.stem, p, out[p.stem].threshold, MODE)
        except Exception as e:  # a bad file must not take the wake word down
            log.error("verifier %s not loaded: %s", p, e)
    return out


class WindowLog:
    """Append-only per-day log of scored windows; never raises."""

    def __init__(self):
        self.day, self.rows = None, 0

    def _own(self, p):
        if OWNER:
            u, g = (int(x) for x in OWNER.split(":"))
            os.chown(p, u, g)

    def _roll(self, day):
        self.day = day
        csv = LOG_DIR / f"{day}.csv"
        self.rows = sum(1 for _ in csv.open()) if csv.exists() else 0
        cutoff = time.time() - KEEP_DAYS * 86400
        for p in LOG_DIR.glob("*.*"):
            if p.suffix in (".f32", ".csv") and p.stat().st_mtime < cutoff:
                p.unlink()

    def add(self, now, wake, prob, vscore, decision, window):
        try:
            LOG_DIR.mkdir(parents=True, exist_ok=True)
            day = now.strftime("%Y-%m-%d")
            if day != self.day:
                self._roll(day)
            if self.rows >= MAX_ROWS_PER_DAY:
                return
            f32, csv = LOG_DIR / f"{day}.f32", LOG_DIR / f"{day}.csv"
            new = not csv.exists()
            with f32.open("ab") as f:
                f.write(window.astype(np.float32).tobytes())
            with csv.open("a") as f:
                v = "" if vscore is None else f"{vscore:.4f}"
                f.write(f"{now.isoformat(timespec='milliseconds')},{wake},{prob:.4f},{v},{decision}\n")
            if new:
                self._own(f32)
                self._own(csv)
            self.rows += 1
        except Exception as e:
            log.error("window log: %s", e)


VERIFIERS = None  # loaded on first use: main() sets up logging after import
WINDOWS = WindowLog()


class Checked:
    """Wraps a detector's OpenWakeWord model: same probabilities, except a wake
    the verifier rejects comes out as 0."""

    def __init__(self, inner, name, threshold):
        global VERIFIERS
        if VERIFIERS is None:
            VERIFIERS = load_verifiers()
        self.inner, self.name, self.threshold = inner, name, threshold
        self.verifier = VERIFIERS.get(name)

    def process_streaming(self, features):
        m = self.inner
        for prob in m.process_streaming(features):
            if prob > LOG_ABOVE:
                # The window the model just scored: the generator decrements
                # new_embeddings before it runs and yields (pyopen_wakeword 1.1).
                start = len(m.embeddings) - (m.new_embeddings + 1)
                window = m.embeddings[start:start + m.input_windows]
                v = self.verifier.score(window) if self.verifier else None
                decision = "below"
                if prob > self.threshold:
                    if v is None:
                        decision = "pass"
                    elif v >= self.verifier.threshold:
                        decision = "verified"
                    else:
                        decision = "rejected" if MODE == "on" else "would-reject"
                    log.info("%s %.2f verifier %s: %s", self.name, prob,
                             "-" if v is None else f"{v:.2f}", decision)
                WINDOWS.add(datetime.now().astimezone(), self.name, prob, v, decision, window)
                if decision == "rejected":
                    prob = 0.0
            yield prob

    def reset(self):
        self.inner.reset()

    def __getattr__(self, attr):
        return getattr(self.inner, attr)


class Handler(OpenWakeWordEventHandler):
    async def handle_event(self, event):
        keep = await super().handle_event(event)
        if Detect.is_type(event.type):  # detectors are (re)made on Detect
            for d in self.detectors.values():
                if not isinstance(d.oww_model, Checked):
                    d.oww_model = Checked(d.oww_model, d.id, self.threshold)
        return keep


oww_main.OpenWakeWordEventHandler = Handler

if __name__ == "__main__":
    oww_main.run()
