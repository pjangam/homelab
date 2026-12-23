"""Our own voice clips: what woke a satellite and what it heard next.

HA's debug recording (`debug_recording_dir`) loses runs: its writer thread
stops for good the first time no audio arrives for 5 s (`queue.get(timeout=5)`
in assist_pipeline/run.py), so after any WiFi hiccup the rest of that run -
including the wake and the command - is never written, and the half-file is
then pruned. That lost the 2026-12-23 10:21 false wake. The two Wyoming
proxies see every byte anyway, so they save the clips themselves:

  <CLIPS_DIR>/<YYYY-MM-DD>/<HHMMSS>-1-wake-<word>.wav     last WAKE_S before the detection
  <CLIPS_DIR>/<YYYY-MM-DD>/<HHMMSS>-2-command-<text>.wav  the whole command, named by its transcript

Files older than KEEP_DAYS are deleted on each save. Stdlib only (the
wake-proxy image is bare python:3.12-alpine). Never raises: a failed save is
logged and the voice pipeline carries on.
"""
import os
import re
import shutil
import time
import wave
from collections import deque
from pathlib import Path

CLIPS_DIR = Path(os.environ.get("CLIPS_DIR", "/clips"))
KEEP_DAYS = float(os.environ.get("CLIPS_KEEP_DAYS", "3"))
WAKE_S = 10
# uid:gid for the files; the containers run as root and the user plays/deletes them
OWNER = os.environ.get("CLIPS_OWNER", "")


class Ring:
    """The last `seconds` of a PCM stream, kept as whole chunks."""

    def __init__(self, seconds=WAKE_S):
        self.seconds = seconds
        self.fmt = (16000, 2, 1)
        self.chunks = deque()
        self.size = 0

    def start(self, rate, width, channels):
        self.fmt = (rate, width, channels)
        self.chunks.clear()
        self.size = 0

    def add(self, pcm):
        self.chunks.append(pcm)
        self.size += len(pcm)
        cap = self.seconds * self.fmt[0] * self.fmt[1] * self.fmt[2]
        while self.chunks and self.size - len(self.chunks[0]) >= cap:
            self.size -= len(self.chunks.popleft())

    def pcm(self):
        return b"".join(self.chunks)


def _slug(text, n=60):
    return re.sub(r"[^\w]+", "_", text.strip().lower()).strip("_")[:n] or "nothing"


def _chown(p):
    if OWNER:
        uid, _, gid = OWNER.partition(":")
        os.chown(p, int(uid), int(gid or uid))


def prune(now=None):
    now = now or time.time()
    for day in CLIPS_DIR.glob("????-??-??"):
        for f in day.iterdir():
            if now - f.stat().st_mtime > KEEP_DAYS * 86400:
                f.unlink()
        if not any(day.iterdir()):
            shutil.rmtree(day, ignore_errors=True)


def save(kind, label, pcm, fmt, log=print):
    """kind '1-wake' / '2-command'. Returns the path, or None."""
    try:
        if not pcm:
            return None
        rate, width, channels = fmt
        day = CLIPS_DIR / time.strftime("%Y-%m-%d")
        new_day = not day.exists()
        day.mkdir(parents=True, exist_ok=True)
        if new_day:
            _chown(day)
        path = day / f"{time.strftime('%H%M%S')}-{kind}-{_slug(label)}.wav"
        with wave.open(str(path), "wb") as w:
            w.setnchannels(channels)
            w.setsampwidth(width)
            w.setframerate(rate)
            w.writeframes(pcm)
        _chown(path)
        prune()
        return path
    except Exception as e:  # noqa: BLE001 - a clip must never break the pipeline
        log(f"clip save failed: {e!r}")
        return None
