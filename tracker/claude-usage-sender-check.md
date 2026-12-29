# Claude usage: a second check on which devices can send counts
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (2-3h)

#### Open items
- [ ] **Pramod, when picked up:** decide whether the tailnet address check is enough (close this) or a token per Mac is wanted on top
- [ ] **Claude, if a token is wanted:** build option (b) below and test it with one Mac first

**Why:** user, 2026-12-29: "we might need to think on alternative approach so that only valid devices can send payload to xero", then "we can postpone this for some time".
**State:** postponed on purpose, not blocked. The main hole is already closed (commit `347d723`, 2026-12-29); this is only about a second check. **Low priority:** the worst a fake push can do is make a graph wrong, and stored numbers can't be read through this path.

#### What is in place
- **Path:** Claude Code on the Macs → `https://xero.<tailnet>/claude-usage/v1/metrics` → Caddy → the `claude-usage` Prometheus, which listens only on xero itself ([README](../services/claude-usage/README.md)).
- **Check:** Caddy accepts only the tailnet addresses in `CLAUDE_USAGE_MACS` (`.env`); everyone else gets a 404.
- **Tested 2026-12-29:** a push from xero got a 404; the work Mac still got through.
- **It already identifies the device:** a tailnet address is tied to that device's own key.

| Gap left | Effect |
|---|---|
| Any program on a listed Mac can send | wrong graph at worst |
| A Mac re-added to the tailnet can get a new address | its counts stop until `CLAUDE_USAGE_MACS` is updated |

#### Feasibility
**Yes, Claude Code can send a token** ([monitoring docs](https://code.claude.com/docs/en/monitoring-usage), checked 2026-12-29):

| Setting | What it does |
|---|---|
| `OTEL_EXPORTER_OTLP_HEADERS`, or `OTEL_EXPORTER_OTLP_METRICS_HEADERS` for metrics only | fixed header, e.g. `Authorization=Bearer <token>` |
| `otelHeadersHelper` in `settings.json` | runs a script that prints the headers as JSON, at start and every 29 minutes by default. Works with `http/protobuf`, which the Macs use |

Caddy can check it: a [`header` matcher](https://caddyserver.com/docs/caddyfile/matchers) next to the existing address check means both must pass, and several token values can be listed.

#### Options
| Option | Gains | Costs | Verdict |
|---|---|---|---|
| (a) Keep as is | nothing to run | both gaps stay | fine for now |
| (b) Secret token per Mac, checked by Caddy | each Mac revocable separately; other programs need the token too | a secret on each Mac and in `.env` | **Claude's pick if a second check is wanted** |
| (c) Tailscale access rules | enforced before Caddy | rules work per port, so it needs its own port instead of the shared 443; still identifies only the device | no |
| (d) Client certificate per Mac (mTLS) | strongest proof | most setup, plus renewals; Caddy's [`client_auth`](https://caddyserver.com/docs/caddyfile/directives/tls) is set in the site's `tls` block, not per path, so it needs care not to affect the other pages | no |

#### Traps for option (b)
- **It narrows the first gap, it does not close it.** A program running as the same Mac user can read a token in `~/.claude/settings.json`. A helper script reading the macOS Keychain is better, not perfect.
- **A failing helper loses counts:** per the docs, nothing is sent from that session until it works again.
- **Keep the address check too.** A token alone would accept any tailnet device holding a copy.
- **An unset token must reject everyone.** Test missing, wrong and empty headers.
- **`setup-mac.sh` needs changing:** its test push would fail without the token, and `--off` must remove it. Never put a token in the served script or in git.
- **Open Claude sessions keep old settings.** Switch one Mac at a time and restart its sessions.
- **xero's own counts are unaffected:** they go straight to Prometheus, not through Caddy.

#### Overlaps
- [`claude-token-usage.md`](claude-token-usage.md): the dashboard these counts feed. If that is closed or dropped, close this too.

#### Readymade alternatives
- None needed: Caddy and Claude Code already have both halves.

**Cost detail:** ₹0, settings only; nothing to buy.

**Effort detail (option b, estimate):**
| Phase | Hours |
|---|---|
| Caddy check, tested with good, wrong and missing tokens | 0.5h |
| `setup-mac.sh`, token storage, README | 1h |
| Roll out to each Mac, restart sessions, confirm counts arrive | 0.5-1.5h |
- **Will overrun:** the rollout; it needs each Mac at hand.

#### Log
- 2026-12-29: recorded and postponed by the user, after the address check went in.
