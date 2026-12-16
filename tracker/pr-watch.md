# PR watch (Discord post when my GitHub PRs change)
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1-2 evenings (built 2026-11-30, running since 2026-12-01; questions added 2026-12-16)

#### Open items
- [ ] **Claude, first:** finish switching the benchmark on: `projects/pr-watch/nlu_bench.sh phrasings` must run all four entries on xero (no AVX on its CPU, not proven yet), then `projects/jobs-dashboard/install_jobs.py` to install `job-pr-nlu-bench`, and add it to `docs/hardware.md`
- [ ] **Pramod:** ask PR questions in `#pr-watch` as you naturally would, so the benchmark has real data
- [ ] **Together, after a few days of use (ideally ~50 questions):** read `projects/pr-watch/nlu_bench.sh report`, correct Haiku where it was wrong, decide: keep Haiku, or switch to a local model or plain rules
- [ ] **Pramod:** ask a question in `#pr-watch` from the phone, then reply in its thread ("which of those need review?"); say if it reads badly
- [ ] **Pramod:** make a fine-grained read-only GitHub token and add `GH_TOKEN=` to `~/.config/pr-watch/env` (README, Setup step 2); until then it uses xero's own `gh` login
- [ ] **Claude:** after the first real post, check it reads well on the phone; after the token swap, run `pr_watch.py --dry-run` to confirm the same PRs are still seen, HotelPlanner included (questions use the same token)

**Why:** keep up with reviews, change requests, comments, red checks and merges on ~28 open PRs without watching GitHub (user, 2026-11-30). Considered a Claude cloud scheduled task with a digest; chose a script on xero instead, hourly, posting only on change.
**State:** running hourly on xero (timer `job-pr-watch`) since 2026-12-01, reading GitHub with xero's `gh` login (OAuth, `repo` scope) until its own token is added.

#### Log
- 2026-11-30: built `projects/pr-watch/pr_watch.py` (gh GraphQL, state diff, Discord webhook). User asked: on xero not cloud, hourly, post only when something changed, its own GitHub token. Tested against the real 28 PRs: baseline then a second run posts nothing; simulated a new review, red checks and a new conflict and all three were reported. Found and fixed GitHub's transient `mergeable: UNKNOWN` re-reporting every old conflict as new.
- 2026-12-01: user made `#pr-watch` and its webhook and wrote `~/.config/pr-watch/env` (webhook only; `GH_TOKEN` later, so it falls back to xero's `gh` login). Fixed the env and state files to mode 600 (were 664). Baseline: 28 open PRs. Installed `job-pr-watch` with `install_jobs.py`; a manual `systemctl --user start` ran clean under systemd (`gh` keyring login works there). Added to `endpoints.toml` and `docs/hardware.md`.
- 2026-12-01: `--summary` regrouped at the user's request: a count table, then one heading per reason (changes requested, unresolved threads, conflict, checks failing, ready to merge / awaiting review / drafts), each PR counted once. Messages now split only at headings, and `--summary` no longer saves the state.
- 2026-12-01: weekly full summary added at the user's request: timer `job-pr-watch-summary`, Mondays 09:00, `pr_watch.py --summary`, alongside the hourly change-only posts. A file lock keeps the two 09:00 runs from interleaving in Discord.
- 2026-12-07: `--watch` added at the user's request: a daily 09:00 post (timer `job-pr-watch-list`), as its own message in `#pr-watch`, of a fixed PR list (`WATCH_PRS`, heading `WATCH_LABEL`) - first use, the cruise review set. Each PR shows the usual status line plus its base branch and how many commits the base has moved ahead (`compare/head...base`); merged/closed show 🟣/⚫, unreadable entries are listed. Reads and saves no state. Dry-run tested on the Mac against the 5 real PRs plus a merged PR and a malformed entry.
- 2026-12-08: `job-pr-watch-list` moved to 08:30 (user) so it no longer starts with the hourly and Monday 09:00 runs.
- 2026-12-08: set up on xero by Claude: `WATCH_PRS` (5 cruise PRs) and `WATCH_LABEL=Cruise review` added to the env file (still 600), `--watch --dry-run` read all 5, `install_jobs.py` added `job-pr-watch-list`; first post Wed 2026-12-09 08:30.
- 2026-12-16: questions in `#pr-watch` added at the user's request ("list my PR with conflicts under HotelPlanner"). `idea-bot` listens there and runs the new `pr_query.py`: Haiku turns the question into a filter, the script reads GitHub and answers in a thread. Decided with the user: GitHub context only, Haiku not Opus, threads, read-only, own PRs only. Tested: 11 offline tests, 22/22 phrasings through Haiku, routing test with fake Discord objects, live GitHub data.
- 2026-12-16: shadow benchmark added at the user's request: could a small local model replace Haiku for question -> filter? Haiku keeps answering; `nlu_bench.py` replays each logged question daily through keyword rules, MiniLM and spaCy (both trained on our own phrases) and GLiNER2.5-small, and logs the result to a file. User: the domain is tiny, so choose small models; only log for now, look at the numbers after a few days of use. Left out after checking: clitron-gh, git-search-dorker, Gitara, Rasa (reasons in the README).
