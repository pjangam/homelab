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
| `purpose` | `ideas-bot`, `incidents`, `commit-hook`; missing = a session you started | `OTEL_RESOURCE_ATTRIBUTES` in `projects/idea-bot/bot.py`, `projects/claude-auto-remediation/run_triage.sh`, `tools/repo-tools/fix_open_items.sh` |
| `host_name` | which machine | Claude Code |
| `query_source` | `main`, `subagent`, `auxiliary` (titles, summaries) | Claude Code |
| `type` | `input`, `output`, `cacheRead`, `cacheCreation` | Claude Code |
| `model`, `session_id` | as named | Claude Code |

- **Only counts are sent,** not prompts, replies or code. Each series also carries your account email and ids; Claude Code has no switch for the email, so this store stays on xero and the dashboard doesn't show it.
- **The dollar figure is not a bill.** It prices the tokens at API list rates, which makes it the fairer measure of "how much": a re-read (`cacheRead`) token costs a small fraction of a written one. The subscription itself is flat.

## Machines
| Machine | Reports? |
|---|---|
| xero | yes, since 2026-12-13 |
| Macs | not yet, so "total" means xero only (tracker: [`claude-token-usage.md`](../../tracker/claude-token-usage.md)) |

The switch is the `env` block in `~/.claude/settings.json` (user settings: Claude Code ignores these in a repo's settings):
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
```

## Traps
- **Sessions already open don't report.** Claude Code reads the setting at start.
- **Use `increase(x[range] anchored)`, never plain `increase()`.** Plain `increase()` estimates past the last sample and read 50% too high for a run of a few seconds (tested 2026-12-13).
- **`created-timestamp-zero-ingestion` is what makes short runs count.** It writes a 0 at the start; without it, a run that reports once has nothing to rise from.
- **Why not the main Prometheus:** that flag is experimental and changes how everything else is scraped, and the main one keeps only 90 days.
- **`cumulative`, not Claude's default `delta`:** Prometheus drops delta counters.
- **An unknown `purpose` is not an error:** a script that starts Claude without the label counts as your own session.
