# Claude triage agent: watchdogs escalate to a headless Claude that diagnoses and posts the fix in Discord
**Status:** Active
**Priority:** P2
**Cost:** ₹0 (runs on the Claude subscription; each run spends plan allowance)
**Effort:** ~3 evenings (7-9h) left: phase 1, then phase 2's "apply" step; phase 0 done 2026-12-13, phase 2 replies 2026-12-17

#### Open items
- [ ] **Pramod:** confirm claude.ai Settings -> Usage has extra usage off (phase 0 is armed, so runs draw on the plan)
- [ ] **Pramod:** review the phase 1 plan below before it is built
- [ ] **Together, after the review:** pick the fixed list of fixes (used by phases 1 and 2)
- [ ] **Pramod:** try a reply in an `#incidents` thread ("why?", "is it fixed?") and say if the answers help
- [ ] **Claude, after phase 1:** let a Discord reply apply a fix from the fixed list (phase 2's "apply" step)
- [ ] **Together, after a few weeks armed:** judge phase 0's real diagnoses (`~/.local/state/claude-triage/runs.log`); go on to phase 1 only if they are right

**Why:** in the week to 2026-12-13 three failures each sat broken until a human noticed and asked Claude in an interactive session. The watchdogs detect well but can only do their one fixed action, so anything new loops or waits (user, 2026-12-13: "can we create hooks or something for claude to intervene and auto resolve and send ntfy").
**State:** phase 0 built 2026-12-13 in [`projects/claude-auto-remediation/`](../projects/claude-auto-remediation/README.md): diagnose-only triage posted in Discord `#incidents`, **armed 2026-12-13**. `tinxy-watchdog` and `spotify-listed-watchdog` call it when their own fix failed. **Phase 2 replies built 2026-12-17:** each post gets its own thread, and the idea-bot answers replies there by resuming the triage session read-only. Phase 1 and phase 2's "apply a fix" step are not built.

#### Feasibility: yes
- **Known pattern, already running here twice.** `claude -p` headless with a tool allowlist runs on xero today in the idea-bot ([`idea-bot.md`](idea-bot.md): `claude -p --agent idea-dump`, `--permission-mode dontAsk`, subscription login) and in the commit hook (`tools/repo-tools/fix_open_items.sh`, Read/Edit only).
- **CLI flags checked on xero 2026-12-13 (Claude Code 2.1.345):** `--allowedTools`/`--disallowedTools`, `--tools`, `--permission-mode dontAsk`, `--agent`, `--append-system-prompt`, `--output-format stream-json`, `--max-budget-usd` (print mode only), `--no-session-persistence`, `--settings`.
- **Docs:** headless mode <https://code.claude.com/docs/en/headless>; ntfy action buttons <https://docs.ntfy.sh/publish/#action-buttons> (`view`, `http`, `broadcast`; up to 3 per message; an `http` action is sent by the phone, so its URL must be reachable from the phone, i.e. over the tailnet).
- **The hard limit:** Claude is a cloud model. During an ISP outage it is unreachable, so it can never be the first line. It is the second line, for what is still broken after connectivity returns, which is exactly when all three incidents below needed help.

#### The three incidents it is meant for
| Date | What broke | What the watchdog did | What triage would have done |
|---|---|---|---|
| 2026-12-07 | Watchtower auto-updated HA to 2026.12.0; the hand-installed Tinxy integration died on an int `sw_version` | tinxy-watchdog restarted HA every ~40 min overnight ([`tinxy-watchdog.md`](tinxy-watchdog.md)) | read the HA log, see the integration traceback, find the upstream release ha-tinxy-cloud 5.2, **ask** to install it (code install = approval); tell tinxy-watchdog to stop restarting HA |
| 2026-12-13 | ISP outage ~09:10-10:40 IST; Pi-hole upstream DNS failed; tinxy-watchdog restarted HA at 10:40; Spotify dropped both spotifyd devices (xero, wol Pi) | spotify-listed-watchdog restarted both only at 11:30 (15-min grace); a voice "play song" at 11:25 failed: "Could not find media_player.xero_..._spotcast" | on "internet back", check the usual post-outage list (spotifyd listed, Tinxy loaded, voice satellite, AC entity) and restart both spotifyd at ~10:45 (auto) |
| Same week | Dumbledore wake word false wakes; spoken replies turned off | none (not a failure a watchdog sees) | out of scope: not a broken state; tuning stays a session job |

- **Candidate first remediation - built 2026-12-13 without Claude** (`projects/spotifyd/plan-listed-after-outage.md`): make `projects/spotifyd/watchdog_spotify_listed.sh` restart spotifyd soon after the internet returns instead of waiting `MISSING_GRACE_MIN=15`. Offered to the user 2026-12-13, not approved. It is a plain script change and needs no Claude; worth doing first whether or not this project happens.

#### Design
**Flow diagrams, one per phase plus an overview:** [project README](../projects/claude-auto-remediation/README.md#how-it-works).

**Shape:** detect locally (existing watchdogs, unchanged) -> escalate on an *unresolved or unknown* failure -> `claude -p` triage agent with a runbook and a tight allowlist -> at most one ntfy per incident saying what it found, what it did, or what it wants approved.

**What goes to Claude - decided (user, 2026-12-13): a short list, nothing by default.** The four conditions and the ntfy/Discord split are in the [project README](../projects/claude-auto-remediation/README.md#what-goes-to-claude-user-2026-12-13). Today: Tinxy still down after an HA restart, a speaker still missing after a restart.

**Trigger sources** (only the first is kept; the rest were the original proposal, dropped 2026-12-13)
| Source | When it escalates | How |
|---|---|---|
| **Kept:** watchdog escalation | its own fix ran N times without curing it (tinxy-watchdog's 2nd HA restart), or it hit its cooldown | one line: `projects/claude-auto-remediation/escalate.sh <source> <incident-key> <summary>` |
| Dropped: healthcheck state change | a check goes bad and the healthcheck's own auto-fix did not cure it (it already dedups by state) | same script, from `projects/healthcheck/healthcheck.sh` |
| Dropped: internet back | power/ISP watchdog sees connectivity return after an outage longer than ~10 min | same script with a fixed "post-outage sweep" incident |
| Dropped: HA automation | Watchtower's update webhook already reaches HA (`watchtower_update`); a failed integration or repair issue after an update | HA `rest_command` to a small loopback/tailnet webhook on xero; HA in docker cannot run host scripts (same reason the Fix AC button is MQTT) |
| Rejected: a polling Claude loop | - | spends allowance around the clock to find nothing; detection stays in cheap scripts |

**Where it runs**
- **xero**, code in `projects/claude-auto-remediation/` (with its README, a root `Readme.md` index line, and a `jobs.toml` entry only if a timer is needed; the trigger path is on-demand).
- **One `systemd --user` oneshot per run** (`systemd-run --user --unit claude-triage-<key>`), so a run outlives the watchdog that started it, gets a journal, and `RuntimeMaxSec` enforces the timeout.
- **Working tree:** the shared `~/code/homelab` checkout read-only (it needs the READMEs, `docs/hardware.md`, memory). It never commits; any doc change it suggests goes in the ntfy for a session to apply.

**The runbook is the repo**
- System prompt via `--agent claude-triage` (a `.claude/agents/claude-triage.md`): read the README of the project the escalating watchdog belongs to, its traps section, its tracker Log, and `docs/hardware.md`, before acting.
- Memory rules apply as written: released versions only, no builds from unmerged PRs or patched source; HA restart side effects (reload Tinxy, re-kick the voice satellite); diagnose by the service's environment.
- Each new incident it cannot fix becomes a proposed trap line for the README, sent in the ntfy, so the runbook grows from real failures.

**Safe actions vs needs-approval** (to be settled together; this is the starting proposal)
| Auto (phase 1) | Ask (phase 2) | Never |
|---|---|---|
| restart one named container (`docker restart <name>`) from a fixed list | install or upgrade any code, integration or HACS/Marketplace package | read `.env*`, `~/.ssh`, credentials, `certs/`, `vw-data/` |
| restart one named `systemd --user` unit from a fixed list | edit any config file or `docker-compose.yml`; `docker compose up/down/pull` | `git commit/push/reset`, delete files |
| reload one HA config entry (Tinxy) via the REST API | anything on the Pi that needs sudo (also cannot work headless: no tty) | restart HA more than once per incident |
| restart spotifyd on xero or the Pi (existing fix scripts) | restart HA when a watchdog already did | change permissions, settings, hooks |
| run an existing `fix_*.sh` / `check_*.sh` from the repo | pin or roll back an image | anything during an active outage |

- **How the allowlist is enforced:** not by the prompt. Shell access is only through one wrapper, `triage_action.sh <verb> <target>`, which checks the verb and target against a fixed table and refuses the rest; the agent's `--allowedTools` is `Read`, `Grep`, `Glob`, a few read-only commands (`journalctl --user`, `docker logs --tail`, `docker ps`, `systemctl --user status`, HA `GET` via a helper that injects `HA_TOKEN` so the agent never sees it) and `Bash(triage_action.sh:*)`. Same fence style as the idea-bot's `ALLOWED_TOOLS`, proved with a `--probe` that tries forbidden actions.

**Approval**
| Option | How | For / against |
|---|---|---|
| **A. "Reply in a Claude session"** (recommended for phase 0-1) | the ntfy carries the diagnosis and the exact proposed command; the user opens a session and says "do it" | zero new attack surface; slower |
| **C. Reply in Discord `#incidents`** (chosen direction for phase 2, 2026-12-13) | the idea-bot resumes the triage session on a reply; only fixes on the fixed list, anything bigger says "needs a session" | reuses the bot, no new endpoint, can also ask "why"; diagnoses sit on Discord, and whoever holds the Discord account can approve |
| Replaced by C: **B. ntfy `http` action buttons** | `Approve` / `Ignore` buttons POST to `https://xero.{tailnet}/triage/approve/<one-time-token>`; a tiny listener runs the stored action once | one tap from the phone; needs a new endpoint (Caddy path, `endpoints.toml`), single-use expiring tokens, and it must only replay the exact stored action, never take a command from the request |

**Guardrails**
- **Read-only by default; dry-run first.** Phase 0 has no action wrapper at all. Phase 1 starts with `TRIAGE_DRY_RUN=1` for a week: it says what it *would* have done.
- **One run per incident:** a lock (`flock`) plus a state file keyed by incident; the same key within the cooldown (proposal: 6h) only logs.
- **Daily cap:** proposal 5 runs/day; the 6th sends one ntfy "triage cap reached" and stops.
- **Timeout:** `RuntimeMaxSec=600`; a killed run still sends "triage timed out" with the log path.
- **Spend:** `--max-budget-usd` caps API-billed runs; on the subscription the real caps are the run limits above plus extra usage turned off.
- **Model:** Sonnet by default for cost; triage is reading logs, not design.
- **Transcript per run:** `--output-format stream-json` to `~/.local/state/claude-triage/<date>-<key>.jsonl`, pruned after 30 days; the ntfy links the file name.
- **Never lie about state:** the ntfy says "fixed" only after re-running the watchdog's own check; otherwise "tried X, still broken".
- **Secrets:** never in the prompt, the transcript or the ntfy; the HA helper reads `HA_TOKEN` itself.

**Failure modes**
- **Internet down = Claude down.** Escalations during an outage are queued, not run; the "internet back" trigger runs one sweep afterwards. Local watchdogs stay the only first line.
- **Loops with the watchdogs:** a watchdog that escalated must back off (a `triage-owns-<key>` marker it checks before its own fix) so the two do not both restart HA. The 2026-12-07 overnight HA restarts are the case to test.
- **HA restart side effects:** if triage restarts HA (approval only), it runs the documented follow-ups: reload Tinxy, re-kick the voice satellite; the AC recovers via `miraie-ha-birth`.
- **Allowance exhausted:** a run that cannot start (usage limit) falls back to a plain ntfy with the watchdog's summary, so no alert is lost.
- **Bad diagnosis:** phase 0 measures this. If the notify-only reports are wrong more than occasionally, stop there.
- **Login expiry:** headless runs fail silently if the subscription login lapses; the escalate script checks the exit code and alerts.

**Auth and cost**
| Route | Cost | Verdict |
|---|---|---|
| **Claude subscription login on xero** (as idea-bot) | ₹0 extra; each run spends the same plan allowance as sessions ([`claude-token-usage.md`](claude-token-usage.md)) | recommended; caps keep it to a few runs on a bad day |
| API key | estimate only: ~₹5-40 per triage run on Sonnet (tens of thousands of tokens of logs and READMEs), so ~₹0-200/month at a few incidents | rejected unless the allowance becomes the problem; user prefers the subscription login ([`openclaw.md`](openclaw.md)) |
| HA's Anthropic integration | - | not used; it currently fails auth with 401 (separate issue), and HA cannot run host commands anyway |

#### Overlaps
- [`idea-bot.md`](idea-bot.md) - same runner pattern (`claude -p --agent`, dontAsk, allowlist, subscription); reuse its probe approach and lessons.
- [`healthcheck.md`](healthcheck.md), [`tinxy-watchdog.md`](tinxy-watchdog.md), [`miraie-ac-self-healing.md`](miraie-ac-self-healing.md), [`power-watchdog.md`](power-watchdog.md) - the detectors that would escalate; their own fixes stay.
- [`openclaw.md`](openclaw.md) - also has webhooks and can message first, but see below.
- [`claude-token-usage.md`](claude-token-usage.md) - triage runs draw on the same allowance.
- [`ntfy-push.md`](ntfy-push.md) - the alert channel; `homelab-health` topic, write-only token.
- [`health-led.md`](health-led.md) - a "triage working / waiting for approval" state could show there later.

#### Readymade alternatives
| Option | Verdict |
|---|---|
| OpenClaw (trial on xero) | rejected for this: third-party harness billed to extra usage since 2026-04, ~1.2 GB idle RSS, and its fence is broader than a fixed action table |
| Claude cloud scheduled tasks | rejected: runs in the cloud, cannot see xero's logs or the LAN |
| HolmesGPT, k8sgpt and similar AIOps tools | not checked in depth; built around Kubernetes/Prometheus and API keys, not docker compose + systemd --user |
| More rule-based watchdogs only | still the first line; they cannot handle a failure nobody wrote a rule for, which is what this is for |
| Stop Watchtower updating HA | worth considering separately: it prevents the 2026-12-07 class, but trades it for manual updates |

#### Parts
Nothing to buy: runs on xero with the existing Claude login, ntfy and HA token.

**Cost detail:** ₹0 hardware. The real cost is plan allowance, a few runs on a bad day, capped at 5/day. Cheaper variant: phase 0 only (notify-only), which spends the same per run but never risks a wrong action.

**Effort detail**
| Phase | What | Hours |
|---|---|---|
| 0 | `escalate.sh`, lock/cooldown/cap, the `claude-triage` agent and runbook prompt, read-only allowlist, ntfy; replay the three incidents from saved logs; hook in tinxy-watchdog and the healthcheck | 5-6h |
| 1 | `triage_action.sh` with the fixed table, `--probe` proving refusals, a week of dry-run, then arm; watchdog back-off marker | 5-7h |
| 2 | reply in Discord: keep triage sessions (drop `--no-session-persistence`), idea-bot handles `#incidents`, fixes only through the fixed list | 3-5h |
| docs | README, root index line, `docs/hardware.md` (new user units on xero), `endpoints.toml` | 1h |

- **The phase that will overrun:** phase 1's fencing and the replay tests, not the code: proving every forbidden action is refused, and reproducing a realistic failure (an HA update breaking an integration, an outage) without breaking the house.

#### Log
- 2026-12-13: idea recorded after three incidents in a week needed a human in a session. Feasibility checked against the CLI on xero (2.1.345) and the existing idea-bot/commit-hook patterns. Not built; user reviews first.
- 2026-12-13: flow diagram and plan for the spotify-listed-watchdog outage rule written for review (`projects/spotifyd/plan-listed-after-outage.md`); not built.
- 2026-12-13: spotify-listed-watchdog outage rule built (user: start): missing speakers restart at once for 60 min after the internet returns; 15 tests pass. Removed from this project's open items.
- 2026-12-13: phase 0 built (user: "start claude-auto-remediation phase 0"), `projects/claude-auto-remediation/`, **not armed**.
  - **What:** `triage.sh` gates (arm file, internet up, 6h cooldown per key, 5 runs a day, flock) and starts `run_triage.sh` as a transient user unit: `claude -p` on Sonnet, read-only allowlist, `dontAsk`, `env -i`, 10 min timeout, `--max-budget-usd 3`, stream-json transcript in `~/.local/state/claude-triage/`, one ntfy.
  - **`--max-budget-usd` works on the subscription login:** a run stops with `error_max_budget_usd`, priced at list rates.
  - **Hooks:** tinxy-watchdog after the HA restart tier (`tinxy-down`); spotify-listed-watchdog on a failed restart or still missing after a restart. The healthcheck is not hooked: its alert fires on any change in problems.
  - **Fence probe** (`run_triage.sh ... --probe`): `.env*` read/cat/grep, a redirect, a chained `touch`, Write, `systemctl --user restart` and a `~/.config/*/env` read were all refused, and no secret reached the transcript. `git status` was auto-allowed by Claude Code until `Bash(git:*)` was denied explicitly. `ha_get.sh config` was refused because it returns the home's location.
  - **Tests:** `test_triage.sh` 14/14; `test_watchdog_spotify_listed.sh` 19/19, including 3 new escalation cases. tinxy-watchdog has no test file; checked with `bash -n`.
- 2026-12-13: phase 0 replays: 2 runs, Sonnet, by hand with `--force --foreground`.
  - **Tinxy 2026-12-07** (no ntfy): 37s, ~$0.36 at list rates. **Correct.** Cause: HA 2026.12.0 rejecting an int `sw_version`. It saw the fix (`str()`) already in the installed code, and said the cause came from the README trap and tracker, because the old logs had rotated. Unasked, it noticed today's restarts during the ISP outage, and proposed making the watchdog skip restarts while the internet is down.
  - **Spotify 2026-12-13** (sent as `[TEST]` ntfy): 30s, ~$0.21. **Correct.** Cause: stale sessions after the outage; the 11:25 voice play fell inside the 15 min grace. It saw that the outage rule is already built (91f86a8). It also noted a real gap: the rule pings 1.1.1.1/8.8.8.8, so a DNS-only outage does not trigger it.
  - **Wrong:** its fallback command `ssh pramod@raspberrypi`, which does not resolve. `prompt.md` now gives the Pi's address.
  - **Seen:** it flagged watchdog journal lines at 12:01:59 that look like a test run writing to the real journal. These were not from this session's runs, which stub `logger`.
  - **Caveat:** both incidents are already in README traps or the tracker, so these replays test the runbook path, not a blind diagnosis.
- 2026-12-13: flow diagrams drawn for all three phases plus an overview (user), in the project README; phases 1 and 2 follow the plan above and are marked planned.
- 2026-12-13: scope and channels settled (user: "sending everything there is just waste of tokens"), and phase 0 changed to match:
  - Diagnoses go to Discord `#incidents` (channel made by the user), ntfy only as the fallback. Real `[TEST]` run posted there, 39s.
  - Tinxy calls Claude only when still down 10 min after the HA restart, not at the restart itself; that state also gets a new health check alert on ntfy.
  - No Claude run when xero is logged out of Spotify: that alert already gives the fix.
  - Phase 2 becomes "reply in Discord" instead of ntfy buttons. Not built: first see how phase 0 does.
- 2026-12-13: phase 0 armed by the user. From here its real diagnoses are being judged.
- 2026-12-15: Discord two-factor login is on (user: authenticator app already enabled), so that condition for phase 2 is met.
- 2026-12-17: phase 2 replies built (user: "do both" - a thread per post, and replies answered).
  - **Why:** a reply to an `#incidents` post did nothing, and replies sat loose in the channel, because the bot only listened in `#ideas` and `#pr-watch`.
  - **Threads:** `post_incident.sh` opens a thread on each post and prints `discord thread <id>`; `run_triage.sh` keeps its session (no more `--no-session-persistence`, except the probe) and saves thread -> session in `~/.local/state/claude-triage/threads/`.
  - **Replies:** the idea-bot routes `#incidents` (a thread reply, a Discord reply to a post, a new message) to `reply_triage.sh`. It resumes the session, or starts fresh with the post as context, under the same fence (`triage_lib.sh`, shared with `run_triage.sh`). It caps replies at 20 a day, and catch-up looks back 1 day.
  - **Not built:** applying a fix from Discord. That needs phase 1's fixed list, which is not agreed yet. Replies say "open a session" instead.
  - **Tests:** `test_post_incident.sh` 10/10, `test_reply_triage.sh` 16/16, `test_triage.sh` passes, `test_incident_routing.py`, `test_pr_routing.py` and `test_watchdog.py` pass. Fence probe re-run after the refactor: passed, 8 denials.
  - **Live:** after the restart, catch-up answered the user's earlier reply in `#incidents` in a new thread. Fresh run, 18s, ~$0.14 at list rates. The thread's session was saved.
