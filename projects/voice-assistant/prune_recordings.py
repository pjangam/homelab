#!/usr/bin/env python3
"""Keep HA's voice debug recordings small: what a run heard, nothing else.

HA (assist_pipeline: debug_recording_dir) saves one folder per pipeline run,
<dir>/<device id>/<pipeline>/<run>/, holding 00_wake-*.wav (everything the
satellite streamed while waiting for the wake word - hours of room noise) and,
when the wake word fired, 01_stt-*.wav (the command). Unpruned that was 2.8GB
in three days (2026-10). For each run nobody is writing to any more:

- no 01_stt file      -> the wake word never fired: delete the run
- 00_wake longer than KEEP_WAKE_S -> keep only its last KEEP_WAKE_S seconds,
  which hold the sound that woke it (what we need for a false wake)
- older than KEEP_DAYS -> delete the run

Run by the voice-recordings-prune job (projects/jobs-dashboard/jobs.toml).
  RECORDINGS   default ~/voice-recordings (outside every backup)
"""
import os
import shutil
import sys
import time
import wave
from pathlib import Path

ROOT = Path(os.environ.get("RECORDINGS", Path.home() / "voice-recordings"))
KEEP_DAYS = 3
KEEP_WAKE_S = 10
IDLE_S = 120  # HA writes a live run's wake file continuously


def trim_wake(path: Path) -> bool:
    with wave.open(str(path), "rb") as w:
        params = w.getparams()
        frame_bytes = params.nchannels * params.sampwidth
        keep = KEEP_WAKE_S * params.framerate
        header_ok = params.nframes > 0
        # A header HA never finalized (stopped mid-run) says 0 frames
        nframes = params.nframes if header_ok else (path.stat().st_size - 44) // frame_bytes
        if nframes <= keep * 1.5:
            return False
        if header_ok:
            w.setpos(nframes - keep)
            frames = w.readframes(keep)
    if not header_ok:
        with open(path, "rb") as f:
            f.seek(-keep * frame_bytes, os.SEEK_END)
            frames = f.read()
    tmp = path.with_suffix(".tmp")
    with wave.open(str(tmp), "wb") as out:
        out.setparams(params._replace(nframes=0))
        out.writeframes(frames)
    os.utime(tmp, (path.stat().st_atime, path.stat().st_mtime))
    tmp.replace(path)
    return True


def main() -> int:
    if not ROOT.is_dir():
        print(f"{ROOT} missing - recording off?")
        return 0
    now = time.time()
    deleted = trimmed = 0
    for run in sorted(p for p in ROOT.glob("*/*/*") if p.is_dir()):
        files = list(run.iterdir())
        newest = max((f.stat().st_mtime for f in files), default=run.stat().st_mtime)
        if now - newest < IDLE_S:
            continue
        if now - newest > KEEP_DAYS * 86400 or not any(f.name.startswith("01_stt") for f in files):
            shutil.rmtree(run)
            deleted += 1
            continue
        for f in files:
            if f.name.startswith("00_wake") and f.suffix == ".wav":
                try:
                    trimmed += trim_wake(f)
                except (wave.Error, EOFError, OSError) as e:
                    print(f"{f}: {e}", file=sys.stderr)
    # Device/pipeline folders left empty by the deletes
    for d in sorted(ROOT.glob("*/*"), reverse=True):
        if d.is_dir() and not any(d.iterdir()):
            d.rmdir()
    if deleted or trimmed:
        print(time.strftime("%F %T"), f"deleted {deleted} runs, trimmed {trimmed} wake files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
