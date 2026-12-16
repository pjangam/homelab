#!/usr/bin/env python3
"""Tests for pr_query.py.

    test_pr_query.py          # offline: filtering and replies, fake PRs
    test_pr_query.py --live   # also asks the real Haiku the phrasings below
"""
import json
import os
import subprocess
import sys
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pr_query as q


def pr(number, full="HotelPlanner/web", **kw):
    s = {"full": full, "repo": full.split("/")[-1], "number": number, "title": f"PR {number}",
         "url": f"https://github.com/{full}/pull/{number}", "draft": False, "mergeable": "MERGEABLE",
         "decision": "APPROVED", "checks": "SUCCESS", "unresolved": 0, "base": "main", "head": "abc",
         "behind": None, "opened": 3, "idle": 1}
    return {**s, **kw}


def run(prs, f, total=None, lag=0):
    with mock.patch.object(q, "fetch", return_value=(prs, total or len(prs))), \
            mock.patch.object(q.pr_watch, "base_lag", side_effect=lambda r, b, h: lag):
        return "\n".join(q.run_filter(f, retry_waits=()))


class Filtering(unittest.TestCase):
    def test_unknown_conflict_is_neither_hit_nor_dropped(self):
        out = run([pr(1, mergeable="CONFLICTING"), pr(2), pr(3, mergeable="UNKNOWN")], {"conflict": True})
        self.assertIn("## 1 PR\n", out)
        self.assertIn("Can't tell yet (1)", out)
        self.assertIn("web#3", out.split("Can't tell")[1])
        self.assertNotIn("web#2", out)

    def test_unknown_is_retried(self):
        reads = [([pr(1, mergeable="UNKNOWN")], 1), ([pr(1, mergeable="CONFLICTING")], 1)]
        with mock.patch.object(q, "fetch", side_effect=reads), \
                mock.patch.object(q.pr_watch, "base_lag", return_value=0):
            out = "\n".join(q.run_filter({"conflict": True}, retry_waits=(0, 0)))
        self.assertIn("## 1 PR\n", out)
        self.assertNotIn("Can't tell", out)

    def test_unknown_conflict_irrelevant_when_another_test_fails(self):
        s = pr(1, mergeable="UNKNOWN", decision="REVIEW_REQUIRED")
        self.assertIs(q.matches(s, {"ready_to_merge": True}), False)
        self.assertIs(q.matches(s, {"conflict": True, "review": ["approved"]}), False)
        self.assertIsNone(q.matches(s, {"conflict": True, "review": ["awaiting_review"]}))

    def test_any(self):
        f = {"match": "any", "conflict": True, "checks": ["failing"]}
        self.assertIs(q.matches(pr(1, checks="FAILURE", mergeable="UNKNOWN"), f), True)
        self.assertIs(q.matches(pr(1), f), False)

    def test_ready(self):
        f = {"ready_to_merge": True}
        self.assertTrue(q.matches(pr(1), f))
        self.assertTrue(q.matches(pr(1, decision=None, checks=None), f))
        for bad in ({"draft": True}, {"unresolved": 1}, {"checks": "PENDING"},
                    {"mergeable": "CONFLICTING"}, {"decision": "CHANGES_REQUESTED"}):
            self.assertIs(q.matches(pr(1, **bad), f), False, bad)

    def test_behind(self):
        self.assertIn("## 1 PR\n", run([pr(1)], {"behind_min": 21}, lag=21))
        self.assertIn("## 0 PRs", run([pr(1)], {"behind_min": 21}, lag=20))
        self.assertIn("Can't tell yet (1)", run([pr(1)], {"behind_min": 21}, lag=None))

    def test_where(self):
        prs = [pr(1), pr(2, "me/web-tools"), pr(3, "me/web")]
        self.assertEqual([s["number"] for s in q.scope(prs, {"where": ["hotel planner"]})[0]], [1])
        self.assertEqual([s["number"] for s in q.scope(prs, {"where": ["web"]})[0]], [1, 3])
        self.assertEqual([s["number"] for s in q.scope(prs, {"where": ["tools"]})[0]], [2])
        self.assertIn("No open PR of yours is in: nope", run(prs, {"where": ["nope"]}))

    def test_truncated_search_is_said(self):
        self.assertIn("may be incomplete", run([pr(1)], {}, total=140))


class Errors(unittest.TestCase):
    def test_github_failure_is_an_error_not_zero(self):
        bad = subprocess.CompletedProcess([], 1, "", "HTTP 401: Bad credentials")
        with mock.patch.object(q.subprocess, "run", return_value=bad), self.assertRaises(q.QueryError) as e:
            q.run_filter({})
        self.assertIn("401", str(e.exception))

    def test_unsupported_runs_no_search(self):
        with mock.patch.object(q, "ask_claude", return_value={"kind": "unsupported", "unsupported_part": "risk"}), \
                mock.patch.object(q, "fetch") as fetch:
            messages, f = q.answer("riskiest PR?")
        fetch.assert_not_called()
        self.assertIn("risk", messages[0])
        self.assertIsNone(f)

    def test_claude_gets_no_secrets(self):
        with mock.patch.dict(os.environ, {"DISCORD_TOKEN": "x", "GH_TOKEN": "x", "NTFY_HEALTH_TOKEN": "x"}):
            self.assertFalse([k for k in q.claude_env() if k.startswith(("DISCORD", "GH_", "NTFY"))])


HP = {"where": ["HotelPlanner"], "conflict": True}
PHRASINGS = [  # question, previous filter, expected filter
    ("list my PR with conflicts under HotelPlanner", None, {"kind": "query", **HP}),
    ("what's ready to merge?", None, {"kind": "query", "ready_to_merge": True}),
    ("which PRs are mergeable", None, {"kind": "query", "conflict": False}),
    ("PRs that need review", None, {"kind": "query", "review": ["awaiting_review"]}),
    ("failing CI in playground", None, {"kind": "query", "where": ["playground"], "checks": ["failing"]}),
    ("more than 20 commits behind", None, {"kind": "query", "behind_min": 21}),
    ("how many commits behind are my HotelPlanner PRs?", None,
     {"kind": "query", "where": ["HotelPlanner"], "show_behind": True}),
    ("conflicts or red checks", None, {"kind": "query", "match": "any", "conflict": True, "checks": ["failing"]}),
    ("has conflicts and still needs review", None,
     {"kind": "query", "conflict": True, "review": ["awaiting_review"]}),
    ("all my open prs", None, {"kind": "query"}),
    ("only drafts", None, {"kind": "query", "draft": True}),
    ("waiting on review for over a week", None,
     {"kind": "query", "review": ["awaiting_review"], "opened_days_min": 7}),
    ("prs with unresolved comments, no drafts", None,
     {"kind": "query", "unresolved_threads": True, "draft": False}),
    ("what needs my attention", None,
     {"kind": "query", "match": "any", "conflict": True, "review": ["changes_requested"],
      "checks": ["failing"], "unresolved_threads": True}),
    ("which of those need review?", HP, {"kind": "query", **HP, "review": ["awaiting_review"]}),
    ("show approved PRs in all repos", HP, {"kind": "query", "review": ["approved"]}),
    ("which PR is the riskiest?", None, {"kind": "unsupported"}),
    ("merge the approved ones", None, {"kind": "unsupported"}),
    ("PRs waiting for my review", None, {"kind": "unsupported"}),
    ("what did I merge last week", None, {"kind": "unsupported"}),
    # phone-style ones, added for nlu_bench.py (2026-12-16)
    ("any conflicts?", None, {"kind": "query", "conflict": True}),
    ("whats red right now", None, {"kind": "query", "checks": ["failing"]}),
    ("approved but not merged yet", None, {"kind": "query", "review": ["approved"]}),
    ("green checks and approved", None, {"kind": "query", "checks": ["passing"], "review": ["approved"]}),
    ("reservations-itinerary PRs with failing checks", None,
     {"kind": "query", "where": ["reservations-itinerary"], "checks": ["failing"]}),
    ("PRs at least 100 commits behind in HotelPlanner", None,
     {"kind": "query", "where": ["HotelPlanner"], "behind_min": 100}),
    ("not updated in 10 days", None, {"kind": "query", "idle_days_min": 10}),
    ("everything without drafts", None, {"kind": "query", "draft": False}),
    ("ready to merge into stage", None, {"kind": "query", "ready_to_merge": True, "base": "stage"}),
    ("who asked me to change something", None, {"kind": "unsupported"}),  # who = the reviewer
    ("only the ones without conflicts", {"where": ["HotelPlanner"]},
     {"kind": "query", "where": ["HotelPlanner"], "conflict": False}),
    ("and how many of them are failing?", {"review": ["awaiting_review"]},
     {"kind": "query", "review": ["awaiting_review"], "checks": ["failing"]}),
    ("rebase the ones that are behind", None, {"kind": "unsupported"}),
    ("which has the biggest diff", None, {"kind": "unsupported"}),
    ("turn off the living room light", None, {"kind": "off_topic"}),
    ("is home assistant up?", None, {"kind": "off_topic"}),
    ("what can you do", None, {"kind": "help"}),
]


def live():
    def ask(case):
        try:
            got = q.ask_claude(case[0], case[1])
        except q.QueryError as e:
            return {"error": str(e)}
        if got["kind"] != "query":
            got = {"kind": got["kind"]}
        if got.get("match") == "all":  # the default, spelled out
            del got["match"]
        return got
    bad = 0
    with ThreadPoolExecutor(4) as pool:
        for (text, _, want), got in zip(PHRASINGS, pool.map(ask, PHRASINGS)):
            ok = got == want
            bad += not ok
            print(("ok   " if ok else "DIFF ") + text + ("" if ok else f"\n     want {json.dumps(want)}\n     got  {json.dumps(got)}"))
    print(f"{len(PHRASINGS) - bad}/{len(PHRASINGS)} phrasings as expected")
    return bad


if __name__ == "__main__":
    is_live = "--live" in sys.argv
    result = unittest.main(argv=sys.argv[:1], exit=False).result
    sys.exit(not result.wasSuccessful() or (live() if is_live else 0) > 0)
