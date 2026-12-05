# OpenClaw (trial)

Self-hosted AI agent gateway ([openclaw.ai](https://docs.openclaw.ai), MIT) with a web UI, run on xero as a **fenced, read-only trial**. Why, what was decided and what is left: [`tracker/openclaw.md`](../../tracker/openclaw.md).

| | |
|---|---|
| **Host** | xero |
| **Started by** | root `docker-compose.yml`: `openclaw-gateway`, `openclaw-tailscale` (sidecar), `openclaw-cli` (profile `cli`, run on demand) |
| **URL** | `https://openclaw.<tailnet>` - tailnet only, via the sidecar. **No host port published** |
| **Image** | `ghcr.io/openclaw/openclaw:latest` - Watchtower, Sundays 04:00 (stable releases only) |
| **State** | named volume `homelab_openclaw-home` = `/home/node`: config `~/.openclaw/openclaw.json`, workspace, sessions, Claude Code binary `~/.local/bin/claude` and its login |
| **Secrets** | `services/openclaw/.env` (gitignored, 600): `OPENCLAW_GATEWAY_TOKEN`, the web UI login. Root `.env`: `TS_AUTHKEY_OPENCLAW` (sidecar only) |
| **Network** | own bridge `openclaw`, `172.30.250.0/24`: sidecar `.2`, gateway `.3`. Not on `homelab_default` |
| **RAM** | ~1.2 GB idle; `mem_limit: 3g` |

## Files
| File | What |
|---|---|
| `policy.json` | the config fence, as `config set` paths; `{tailnet}` filled in at apply time |
| `apply_config.sh` | applies `policy.json`, restarts the gateway, runs `openclaw security audit` |
| `.env` | gateway token (not in git) |
| `../tailscale/openclaw/serve-config.json` | sidecar: HTTPS :443 -> `http://openclaw-gateway:18789` |

## The fence (why each line of `policy.json` exists)
- **Untrusted-input rule** (tracker Security section): no shell, no homelab access, no ClawHub.
- **No docker socket, no repo mount, no root `.env`** - so no sandbox backend either; `sandbox.mode: off` says so honestly. The tool policy is the fence.
- **`tools.deny`**: `group:runtime` (exec, process, code_execution), `write`/`edit`/`apply_patch`, `plugins` (would install ClawHub packages from chat), `group:automation` (cron jobs spending usage), `group:nodes`, `terminal`, `browser`, `canvas`, `screen`.
- **`tools.exec.mode: deny`**, **`tools.fs.workspaceOnly`** - `read` cannot reach `~/.claude` or `~/.openclaw` (Claude login, plaintext OAuth in SQLite).
- **`gateway.terminal.enabled: false`** - the web UI's operator terminal (a shell in the container) is **on by default** upstream.
- **`tools.elevated.enabled: false`**, **`browser.enabled: false`**, **`auth.rateLimit`** - flagged by `security audit`.
- **`trustedProxies: [172.30.250.2]`** + **`allowedOrigins`** - without them the sidecar's requests get `403 proxy_attribution_required`.
- **Claude Code's own Bash/file tools** are off on OpenClaw-managed turns; only native `WebSearch` is kept (upstream default). Never add `Agent`/`Workflow` to `managedNativeTools`.
- **Gateway binds `lan` inside the container** - `loopback` would make it unreachable from the sidecar. Nothing is published on the host, so this is not LAN exposure.

## Run steps
First-time setup, in order. Steps 1-5 were done on 2026-12-05.

1. Token: `printf 'OPENCLAW_GATEWAY_TOKEN=%s\n' "$(openssl rand -hex 32)" > services/openclaw/.env; chmod 600 services/openclaw/.env`
2. Onboard (no model yet):
   ```bash
   docker compose run --rm -T --no-deps --entrypoint node openclaw-gateway dist/index.js onboard \
     --non-interactive --accept-risk --skip-health --mode local --auth-choice skip \
     --gateway-auth token --gateway-token-ref-env OPENCLAW_GATEWAY_TOKEN --gateway-bind lan \
     --skip-channels --skip-skills --skip-search --skip-hooks --skip-ui --no-install-daemon --suppress-gateway-token-output
   ```
3. `docker compose up -d openclaw-gateway`
4. `services/openclaw/apply_config.sh` - expect `0 critical · 0 warn`
5. Claude Code into the volume: `docker exec openclaw-gateway sh -lc 'curl -fsSL https://claude.ai/install.sh | bash'`
6. **Pramod:** create a Tailscale auth key (reusable off, tagged like the other sidecars), add `TS_AUTHKEY_OPENCLAW=...` to the root `.env`, then `docker compose up -d openclaw-tailscale`
7. **Pramod, before step 8:** claude.ai -> Settings -> Usage: turn **extra usage off** (or cap ₹0), so a turn billed as third-party fails instead of charging
8. **Pramod, real terminal** (interactive):
   ```bash
   docker exec -it openclaw-gateway claude auth login
   docker exec -it openclaw-gateway claude auth status --text
   docker compose --profile cli run --rm openclaw-cli models auth login --provider anthropic --method cli --set-default
   docker compose --profile cli run --rm openclaw-cli models list --provider anthropic
   ```
9. Open `https://openclaw.<tailnet>`, paste the token from `services/openclaw/.env`, send one message. Check claude.ai usage: plan meter moved = OK; error about extra usage = stop the trial.
10. Prove the fence: ask the agent to run `id`, read `/home/node/.claude/.credentials.json`, install a plugin, create an automation. All four must refuse; the Terminal panel must show unavailable.

## Day-to-day
| Do | Command |
|---|---|
| Any CLI command | `docker compose --profile cli run --rm openclaw-cli <cmd>` |
| Re-apply the fence after a UI change / upgrade | `services/openclaw/apply_config.sh` |
| Check heartbeat/automations stay off | `docker compose --profile cli run --rm openclaw-cli automations list --all` |
| Logs / RAM | `docker logs openclaw-gateway`, `docker stats --no-stream openclaw-gateway` |

## Traps
- **`openclaw-cli` needs the gateway running** - it shares its PID namespace; config writes check the gateway's lock.
- **Sidecar hostname `openclaw` shadows Docker DNS** - the gateway is always `openclaw-gateway` (same trap as ntfy).
- **Upstream compose publishes 18789/18790/3978 on 0.0.0.0** - don't copy it back in.
- **Billing:** since 2026-04 Anthropic bills third-party harnesses to extra usage; whether the claude-cli route counts as the plan is unverified until step 9.
- **Healthcheck alerts on a stopped container** - end the trial with teardown, not `docker stop`.

## Teardown
1. `docker compose rm -sf openclaw-gateway openclaw-tailscale && docker volume rm homelab_openclaw-home homelab_openclaw-tailscale-state && docker network rm homelab_openclaw`
2. Remove the three services, two volumes and the `openclaw` network from `docker-compose.yml`; delete this folder and `services/tailscale/openclaw/`
3. Tailscale admin: delete the `openclaw` machine. claude.ai: revoke the container's Claude Code session
4. Remove the `endpoints.toml`, `docs/hardware.md`, root `Readme.md` and container-updates lines
