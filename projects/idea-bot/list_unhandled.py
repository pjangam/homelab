#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Dry run of the bot's catch-up: list the user's #ideas messages from the last
7 days that carry no reaction from the bot. Reads nothing but channel history;
changes nothing. Usage: projects/idea-bot/list_unhandled.py"""
import json
import urllib.request
from pathlib import Path

env = dict(l.split("=", 1) for l in
           (Path.home() / ".config/idea-bot/env").read_text().split()
           if "=" in l)
H = {"Authorization": f"Bot {env['DISCORD_TOKEN']}",
     "User-Agent": "DiscordBot (idea-bot, 1)"}
MARKS = {"⏳", "✅", "❌", "⚠️"}


def get(path):
    req = urllib.request.Request(f"https://discord.com/api/v10{path}", headers=H)
    return json.load(urllib.request.urlopen(req, timeout=15))


for m in reversed(get(f"/channels/{env['IDEA_BOT_CHANNEL_ID']}/messages?limit=50")):
    if m["author"]["id"] != env["IDEA_BOT_USER_ID"] or m["type"] not in (0, 19):
        continue
    done = any(r.get("me") and r["emoji"]["name"] in MARKS
               for r in m.get("reactions", []))
    print("handled  " if done else "UNHANDLED", m["timestamp"][:16],
          m["content"][:70].replace("\n", " "))
