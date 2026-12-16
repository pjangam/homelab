"""Offline check of #pr-watch routing with fake Discord objects: questions and
thread follow-ups go to pr_query, ideas still go to handle(), other people are
ignored, and a busy idea run does not block a PR question. Run with the bot's
uv python, like test_watchdog.py."""
import asyncio, os, sys, tempfile
from pathlib import Path
from unittest import mock
sys.path.insert(0, os.path.dirname(__file__))
import bot

ME, IDEAS, PRS = 1, 10, 20
tmp = Path(tempfile.mkdtemp())
bot.STATE_DIR, bot.THREADS_FILE, bot.PR_THREADS_FILE = tmp, tmp / "t.json", tmp / "p.json"


def thread(tid, parent):
    t = mock.MagicMock(spec=bot.discord.Thread, id=tid, parent_id=parent)
    t.send = mock.AsyncMock()
    return t


def message(mid, text, channel, author=ME):
    m = mock.MagicMock(id=mid, content=text, channel=channel, attachments=[])
    m.author.id, m.author.bot = author, False
    m.add_reaction = mock.AsyncMock()
    m.create_thread = mock.AsyncMock(return_value=thread(mid, channel.id))
    m.guild.get_thread.return_value = None
    return m


async def main():
    client = bot.IdeaBot(ME, IDEAS, PRS)
    client.handle = mock.AsyncMock()
    prs = mock.MagicMock(spec=bot.discord.TextChannel, id=PRS)
    ideas = mock.MagicMock(spec=bot.discord.TextChannel, id=IDEAS)
    calls = []

    async def query(question, previous):
        calls.append((question, previous))
        return {"ok": True, "messages": ["a", "b"], "filter": {"conflict": True}}
    with mock.patch.object(bot, "run_pr_query", query):
        async with client.lock:  # an idea run in progress
            first = message(100, "PRs with conflicts", prs)
            await asyncio.wait_for(client.on_message(first), 2)
        assert calls == [("PRs with conflicts", None)], calls
        assert first.create_thread.return_value.send.await_count == 2
        first.add_reaction.assert_awaited_once_with("✅")
        await client.on_message(message(101, "which need review?", thread(100, PRS)))
        assert calls[1] == ("which need review?", {"conflict": True}), calls
        assert bot.load_threads(bot.PR_THREADS_FILE) == {"100": {"conflict": True}}
        await client.on_message(message(102, "PRs", prs, author=2))
        assert len(calls) == 2, "someone else's message was acted on"
        client.handle.assert_not_awaited()
        await client.on_message(message(103, "an idea", ideas))
        assert len(calls) == 2 and client.handle.await_count == 1

    async def broken(*_):
        raise RuntimeError("boom")
    with mock.patch.object(bot, "run_pr_query", broken):
        bad = message(104, "PRs", prs)
        await client.on_message(bad)  # must not raise
        bad.add_reaction.assert_awaited_once_with("❌")

    # the real subprocess, crashing: the user gets a reason, not silence
    with mock.patch.object(bot, "PR_QUERY", tmp / "missing.py"):
        res = await bot.run_pr_query("x", None)
    assert not res["ok"] and "crashed" in res["messages"][0], res
    print("pr routing ok")

asyncio.run(main())
