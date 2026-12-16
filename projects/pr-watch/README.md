# pr-watch

Hourly watcher for **your own GitHub PRs** (every open PR you authored, any
org). Posts one Discord message to `#pr-watch` **only when something changed**
since the last run; a quiet hour posts nothing. Tracker:
[`tracker/pr-watch.md`](../../tracker/pr-watch.md).

| | |
|---|---|
| **Runs on** | xero, timers `job-pr-watch` (`hourly`: changes only), `job-pr-watch-summary` (Mondays 09:00: `--summary`) and `job-pr-watch-list` (daily 08:30: `--watch`), all in `projects/jobs-dashboard/jobs.toml`, log `pr-watch.log` |
| **Reads** | GitHub GraphQL through `gh api graphql` |
| **Auth** | `GH_TOKEN` in the config file (a token only this job uses); without it, xero's own `gh` login (what it uses since 2026-12-01, until the token is added) |
| **Posts** | Discord webhook `DISCORD_WEBHOOK_URL`, mentions disabled |
| **Config** | `~/.config/pr-watch/env` (mode 600, not in git); `--watch` also reads `WATCH_PRS` and `WATCH_LABEL` there |
| **State** | `~/.local/state/pr-watch/state.json` - last snapshot of each open PR |

## Architecture

The timed posts and the questions share the GitHub access and the channel, nothing else (source `architecture.puml`):

![pr-watch architecture](architecture.svg)

Edit the `.puml`, run `render_diagrams.sh` (PlantUML in Docker) and commit the `.svg`/`.png` with it.

## What gets posted

| Event | Line |
|---|---|
| Review: approved / changes requested / commented with a body | ✅ / 🔴 / 💬 with the reviewer |
| New comment (PR conversation or review thread) | 💬 who, first 120 characters, link (max 3 per PR, then "… N more") |
| Checks turn red, or green again after red | ❌ / ✔️ |
| Mergeable -> conflicting | ⚠️ merge conflict |
| Merged / closed / reopened | 🟣 / ⚫ / 🟢 |

- Each PR with news gets a header line with its current status (draft, awaiting review / approved / changes requested, checks failing, conflict, N unresolved threads).
- **Your own** reviews and comments are never news.
- **First run** records the baseline silently. A PR you open later starts being watched on its first run, also silently.
- Merged/closed PRs are reported once, then dropped from the state.

## `--summary` (Mondays 09:00, or by hand)

- **Count table first** (monospaced), then one Discord heading per section with its count. Empty sections are left out of the list but stay in the table at 0.
- **Each PR counted once**, in the first section it matches, in this order; its status line still shows its other problems.

| Group | Section | Rule |
|---|---|---|
| Needs you | 🔴 Changes requested | review decision is changes requested |
| Needs you | 💬 Unresolved threads | at least one unresolved review thread |
| Needs you | ⚠️ Merge conflict | conflicting with its base |
| Needs you | ❌ Checks failing | check rollup failure or error |
| Needs you | 🚀 Ready to merge | approved or no review required, checks green or none |
| Waiting on others | 👀 Awaiting review | everything else that is not a draft |
| 📝 Drafts | | every draft, whatever its state |

- Long posts split into several messages **only at a section heading**; a section too long for one message repeats its heading with "(cont.)".
- **Mondays at 09:00** the hourly run also fires; a lock (`state.json.lock`) makes the two take turns so their messages never interleave.
- `--summary` does not save the state, so it never swallows a change the next hourly run should post.

## `--watch` (daily 08:30, a separate message)

A status post for a **fixed list of PRs** (e.g. one review set), posted as its own message in `#pr-watch`.

| | |
|---|---|
| **List** | `WATCH_PRS=owner/repo#123,owner/repo#456` in the env file, posted in that order; PRs need not be yours |
| **Heading** | `WATCH_LABEL=...` (default "Watch list") -> `## 🔭 <label> (N PRs)` |
| **Per PR** | the same status line as `--summary`, plus the base branch and how many commits it has moved ahead of the PR (`compare/head...base`); merged/closed PRs show 🟣 / ⚫ |
| **State** | reads none, saves none: always posts, even when nothing changed |

- Why the "behind" count: a PR that falls far behind its base usually ends in a conflict; seeing it early is cheaper (user, 2026-12-07).
- A stacked PR shows its feature-branch base and how far that branch moved.
- An entry that cannot be read (typo, no access) is listed as such, not skipped.

## Ask a question in `#pr-watch`

Type a question in the channel; `idea-bot` opens a thread and answers there. A reply in the thread builds on the last filter ("which of those need review?").

| Step | Who |
|---|---|
| Receives the message (only yours), opens the thread | [`idea-bot`](../idea-bot/README.md), `IDEA_BOT_PR_CHANNEL_ID` in its env file |
| Question -> filter | Claude **Haiku**, no tools, run in an empty folder: it sees the question and the previous filter, never PR data |
| Filter -> answer | `pr_query.py` reads GitHub and builds the list; the reply starts with the filter it used |

- **Can filter on:** org/repo, PR number, title, base branch, draft, conflicts, ready to merge, review state, checks, unresolved threads, commits behind, days since opened or last update; "or" between conditions works.
- **Cannot, and says so:** other people's PRs, merged/closed PRs, judgement ("riskiest"), any action. Read-only.
- **"Can't tell yet":** GitHub works out conflicts on demand. The script re-reads for up to 8 s, then lists what is still unknown separately.
- **A failure is an error message, never "0 PRs".** An org or repo that matches nothing is named too.
- **Commits behind** costs one GitHub call per PR, so it shows when asked for or when the list has 10 PRs or fewer.
- **Questions sent while the bot is down** are not answered later; ask again.

```bash
projects/pr-watch/pr_query.py "HotelPlanner PRs with conflicts"   # same answer, in the terminal
projects/pr-watch/pr_query.py --filter '{"behind_min": 21}'       # no Claude
projects/pr-watch/test_pr_query.py                                # offline tests
projects/pr-watch/test_pr_query.py --live                         # + 22 phrasings through Haiku; run after changing the prompt or model
```

| File | What |
|---|---|
| `pr_watch.py` | the timers' posts: changes, `--summary`, `--watch` |
| `pr_query.py` | one question -> one answer; edits are live on the next question, no restart |
| `test_pr_query.py` | tests for `pr_query.py` |
| `nlu_bench.py`, `nlu_bench.sh`, `nlu_examples.py`, `test_nlu_bench.py` | the benchmark above |
| `architecture.puml` + `render_diagrams.sh` | the diagram above (renders `.svg`/`.png`) |

## Benchmark: could a local model replace Haiku?

A shadow test (since 2026-12-16). Haiku answers in Discord; once a day the same questions are replayed through small local models and the filters compared. Nothing here can reach the channel.

| Entry | What | Trained on our phrases? |
|---|---|---|
| `rules` | keyword rules, the floor to beat | - |
| `minilm` | all-MiniLM-L6-v2 (22M) + a classifier | yes, `nlu_examples.py` |
| `spacy` | spaCy text classifier, no pretrained model | yes, the same phrases |
| `gliner` | GLiNER2.5-small (74M) | no |

- **An entry only names what the question is about.** Numbers, repo names, "or" and follow-ups are plain code shared by all four, so the scores compare the models, not the plumbing.
- **Daily, not live:** job `job-pr-nlu-bench` (04:40) loads a model, scores the new questions and exits, so nothing stays in memory and your answers are not slowed.
- **Worked** = same filter as Haiku (`exact`), or a different filter that gave the same non-empty list (`same list`). Everything else is `missed`.
- **Haiku counts as right unless corrected.** Where it was wrong, record the right filter with `correct`; then Haiku loses the point.
- **Do not add real or test questions to `nlu_examples.py`** while the benchmark runs. After changing an entry, change `VERSION`: scores start again for it, over all logged questions.

```bash
projects/pr-watch/nlu_bench.sh report      # the score so far, and every miss
projects/pr-watch/nlu_bench.sh run         # score new questions now
projects/pr-watch/nlu_bench.sh phrasings   # the fixed questions in test_pr_query.py
projects/pr-watch/nlu_bench.sh correct <id> '{"conflict": true}'   # Haiku was wrong on this one
projects/pr-watch/test_nlu_bench.py        # offline tests
```

| State (`~/.local/state/pr-watch/`, owner-only) | What |
|---|---|
| `questions.jsonl` | each Discord question, Haiku's filter and time, and the PR list it ran on (work PR titles) |
| `nlu_results.jsonl` | what each entry made of it |
| `nlu_corrections.json` | your corrections |

Looked at and left out (2026-12-16): `clitron-gh` (its schema has no conflict, review or check fields), `git-search-dorker` (finds repositories), Gitara (local `git` commands), Rasa (needs Python 3.10 or older), DeBERTa zero-shot (too general).

## Setup

1. Discord: in the private server, create channel `#pr-watch` -> Edit channel -> Integrations -> Webhooks -> New webhook -> Copy URL.
2. GitHub: a **fine-grained** token (Settings -> Developer settings -> Fine-grained tokens): resource owner the org, repository access to the repos you open PRs in, **read-only** permissions *Pull requests*, *Commit statuses*, *Checks* (Metadata is automatic). The org may have to approve it.
3. On xero:
   ```bash
   mkdir -p ~/.config/pr-watch && vi ~/.config/pr-watch/env && chmod 600 ~/.config/pr-watch/env   # vi creates it 664: the chmod matters
   # DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/...
   # GH_TOKEN=github_pat_...
   # WATCH_PRS=owner/repo#123,owner/repo#456      (for --watch)
   # WATCH_LABEL=Cruise review                      (optional)
   projects/pr-watch/pr_watch.py --dry-run          # prints instead of posting; records the baseline
   projects/pr-watch/pr_watch.py --watch --dry-run  # prints the watch-list post
   projects/jobs-dashboard/install_jobs.py          # installs the job-pr-watch* timers
   ```

## By hand

```bash
projects/pr-watch/pr_watch.py --dry-run    # what would be posted now (still saves state)
projects/pr-watch/pr_watch.py --summary    # post every open PR's status, grouped by reason
projects/pr-watch/pr_watch.py --summary --dry-run   # same, printed with the message breaks
projects/pr-watch/pr_watch.py --watch      # post the WATCH_PRS status now
rm ~/.local/state/pr-watch/state.json      # reset: next run is a silent baseline
```

## Traps

- **GitHub's "UNKNOWN" mergeable and empty check rollups** appear while it recomputes; the script keeps the last known value, so only MERGEABLE -> CONFLICTING is reported. Without that, every recompute re-reported old conflicts (found in testing, 2026-11-30).
- **A fine-grained token covers one resource owner.** PRs in repos outside it (e.g. personal `playground`) vanish from the search; use a second job/config if they matter. `pr_query.py` uses the same token, so the same PRs would vanish from its answers.
- **Work data on xero:** PR titles, reviewer names and comment snippets land in the state file, the job log and Discord (user's choice, 2026-11-30).
- The webhook URL is a write-only secret for that one channel; if it leaks, delete the webhook in Discord and make a new one.
