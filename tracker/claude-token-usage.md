# Claude Code token use: see what uses it, then use less
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (2-3h)

#### Open items
- [ ] **Pramod:** say whether the work MacBook uses the same Claude account as xero; that decides what "total" covers
- [ ] **Pramod, when the Mac is idle:** run the setup line again (Mac name fix), then restart each old Claude session: `/exit`, `source ~/.zshrc`, `claude --continue` from its folder ([steps](../services/claude-usage/README.md#add-a-mac)). Until then they are not counted
- [ ] **Together, after a week of data:** read the Claude usage dashboard and decide what to cut
- [ ] **Pramod:** in Claude Code run `/usage`, press `w` for the 7-day view, and note the weekly bar and the top rows. This decides it: limits not being hit = close this file
- [ ] **Pramod:** say what the reel's video offers (tool name, or the link it sends for commenting "Code"); only the caption could be read
- [ ] **Pramod:** confirm the assumption that this is about hitting limits in your own sessions, not just an interesting link
- [ ] **Claude, after the `/usage` numbers:** apply the built-in fixes below that match the top rows

**Why:** an [Instagram reel](https://www.instagram.com/reel/Dfi0tMXId5K/) by alex.nex.tech (2026-11-09), sent 2026-12-12 with no comment. Its caption says Claude Code hits its token limit in the middle of tasks and interrupts the work.
**State:** measuring is built for xero (2026-12-13): [`services/claude-usage`](../services/claude-usage/README.md), Grafana dashboard "Claude usage". The part about using less is researched, nothing changed. **Recommendation: do not install a token-saver tool; measure with `/usage` and use the built-in controls first.**

#### What used the tokens before the dashboard (xero's saved sessions, about 2026-11-05 to 12-13)
| Source | Share of 637M tokens |
|---|---|
| Interactive sessions | 84% |
| Helper agents they start | 14% |
| Automatic runs (mostly the ideas bot, some commit hook) | 2% |

- **About 96% of it was re-reading the conversation so far** (cache reads, the cheapest kind), so long sessions are the biggest lever: start a new one per topic.
- **Incident diagnosis is not in these numbers:** its runs save no session.

#### Measuring: options considered (2026-12-13)
| Option | Verdict |
|---|---|
| Claude Code's own OpenTelemetry metrics + Grafana | **built**: exact counts, our own label per job, no new tool to trust |
| [ccusage](https://github.com/ryoppippi/ccusage) | reads the saved sessions; splits by folder only, so the ideas bot and homelab sessions look the same |
| An agent that audits usage | rejected: spends tokens to add up numbers |

#### What the reel shows, and what is not known
- **Read:** the caption and five hashtags. They name the problem only: no tool, repo, setting or link.
- **Not read:** the video. The idea bot has no download tool (on purpose, see [`projects/idea-bot`](../projects/idea-bot/README.md)).
- **Hint:** many comments are the single word "Code", so the video probably offers a link in return for a comment. That is a guess.
- **Assumption made here:** the reel promotes a tool that cuts token use. The candidates below came from a web search, **not from the reel**.

#### Feasibility
- **Yes, usage can be cut, for free**, with controls already in Claude Code ([official cost docs](https://code.claude.com/docs/en/costs)).
- **The advertised "60-90%" is not a 60-90% smaller bill.** It is the cut in shell command output, a part of what a session sends. rtk's own README says so.

#### Two different limits
| Limit | What happens | What helps |
|---|---|---|
| **Context window** (one session fills up) | the session compacts and can lose detail | `/clear` between jobs, `/compact <what to keep>`, subagents for bulky reading |
| **Plan allowance** (shared by everything on the login) | work stops until the window resets | fewer and smaller requests, lighter model or effort, fewer automatic runs |

#### Built-in fixes, recommended
| Fix | Here |
|---|---|
| **`/usage`** shows shares by skill, subagent, plugin and MCP server, with recommendations | start here; a row's share is how much usage it touches, not what the fix saves |
| **`/clear`** when the job changes | long sessions resend their whole history on every request |
| **Lighter model or lower `/effort`** for simple work | the idea bot's `bot.py` passes no model or effort flag, so each idea runs on the defaults |
| **`/mcp`**: turn off unused servers | tool definitions already load only when needed, so expect a small gain |
| **Smaller `CLAUDE.md`**: docs say under 200 lines | 35 lines but 12.7KB (2026-12-12), because the lines are long. Roughly 3,000 tokens (estimate). Rules used only for some jobs could become skills |
| **Fewer automatic turns** | scheduled tasks, background check-ins and cross-session messages each resend the full context |

#### Tools considered
| Tool | What it does | Evidence | Verdict |
|---|---|---|---|
| [rtk](https://github.com/rtk-ai/rtk) | a hook rewrites shell commands so their output is trimmed | independent tests below: no reliable saving, sometimes dearer | no |
| [token-optimizer](https://github.com/alexgreensh/token-optimizer) | plugin; trims output and repeat file reads | 18% fewer tokens in [one test of one task](https://computingforgeeks.com/reduce-claude-code-token-usage-tools/) | no for now; it changes what Claude sees when reading files, and the licence is noncommercial |
| [Claude-Code-Usage-Monitor](https://github.com/Maciek-roboblog/Claude-Code-Usage-Monitor) | shows usage only | not tested | not needed, `/usage` covers it |

**Independent tests of rtk:**
| Test | Result |
|---|---|
| [Glia, July 2026](https://gliai.com/research/rtk-token-savings-benchmark): Opus 5, 18 runs per setup | total cost **5.8% higher**; per task the range ran from 18% lower to 33% higher, so no clear effect |
| [rtk issue #5087, 2026-11-12](https://github.com/rtk-ai/rtk/issues/5087): rtk 1.1.0, Haiku 5.5, 80 runs | cost per solved task **36% higher** (95% CI 17-53%). Claude often re-ran commands to see what was cut |
| [JetBrains, July 2026](https://blog.jetbrains.com/ai/2026/07/rtk-claude-code-token-savings/) | 7.6% higher at low effort, no difference at high. From a search summary; the page refused the fetch |

#### Traps
- **A tool's own "tokens saved" counter is not the bill.** Judge any trial by `/usage` over similar work.
- **Trimmed output hides evidence.** Much of the work here is reading logs, where the dropped line can be the one that matters.
- **These tools hook into every session** and see command output, secrets included. Review the code before installing one.
- **Don't run a script a reel's link sends.** Bring the link here first.

#### Overlaps
| File | Link to this |
|---|---|
| [`idea-bot.md`](idea-bot.md) | every idea is a full agent run on the same allowance |
| [`openclaw.md`](openclaw.md) | an always-on agent that may draw on the same plan |
| [`local-qwen-delegation.md`](local-qwen-delegation.md) | the other route: move trivial work to a local model. It found Claude Code itself cannot do that |

#### Readymade alternatives
- **A bigger plan or usage credits** (`/usage-credits`) buys more allowance with no setup. Not priced: the current plan is not recorded in this repo, and `/usage` should show a need first.

#### Parts
- **Nothing to buy:** software settings only (no parts block on purpose).

**Cost detail:** ₹0. A bigger plan would be a separate decision.

**Effort detail:**
| Phase | Hours |
|---|---|
| Read `/usage`, decide whether to go on | 0.25h |
| Apply the matching built-in fixes | 1h |
| Trim `CLAUDE.md` or move rules into skills, if it ranks high | 1-1.5h |
| Compare `/usage` after a normal week | 0.25h |
- **Will overrun:** trimming `CLAUDE.md`. Each rule is there because something went wrong, so it needs care.

#### Log
- 2026-12-12: recorded from the Discord idea bot. Caption read, video not. Token-saver tools researched and not recommended; `/usage` first.
- 2026-12-13: usage dashboard built for xero (user: "create report on grafana as per your suggested solution"). Checked: a test run's own count and the stored count matched exactly (31,749); ideas bot and incident runs show under their own names.
- 2026-12-13: way in for the Macs built: one-line setup script served by xero, work split by client and task from `~/code/techspian/<client>/<task>` (user). Tested from xero through the tailnet address with a pretend folder, not yet on a Mac. Test data cleared.
- 2026-12-15: first counts from the work Mac arrived, as "other" under a network-given hostname and with no client/task. The Mac now sends its own name, and the setup script prints the labels a new tab will have.
- 2026-12-17: asked to count Duet too. Not possible: Duet runs in its own managed environment with no telemetry settings, and can't reach the tailnet. Its share is only in the app under Settings > Usage; README says so.
