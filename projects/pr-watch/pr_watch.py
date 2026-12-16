#!/usr/bin/env python3
"""Hourly watcher for the user's own GitHub PRs; posts what changed to Discord.

Reads every open PR authored by the gh-logged-in user (`gh api graphql`, the
login xero already has), compares with the last run's snapshot, and posts one
Discord message (webhook) listing what happened since: new reviews (approved,
changes requested, commented), new comments, checks turning red or green,
merge conflicts, merged, closed. Nothing new -> nothing posted.

    pr_watch.py             # hourly job (job-pr-watch)
    pr_watch.py --dry-run   # print the message instead of posting; state still saved
    pr_watch.py --summary   # post every open PR's status, grouped by reason
                            # (job-pr-watch-summary, Mondays 09:00, or by hand)
    pr_watch.py --watch     # post the status of the PRs listed in WATCH_PRS as
                            # its own message (job-pr-watch-list, daily 08:30)

Config: ~/.config/pr-watch/env, never in git: DISCORD_WEBHOOK_URL=... and
GH_TOKEN=... (a token only this job uses; without it, xero's gh login).
--watch also reads WATCH_PRS=owner/repo#123,owner/repo#456 (in order) and an
optional WATCH_LABEL=... for the message heading.
State:  ~/.local/state/pr-watch/state.json  (snapshot per PR).
Posts only when something changed since the last run (user, 2026-11-30); the
first run just records the baseline silently.
"""
import fcntl
import json
import os
import subprocess
import sys
import urllib.request
from datetime import datetime, timedelta, timezone

ENV_FILE = os.path.expanduser("~/.config/pr-watch/env")
STATE_FILE = os.path.expanduser("~/.local/state/pr-watch/state.json")
DISCORD_LIMIT = 1900  # Discord's hard limit is 2000 characters per message

PR_FIELDS = """
  ... on PullRequest {
    id number title url state merged isDraft mergeable reviewDecision
    repository { nameWithOwner }
    reviews(last: 30) { nodes { id author { login } state submittedAt url bodyText } }
    comments(last: 30) { nodes { id author { login } createdAt url bodyText } }
    reviewThreads(last: 50) { nodes { isResolved comments(last: 20) { nodes { id author { login } createdAt url bodyText } } } }
    commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
  }"""

QUERY = """
query($q: String!) {
  viewer { login }
  search(query: $q, type: ISSUE, first: 50) { nodes { %s } }
}""" % PR_FIELDS


PR_QUERY = """
query($owner: String!, $name: String!, $n: Int!) {
  viewer { login }
  repository(owner: $owner, name: $name) { pullRequest(number: $n) { baseRefName headRefName %s } }
}""" % PR_FIELDS


def gh_pr(repo, number):
    """One PR by owner/repo and number (the PR need not be yours)."""
    owner, name = repo.split("/", 1)
    out = subprocess.run(["gh", "api", "graphql", "-f", f"query={PR_QUERY}", "-f", f"owner={owner}",
                          "-f", f"name={name}", "-F", f"n={number}"],
                         capture_output=True, text=True, check=True).stdout
    data = json.loads(out)["data"]
    return data["viewer"]["login"], data["repository"]["pullRequest"]


def base_lag(repo, base, head):
    """Commits on the base branch that the PR branch does not have yet; None if
    GitHub cannot compare (head branch deleted, no access, too slow)."""
    try:
        p = subprocess.run(["gh", "api", f"repos/{repo}/compare/{head}...{base}", "--jq", ".ahead_by"],
                           capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        return None
    return int(p.stdout) if p.returncode == 0 and p.stdout.strip().isdigit() else None


def gh_search(q):
    # GH_TOKEN from ~/.config/pr-watch/env (a token only this job uses) wins
    # over the gh login; gh reads it from the environment.
    out = subprocess.run(["gh", "api", "graphql", "-f", f"query={QUERY}", "-f", f"q={q}"],
                         capture_output=True, text=True, check=True).stdout
    data = json.loads(out)["data"]
    return data["viewer"]["login"], [n for n in data["search"]["nodes"] if n]


def snapshot(pr, me):
    """The parts of a PR we diff on, keyed so a new item is a new id."""
    comments = {}
    for c in pr["comments"]["nodes"]:
        comments[c["id"]] = c
    unresolved = 0
    for t in pr["reviewThreads"]["nodes"]:
        if not t["isResolved"]:
            unresolved += 1
        for c in t["comments"]["nodes"]:
            comments[c["id"]] = c
    rollup = (pr["commits"]["nodes"] or [{}])[0].get("commit", {}).get("statusCheckRollup") or {}
    return {
        "repo": pr["repository"]["nameWithOwner"].split("/")[-1],
        "number": pr["number"],
        "title": pr["title"],
        "url": pr["url"],
        "state": "MERGED" if pr["merged"] else pr["state"],
        "draft": pr["isDraft"],
        "mergeable": pr["mergeable"],
        "decision": pr["reviewDecision"],
        "checks": rollup.get("state"),
        "unresolved": unresolved,
        # Only other people's reviews and comments are news.
        "reviews": {r["id"]: {"who": (r["author"] or {}).get("login", "ghost"), "state": r["state"],
                              "url": r["url"], "text": r["bodyText"]}
                    for r in pr["reviews"]["nodes"] if (r["author"] or {}).get("login") != me},
        "comments": {cid: {"who": (c["author"] or {}).get("login", "ghost"), "url": c["url"],
                           "text": c["bodyText"]}
                     for cid, c in comments.items() if (c["author"] or {}).get("login") != me},
    }


def short(text, n=120):
    text = " ".join((text or "").split())
    return text if len(text) <= n else text[: n - 1] + "…"


def diff(old, new):
    """Events for one PR, as display lines (without the PR header)."""
    ev = []
    if new["state"] != old["state"]:
        ev.append({"MERGED": "🟣 merged", "CLOSED": "⚫ closed without merging",
                   "OPEN": "🟢 reopened"}.get(new["state"], new["state"].lower()))
    for rid, r in new["reviews"].items():
        if rid in old["reviews"]:
            continue
        if r["state"] == "APPROVED":
            ev.append(f"✅ approved by {r['who']}")
        elif r["state"] == "CHANGES_REQUESTED":
            ev.append(f"🔴 changes requested by {r['who']}: {short(r['text'])}" if r["text"].strip()
                      else f"🔴 changes requested by {r['who']}")
        elif r["state"] == "DISMISSED":
            ev.append(f"review by {r['who']} dismissed")
        elif r["text"].strip():  # COMMENTED with a body; bare ones carry inline comments, listed below
            ev.append(f"💬 {r['who']} reviewed: {short(r['text'])}")
    new_comments = [c for cid, c in new["comments"].items() if cid not in old["comments"]]
    for c in new_comments[:3]:
        ev.append(f"💬 {c['who']}: {short(c['text'])} <{c['url']}>")
    if len(new_comments) > 3:
        ev.append(f"💬 … and {len(new_comments) - 3} more comments")
    if new["checks"] != old["checks"] and new["state"] == "OPEN":
        if new["checks"] in ("FAILURE", "ERROR"):
            ev.append("❌ checks failing")
        elif new["checks"] == "SUCCESS" and old["checks"] in ("FAILURE", "ERROR"):
            ev.append("✔️ checks green again")
    # Only MERGEABLE -> CONFLICTING is news: GitHub says UNKNOWN while it
    # recomputes, and carry_forward() keeps the last known value over it.
    if new["mergeable"] == "CONFLICTING" and old["mergeable"] == "MERGEABLE" and new["state"] == "OPEN":
        ev.append("⚠️ merge conflict")
    return ev


def carry_forward(old, new):
    """GitHub returns mergeable UNKNOWN and checks None while recomputing;
    keep the last known value so a recompute is not reported as a change."""
    if new["mergeable"] == "UNKNOWN" and old:
        new["mergeable"] = old["mergeable"]
    if new["checks"] is None and old:
        new["checks"] = old["checks"]
    return new


def status_line(s):
    bits = []
    if s["draft"]:
        bits.append("draft")
    bits.append({"APPROVED": "approved", "CHANGES_REQUESTED": "changes requested",
                 "REVIEW_REQUIRED": "awaiting review"}.get(s["decision"], "no review needed"))
    if s["checks"] in ("FAILURE", "ERROR"):
        bits.append("checks failing")
    if s["mergeable"] == "CONFLICTING":
        bits.append("conflict")
    if s["unresolved"]:
        bits.append(f"{s['unresolved']} unresolved")
    return ", ".join(bits)


def header(s):
    return f"**{s['repo']}#{s['number']}** [{short(s['title'], 70)}](<{s['url']}>)"


# --summary sections, in priority order: each PR is counted once, in the first
# section it matches (its status line still shows everything else). Grouped
# per reason with counts up front (user, 2026-12-01).
SECTIONS = [
    ("Needs you", "🔴", "Changes requested", lambda s: s["decision"] == "CHANGES_REQUESTED"),
    ("Needs you", "💬", "Unresolved threads", lambda s: s["unresolved"] > 0),
    ("Needs you", "⚠️", "Merge conflict", lambda s: s["mergeable"] == "CONFLICTING"),
    ("Needs you", "❌", "Checks failing", lambda s: s["checks"] in ("FAILURE", "ERROR")),
    ("Needs you", "🚀", "Ready to merge", lambda s: s["decision"] in ("APPROVED", None)
                                                   and s["checks"] in ("SUCCESS", None)),
    ("Waiting on others", "👀", "Awaiting review", lambda s: True),
]


def summary(prs):
    drafts = [s for s in prs if s["draft"]]
    buckets = {title: [] for _, _, title, _ in SECTIONS}
    for s in prs:
        if s["draft"]:
            continue
        for _, _, title, match in SECTIONS:
            if match(s):
                buckets[title].append(s)
                break

    # Count table first, monospaced so the numbers line up.
    rows, group = [], None
    for g, _, title, _ in SECTIONS:
        if g != group:
            group = g
            n = sum(len(buckets[t]) for gg, _, t, _ in SECTIONS if gg == g)
            rows.append(f"{g:<22}{n:>3}")
        rows.append(f"  {title:<20}{len(buckets[title]):>3}")
    rows.append(f"{'Drafts':<22}{len(drafts):>3}")
    lines = [f"# 📋 {len(prs)} open PRs", "```\n" + "\n".join(rows) + "\n```"]

    group = None
    for g, icon, title, _ in SECTIONS:
        if not buckets[title]:
            continue
        heading = f"### {icon} {title} ({len(buckets[title])})"
        if g != group:  # one line, so a message break never separates the two
            group = g
            heading = f"## {g}\n" + heading
        lines.append(heading)
        lines += [f"- {header(s)} - {status_line(s)}" for s in buckets[title]]
    if drafts:
        lines.append(f"## 📝 Drafts ({len(drafts)})")
        lines += [f"- {header(s)} - {status_line(s)}" for s in drafts]
    return lines


def watch_list(spec, label):
    """--watch: a status post for a fixed list of PRs, in the listed order,
    with how far each base branch has moved ahead of the PR (a PR that falls
    far behind usually ends in a conflict; user, 2026-12-07)."""
    entries = [e.strip() for e in spec.split(",") if e.strip()]
    lines = [f"## 🔭 {label} ({len(entries)} PRs)"]
    for entry in entries:
        repo, _, number = entry.partition("#")
        try:
            me, pr = gh_pr(repo, int(number))
        except (subprocess.CalledProcessError, ValueError, KeyError, TypeError):
            lines.append(f"- **{entry}** - could not be read")
            continue
        if not pr:
            lines.append(f"- **{entry}** - not found")
            continue
        s = snapshot(pr, me)
        if s["state"] != "OPEN":
            lines.append(f"- {header(s)} - {'🟣 merged' if s['state'] == 'MERGED' else '⚫ closed'}")
            continue
        lag = base_lag(repo, pr["baseRefName"], pr["headRefName"])
        base = f"base `{pr['baseRefName']}`" + (f", {lag} behind" if lag else ", up to date" if lag == 0 else "")
        lines.append(f"- {header(s)} - {status_line(s)}; {base}")
    return lines


def load_env():
    if os.path.exists(ENV_FILE):
        for line in open(ENV_FILE):
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.strip().split("=", 1)
                os.environ.setdefault(k, v.strip().strip('"').strip("'"))


def chunk_lines(lines):
    """Pack lines into Discord-sized messages, splitting only before a heading
    (a line starting with #) so a section never starts mid-list in the next
    message. A section too long for one message repeats its heading."""
    blocks = []
    for line in lines:
        line = line[:DISCORD_LIMIT]
        if line.startswith("#") or not blocks:
            blocks.append([line])
        else:
            blocks[-1].append(line)
    chunks, cur = [], ""
    for block in blocks:
        text = "\n".join(block) + "\n"
        if cur and len(cur) + len(text) > DISCORD_LIMIT:
            chunks.append(cur)
            cur = ""
        if len(text) <= DISCORD_LIMIT:
            cur += text
            continue
        head = block[0] if block[0].startswith("#") else ""
        for line in block:
            if len(cur) + len(line) + 1 > DISCORD_LIMIT:
                chunks.append(cur)
                cur = (head + " (cont.)\n") if head else ""
            cur += line + "\n"
    if cur:
        chunks.append(cur)
    return chunks


def post(lines, dry_run):
    chunks = chunk_lines(lines)
    for chunk in chunks:
        if dry_run:
            print(chunk + "----- (message break)")
            continue
        req = urllib.request.Request(
            os.environ["DISCORD_WEBHOOK_URL"],
            data=json.dumps({"content": chunk, "allowed_mentions": {"parse": []}}).encode(),
            headers={"Content-Type": "application/json", "User-Agent": "homelab-pr-watch"})
        urllib.request.urlopen(req, timeout=20).read()


def main():
    # State holds work PR titles and comment snippets: owner-only files
    # (each run writes a fresh file, so a one-off chmod does not last).
    os.umask(0o077)
    dry_run = "--dry-run" in sys.argv
    # The Monday summary and the hourly run both start at 09:00: take turns,
    # so their Discord messages never interleave.
    os.makedirs(os.path.dirname(STATE_FILE), exist_ok=True)
    lock = open(STATE_FILE + ".lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    load_env()
    if not dry_run and not os.environ.get("DISCORD_WEBHOOK_URL"):
        sys.exit(f"DISCORD_WEBHOOK_URL missing in {ENV_FILE}")

    if "--watch" in sys.argv:
        # A status post for a fixed list; reads no state and saves none.
        if not os.environ.get("WATCH_PRS"):
            sys.exit(f"WATCH_PRS missing in {ENV_FILE}")
        post(watch_list(os.environ["WATCH_PRS"], os.environ.get("WATCH_LABEL", "Watch list")), dry_run)
        return

    me, open_prs = gh_search("is:pr author:@me is:open archived:false")
    current = {pr["id"]: snapshot(pr, me) for pr in open_prs}

    state = {}
    if os.path.exists(STATE_FILE):
        state = json.load(open(STATE_FILE))
    first_run = not state

    # PRs seen open last time but not now: fetch recently closed ones to say merged/closed.
    gone = [pid for pid in state if pid not in current]
    if gone:
        since = (datetime.now(timezone.utc) - timedelta(days=3)).strftime("%Y-%m-%d")
        _, closed = gh_search(f"is:pr author:@me is:closed updated:>={since}")
        for pr in closed:
            if pr["id"] in gone:
                current[pr["id"]] = snapshot(pr, me)

    lines = []
    if "--summary" in sys.argv:
        lines = summary([s for s in current.values() if s["state"] == "OPEN"])
    elif first_run:
        pass  # baseline only: posts happen only when a PR changes from this point
    else:
        for pid, new in current.items():
            old = state.get(pid)
            carry_forward(old, new)
            if old is None:
                continue  # newly opened by you: nothing to report yet
            ev = diff(old, new)
            if ev:
                lines.append(header(new) + (f" - {status_line(new)}" if new["state"] == "OPEN" else ""))
                lines += [f"  {e}" for e in ev]
    if lines:
        post(lines, dry_run)
        print(f"posted {len(lines)} lines" if not dry_run else "")
    else:
        print("no changes")

    if "--summary" in sys.argv:
        return  # a status report, not a diff: leave the state for the hourly run
    # Keep only open PRs for next time (merged/closed are reported once).
    os.makedirs(os.path.dirname(STATE_FILE), exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    json.dump({k: v for k, v in current.items() if v["state"] == "OPEN"}, open(tmp, "w"))
    os.replace(tmp, STATE_FILE)


if __name__ == "__main__":
    main()
