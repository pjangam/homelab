# claude-auto-remediation (Claude triage, phase 0)

When a watchdog's own fix has not cured a failure, it calls `triage.sh`. That starts a headless `claude -p` run which diagnoses **read-only** and sends **one** ntfy to `homelab-health`: what it found, plus the exact fix it would propose. Nothing is restarted, edited or committed. To apply the fix, reply in a Claude session (approval option A).

- **Plan, incidents, phases 1-2, Log:** [`tracker/claude-auto-remediation.md`](../../tracker/claude-auto-remediation.md)
- **Host:** xero. It uses xero's Claude subscription login (`~/.local/bin/claude`), the same login as the idea-bot.
- **Status:** built 2026-12-13, **not armed**. While it is unarmed, every call only logs `triage not armed` and exits 0.

## How it works
**Overview** - the phases differ only in who applies the fix:

![Overview of the three phases](flow_overview.svg)

| Phase | State | Diagram |
|---|---|---|
| 0: diagnose, send the fix | built, not armed | [flow_phase0.svg](flow_phase0.svg) |
| 1: apply safe fixes from a fixed list | planned | [flow_phase1.svg](flow_phase1.svg) |
| 2: approve risky fixes from the phone | planned | [flow_phase2.svg](flow_phase2.svg) |

**Phase 0, as built:**

![Phase 0 flow](flow_phase0.svg)

**Phase 1, planned:**

![Phase 1 flow](flow_phase1.svg)

**Phase 2, planned:**

![Phase 2 flow](flow_phase2.svg)

## Files
| File | What |
|---|---|
| `triage.sh` | Entry point for watchdogs: `triage.sh <incident-key> "<description>" [project]`. Checks the gates, then starts `run_triage.sh` as a transient `systemd --user` unit and returns at once. Always exits 0. |
| `run_triage.sh` | One run: `claude -p` with the read-only allowlist and the system prompt from `prompt.md`, then the ntfy. Skips every gate, so watchdogs must not call it directly. `--probe` runs the fence test. |
| `prompt.md` | The agent's instructions: the runbook order (README traps, tracker, `docs/hardware.md`), its tools, the house rules and the ntfy format. |
| `ha_get.sh` | Read-only HA REST `GET` for the agent. It reads `HA_TOKEN` itself, so the agent never sees the token. It refuses non-API paths and `/api/config` (the home's location). |
| `flow_*.puml`, `style.iuml`, `render_diagrams.sh` | Source of the diagrams above. Re-render and commit the SVGs after an edit, and when a phase is built or armed. |
| `test_triage.sh` | Tests the gates with stubs: unarmed, no internet, cooldown, `--force`, daily cap, bad arguments. |

## What starts it
| Caller | When | Incident key |
|---|---|---|
| `projects/tinxy-watchdog/watchdog_tinxy.sh` | Right after its full-restart tier (`docker restart homeassistant`) | `tinxy-down` |
| `projects/spotifyd/watchdog_spotify_listed.sh` | A device is still missing after a previous restart, so it is about to restart again | `spotify-still-missing-<host>` |
| same | A restart of the device's spotifyd failed | `spotify-restart-failed-<host>` |

- **No timer of its own.** Each run is a transient unit named `claude-triage-<key>-<epoch>`, with `RuntimeMaxSec=720` as a backstop.
- **Not hooked into `healthcheck.sh` yet.** Its one alert point fires on every change in the set of problems (backups, temperatures, ...), which would use up the daily cap. That hook is left for phase 1.

## Gates and guardrails
| Guard | Value | Where |
|---|---|---|
| Armed | only if `~/.config/claude-triage/armed` exists | `triage.sh` |
| Internet down | not run, no cooldown spent; the watchdog's next escalation retries | `triage.sh` (pings 1.1.1.1 / 8.8.8.8) |
| One run per incident | `flock` + 6h cooldown per key (`TRIAGE_COOLDOWN_H`) | `triage.sh` |
| Daily cap | 5 runs (`TRIAGE_MAX_PER_DAY`); the 6th sends one "cap reached" ntfy per day | `triage.sh` |
| Timeout | `timeout 600`, then a "timed out" ntfy; `RuntimeMaxSec=720` as a backstop | `run_triage.sh` |
| Spend | `--max-budget-usd 3` (`TRIAGE_BUDGET_USD`). **This works on the subscription login** (checked 2026-12-13: a run ends with `error_max_budget_usd`, priced at list rates). Extra usage turned off in claude.ai is still the real cap. | `run_triage.sh` |
| Model | Sonnet (`TRIAGE_MODEL`) | `run_triage.sh` |
| Tools | `Read`, `Grep`, `Glob`, plus Bash prefixes: `docker ps/logs/stats --no-stream`, `journalctl`, `systemctl --user status/list-timers/is-active/is-failed`, `tailscale status`, `ping -c`, `uptime`, `df -h`, `free -m`, `ha_get.sh`, `check_spotify_listed.sh`, `check_pi_spotifyd.sh` | `run_triage.sh` `ALLOWED_TOOLS` |
| Refused | everything else (`--permission-mode dontAsk`); explicitly Edit/Write, web, subagents, `git`, and reading `.env*`, `~/.config/**/env`, `~/.config/**/*.env`, spotifyd/gh/rclone config, `~/.ssh`, credentials, `vw-data/`, `certs/`, `backups/`, `postgres/`, HA `secrets.yaml` and `.storage/` | `run_triage.sh` `DISALLOWED_TOOLS` |
| Environment | the run gets `env -i`: no `HA_TOKEN` or ntfy token from the calling watchdog | `run_triage.sh` |

## State and logs (not in git)
| What | Where |
|---|---|
| Transcript per run (stream-json), pruned after 30 days | `~/.local/state/claude-triage/transcripts/<date>-<time>-<key>.jsonl` (+ `.err` if stderr had anything) |
| One line per run: rc, seconds, estimated cost, permission denials | `~/.local/state/claude-triage/runs.log` |
| Cooldown per key, runs per day | `~/.local/state/claude-triage/keys/`, `runs-<date>` |
| Journal | `journalctl -t claude-triage`; a run's unit: `journalctl --user -u 'claude-triage-*'` |
| Arm file | `~/.config/claude-triage/armed` |

## Run commands
1. Arm it, only after checking claude.ai Settings -> Usage has extra usage **off**:
   ```bash
   mkdir -p ~/.config/claude-triage && touch ~/.config/claude-triage/armed
   ```
2. Disarm it:
   ```bash
   rm ~/.config/claude-triage/armed
   ```
3. Run the gate tests (they start no Claude run):
   ```bash
   projects/claude-auto-remediation/test_triage.sh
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
- **It never claims a fix.** Phase 0 cannot act. Phase 1 (restarts through a fixed `triage_action.sh` table) is planned in the tracker and not built.
