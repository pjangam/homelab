# OpenClaw (self-hosted always-on AI agent) - fenced trial
**Status:** Active
**Priority:** P3
**Cost:** ₹0 if the claude-cli route counts as the Claude plan; otherwise extra usage (kept off, so the trial stops instead)
**Effort:** ~1 evening (3-4h) for a read-only trial

#### Open items
- [ ] **Together, before first use:** start the stopped container and review its fence
- [ ] **Pramod:** create a Tailscale auth key, add `TS_AUTHKEY_OPENCLAW=...` to the root `.env`, then `docker compose up -d openclaw-tailscale` (README run step 6)
- [ ] **Pramod:** turn extra usage **off** in claude.ai Settings -> Usage, before the first message
- [ ] **Pramod:** `claude auth login` + `models auth login` in the container, from a real terminal (README run step 8)
- [ ] **Together, after the login:** one test message; check which usage meter moved - extra usage = stop and tear down
- [ ] **Claude, after the test message:** prove the fence (agent refuses `id`, reading `~/.claude`, a plugin install, an automation; Terminal panel unavailable); measure RSS during a live `claude` turn
- [ ] **Pramod, end of trial:** keep it or tear it down (README Teardown)

**Why:** looked at 2026-11-26 as a possible "always-on Claude" you chat with from the phone. The user's verdict at the end of that conversation: *"record this as an idea for later. based on this discussion this is never going to be needed"*. Parked because nearly everything it does is already covered here, not because something blocks it.
**State:** reopened 2026-12-05 (user: *"let's setup openclaw in docker container"*). Gateway running on xero, fenced; waiting on the Tailscale key and the Claude login. How it is built and run: [`services/openclaw/README.md`](../services/openclaw/README.md).

#### What it is
| | |
|---|---|
| **Project** | OpenClaw, open source (MIT), self-hosted; formerly Clawdbot / Moltbot. About a year old as of 2026-11 |
| **Who runs it** | a nonprofit foundation, since its creator joined OpenAI |
| **Shape** | an always-on gateway daemon you chat with through messaging apps; memory is files on disk |
| **Triggers** | heartbeat, cron, webhooks, Gmail hooks - so it can message you first |
| **Skills** | the ClawHub marketplace |
| **Links** | [docs.openclaw.ai](https://docs.openclaw.ai), [github.com/openclaw/openclaw](https://github.com/openclaw/openclaw), [Docker install](https://docs.openclaw.ai/install/docker) |

#### What was concluded (2026-11-26)
- **Not "a long-running session with huge context".** Same model, same context window; sessions still compact or reset. Its memory is files, the same idea as the Claude Code memory folder and `CLAUDE.md` already in use.
- **Phone capture is already solved.** Termius plus Claude Code Remote Control does it; the only friction is starting a session. If that is ever worth fixing, do it separately, not with OpenClaw:
  - one long-lived tmux session with Remote Control on, or
  - an iOS Shortcut / tiny bot that posts to an inbox file on xero.
- **Already covered, and better:**

| Need | What does it today |
|---|---|
| Homelab ops | Claude Code sessions on xero, this repo |
| Voice | HA satellites; LLM small talk planned in [voice-conversation](voice-conversation.md) |
| Scheduled checks | cron / systemd timers + ntfy |
| Device control | Home Assistant |
| Phone access to sessions | Termius + Remote Control; [clawlight-iphone-console](clawlight-iphone-console.md) |

- **The only two things it adds:**
  1. **Messaging you first** - follow-up reminders, a judgment-based morning brief.
  2. **Watching email and personal GitHub PR comments with judgment**, all in one feed.
- **Cheaper route for those two:** a scheduled Claude task + the Gmail connector + ntfy gets about 70% of it with no new service on xero. Try that first if the itch appears.
- **Work repos and work email are out of scope.** The employer M1 Mac runs only clawlight; employer data must not go through a personal agent on xero.

#### Security - the rules any watcher must follow
- **Email and PR comments are untrusted input** (prompt injection). Any watcher is **notify-only**:
  - read-only Gmail / GitHub access; no send, no reply
  - no shell, no homelab access
  - its only output is a message to the user
- **Never combine** untrusted input + private data + an outbound channel in one agent.
- **No ClawHub skills.** Early-2026 reports of malicious skills and of exposed OpenClaw instances.
- **Blast radius on xero is high:** Vaultwarden, the backups, `BACKUP_PASSPHRASE` and the docker socket all live there.

#### Trial as built (2026-12-05)
Details, run steps and teardown: [`services/openclaw/README.md`](../services/openclaw/README.md). Decisions taken after an architecture review:

| Decision | Choice | Why |
|---|---|---|
| Access | `openclaw-tailscale` sidecar, `https://openclaw.<tailnet>`, no host port | Caddy is host-networked and listens on every interface with no firewall, so a Caddy port would reach the home WiFi too (user, 2026-12-05) |
| Bind | `lan` **inside** the container | the sketch's "override to loopback" below was wrong: loopback makes a containerised gateway unreachable |
| Updates | `:latest` + Watchtower | stable releases only; security fixes during the trial (user, 2026-12-05) |
| Billing | extra usage off before the first message, then one test message | Anthropic bills third-party harnesses to extra usage since 2026-04; the claude-cli route is unverified (user, 2026-12-05) |
| Fence | `services/openclaw/policy.json`: deny runtime/write/plugins/automation/nodes/UI tools, `exec.mode deny`, `fs.workspaceOnly`, terminal, elevated and browser off; sandbox `off` | no docker socket = no sandbox backend; upstream has the web terminal and agent plugin installs **on** by default. `security audit`: 0 critical, 0 warn |
| Isolation | own docker network `openclaw`, own `services/openclaw/.env`, one home volume | off `homelab_default` (Immich DB, Vaultwarden) and away from the root `.env` secrets |
| Heartbeat | ships as a disabled automation job; agent denied `group:automation` | cost |

#### Trial sketch (2026-11-26, superseded by the table above)
- **Home:** `services/openclaw/` (off-the-shelf software), its own compose file, README with the folder.
- **Image:** `ghcr.io/openclaw/openclaw` (set `OPENCLAW_IMAGE`; the setup script otherwise builds `openclaw:local`).
- **Network:** Gateway + Control UI on port 18789, bound to **localhost** on xero; reached over the tailnet through a Caddy HTTPS block (single-file mount, so `docker restart caddy` after the edit).
- **Trap - bind:** the Docker setup defaults the gateway bind to `lan` (`OPENCLAW_GATEWAY_BIND`, `gateway.bind`). Override it to loopback.
- **State:** its own directory (`OPENCLAW_CONFIG_DIR` -> `/home/node/.openclaw`, workspace, auth secret dir). No repo mount, no docker socket, no shared `.env`.
- **Tools:** `agents.defaults.sandbox` mode `non-main`, `workspaceAccess: none`; deny `exec` in tool policy; then run `openclaw security audit`.
- **Trap - sandbox needs docker:** sandboxing is off by default and its default backend drives the `docker` CLI, which would need the docker socket the rule above forbids. With no socket, the `exec` deny and no workspace are the real fence; check what `non-main` does without a backend before relying on it.
- **Model:** the user's **Claude login** via the bundled claude-cli backend, not an API key. The user runs it (interactive):
  ```bash
  openclaw-cli models auth login --provider anthropic --method cli --set-default
  ```
- **Trap - heartbeat cost:** the heartbeat spends subscription usage around the clock. Decide whether to enable it at all.
- **Channel:** web UI first; maybe **Discord** later (user's preference), locked to the user's ID with `dmPolicy` / `allowFrom` or pairing.
- **Bookkeeping if built:** `projects/endpoints/endpoints.toml` entry, `docs/hardware.md` (new container on xero).
- **RAM:** xero has 32GB (Crucial, since 2026-10) but runs a lot; measure the gateway's idle RSS on day one.

#### Rejected
| Option | Why not |
|---|---|
| OpenClaw as the phone-capture tool | already done with Termius + Remote Control; a new service for start-up friction is overkill |
| OpenClaw for ops / voice / checks / devices | Claude Code, HA, cron + ntfy already do these better |
| ClawHub skills | malicious-skill reports, early 2026 |
| Any watcher that can reply, run shell or touch the homelab | untrusted input + private data + outbound channel |
| Work email / work repos | employer data stays off personal infrastructure |
| API-key model | user prefers the Claude subscription login |

**What would reopen it:** wanting something that messages you first (follow-up reminders, email/PR triage) **and** finding the scheduled-Claude-task + ntfy route is not enough.

#### Cost and effort detail
- **Cost ₹0:** runs on xero, model through the existing Claude subscription. The hidden cost is subscription usage if the heartbeat is on, and xero RAM.
- **Effort ~1 evening (3-4h)** for a read-only trial:
  - 1h: compose file, localhost bind, Caddy block
  - 1h: sandbox / tool policy, `security audit`, Claude login (user)
  - 1-2h: web UI trial, decide keep or delete - the overrun is the hardening, not the install

#### Log
- 2027-01-01: healthcheck no longer alerts while the OpenClaw containers are stopped (user); `STOPPED_ON_PURPOSE` in `projects/healthcheck/healthcheck.sh`.
- 2026-12-29: container stopped (user): installed but never set up. `docker compose up -d openclaw-gateway` starts it; a plain `docker compose up -d` would too. Review its security before first use.
- 2026-11-26: researched in conversation; concluded it adds only "messages you first" and judged email/PR triage; parked, probably never.
- 2026-12-05: reopened as a trial. Architecture review found the bind note backwards, a Caddy port reaching the LAN, terminal/plugin installs on by default and billing to extra usage. Built: gateway `2026.12.3` on its own network with sidecar config, fence applied (`security audit` 0 warn), Claude Code 2.1.337 in the volume; ~1.2 GB idle RSS. Waiting on the Tailscale key and the Claude login.
