# Fable as the advisor model in Claude Code, on the work Mac
**Status:** Active
**Priority:** P3
**Cost:** ₹0 (assumes the work Claude account pays, see Cost detail)
**Effort:** ~1 evening (under 1h), spread over a week of normal use

#### Open items
- [ ] **Pramod:** start a **new** Claude Code session on the work Mac and run `/advisor`. If Fable is selected, it was saved; if not, run `/advisor fable` there
- [ ] **Pramod:** open `/model` on that Mac and look at the Fable row. "Requires usage credits" means each call is billed on top of the plan, so check that is fine at work
- [ ] **Pramod, after a week of use:** look at `/usage`, then keep it or run `/advisor off`, and say so in the Discord thread so this file can be closed

**Why:** "set fable as advisor", sent through the Discord idea bot, processed 2026-12-12. It is mostly for work on the Mac, **not for xero or the homelab** (user, 2026-12-14).
**State:** Pramod set it with `/advisor` in one session (his reply, 2026-12-14). Which machine that was is not recorded. xero has no saved advisor (`~/.claude/settings.json` checked 2026-12-14), and nothing changes there.

#### Decisions
| Decision | Choice | Why |
|---|---|---|
| Where | the Mac used for work | that is where he needs it (user, 2026-12-14) |
| xero, homelab sessions, idea bot | no advisor | not needed there (user, 2026-12-14) |
| Who sets it | Pramod, by hand on the Mac | xero has no ssh to the Mac, and work settings don't belong in this repo |

#### Assumptions
- **"Mac" means the employer's MacBook**, because he said it is for work. The personal MacBook is the one used for the homelab.
- **Claude Code there signs in with a work account.** If it uses his own plan, the Pro/Max rows below apply.

#### Feasibility
- **Yes, it is one command**, with nothing to build ([advisor docs](https://code.claude.com/docs/en/advisor)).
- **What it does:** the main model keeps doing the work, and can ask the advisor for guidance. The advisor reads the full conversation, tool calls and results included.
- **The pairing is allowed:** Opus 5.5 as main model accepts Fable as advisor. Sonnet and Haiku main models accept it too.
- **Version:** Fable 5.2 needs Claude Code 2.1.321 or later. The Mac's version is not checked.
- **The feature is marked experimental**, so commands and behaviour can change.

#### Ways to set it
| Way | Scope |
|---|---|
| `/advisor fable` | normally saved as `advisorModel` in user settings, so every later session **on that machine** |
| `claude --advisor fable` | that session only; good for one hard job |
| `/advisor` | shows the current choice |
| `/advisor off` | clears it |

#### What it costs
| Plan | Fable use |
|---|---|
| Pro | not included, paid from usage credits |
| Max, Ultra | included, up to 50% of the weekly limit, and it uses that limit faster than other models |
| Team or seat-based Enterprise, premium seat | included, up to 50% of the weekly limit |
| Team or seat-based Enterprise, standard seat | not included, paid from usage credits |
| Usage-based Enterprise | billed at API rates |

Source: [Fable on your plan](https://support.claude.com/en/articles/15424964-claude-fable-models-on-your-plan), read 2026-12-14.

- **Rates** ([API pricing](https://platform.claude.com/docs/en/about-claude/pricing), 2026-12-12): Fable 5.2 is $8 in / $40 out per million tokens, Opus 5.5 is $4 / $20.
- **The input is the expensive part.** Each call re-reads the whole conversation, and that read is not cached.

| Conversation so far | One advisor call (estimate) |
|---|---|
| 30,000 tokens | ~$0.30, ~₹27 |
| 100,000 tokens | ~$0.86, ~₹78 |
| 300,000 tokens | ~$2.46, ~₹220 |

Estimates assume API rates, 1,600 output tokens per call (the [API docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/advisor-tool) say 1,400-1,800 is typical) and ₹90 to the dollar.

#### Recommendation
- **Fable included in the seat:** leave it on for a week, then decide from `/usage`.
- **Fable billed on top:** use `--advisor fable` for hard jobs only.
- **The gain is unproven for Opus with a Fable advisor.** Anthropic's docs give no quality figures for it, and say results depend on the task.
- **Good fit:** multi-step design and debugging. **Poor fit:** quick questions and small edits.

#### Traps
- **A work admin controls Fable.** On Team and Enterprise an owner chooses the available models, and on Enterprise Fable 5.2 stays off until an admin enables it.
- **It can be off without an error.** If consent is missing or the API refuses the pairing, requests go out without the advisor. Check for an `Advising` line in a session.
- **No cap on calls.** The main model decides when to ask; a prompt can nudge it, but no setting limits it.
- **Subagents inherit the advisor**, so a job that starts several can make several sets of calls.
- **Consent changes the main model.** Where Fable needs credits, `/advisor fable` is not saved until you accept through `/model fable`, which also makes Fable the main model. Run `/model opus` afterwards.
- **The advice may not be readable.** Fable 5.2 returns it encrypted through the API, so judge it by the results.
- **If it is ever saved on xero:** the idea bot and the commit hook's fixer run `claude -p` on that login and could use it, and the [model docs](https://code.claude.com/docs/en/model-config) say such runs bill Fable to credits without asking. Set `CLAUDE_CODE_DISABLE_ADVISOR_TOOL=1` for both first.

#### Alternatives
| Option | Compared with the advisor |
|---|---|
| `/model fable` for one hard session | strongest, and Fable rates for all of the work |
| Opus as its own advisor (`/advisor opus`) | allowed, at half the Fable rates; no stronger model involved |
| `opusplan` | Opus plans, Sonnet does the work: a saving, not a quality gain over Opus |
| **Rejected:** `model: fable` on the `architecture-review` agent | it is a homelab agent, and this is not for the homelab |

#### Overlaps
| File | Link to this |
|---|---|
| [`claude-token-usage.md`](claude-token-usage.md) | pulls the other way (use less of the allowance), but only matters here if the Mac and xero share a login |

#### Parts
- **Nothing to buy:** a software setting only (no parts block on purpose).

**Cost detail:** ₹0 to Pramod if Claude Code on the work Mac uses a work account; the employer's bill may still rise by the per-call amounts above. On his own Pro plan, a trial would be ₹500-1,000 of credits.

**Effort detail:**
| Phase | Hours |
|---|---|
| Check it was saved, and the Fable row in `/model` | 0.1h |
| Confirm an `Advising` line during normal work | 0.1h |
| Look at `/usage` after a week | 0.25h |
- **Will overrun:** judging whether it helped. There is no before/after measure of quality, only usage.

#### Log
- 2026-12-12: recorded from the Discord idea bot. Feature, pairing, version and plan terms checked against Anthropic's docs; nothing switched on.
- 2026-12-14: Pramod replied that he set it in one session, and wants it mostly for work on the Mac, not xero or the homelab. Scope changed from xero to the work Mac, the headless-run task dropped, Team and Enterprise terms added. Status Backlog to Active.
