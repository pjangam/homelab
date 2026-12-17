"""Offline check of #incidents replies with fake Discord objects: a reply in a
post's thread, a Discord "reply" to the post in the channel (answered in the
post's thread, opened if missing), and a new message in the channel (its own
thread) all reach reply_triage with the right thread and context; other
people are ignored, ideas still go to handle(), a crash reacts ❌. Run with the
bot's uv python, like test_watchdog.py."""
import asyncio, os, sys, tempfile
from pathlib import Path
from unittest import mock
sys.path.insert(0, os.path.dirname(__file__))
import bot

ME, IDEAS, INC = 1, 10, 30
tmp = Path(tempfile.mkdtemp())
bot.STATE_DIR, bot.THREADS_FILE, bot.PR_THREADS_FILE = tmp, tmp / "t.json", tmp / "p.json"

POST = "**triage: spotifyd keeps restarting**\nFound: ..."


def post_msg(mid, channel):
    p = mock.MagicMock(id=mid, content=POST)
    p.create_thread = mock.AsyncMock(return_value=thread(mid, channel))
    return p


def thread(tid, parent):
    t = mock.MagicMock(spec=bot.discord.Thread, id=tid, parent_id=parent.id)
    t.parent = parent
    t.send = mock.AsyncMock()
    return t


def channel(cid):
    c = mock.MagicMock(spec=bot.discord.TextChannel, id=cid)
    c.fetch_message = mock.AsyncMock(side_effect=lambda mid: post_msg(mid, c))
    return c


def message(mid, text, ch, author=ME, ref=None, existing_thread=None):
    m = mock.MagicMock(id=mid, content=text, channel=ch, attachments=[])
    m.author.id, m.author.bot = author, False
    m.reference = mock.MagicMock(message_id=ref) if ref else None
    m.add_reaction = mock.AsyncMock()
    m.remove_reaction = mock.AsyncMock()
    m.create_thread = mock.AsyncMock(return_value=thread(mid, ch))
    m.guild.get_thread.return_value = existing_thread
    return m


async def main():
    client = bot.IdeaBot(ME, IDEAS, None, INC)
    client.handle = mock.AsyncMock()
    inc, ideas = channel(INC), channel(IDEAS)
    calls = []

    async def reply(thread_id, text, context):
        calls.append((thread_id, text, context))
        return True, "answer"
    with mock.patch.object(bot, "run_reply_triage", reply), \
         mock.patch.object(type(client), "user", new=mock.PropertyMock(return_value=None)):
        # 1. reply inside the post's thread: thread id = post id
        t = thread(500, inc)
        m = message(501, "why?", t)
        await client.on_message(m)
        assert calls[-1] == (500, "why?", POST), calls
        t.send.assert_awaited_with("answer", allowed_mentions=mock.ANY)
        m.add_reaction.assert_awaited_with("✅")

        # 2. Discord reply to the post in the channel, post has no thread yet
        m = message(502, "is it fixed?", inc, ref=600)
        await client.on_message(m)
        assert calls[-1] == (600, "is it fixed?", POST), calls
        m.create_thread.assert_not_awaited()  # thread goes on the post, not the reply

        # 3. Discord reply to a post that already has its thread
        existing = thread(700, inc)
        m = message(503, "check the Pi", inc, ref=700, existing_thread=existing)
        await client.on_message(m)
        assert calls[-1] == (700, "check the Pi", POST), calls
        assert existing.send.await_count == 2  # "answered here" note + answer

        # 4. new message in the channel: own thread, no context
        m = message(504, "is the Pi ok?", inc)
        await client.on_message(m)
        assert calls[-1] == (504, "is the Pi ok?", ""), calls
        m.create_thread.assert_awaited_once()

        # someone else, and an idea: not triage
        await client.on_message(message(505, "hi", inc, author=2))
        await client.on_message(message(506, "an idea", ideas))
        assert len(calls) == 4 and client.handle.await_count == 1

    async def broken(*_):
        raise RuntimeError("boom")
    with mock.patch.object(bot, "run_reply_triage", broken):
        bad = message(507, "why?", thread(500, inc))
        await client.on_message(bad)  # must not raise
        bad.add_reaction.assert_awaited_with("❌")

    # the real subprocess, missing: the user gets a reason, not silence
    with mock.patch.object(bot, "REPLY_TRIAGE", tmp / "missing.sh"):
        ok, text = await bot.run_reply_triage(1, "x", "")
    assert not ok and "Could not start" in text, text
    print("incident routing ok")

asyncio.run(main())
