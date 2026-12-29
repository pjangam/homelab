# idea-bot

A Discord bot that sends ideas from the phone straight to the `idea-dump` agent. No logging in, no starting Claude, no resuming a session. Tracker entry: [`tracker/idea-bot.md`](../../tracker/idea-bot.md).

## How it works

| Step | What happens |
|---|---|
| You post in `#ideas` | a one-liner, a link, or both, in the private Discord server |
| Bot opens a thread on it | reacts ⏳, shows "typing" while it works |
| Headless Claude runs | `claude -p --agent idea-dump` in `~/code/homelab`, on the Claude subscription login |
| Agent writes and commits | `tracker/<slug>.md` + `PROJECTS.md`, pushed to `main` |
| Summary comes back | in the thread: file, commit, Cost/Effort, questions for you; ✅ or ❌ on your message |
| You reply in the thread | resumes the **same** Claude session, which updates the same file |

- **Host:** xero, `systemd --user` unit `idea-bot` (linger is on, so it runs with nobody logged in).
- **Only your Discord user ID** is acted on. Anyone else's message is ignored silently.
- **One idea at a time.** A second idea waits ("Queued behind another idea").
- **Refuses to run if the checkout is not on `main`.** Other sessions share this working tree and sometimes branch it.
- **Heals itself:** disconnected from Discord for 10 min (`IDEA_BOT_STALE_MIN`), it exits and systemd starts a fresh process. It waits while a Claude run is in progress.
- **Catches up:** on every connect it reads the last 7 days of `#ideas` and its active threads and processes your messages that have no ⏳/✅/❌/⚠️ from the bot. Ideas posted while it was down are not lost.
- **Tells you:** one ntfy push to `homelab-health` when an outage starts ("idea-bot lost Discord") and one when it is back, with the count of messages caught up. Restarts in between don't push again (`~/.local/state/idea-bot/outage.json`).
- **No inbound port.** The bot connects out to Discord, so there is nothing for `endpoints.toml`.

## PR questions in `#pr-watch`

The same bot answers questions about your GitHub PRs there. It runs [`projects/pr-watch/pr_query.py`](../pr-watch/README.md#ask-a-question-in-pr-watch) as a separate process and posts the answer in a thread.

- **On when** `IDEA_BOT_PR_CHANNEL_ID` is set in the env file; unset = off.
- **Own lock**, so an idea run does not hold up a PR question. 150 s limit.
- **Haiku, no tools, no repo context** - none of the idea-dump permissions below apply.
- **No catch-up:** questions sent while the bot was down are dropped.

## Incident replies in `#incidents`

Claude triage ([`claude-auto-remediation`](../claude-auto-remediation/README.md)) posts its diagnoses there, each in its own thread. The bot answers your replies.

- **On when** `INCIDENTS_CHANNEL_ID` is set; the unit loads it from `~/.config/claude-triage/env`. Unset = off.
- **Where:** a reply in a post's thread; a Discord "reply" to a post in the channel (answered in the post's thread, opened if missing); a new message in the channel (its own thread).
- **What runs:** `projects/claude-auto-remediation/reply_triage.sh`, which resumes the triage session **read-only** (the triage fence, not the idea-dump permissions). It cannot apply fixes.
- **Own lock**, so an idea run does not hold up a reply. Up to ~22 min (a failed resume plus a fresh run).
- **Catch-up looks back 1 day** (`INCIDENT_CATCH_UP_DAYS`), not 7.

## Diagrams

Every part and what talks to what (source `architecture.puml`):

![idea-bot architecture](architecture.svg)

One idea, then one reply in its thread, step by step (source `sequence_new_idea.puml`):

![new idea sequence](sequence_new_idea.svg)

Every decision one Discord message passes through, and where it stops (source `message_routing.puml`):

![message routing](message_routing.svg)

Edit a `.puml`, run `render_diagrams.sh` (PlantUML in Docker; xero has no Java) and commit the `.svg`/`.png` with it. Tildes are written `<U+007E>` in the sources: a bare `~` is PlantUML's escape character.

## What the agent may do

Headless runs use `--permission-mode dontAsk`: anything not on the list in `bot.py` (`ALLOWED_TOOLS`) is refused, not asked.

| Allowed | Refused |
|---|---|
| Read in the repo and the Claude memory notes; WebSearch, WebFetch | the rest of the disk, and in the repo: `.env*`, `secrets.yaml`/`secrets.h`, `certs/`, Docker data folders, `backups/`, password and account files, root logs, security findings (`DISALLOWED_TOOLS`) |
| Edit/Write in `tracker/`, Edit `PROJECTS.md` | writes anywhere else |
| `git status`, `git branch --show-current`, and `idea_git.py` (`save`, `push`, `log`, `diff`) for `tracker/<slug>.md` files only | all other git: its options reach files outside `tracker/` |
| `tracker.py`, `check_open_items.sh` | any other shell: no `ssh`, `curl`, `docker`, `rm` |

- **Why so tight:** the links you send are pages written by strangers, and a page can carry instructions. With no shell and no secrets readable, the worst a page can do is spoil the one tracker file.
- **Checked 2026-11-27** with `bot.py --probe` (below): tracker writes and commits allowed; `.env.mqtt`, `curl`, `rm`, writes to `projects/` and `git reset` refused.

## Files

| File | What |
|---|---|
| `bot.py` | the bot (uv script, `discord.py`); `--probe` runs the Claude side without Discord |
| `idea_git.py` + `test_idea_git.sh` | the agent's only way to commit and push; the test runs it in a throwaway clone |
| `idea-bot.service` | `systemd --user` unit; also loads `.env.ntfy` for `NTFY_HEALTH_TOKEN` and `~/.config/claude-triage/env` for `INCIDENTS_CHANNEL_ID` |
| `list_unhandled.py` | dry run of the catch-up: which of your recent messages the bot has not handled. Read-only |
| `test_pr_routing.py` | offline test: `#pr-watch` questions, follow-ups and failures go where they should |
| `test_incident_routing.py` | offline test: `#incidents` replies (in a thread, a Discord reply, a new message) reach `reply_triage.sh` with the right thread and post |
| `test_watchdog.py` | offline test of the watchdog, outage push and the secret-free agent env |
| `*.puml` + `render_diagrams.sh` | the diagrams above (renders `.svg`/`.png`) |
| `assets/banner.svg` + `render_banner.sh` | Discord profile banner (1360×480); upload `banner.png` in the Developer Portal → Bot → Banner |
| `~/.config/idea-bot/env` | **secrets, not in git**: `DISCORD_TOKEN`, `IDEA_BOT_USER_ID`, `IDEA_BOT_CHANNEL_ID`; plus `IDEA_BOT_PR_CHANNEL_ID` (not secret) |
| `~/.local/state/idea-bot/pr_threads.json` | `#pr-watch` thread → last PR filter, for follow-ups |
| `~/.local/state/idea-bot/threads.json` | Discord thread → Claude session id, so thread replies resume the right session |
| `~/.local/state/idea-bot/outage.json` | present only during an outage, so it pushes once on lost and once on back |

## Set up (once)

1. **Discord server:** in Discord, **+** → Create My Own → For me and my friends → name it `homelab`. Add a text channel `#ideas`.
2. **Developer mode:** User Settings → Advanced → Developer Mode on. Then right-click (long-press on iPhone) your own name → **Copy User ID**, and `#ideas` → **Copy Channel ID**.
3. **Bot:** at <https://discord.com/developers/applications> → New Application `idea-bot` → **Bot** tab:
   - **Reset Token** → copy it (shown once).
   - Turn on **Message Content Intent** (the bot can't read your messages without it).
   - Turn off **Public Bot**.
4. **Invite it:** **OAuth2** tab → URL Generator → scope `bot` → permissions: View Channels, Send Messages, Create Public Threads, Send Messages in Threads, Read Message History, Add Reactions. Open the URL, pick the `homelab` server.
5. **Secrets on xero** (type them yourself; never paste the token into a Claude session):
   ```sh
   mkdir -p ~/.config/idea-bot && vi ~/.config/idea-bot/env && chmod 600 ~/.config/idea-bot/env
   ```
   ```
   DISCORD_TOKEN=...
   IDEA_BOT_USER_ID=...
   IDEA_BOT_CHANNEL_ID=...
   ```
6. **Install and start:**
   ```sh
   cd ~/code/homelab
   ln -sf ~/code/homelab/projects/idea-bot/idea-bot.service ~/.config/systemd/user/idea-bot.service
   systemctl --user daemon-reload
   systemctl --user enable --now idea-bot
   journalctl --user -u idea-bot -f      # expect "logged in as idea-bot#..."
   ```
7. **Try it:** post a one-liner in `#ideas`. A thread opens, and a few minutes later the summary arrives.

## Operate

```sh
systemctl --user daemon-reload && systemctl --user restart idea-bot   # after editing bot.py or the unit
journalctl --user -u idea-bot -n 50        # what it did
projects/idea-bot/bot.py --probe "..."     # run the Claude side by hand, same flags
projects/idea-bot/list_unhandled.py        # what the next catch-up would process
"$(ls -d ~/.cache/uv/environments-v2/bot-*/bin/python3 | head -1)" projects/idea-bot/test_watchdog.py
"$(ls -d ~/.cache/uv/environments-v2/bot-*/bin/python3 | head -1)" projects/idea-bot/test_pr_routing.py
"$(ls -d ~/.cache/uv/environments-v2/bot-*/bin/python3 | head -1)" projects/idea-bot/test_incident_routing.py
```

## Traps

- **"Message Content Intent" not saved** → `PrivilegedIntentsRequired` in the journal and a restart every 30s. Toggle it, then click **Save Changes**.
- **Bot not in the server** (invite never completed) → it logs in, then sees nothing at all: no `message from` lines. Check with `GET https://discord.com/api/v10/users/@me/guilds` and the bot token; `[]` means re-run the invite.
- **Stuck DNS inside the process (2026-12-09 → 12-12):** every reconnect failed with "Temporary failure in name resolution" while lookups from the shell worked. The unit stayed `active`, so nothing alerted. A restart fixed it; the watchdog now does that by itself.
- **Discord does not replay** messages sent while the bot is down. The catch-up reads history instead. A message the bot reacted ⚠️ to (not on `main`, unknown thread) counts as handled: post it again.
- **Catch-up looks back 7 days only** (`CATCH_UP_DAYS`), so old unreacted messages from setup day stay ignored.
- **Every received message is logged** (`message from <user> in channel <id>`); none means Discord is not delivering, not that the bot ignored it.
- **A run takes minutes.** The idea-dump agent researches and prices; ⏳ means it's working. Timeout is 30 min (`IDEA_BOT_TIMEOUT`).
- **Uses the Claude subscription.** Each idea is a full agent run, so it eats the same allowance as a session.
- **The commit hook can call a headless `claude -p` itself** (`fix_open_items.sh`) if the agent's file breaks the Open items format; that runs inside the agent's `git commit` and is expected.
- **A thread from before a `threads.json` loss** gets "I don't have a Claude session for this thread": post the idea again in the channel.
