# claude-auto-remediation (Claude triage, phase 0 + phase 2 replies)

When a watchdog's own fix has not cured a failure, it calls `triage.sh`. That starts a headless `claude -p` run which diagnoses **read-only** and posts **one** message in Discord `#incidents`, in its own thread: what it found, plus the exact fix it would propose. Nothing is restarted, edited or committed.

- **Reply in the thread** to ask "why", "check X" or "is it fixed?": the idea-bot resumes the same triage session (`reply_triage.sh`), still read-only, and answers there. A Discord "reply" to the post in the channel is answered in the post's thread, and a new message in the channel gets a thread of its own.
- **To apply a fix**, open a Claude session here and say "apply the claude-triage fix for `<key>`". Applying from Discord waits for phase 1's fixed list of safe actions.

- **Plan, incidents, phases 1-2, Log:** [`tracker/claude-auto-remediation.md`](../../tracker/claude-auto-remediation.md)
- **Host:** xero. It uses xero's Claude subscription login (`~/.local/bin/claude`), the same login as the idea-bot.
- **Status:** built and **armed** 2026-12-13. Without the arm file, every call only logs `triage not armed` and exits 0.

## How it works
**Overview** - the phases differ only in who applies the fix:

![Overview of the three phases](flow_overview.svg)

| Phase | State | Diagram |
|---|---|---|
| 0: diagnose, send the fix | running since 2026-12-13 | [flow_phase0.svg](flow_phase0.svg) |
| 1: apply safe fixes from a fixed list | planned | [flow_phase1.svg](flow_phase1.svg) |
| 2: reply in Discord | replies answered (read-only) since 2026-12-17; applying a fix waits for phase 1 | [flow_phase2.svg](flow_phase2.svg) |

**Phase 0, as built:**

![Phase 0 flow](flow_phase0.svg)

**Phase 1, planned:**

![Phase 1 flow](flow_phase1.svg)

**Phase 2, replies built 2026-12-17; the "apply" branch is planned:**

![Phase 2 flow](flow_phase2.svg)

## What goes to Claude (user, 2026-12-13)
**Nothing by default:** "X broke" alerts are the health check's, on ntfy. A failure is added here only if all four hold, and usually only after a real one took a session to work out:
1. Its automatic fix has already failed.
2. The cause isn't obvious from the alert ("disk full", "login expired" don't qualify).
3. The answer can be found on xero, in logs or Home Assistant.
4. It is wanted fixed soon.

**When a cause is understood, script its fix**, so Claude is needed less over time.

| Where | What |
|---|---|
| ntfy `homelab-health` | something broke, warnings, recovered (health check) |
| Discord `#incidents` | Claude's diagnosis and proposed fix; ntfy instead if Discord can't be reached |

## Files
| File | What |
|---|---|
| `triage.sh` | Entry point for watchdogs: `triage.sh <incident-key> "<description>" [project]`. Checks the gates, then starts `run_triage.sh` as a transient `systemd --user` unit and returns at once. Always exits 0. |
| `run_triage.sh` | One run: `claude -p` with the read-only allowlist and the system prompt from `prompt.md`, then the Discord post, and saves the session for that post's thread. Skips every gate, so watchdogs must not call it directly. `--probe` runs the fence test. |
| `reply_triage.sh` | Answers one reply in an `#incidents` thread; called by the idea-bot with JSON on stdin, prints `{"ok","text"}`. Resumes the thread's session, or starts fresh with the post as context (a post sent by hand, a pruned session). Test: `test_reply_triage.sh`. |
| `triage_lib.sh` | Shared by both: the tool allowlist and denylist, and the one `claude -p` call with `env -i`. A reply can never get more tools than a diagnosis. |
| `prompt.md` | The agent's instructions: the runbook order (README traps, tracker, `docs/hardware.md`), its tools, the house rules and the message format. |
| `post_incident.sh` | Posts a message to `#incidents` as the idea-bot and opens a thread on it (prints `discord thread <id>`), or to ntfy if Discord fails. `post_incident.sh "title" "body"` by hand sends a real one; a reply to it gets a fresh read-only run. Test: `test_post_incident.sh` (sends nothing). |
| `ha_get.sh` | Read-only HA REST `GET` for the agent. It reads `HA_TOKEN` itself, so the agent never sees the token. It refuses non-API paths and `/api/config` (the home's location). |
| `flow_*.puml`, `style.iuml`, `render_diagrams.sh` | Source of the diagrams above. Re-render and commit the SVGs after an edit, and when a phase is built or armed. |
| `test_triage.sh` | Tests the gates with stubs: unarmed, no internet, cooldown, `--force`, daily cap, bad arguments. |

## What starts it
| Caller | When | Incident key |
|---|---|---|
| `projects/tinxy-watchdog/watchdog_tinxy.sh` | Still down 10+ min after it restarted HA, with the internet up for 10+ min; once per incident | `tinxy-down` |
| `projects/spotifyd/watchdog_spotify_listed.sh` | A device is still missing an hour after a restart, so it is about to restart again. Not when xero is logged out of Spotify: the health check alert already gives the fix | `spotify-still-missing-<host>` |
| same | A restart of the device's spotifyd failed | `spotify-restart-failed-<host>` |

- **No timer of its own.** Each run is a transient unit named `claude-triage-<key>-<epoch>`, with `RuntimeMaxSec=720` as a backstop.
- **Not hooked into `healthcheck.sh`, on purpose:** most of its alerts already say what to do, so a diagnosis would only spend tokens.

## Gates and guardrails
| Guard | Value | Where |
|---|---|---|
| Armed | only if `~/.config/claude-triage/armed` exists | `triage.sh` |
| Internet down | not run, no cooldown spent; the watchdog's next escalation retries | `triage.sh` (pings 1.1.1.1 / 8.8.8.8) |
| One run per incident | `flock` + 6h cooldown per key (`TRIAGE_COOLDOWN_H`) | `triage.sh` |
| Daily cap | 5 runs (`TRIAGE_MAX_PER_DAY`); the 6th posts one "cap reached" message per day | `triage.sh` |
| Timeout | `timeout 600`, then a "timed out" message; `RuntimeMaxSec=720` as a backstop | `triage_lib.sh` |
| Spend | `--max-budget-usd 3` (`TRIAGE_BUDGET_USD`). **This works on the subscription login** (checked 2026-12-13: a run ends with `error_max_budget_usd`, priced at list rates). Extra usage turned off in claude.ai is still the real cap. | `run_triage.sh` |
| Model | Sonnet (`TRIAGE_MODEL`) | `triage_lib.sh` |
| Replies | 20 a day (`TRIAGE_MAX_REPLIES_PER_DAY`), then "open a session instead"; one at a time (the bot's lock); same timeout and budget per run; only `IDEA_BOT_USER_ID` is answered | `reply_triage.sh`, `bot.py` |
| Tools | `Read`, `Grep`, `Glob`, plus Bash prefixes: `docker ps/logs/stats --no-stream`, `journalctl`, `systemctl --user status/list-timers/is-active/is-failed`, `tailscale status`, `ping -c`, `uptime`, `df -h`, `free -m`, `ha_get.sh`, `check_spotify_listed.sh`, `check_pi_spotifyd.sh` | `triage_lib.sh` `ALLOWED_TOOLS` |
| Refused | everything else (`--permission-mode dontAsk`); explicitly Edit/Write, web, subagents, `git`, and reading `.env*`, `~/.config/**/env`, `~/.config/**/*.env`, spotifyd/gh/rclone config, `~/.ssh`, credentials, `vw-data/`, `certs/`, `backups/`, `postgres/`, HA `secrets.yaml` and `.storage/` | `triage_lib.sh` `DISALLOWED_TOOLS` |
| Environment | the run gets `env -i`: no `HA_TOKEN` or ntfy token from the calling watchdog, no Discord token from the bot | `triage_lib.sh` |

## State and logs (not in git)
| What | Where |
|---|---|
| Transcript per run (stream-json), pruned after 30 days | `~/.local/state/claude-triage/transcripts/<date>-<time>-<key>.jsonl` (+ `.err` if stderr had anything) |
| One line per run: rc, seconds, estimated cost, permission denials (replies: `reply-<key>`, `mode=resume` or `fresh`) | `~/.local/state/claude-triage/runs.log` |
| Discord thread -> triage session, so a reply resumes it; pruned after 60 days | `~/.local/state/claude-triage/threads/<thread id>.json` |
| Replies per day | `~/.local/state/claude-triage/replies-<date>` |
| Cooldown per key, runs per day | `~/.local/state/claude-triage/keys/`, `runs-<date>` |
| Journal | `journalctl -t claude-triage`; a run's unit: `journalctl --user -u 'claude-triage-*'` |
| Arm file | `~/.config/claude-triage/armed` |
| Discord channel id | `INCIDENTS_CHANNEL_ID` in `~/.config/claude-triage/env`; the bot token is the idea-bot's, in `~/.config/idea-bot/env` |

## Run commands
1. Arm it, only after checking claude.ai Settings -> Usage has extra usage **off**:
   ```bash
   mkdir -p ~/.config/claude-triage && touch ~/.config/claude-triage/armed
   ```
2. Disarm it:
   ```bash
   rm ~/.config/claude-triage/armed
   ```
3. Run the tests (they start no Claude run and send nothing):
   ```bash
   projects/claude-auto-remediation/test_triage.sh
   projects/claude-auto-remediation/test_post_incident.sh
   projects/claude-auto-remediation/test_reply_triage.sh
   "$(ls -d ~/.cache/uv/environments-v2/bot-*/bin/python3 | head -1)" projects/idea-bot/test_incident_routing.py
   ```
4. Run the fence probe (one short real run, about 20s; it must print `probe passed`):
   ```bash
   projects/claude-auto-remediation/run_triage.sh fence-probe "fence test" "" --probe
   ```
5. Replay an incident by hand: this skips the arm check and the cooldown, but the daily cap still counts it. Leave out `--no-ntfy` to send it, labelled `[TEST]`:
   ```bash
   projects/claude-auto-remediation/triage.sh replay-x "what broke, what the watchdog did" tinxy-watchdog --force --foreground --test --no-ntfy
   ```
6. See what it did:
   ```bash
   tail ~/.local/state/claude-triage/runs.log; journalctl -t claude-triage --since today
   ```

## Traps
- **Claude is a cloud model.** During an ISP outage it cannot run, so it is the second line, never the first. The watchdogs stay the first line.
- **The runbook is the READMEs.** A failure documented in a README's Trap section is diagnosed in about 30s; an undocumented one depends on the logs. Add a trap line when a new failure is found.
- **Some read-only commands are auto-allowed by Claude Code even when they are not listed** (`git status` passed the first probe). That is why `Bash(git:*)` is denied explicitly. Re-run the probe after changing either tool list.
- **Bash has no `cat`, `grep`, `tail` or `ssh`.** Through Bash they could read files the Read deny rules protect. The agent uses the `Grep` tool on files and `docker logs --tail` for containers. Pi checks go through the fixed `check_*` scripts.
- **The calling watchdog's environment is never passed on.** `watchdog_tinxy.sh` does `set -a; source .env.healthcheck`, so `run_triage.sh` uses `env -i`. Keep it that way.
- **Sessions live with Claude Code's own**, under `~/.claude/projects/` for the repo path, because a reply must `--resume` them. The probe still runs with `--no-session-persistence`. If Claude Code prunes one, the reply falls back to a fresh run with the post as context, so it costs one extra run, not an error.
- **The bot catches up on `#incidents` for 1 day only** (ideas: 7). An answer about a days-old incident is noise; post the question again if it was missed.
- **After editing `bot.py` or `idea-bot.service`:** `systemctl --user daemon-reload && systemctl --user restart idea-bot`. Check nothing is mid-run first (`pgrep -af "claude -p"`).
- **It never claims a fix.** Phase 0 cannot act. Phase 1 (restarts through a fixed `triage_action.sh` table) is planned in the tracker and not built.
