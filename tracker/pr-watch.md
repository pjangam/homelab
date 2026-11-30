# PR watch (Discord post when my GitHub PRs change)
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (built 2026-11-30; setup left)

#### Open items
- [ ] **Pramod:** create `#pr-watch` + webhook, and a fine-grained read-only GitHub token; put both in `~/.config/pr-watch/env` on xero (`projects/pr-watch/README.md`, Setup)
- [ ] **Claude:** then run the baseline and install `job-pr-watch`; check the first real post

**Why:** keep up with reviews, change requests, comments, red checks and merges on ~28 open PRs without watching GitHub (user, 2026-11-30). Considered a Claude cloud scheduled task with a digest; chose a script on xero instead, hourly, posting only on change.
**State:** script done and tested with `--dry-run`; timer not installed until the config exists (it would fail hourly without it).

#### Log
- 2026-11-30: built `projects/pr-watch/pr_watch.py` (gh GraphQL, state diff, Discord webhook). User asked: on xero not cloud, hourly, post only when something changed, its own GitHub token. Tested against the real 28 PRs: baseline then a second run posts nothing; simulated a new review, red checks and a new conflict and all three were reported. Found and fixed GitHub's transient `mergeable: UNKNOWN` re-reporting every old conflict as new.
