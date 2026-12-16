#!/usr/bin/env python3
"""Answer one question about the user's own open GitHub PRs.

    pr_query.py "HotelPlanner PRs with conflicts"     # prints the answer
    pr_query.py --filter '{"conflict": true}'         # skip Claude, run a filter
    pr_query.py --json < request.json                 # what idea-bot calls

Claude (Haiku, no tools, run outside the repo) only turns the question into a
filter: it sees the question, the filter fields and the previous filter of the
thread, never any PR data. This script reads GitHub and builds the reply, so
Claude cannot invent or drop a PR. Every reply shows the filter it used.

Three outcomes are kept apart on purpose: nothing matched, GitHub or Claude
failed (an error, never "0 PRs"), and "can't tell yet" (GitHub still working
out whether a PR conflicts).

--json: stdin {"question": ..., "previous": filter or null}; stdout {"ok": bool,
"messages": [Discord-sized strings], "filter": filter to keep, or null}.
GitHub access and config are pr_watch.py's. Read-only.
"""
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

import pr_watch

CLAUDE = os.environ.get("PR_QUERY_CLAUDE", os.path.expanduser("~/.local/bin/claude"))
MODEL = os.environ.get("PR_QUERY_MODEL", "haiku")
WORKDIR = os.path.expanduser("~/.local/state/pr-watch/claude-cwd")  # empty: no CLAUDE.md
QUESTIONS = os.path.expanduser("~/.local/state/pr-watch/questions.jsonl")  # for nlu_bench.py
LIMIT = 100  # GitHub's most per search page
BEHIND_ALWAYS = 10  # lists up to this long show "commits behind" unasked

QUERY = """
query($q: String!) {
  search(query: $q, type: ISSUE, first: %d) { issueCount nodes { ... on PullRequest {
    number title url isDraft mergeable reviewDecision createdAt updatedAt
    baseRefName headRefOid repository { nameWithOwner }
    reviewThreads(last: 100) { nodes { isResolved } }
    commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
  } } }
}""" % LIMIT

REVIEW = {"awaiting_review": "REVIEW_REQUIRED", "approved": "APPROVED",
          "changes_requested": "CHANGES_REQUESTED", "not_required": None}
CHECKS = {"failing": ("FAILURE", "ERROR"), "passing": ("SUCCESS",),
          "running": ("PENDING", "EXPECTED"), "none": (None,)}

DAYS = {"type": "integer", "minimum": 0}
SCHEMA = {
    "type": "object", "additionalProperties": False, "required": ["kind"],
    "properties": {
        "kind": {"enum": ["query", "unsupported", "off_topic", "help"]},
        "unsupported_part": {"type": "string"},
        "where": {"type": "array", "items": {"type": "string"}},
        "numbers": {"type": "array", "items": {"type": "integer"}},
        "title_contains": {"type": "string"},
        "base": {"type": "string"},
        "draft": {"type": "boolean"},
        "match": {"enum": ["all", "any"]},
        "conflict": {"type": "boolean"},
        "ready_to_merge": {"type": "boolean"},
        "unresolved_threads": {"type": "boolean"},
        "review": {"type": "array", "items": {"enum": list(REVIEW)}},
        "checks": {"type": "array", "items": {"enum": list(CHECKS)}},
        "behind_min": {"type": "integer", "minimum": 0},
        "behind_max": {"type": "integer", "minimum": 0},
        "opened_days_min": DAYS, "opened_days_max": DAYS,
        "idle_days_min": DAYS, "idle_days_max": DAYS,
        "show_behind": {"type": "boolean"},
        "sort": {"enum": ["priority", "behind", "oldest", "idle"]},
    },
}

SYSTEM = """\
You turn one question about the user's OWN OPEN GitHub pull requests into a
filter. You never answer the question; a script runs the filter. Set only the
fields the question asks for.

kind:
- query: the fields below express the whole question. "my PRs" or "status" with
  no condition is a query with no other fields.
- unsupported: about PRs, but some part cannot be expressed (other people's
  PRs, PRs waiting for the user's own review, merged or closed PRs, who the
  reviewer is, size, risk, what the code does, or any action such as merge,
  rebase or comment). Put that part in unsupported_part, a few words. Never
  drop a part silently or swap in a different filter.
- off_topic: not about pull requests.
- help: asks what you can do.

Scope fields, always required to match:
- where: organisation, owner or repository names, as written.
- numbers: PR numbers. title_contains: words in the title. base: target branch.
- draft: true only drafts, false no drafts. Unset includes both.

Condition fields, combined by match ("all" by default; "any" when the question
says or):
- conflict: true has merge conflicts; false has none. "Mergeable" alone, or
  "can be merged cleanly", is conflict=false.
- ready_to_merge: true for "ready to merge", "can I merge": no conflict,
  approved or no review needed, checks fine, no open threads, not a draft.
- review: needs/awaiting review = awaiting_review; also approved,
  changes_requested, not_required. Several values mean any of them.
- checks: failing, passing, running, none. CI and build mean checks.
- unresolved_threads: open review threads or unresolved comments.
- behind_min / behind_max: commits the base branch is ahead, inclusive. "more
  than 20 behind" = behind_min 21; "behind" or "outdated" = behind_min 1; "up to
  date with base" = behind_max 0.
- opened_days_min / _max: days since opened. idle_days_min / _max: days since
  last update. "older than a week" = opened_days_min 7; "stale" with no number =
  idle_days_min 14; "opened this week" = opened_days_max 7.
"Need my attention" or "what should I fix" = match any with conflict true,
review changes_requested, checks failing, unresolved_threads true.

Display fields:
- show_behind: true when asked how far behind PRs are, with no limit given.
- sort: behind, oldest or idle, only when the question asks for that order.

A previous filter may be given. If the question builds on it ("which of those",
"only the approved ones", "and failing checks?"), return the previous fields plus
the new ones. If it stands alone, ignore the previous filter."""

EXAMPLES = ("*HotelPlanner PRs with conflicts* · *what's ready to merge?* · *failing checks* · "
            "*more than 20 commits behind* · *awaiting review for over a week* · *what needs my attention?*")
CAN_DO = ("I can filter your own open PRs by org or repo, title, base branch, draft, conflicts, review "
          "state, checks, unresolved threads, commits behind, and age or last update.\nTry: " + EXAMPLES)


class QueryError(Exception):
    """Something failed; the text is shown to the user."""


# --- question -> filter (Claude) -------------------------------------------

def claude_env():
    """Claude gets no secrets: it needs none of them. The telemetry settings are
    copied in because --setting-sources "" skips the file that holds them."""
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("DISCORD_", "NTFY_", "GH_", "GITHUB_", "IDEA_BOT_"))}
    try:
        with open(os.path.expanduser("~/.claude/settings.json")) as fh:
            env.update({k: str(v) for k, v in json.load(fh).get("env", {}).items()
                        if k.startswith("OTEL_") or k == "CLAUDE_CODE_ENABLE_TELEMETRY"})
    except (OSError, ValueError):
        pass  # no usage numbers is no reason to fail the question
    env["OTEL_RESOURCE_ATTRIBUTES"] = "purpose=pr-query"  # services/claude-usage
    return env


def ask_claude(question, previous=None):
    os.makedirs(WORKDIR, exist_ok=True)
    prompt = f"Previous filter: {json.dumps(previous) if previous else 'none'}\nQuestion: {question[:1000]}"
    cmd = [CLAUDE, "-p", "--model", MODEL, "--tools", "", "--strict-mcp-config",
           "--setting-sources", "", "--no-session-persistence", "--output-format", "json",
           "--system-prompt", SYSTEM, "--json-schema", json.dumps(SCHEMA)]
    try:
        p = subprocess.run(cmd, input=prompt, capture_output=True, text=True,
                           timeout=60, cwd=WORKDIR, env=claude_env())
    except subprocess.TimeoutExpired:
        raise QueryError("Claude took too long to read the question. Try again.")
    except OSError as e:
        raise QueryError(f"Could not start Claude: {e}")
    try:
        data = json.loads(p.stdout)
    except json.JSONDecodeError:
        raise QueryError(f"Claude failed (exit {p.returncode}): {pr_watch.short(p.stderr or p.stdout, 300)}")
    f = data.get("structured_output")
    if data.get("is_error") or not isinstance(f, dict) or "kind" not in f:
        raise QueryError(f"Claude could not read the question: {pr_watch.short(str(data.get('result')), 300)}")
    return f


# --- GitHub -----------------------------------------------------------------

def fetch():
    """(open PRs, how many GitHub says there are). Raises QueryError."""
    try:
        p = subprocess.run(["gh", "api", "graphql", "-f", f"query={QUERY}", "-f",
                            "q=is:pr author:@me is:open archived:false"],
                           capture_output=True, text=True, timeout=40)
    except (subprocess.TimeoutExpired, OSError) as e:
        raise QueryError(f"GitHub could not be read ({type(e).__name__}).")
    if p.returncode != 0:
        raise QueryError(f"GitHub could not be read: {pr_watch.short(p.stderr, 300)}")
    try:
        search = json.loads(p.stdout)["data"]["search"]
        return [simplify(n) for n in search["nodes"] if n], search["issueCount"]
    except (ValueError, KeyError, TypeError) as e:
        raise QueryError(f"GitHub sent an answer I could not read ({type(e).__name__}).")


def days_since(stamp):
    return (datetime.now(timezone.utc) - datetime.fromisoformat(stamp.replace("Z", "+00:00"))).days


def simplify(pr):
    """Same keys as pr_watch.snapshot() where status_line() and header() use them."""
    rollup = (pr["commits"]["nodes"] or [{}])[0].get("commit", {}).get("statusCheckRollup") or {}
    full = pr["repository"]["nameWithOwner"]
    return {"full": full, "repo": full.split("/")[-1], "number": pr["number"], "title": pr["title"],
            "url": pr["url"], "draft": pr["isDraft"], "mergeable": pr["mergeable"],
            "decision": pr["reviewDecision"], "checks": rollup.get("state"),
            "unresolved": sum(not t["isResolved"] for t in pr["reviewThreads"]["nodes"]),
            "base": pr["baseRefName"], "head": pr["headRefOid"], "behind": None,
            "opened": days_since(pr["createdAt"]), "idle": days_since(pr["updatedAt"])}


def add_behind(prs):
    with ThreadPoolExecutor(8) as pool:
        lags = pool.map(lambda s: pr_watch.base_lag(s["full"], s["base"], s["head"]), prs)
        for s, lag in zip(prs, lags):
            s["behind"] = lag


# --- filter -----------------------------------------------------------------

def norm(text):
    return re.sub(r"[^a-z0-9/]", "", text.lower())


def in_where(s, name):
    """2 = the owner or repo itself, 1 = part of the name, 0 = no."""
    full, n = norm(s["full"]), norm(name)
    if not n:
        return 0
    return 2 if n in (full, *full.split("/")) else 1 if n in full else 0


def scope(prs, f):
    """PRs inside the scope fields, and the `where` names that matched none."""
    unknown = []
    if f.get("where"):
        keep = set()
        for name in f["where"]:
            scores = [in_where(s, name) for s in prs]
            best = max(scores, default=0)  # an exact name beats a partial one
            if not best:
                unknown.append(name)
            else:
                keep |= {i for i, score in enumerate(scores) if score == best}
        prs = [s for i, s in enumerate(prs) if i in keep]
    if f.get("numbers"):
        prs = [s for s in prs if s["number"] in f["numbers"]]
    if f.get("title_contains"):
        prs = [s for s in prs if f["title_contains"].lower() in s["title"].lower()]
    if f.get("base"):
        prs = [s for s in prs if s["base"].lower() == f["base"].lower()]
    if f.get("draft") is not None:
        prs = [s for s in prs if s["draft"] == f["draft"]]
    return prs, unknown


def conflict(s):
    return {"CONFLICTING": True, "MERGEABLE": False}.get(s["mergeable"])  # None: not known yet


def all_of(values):
    return False if False in values else None if None in values else True


def any_of(values):
    return True if True in values else None if None in values else False


def ready(s):
    """Same rule as the Monday summary's "Ready to merge"."""
    clean = None if conflict(s) is None else not conflict(s)
    return all_of([not s["draft"], not s["unresolved"], s["decision"] in ("APPROVED", None),
                   s["checks"] in ("SUCCESS", None), clean])


def same(value, wanted):
    return None if value is None else value == wanted


def within(value, low, high):
    if value is None:
        return None
    return (low is None or value >= low) and (high is None or value <= high)


def matches(s, f):
    """True, False, or None when GitHub has not said yet."""
    tests = []
    if f.get("conflict") is not None:
        tests.append(same(conflict(s), f["conflict"]))
    if f.get("ready_to_merge") is not None:
        tests.append(same(ready(s), f["ready_to_merge"]))
    if f.get("unresolved_threads") is not None:
        tests.append(bool(s["unresolved"]) == f["unresolved_threads"])
    if f.get("review"):
        tests.append(s["decision"] in [REVIEW[r] for r in f["review"]])
    if f.get("checks"):
        tests.append(any(s["checks"] in CHECKS[c] for c in f["checks"]))
    for field, key in (("behind", "behind"), ("opened_days", "opened"), ("idle_days", "idle")):
        low, high = f.get(field + "_min"), f.get(field + "_max")
        if low is not None or high is not None:
            tests.append(within(s[key], low, high))
    if not tests:
        return True
    return any_of(tests) if f.get("match") == "any" else all_of(tests)


def wants_behind(f):
    return f.get("show_behind") or f.get("sort") == "behind" or "behind_min" in f or "behind_max" in f


def wants_conflict(f):
    return f.get("conflict") is not None or f.get("ready_to_merge") is not None


# --- reply ------------------------------------------------------------------

def span(low, high, unit):
    if low is not None and high is not None:
        return f"{low}-{high} {unit}"
    return f"{low}+ {unit}" if low is not None else f"at most {high} {unit}"


def describe(f):
    where, conds = [], []
    if f.get("where"):
        where.append("in " + " or ".join(f["where"]))
    if f.get("numbers"):
        where.append(", ".join(f"#{n}" for n in f["numbers"]))
    if f.get("title_contains"):
        where.append(f"title has “{f['title_contains']}”")
    if f.get("base"):
        where.append(f"base {f['base']}")
    if f.get("draft") is not None:
        where.append("drafts only" if f["draft"] else "no drafts")
    if f.get("conflict") is not None:
        conds.append("has conflicts" if f["conflict"] else "no conflicts")
    if f.get("ready_to_merge") is not None:
        conds.append("ready to merge" if f["ready_to_merge"] else "not ready to merge")
    if f.get("review"):
        conds.append("review: " + " or ".join(r.replace("_", " ") for r in f["review"]))
    if f.get("checks"):
        conds.append("checks: " + " or ".join(f["checks"]))
    if f.get("unresolved_threads") is not None:
        conds.append("unresolved threads" if f["unresolved_threads"] else "no unresolved threads")
    for field, unit in (("behind", "commits behind"), ("opened_days", "days since opened"),
                        ("idle_days", "days since last update")):
        low, high = f.get(field + "_min"), f.get(field + "_max")
        if low is not None or high is not None:
            conds.append(span(low, high, unit))
    joined = (" OR " if f.get("match") == "any" else " · ").join(conds)
    return " · ".join(where + ([joined] if joined else [])) or "all open PRs"


def priority(s):
    """Position in the Monday summary: what needs the user first, drafts last."""
    if s["draft"]:
        return len(pr_watch.SECTIONS)
    return next(i for i, (_, _, _, match) in enumerate(pr_watch.SECTIONS) if match(s))


def sort_key(f):
    if f.get("sort") == "behind" or f.get("sort") is None and wants_behind(f):
        return lambda s: -1 if s["behind"] is None else -s["behind"]
    if f.get("sort") == "oldest" or f.get("sort") is None and "opened_days_min" in f:
        return lambda s: -s["opened"]
    if f.get("sort") == "idle" or f.get("sort") is None and "idle_days_min" in f:
        return lambda s: -s["idle"]
    return priority


def pr_line(s, f, behind_known):
    bits = [pr_watch.status_line(s)]
    if s["mergeable"] == "UNKNOWN":
        bits.append("conflicts not known yet")
    if s["checks"] in CHECKS["running"]:
        bits.append("checks running")
    if behind_known:
        n = s["behind"]
        bits.append(f"commits behind `{s['base']}` unknown" if n is None else
                    f"{n} behind `{s['base']}`" if n else f"up to date with `{s['base']}`")
    if "opened_days_min" in f or "opened_days_max" in f or f.get("sort") == "oldest":
        bits.append(f"opened {s['opened']}d ago")
    if "idle_days_min" in f or "idle_days_max" in f or f.get("sort") == "idle":
        bits.append(f"updated {s['idle']}d ago")
    return f"- {pr_watch.header(s)} - {', '.join(bits)}"


def run_filter(f, retry_waits=(3, 5), record=None):
    prs, total = fetch()
    if wants_conflict(f):
        # GitHub works out conflicts on demand: the first read starts it.
        for wait in retry_waits:
            if not any(s["mergeable"] == "UNKNOWN" for s in scope(prs, f)[0]):
                break
            time.sleep(wait)
            prs, total = fetch()
    inside, unknown = scope(prs, f)
    behind_known = bool(wants_behind(f))
    if behind_known:
        add_behind(inside)
    hits = [s for s in inside if matches(s, f) is True]
    unsure = [s for s in inside if matches(s, f) is None]
    if not behind_known and 0 < len(hits) + len(unsure) <= BEHIND_ALWAYS:
        add_behind(hits + unsure)
        behind_known = True

    if record is not None:
        record["prs"] = prs
    lines = [f"## {len(hits)} PR{'' if len(hits) == 1 else 's'}", f"-# Filter: {describe(f)}"]
    if unknown:
        owners = sorted({s["full"].split("/")[0] for s in prs})
        lines.append(f"⚠️ No open PR of yours is in: {', '.join(unknown)}. "
                     f"You have open PRs under: {', '.join(owners) or 'nothing'}.")
    if total > len(prs):
        lines.append(f"⚠️ You have {total} open PRs; I only read {len(prs)}, so this list may be incomplete.")
    lines += [pr_line(s, f, behind_known) for s in sorted(hits, key=sort_key(f))]
    if unsure:
        lines.append(f"### ❔ Can't tell yet ({len(unsure)})")
        lines.append("-# GitHub has not worked these out; ask again in a minute.")
        lines += [pr_line(s, f, behind_known) for s in sorted(unsure, key=sort_key(f))]
    return lines


def log_question(record):
    """Keep what Discord questions got, so nlu_bench.py can replay them through
    local models. Holds work PR titles, like state.json: owner-only (umask)."""
    try:
        with open(QUESTIONS, "a") as fh:
            fh.write(json.dumps(record) + "\n")
    except OSError as e:  # the benchmark must never cost the user an answer
        print(f"question log failed: {e}", file=sys.stderr)


def answer(question, previous=None, record=None):
    """(Discord messages, filter to remember or None). Fills record, if given,
    with what the benchmark needs."""
    started = time.monotonic()
    f = ask_claude(question, previous)
    if record is not None:
        record.update(id=datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")[:-3], question=question,
                      previous=previous, haiku=dict(f), haiku_s=round(time.monotonic() - started, 2))
    kind = f.pop("kind")
    part = f.pop("unsupported_part", "")
    if kind == "off_topic":
        return ["I only answer questions about your open GitHub PRs.\n" + CAN_DO], None
    if kind == "help":
        return [CAN_DO], None
    if kind == "unsupported":
        what = f": {pr_watch.short(part, 150)}" if part else ""
        return [f"I can't do that part{what}.\n{CAN_DO}"], None
    return pr_watch.chunk_lines(run_filter(f, record=record)), f


def main():
    os.umask(0o077)
    pr_watch.load_env()
    args = sys.argv[1:]
    if args == ["--json"]:
        try:
            req = json.load(sys.stdin)
            record = {}
            messages, f = answer(req["question"], req.get("previous"), record)
            out = {"ok": True, "messages": messages, "filter": f}
            log_question(record)
        except QueryError as e:
            out = {"ok": False, "messages": [f"❌ {e}"], "filter": None}
        print(json.dumps(out))
        return
    if len(args) not in (1, 2) or args[0] == "--filter" and len(args) != 2:
        sys.exit(__doc__)
    try:
        if args[0] == "--filter":
            messages = pr_watch.chunk_lines(run_filter(json.loads(args[1])))
        else:
            messages, _ = answer(args[0], json.loads(args[1]) if len(args) == 2 else None)
    except QueryError as e:
        sys.exit(f"error: {e}")
    print("\n----- (message break)\n".join(messages))


if __name__ == "__main__":
    main()
