# claude-rc (Claude Code Remote Control)

Lets you start **new** Claude Code sessions on xero from the Claude app's **Code** tab or claude.ai/code, with the Mac off. Set up 2026-12-17 (user: "start new session from app on xero without depending on macbook being online").

- **What:** `claude remote-control`, Claude Code's built-in server mode ([docs](https://code.claude.com/docs/en/remote-control.md)). Sessions run on xero as normal Claude Code in `~/code/homelab`.
- **Host:** xero, `systemd --user` unit `claude-rc`. Linger is on, so it starts at boot with nobody logged in.
- **Use it:** phone → Claude app → **Code** → Devices → **xero / homelab** → send a message. Web: claude.ai/code, environment selector → Remote Control.
- **No inbound port:** it connects out to Anthropic, so there is nothing for `endpoints.toml`.
- **Auth:** the claude.ai login in `~/.claude` (subscription). Nothing secret in this folder.
- **Usage dashboard:** its sessions carry `purpose=remote-control` (`services/claude-usage`).

## Files

| File | What |
|---|---|
| `claude-rc.service` | the unit; symlinked into `~/.config/systemd/user/` |
| `install.sh` | links, enables and starts it; safe to re-run |

## Run steps

1. Install or re-install: `services/claude-rc/install.sh`
2. Check it: `systemctl --user status claude-rc` and `journalctl --user -u claude-rc -n 20` (look for `Connected`).
3. After editing the unit: `systemctl --user daemon-reload && systemctl --user restart claude-rc`

## How it behaves

| Event | What happens |
|---|---|
| Power cut / reboot | starts at boot; `ExecStartPre` waits until `api.anthropic.com` answers, then connects |
| Network down > ~10 min | the server exits by itself; `Restart=always` brings it back every 30 s |
| `systemctl --user stop` | clean stop (exit 143 counts as success), so healthcheck does not alarm |
| Restart | phone sessions in progress are cut; the environment ID stays the same |

## Traps

- **Only one server per folder.** Don't also run `claude remote-control` by hand in `~/code/homelab` (in tmux or SSH) while the unit runs.
- **Prompts can't be answered by the unit.** "Enable Remote Control?", folder trust and spawn mode were answered once by hand and are saved. If a Claude update asks again, the log shows it stuck: stop the unit, run `claude remote-control` once in a terminal, answer, Ctrl+C, start the unit.
- **Spawn mode is `same-dir`, not `worktree`:** worktrees create a branch per session, and this repo works on `main` only. Phone sessions share the checkout with every other session, as SSH sessions already do.
- **Sessions skip permission prompts** (`--permission-mode bypassPermissions`, user 2026-12-17, the `--dangerously-skip-permissions` of Remote Control). Anything typed from the phone runs on xero unasked; the repo's `PreToolUse` hooks still run. Change the flag to `auto` for prompts on risky commands only.
- **Every session is named `homelab`** (`--name homelab`). The user chose that over generated names (2026-12-17): rename each one in the app or with `/rename <name>`.
- **No API-key env vars.** `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` or `CLAUDE_CODE_OAUTH_TOKEN` in the unit's environment stop it from starting.
- **`claude` is a shell function in interactive zsh**; the unit calls `~/.local/bin/claude` directly.
