# tools/repo-tools/

Scripts about this repo itself.

| Script | What it does |
|---|---|
| `find_script_references.sh [NAME]` | everything that refers to a script - in the repo and in the places `git grep` never sees |
| `rewrite_paths.py OLD=NEW ...` | rewrites repo paths across every tracked file for a move (dry run unless `--apply`) |
| `check_hardware_md.sh` | drift check for `docs/hardware.md` |
| `check_endpoints_toml.sh` | drift check for `projects/endpoints/endpoints.toml` |
| `check_readmes.sh [--staged]` | every project/service/tool folder has a `README.md`; `--staged` checks only folders the commit creates (pre-commit) |
| `tracker.py` | the project tracker (`tracker/`, see its README): `index` writes the generated `PROJECTS.md`; `check-staged` is the pre-commit check (index matches, open projects have a budget); `combined` joins the files for the checkers; `path "<title>"` finds a file |
| `check_open_items.sh [--staged]` | lists `tracker/` files missing or misusing the `#### Open items` checklist |
| `fix_open_items.sh` | pre-commit: fixes the changed `tracker/` files into the Open items format (mechanical move, else headless `claude -p`) and re-stages; in a `git commit -- <paths>` it fixes the working tree and stops, so the commit is re-run; `OPEN_ITEMS_AUTOFIX=0` only reports |
| `require_idea_dump.py` | Claude Code `PreToolUse` hook (`.claude/settings.json`): denies a main-session Write/Bash that creates a new Backlog/Parked file in `tracker/` and tells it to use the `idea-dump` agent; the agent itself (hook input `agent_type`) is let through. Test: `test_require_idea_dump.sh` |
| `tool_call_counts.py` | counts Bash/MCP tool calls in the newest Claude Code transcripts (`[N=50]`), to pick read-only `permissions.allow` rules for `.claude/settings.json` |
| `convert_apple_to_bitwarden.py` | one-off password export conversion |

## Before moving or renaming a file

Run `find_script_references.sh NAME`. Some scripts are called by absolute path
from outside git - the crontab, installed systemd units, HA's gitignored
config, running processes - and its "LIVE" column is those. Then move with
`rewrite_paths.py`, dry run first.

Things that fail quietly rather than loudly:

- **The crontab and the installed systemd units hold absolute paths.** Update
  the crontab in the same step as the move, ideally just after a `*/5` tick,
  and confirm the next run used the new path (`journalctl _COMM=cron`) and
  exited cleanly. Since 2026-11-19 xero's scheduled jobs are timers generated
  from `projects/jobs-dashboard/jobs.toml`: edit the path there and re-run
  `install_jobs.py`. Installed units are copies, not symlinks: re-copy to
  `~/.config/systemd/user/`, `systemctl --user daemon-reload`, and restart. A
  missed copy of spotifyd's unit fails silently, because its `ExecStartPre` is
  `-` prefixed. Diff the installed copy against the repo first - they can
  drift (on 2026-09-15 the installed `white-noise.service` had a `playerctl`
  line the repo did not).
- **Depth decides the repo root.** A file in `projects/<name>/` or
  `tools/<name>/` is two levels down: `$(dirname "$0")/../..` or
  `Path(__file__).resolve().parent.parent.parent`. Moving a file up or down a
  level is a code change, not a text substitution - `rewrite_paths.py` does
  not do it.
- **Tests that build a fake repo must mirror directories as real directories
  with per-file symlinks.** Symlinking a whole project folder and then writing
  a stub into it writes through to the real script - see
  `projects/healthcheck/test_healthcheck_dashboard_verify.sh`.
- **Another session may already have created the target.** `git mv src dst`
  into an existing `dst/` nests it as `dst/src/`. Check the target first.

Other machines talk to xero through services and ports, not repo paths, so a
move never breaks a running service on the Pi or the Mac. It does break the
*deploy* scripts that copy a file there, and the Mac's setup scripts that scp
from a repo path - update those in the same commit.
