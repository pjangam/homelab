"""Offline check of the watchdog and push: a fake disconnected client must
write outage.json, push once, and exit 1. Run with the bot's uv python:
  $(ls -d ~/.cache/uv/environments-v2/bot-*/bin/python3) test_watchdog.py"""
import asyncio, os, sys, tempfile, time
from pathlib import Path
from unittest import mock
sys.path.insert(0, os.path.dirname(__file__))
import bot

tmp = Path(tempfile.mkdtemp())
bot.STATE_DIR, bot.OUTAGE_FILE, bot.STALE_SECONDS = tmp, tmp / "outage.json", 0
pushes = []
bot.push = lambda *a: pushes.append(a)
fake = mock.Mock(down_since=time.monotonic() - 900, lock=asyncio.Lock())
exits = []
with mock.patch.object(bot.os, "_exit", side_effect=lambda c: exits.append(c) or (_ for _ in ()).throw(SystemExit)), \
     mock.patch.object(bot.asyncio, "sleep", new=mock.AsyncMock()):
    for _ in range(2):  # second run = after restart, outage file still there
        try:
            asyncio.run(bot.IdeaBot.watchdog(fake))
        except SystemExit:
            pass
assert exits == [1, 1], exits
assert len(pushes) == 1 and "lost" in pushes[0][0], pushes
assert bot.OUTAGE_FILE.exists()
env = bot.claude_env()
assert not any(k.startswith(("NTFY_", "DISCORD_")) for k in env)
print("watchdog ok:", pushes[0][1])
