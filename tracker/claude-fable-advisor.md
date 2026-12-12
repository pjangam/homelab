# Fable as the advisor model in Claude Code
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0 on a Max or Ultra plan; ₹500-1,000 of usage credits for a trial on Pro
**Effort:** ~1 evening (1-2h), spread over a week of normal use

#### Open items
- [ ] **Pramod:** in Claude Code on xero open `/model` and look at the Fable row. "Requires usage credits" means every advisor call costs money; no such note means it is inside the plan. This decides it
- [ ] **Pramod:** say where you want it: every Claude Code session on xero (assumed here), only the big jobs, or also the MacBooks
- [ ] **Pramod, if the plan covers it:** run `/advisor fable` in a session on xero
- [ ] **Claude, before it is saved as the default:** turn the advisor off for the headless runs (idea bot, commit hook), unless you want it there
- [ ] **Together, after a week of use:** compare `/usage` with the week before and keep it or run `/advisor off`

**Why:** "set fable as advisor", sent through the Discord idea bot, processed 2026-12-12. No reason was given. The likely one is better decisions on hard work without running everything on the dearer model.
**State:** researched, **not switched on**. Opus stays the main model (`"model": "opus"` in `~/.claude/settings.json`, no `advisorModel` there).

#### Assumptions
- **"Advisor" means Claude Code's advisor feature**, and "fable" the Claude Fable model. Both names match exactly.
- **Scope is Pramod's login on xero**, where most homelab sessions run.
- **The plan is unknown.** It is not recorded in this repo, and it changes the answer.

#### Feasibility
- **Yes, it is one command**, with nothing to build ([advisor docs](https://code.claude.com/docs/en/advisor)).
- **What it does:** the main model keeps doing the work, and can ask the advisor for guidance. The advisor reads the full conversation, tool calls and results included.
- **The pairing is allowed:** Opus 5.5 as main model accepts Fable as advisor.
- **The version is new enough:** Fable 5.2 needs Claude Code 2.1.321; xero has 2.1.345 installed (2026-12-12).
- **The feature is marked experimental**, so commands and behaviour can change.

#### Ways to set it
| Way | Scope |
|---|---|
| `/advisor fable` | saved as `advisorModel` in user settings, so every later session on that machine |
| `claude --advisor fable` | that session only; good for a trial |
| `/advisor off` | clears it |
| `CLAUDE_CODE_DISABLE_ADVISOR_TOOL=1` | switches the feature off for whatever runs with that variable |

#### What it costs
| Plan | Fable use |
|---|---|
| Pro | not included, paid from usage credits |
| Max, Ultra | included, up to 50% of the weekly limit, and it uses that limit faster than other models |

Sources: [Fable on your plan](https://support.claude.com/en/articles/15424964-claude-fable-models-on-your-plan), [plans page](https://claude.com/pricing), both read 2026-12-12.

- **Rates** ([API pricing](https://platform.claude.com/docs/en/about-claude/pricing), 2026-12-12): Fable 5.2 is $8 in / $40 out per million tokens, Opus 5.5 is $4 / $20.
- **The input is the expensive part.** Each call re-reads the whole conversation, and that read is not cached.

| Conversation so far | One advisor call (estimate) |
|---|---|
| 30,000 tokens | ~$0.30, ~₹27 |
| 100,000 tokens | ~$0.86, ~₹78 |
| 300,000 tokens | ~$2.46, ~₹220 |

Estimates assume API rates, 1,600 output tokens per call (the [API docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/advisor-tool) say 1,400-1,800 is typical) and ₹90 to the dollar.

#### Recommendation
- **On Max or Ultra:** try it for a week on normal work, then decide from `/usage`.
- **On Pro:** don't save it as the default. Use `--advisor fable` for a hard job only.
- **The gain is unproven for this pairing.** Anthropic's docs give no quality figures for Opus with a Fable advisor, and say results depend on the task.
- **Good fit:** multi-step design and debugging. **Poor fit:** quick questions and small edits.

#### Traps
- **No cap on calls.** The main model decides when to ask; a prompt can nudge it, but no setting limits it.
- **Headless runs may pick it up too.** The idea bot and the commit hook's fixer (`tools/repo-tools/fix_open_items.sh`) run `claude -p` on the same login. The [model docs](https://code.claude.com/docs/en/model-config) say such runs bill Fable to credits **without asking**.
  - **Fix:** put `CLAUDE_CODE_DISABLE_ADVISOR_TOOL=1` in the bot's systemd unit and on the hook's `claude -p` line.
- **Subagents inherit the advisor**, so a job that starts several can make several sets of calls.
- **Consent changes the main model.** Where Fable needs credits, `/advisor fable` is not saved until you accept through `/model fable`, which also makes Fable the main model. Run `/model opus` afterwards.
- **It can be off without an error.** If Fable is saved but consent is missing, or the API refuses the pairing, requests go out without the advisor. Check for an `Advising` line in a session.
- **The advice may not be readable.** Fable 5.2 returns it encrypted through the API, so judge it by the results.

#### Alternatives
| Option | Compared with the advisor |
|---|---|
| **`model: fable` on the `architecture-review` agent** | Fable only for reviews you ask for, so use is predictable. Best fallback if the advisor proves dear |
| `/model fable` for one hard session | strongest, and Fable rates for all of the work |
| Opus as its own advisor (`/advisor opus`) | allowed, at half the Fable rates; no stronger model involved |
| `opusplan` | Opus plans, Sonnet does the work: a saving, not a quality gain over today |
| Leave it off | ₹0, and nothing here shows a problem that needs it |

#### Overlaps
| File | Link to this |
|---|---|
| [`claude-token-usage.md`](claude-token-usage.md) | **pulls the other way:** that file is about using less of the allowance, this uses more. Read `/usage` for both at once |
| [`idea-bot.md`](idea-bot.md) | its runs share the login and would inherit a saved advisor |

#### Parts
- **Nothing to buy:** a software setting only (no parts block on purpose).

**Cost detail:** ₹0 extra on Max or Ultra, paid in weekly allowance instead. On Pro, ₹500-1,000 covers very roughly 6-35 calls at the 30,000-100,000 token sizes above. Changing plan is not included.

**Effort detail:**
| Phase | Hours |
|---|---|
| Check the Fable row in `/model`, decide | 0.1h |
| Turn it off for the headless runs | 0.5h |
| Switch it on, confirm an `Advising` line | 0.25h |
| Compare `/usage` after a week | 0.5h |
- **Will overrun:** judging whether it helped. There is no before/after measure of quality, only usage.

#### Log
- 2026-12-12: recorded from the Discord idea bot. Feature, pairing, version and plan terms checked against Anthropic's docs; nothing switched on.
