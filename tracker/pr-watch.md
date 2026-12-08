# PR watch (Discord post when my GitHub PRs change)
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (built 2026-11-30, running since 2026-12-01)

#### Open items
- [ ] **Pramod:** on xero, `git pull`, add `WATCH_PRS=...` (the cruise review set; the list stays out of git) and `WATCH_LABEL=Cruise review` to `~/.config/pr-watch/env`, run `pr_watch.py --watch --dry-run`, then `projects/jobs-dashboard/install_jobs.py` to add `job-pr-watch-list`
- [ ] **Pramod:** make a fine-grained read-only GitHub token and add `GH_TOKEN=` to `~/.config/pr-watch/env` (README, Setup step 2); until then it uses xero's own `gh` login
- [ ] **Claude:** after the first real post, check it reads well on the phone; after the token swap, run `pr_watch.py --dry-run` to confirm the same 28 PRs are still seen

**Why:** keep up with reviews, change requests, comments, red checks and merges on ~28 open PRs without watching GitHub (user, 2026-11-30). Considered a Claude cloud scheduled task with a digest; chose a script on xero instead, hourly, posting only on change.
**State:** running hourly on xero (timer `job-pr-watch`) since 2026-12-01, reading GitHub with xero's `gh` login (OAuth, `repo` scope) until its own token is added.

#### Log
- 2026-11-30: built `projects/pr-watch/pr_watch.py` (gh GraphQL, state diff, Discord webhook). User asked: on xero not cloud, hourly, post only when something changed, its own GitHub token. Tested against the real 28 PRs: baseline then a second run posts nothing; simulated a new review, red checks and a new conflict and all three were reported. Found and fixed GitHub's transient `mergeable: UNKNOWN` re-reporting every old conflict as new.
- 2026-12-01: user made `#pr-watch` and its webhook and wrote `~/.config/pr-watch/env` (webhook only; `GH_TOKEN` later, so it falls back to xero's `gh` login). Fixed the env and state files to mode 600 (were 664). Baseline: 28 open PRs. Installed `job-pr-watch` with `install_jobs.py`; a manual `systemctl --user start` ran clean under systemd (`gh` keyring login works there). Added to `endpoints.toml` and `docs/hardware.md`.
- 2026-12-01: `--summary` regrouped at the user's request: a count table, then one heading per reason (changes requested, unresolved threads, conflict, checks failing, ready to merge / awaiting review / drafts), each PR counted once. Messages now split only at headings, and `--summary` no longer saves the state.
- 2026-12-01: weekly full summary added at the user's request: timer `job-pr-watch-summary`, Mondays 09:00, `pr_watch.py --summary`, alongside the hourly change-only posts. A file lock keeps the two 09:00 runs from interleaving in Discord.
- 2026-12-07: `--watch` added at the user's request: a daily 09:00 post (timer `job-pr-watch-list`), as its own message in `#pr-watch`, of a fixed PR list (`WATCH_PRS`, heading `WATCH_LABEL`) - first use, the cruise review set. Each PR shows the usual status line plus its base branch and how many commits the base has moved ahead (`compare/head...base`); merged/closed show 🟣/⚫, unreadable entries are listed. Reads and saves no state. Dry-run tested on the Mac against the 5 real PRs plus a merged PR and a malformed entry.
- 2026-12-08: `job-pr-watch-list` moved to 08:30 (user) so it no longer starts with the hourly and Monday 09:00 runs.
