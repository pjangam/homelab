#!/usr/bin/env python3
"""Offline tests for nlu_bench.py: turning labels into filters, and scoring.
Standard library only; the models themselves are scored by `nlu_bench.sh phrasings`."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nlu_bench as b
import nlu_examples
from test_pr_query import PHRASINGS, pr


class Compose(unittest.TestCase):
    def check(self, question, labels, want, previous=None, known=("hotelplanner",)):
        self.assertEqual(b.plain(b.compose(question, set(labels), previous, known)), {"kind": "query", **want})

    def test_numbers(self):
        self.check("more than 20 commits behind", ["behind"], {"behind_min": 21})
        self.check("at least 20 behind", ["behind"], {"behind_min": 20})
        self.check("less than 5 behind", ["behind"], {"behind_max": 4})
        self.check("which are behind", ["behind"], {"behind_min": 1})
        self.check("how many commits behind", ["behind"], {})
        self.check("awaiting review for over a week", ["awaiting_review"],
                   {"review": ["awaiting_review"], "opened_days_min": 7})

    def test_names_or_and_follow_up(self):
        self.check("conflicts in HotelPlanner", ["conflict"], {"conflict": True, "where": ["hotelplanner"]})
        self.check("conflicts or red", ["conflict", "failing"], {"match": "any", "conflict": True, "checks": ["failing"]})
        self.check("which of those are approved", ["approved"], {"draft": True, "review": ["approved"]}, {"draft": True})

    def test_refusals(self):
        self.assertEqual(b.compose("merge it", {"action", "approved"}), {"kind": "unsupported"})
        self.assertEqual(b.compose("weather", {"off_topic"}), {"kind": "off_topic"})


class Scoring(unittest.TestCase):
    def test_verdicts(self):
        prs = [pr(1, mergeable="CONFLICTING", checks="FAILURE"), pr(2)]
        q = {"kind": "query"}
        self.assertEqual(b.verdict({**q, "conflict": True}, {**q, "conflict": True, "match": "all"}, prs), "exact")
        self.assertEqual(b.verdict({**q, "conflict": True}, {**q, "checks": ["failing"]}, prs), "same list")
        self.assertEqual(b.verdict({**q, "conflict": True}, q, prs), "missed")
        # two different filters that both find nothing prove nothing
        self.assertEqual(b.verdict({**q, "draft": True}, {**q, "unresolved_threads": True}, prs), "missed")
        self.assertEqual(b.verdict({"kind": "off_topic"}, {"kind": "unsupported"}, prs), "missed")

    def test_no_test_question_is_taught(self):
        def key(text):
            return text.lower().strip(" ?")
        taught = {key(t) for t, _ in nlu_examples.examples()}
        self.assertFalse([q for q, _, _ in PHRASINGS if key(q) in taught])


if __name__ == "__main__":
    unittest.main()
