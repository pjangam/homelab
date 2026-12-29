# Claude usage (tokens, by what used them)

How many tokens Claude Code used, and on what: homelab or other repos, your own sessions, the ideas bot or incident diagnosis. Built 2026-12-13 (user: "I basically want an audit of what used how many tokens").

- **See it:** Grafana dashboard **Claude usage**, `https://xero.<tailnet>/grafana/d/claude-usage`
- **How:** Claude Code's [built-in usage reporting](https://code.claude.com/docs/en/monitoring-usage) (OpenTelemetry) pushes counts every minute, and at exit, to a small Prometheus. No agent and no tokens are spent on it.
- **Host:** xero, container `claude-usage` (`docker-compose.yml`), `127.0.0.1:9092`, about 30MB RAM
- **Data:** volume `claude-usage-data`, kept 3 years. Starts 2026-12-13; nothing older was imported.

## What is counted
| Label | Meaning | Set by |
|---|---|---|
| `vcs_repository_name` | the git repo Claude ran in (`homelab`, ...); missing outside a repo | Claude Code |
| `vcs_owner_name` | the repo's GitHub owner. Anything not `pjangam` counts as **work** | Claude Code |
| `client`, `task` | from the folder: `~/code/techspian/<client>/<task>`. Also counts as **work** | `work-labels.zsh`, on the Macs |
| `purpose` | `ideas-bot`, `pr-query`, `incidents`, `commit-hook`, `remote-control`; missing = a session you started | `OTEL_RESOURCE_ATTRIBUTES` in `projects/idea-bot/bot.py`, `projects/pr-watch/pr_query.py`, `projects/claude-auto-remediation/run_triage.sh`, `tools/repo-tools/fix_open_items.sh`, `services/claude-rc/claude-rc.service` |
| `machine` | a Mac's own name | `work-labels.zsh` |
| `host_name` | the hostname; on a Mac it follows the network, so the dashboard prefers `machine` | Claude Code |
| `query_source` | `main`, `subagent`, `auxiliary` (titles, summaries) | Claude Code |
| `type` | `input`, `output`, `cacheRead`, `cacheCreation` | Claude Code |
| `model`, `session_id` | as named | Claude Code |

- **Only counts are sent,** not prompts, replies or code. Each series also carries your account email and ids; Claude Code has no switch for the email, so this store stays on xero and the dashboard doesn't show it.
- **The dollar figure is not a bill.** It prices the tokens at API list rates, which makes it the fairer measure of "how much": a re-read (`cacheRead`) token costs a small fraction of a written one. The subscription itself is flat.

## Machines
| Machine | Reports? |
|---|---|
| xero | yes, since 2026-12-13 |
| Macs | each needs the setup below once; until then "total" means xero only |
| Cloud sessions (Duet, claude.ai/code) | **never**: they run on Anthropic's machines, which don't read the local settings or reach the tailnet. See their usage in the app under Settings > Usage |

- **Duet can't be added** (checked 2026-12-17): it runs Claude Code in an environment Duet manages, not one on the account, and has no telemetry settings. Variables set on the account's "Default" environment don't reach it.

### Add a Mac
1. Connect Tailscale on the Mac. On xero, add its address (`tailscale status`) to `CLAUDE_USAGE_MACS` in `.env` (addresses separated by spaces), then `docker compose up -d --no-deps caddy`.
2. Run there:
   ```bash
   curl -fsS https://xero.<tailnet>/claude-usage/setup-mac.sh | bash
   ```
3. Open a new terminal tab and start a new Claude session in it.
4. Look for the Mac under "By machine" on the dashboard, after a minute or two.

- **Undo:** the same line ending in `| bash -s -- --off`.
- **What it changes:** the settings below in `~/.claude/settings.json` (old file kept as `settings.json.bak-usage`), and one line in `~/.zshrc` that loads `~/.claude/work-labels.zsh`.
- **What leaves the Mac:** counts, repo, client and task names, the machine name, the Claude account's email. **On an employer's Mac, check that is allowed first.**
- **The way in:** Caddy's `/claude-usage/` (only the Macs in `CLAUDE_USAGE_MACS`; everyone else gets a 404) accepts new counts and serves the two setup files. The stored numbers can't be read there.
- **A Mac's counts stop:** check its Tailscale address is still in `CLAUDE_USAGE_MACS`; it changes if the Mac is re-added to the tailnet.
- **Offline:** counts made while the Mac can't reach xero may be lost.

### The settings

They go in the `env` block of `~/.claude/settings.json` (user settings: Claude Code ignores these in a repo's settings). On a Mac the endpoint is `https://xero.<tailnet>/claude-usage/v1/metrics`:
```json
"CLAUDE_CODE_ENABLE_TELEMETRY": "1",
"OTEL_METRICS_EXPORTER": "otlp",
"OTEL_EXPORTER_OTLP_PROTOCOL": "http/protobuf",
"OTEL_EXPORTER_OTLP_METRICS_ENDPOINT": "http://127.0.0.1:9092/api/v1/otlp/v1/metrics",
"OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE": "cumulative",
"OTEL_METRICS_INCLUDE_REPOSITORY": "true",
"OTEL_RESOURCE_INCLUDE_HOST": "1",
"OTEL_METRICS_INCLUDE_ACCOUNT_UUID": "false"
```

## Add another automatic job
Start its `claude` with `OTEL_RESOURCE_ATTRIBUTES=purpose=<name>` in the environment. It shows up on the dashboard by itself.

## After a change
```bash
docker compose up -d claude-usage                 # flags or image
docker restart claude-usage                       # prometheus.yml
services/grafana/build_dashboards.py && services/grafana/check_queries.py
services/claude-usage/test_usage.sh               # one tiny real Claude run, compared with its own count
services/claude-usage/test_work_labels.sh         # client/task labels, no Claude run
```

## Traps
- **Sessions already open don't report.** Claude Code reads the setting at start.
- **Use `increase(x[range] anchored)`, never plain `increase()`.** Plain `increase()` estimates past the last sample and read 50% too high for a run of a few seconds (tested 2026-12-13).
- **`created-timestamp-zero-ingestion` is what makes short runs count.** It writes a 0 at the start; without it, a run that reports once has nothing to rise from.
- **Why not the main Prometheus:** that flag is experimental and changes how everything else is scraped, and the main one keeps only 90 days.
- **`cumulative`, not Claude's default `delta`:** Prometheus drops delta counters.
- **Client and task are read when Claude starts,** from that folder. A `cd` inside the session doesn't move its tokens.
- **Claude started from an editor or the desktop app** has no client/task; it falls back to the repo's owner and name.
- **An unknown `purpose` is not an error:** a script that starts Claude without the label counts as your own session.
