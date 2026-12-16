#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12,<3.13"
# dependencies = ["gliner2[local]==2.2.0", "torch", "transformers", "scikit-learn", "spacy>=3.8,<3.9"]
# [[tool.uv.index]]
# name = "torch-cpu"
# url = "https://download.pytorch.org/whl/cpu"
# explicit = true
# [tool.uv.sources]
# torch = { index = "torch-cpu" }
# ///
"""Could a small local model replace Haiku in pr_query.py? A shadow benchmark.

Haiku answers in Discord. pr_query.py logs each question; this replays the new
ones through four local entries and compares the filters. Nothing here can
reach the user, and it runs once a day so no model stays in memory.

    nlu_bench.py run        # score questions not scored yet (job-pr-nlu-bench)
    nlu_bench.py report     # the score so far, and every miss
    nlu_bench.py phrasings  # the fixed test questions of test_pr_query.py
    nlu_bench.py correct <id> '<filter json>'   # Haiku was wrong on this one

Entries: rules (keywords, the floor), minilm (all-MiniLM-L6-v2 + a classifier
trained on nlu_examples.py), spacy (a blank English text classifier trained on
the same phrases, no pretrained model), gliner (GLiNER2.5-small, untrained). Each only
names the labels in a question; compose() turns labels into a filter for all of
them, with the numbers, names, "or" and follow-ups handled by plain code.
VERSION must change when an entry changes: scores are kept per version.
"""
import json
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nlu_examples
import pr_query

VERSION = "v1"
STATE = os.path.expanduser("~/.local/state/pr-watch")
RESULTS = os.path.join(STATE, "nlu_results.jsonl")
CORRECTIONS = os.path.join(STATE, "nlu_corrections.json")
MINILM = ("sentence-transformers/all-MiniLM-L6-v2", "1110a243fdf4706b3f48f1d95db1a4f5529b4d41")
GLINER = ("fastino/gliner2.5-small-v1", "b5d42bf7dc7d01c40304ae4ed43c2f13c325a75b")

# --- labels -> filter, shared by every entry --------------------------------

FIELDS = {  # label: filter fields
    "conflict": {"conflict": True}, "no_conflict": {"conflict": False}, "ready": {"ready_to_merge": True},
    "awaiting_review": {"review": ["awaiting_review"]}, "approved": {"review": ["approved"]},
    "changes_requested": {"review": ["changes_requested"]}, "failing": {"checks": ["failing"]},
    "passing": {"checks": ["passing"]}, "running": {"checks": ["running"]},
    "unresolved": {"unresolved_threads": True}, "draft": {"draft": True}, "no_draft": {"draft": False},
    "up_to_date": {"behind_max": 0},
}
ATTENTION = {"match": "any", "conflict": True, "review": ["changes_requested"], "checks": ["failing"],
             "unresolved_threads": True}
UNSUPPORTED = {"action", "others_prs", "closed", "judgement"}
UNITS = {"day": 1, "week": 7, "month": 30}
NOT_NAMES = {"a", "an", "the", "my", "all", "review", "progress", "draft", "drafts", "conflict", "conflicts", "over",
             "more", "me", "today", "days", "weeks", "github", "main", "stage", "base", "last", "this", "every", "which"}


def numbers(text, labels):
    f = {}
    m = re.search(r"(more than|over|at least|less than|under|fewer than|>)?\s*(\d+)\+?\s*(?:commits?\s*)?behind", text)
    if m:
        n, word = int(m[2]), m[1] or "at least"
        if word in ("more than", "over", ">"):
            f["behind_min"] = n + 1
        elif word == "at least":
            f["behind_min"] = n
        else:
            f["behind_max"] = n - 1
    elif "behind" in labels and not re.search(r"\bhow (many|far|much)\b|number of", text):
        f["behind_min"] = 1
    m = re.search(r"(\d+|\ban?|\bone|\btwo|\bthree)\s+(day|week|month)s?", text)
    if m:
        count = {"a": 1, "an": 1, "one": 1, "two": 2, "three": 3}.get(m[1]) or int(m[1])
        idle = "stale" in labels or re.search(r"updat|touch|activity|idle|quiet", text)
        f["idle_days_min" if idle else "opened_days_min"] = count * UNITS[m[2]]
    elif re.search(r"opened (this|in the last) week", text):
        f["opened_days_max"] = 7
    elif "stale" in labels:
        f["idle_days_min"] = 14
    return f


def names(question, known):
    """Owners and repos: ones the user has PRs in, else the word after "in"."""
    words = re.findall(r"[\w./-]+", question)
    hits = [w for w in words if w.lower() in known]
    if not hits:
        hits = [w for w in re.findall(r"\b(?:in|under|from)\s+(?:the\s+|my\s+)?([\w./-]+)", question)
                if w.lower() not in NOT_NAMES and not w.isdigit()]
    return hits


def compose(question, labels, previous=None, known=()):
    text = question.lower()
    if "help" in labels:
        return {"kind": "help"}
    if labels & UNSUPPORTED:
        return {"kind": "unsupported"}
    if labels == {"off_topic"}:
        return {"kind": "off_topic"}
    f = {}
    if "attention" in labels:
        f = dict(ATTENTION)
    else:
        for label in sorted(labels & FIELDS.keys()):
            for field, value in FIELDS[label].items():
                f[field] = f[field] + value if isinstance(value, list) and field in f else value
        f.update(numbers(text, labels))
        if re.search(r"\bor\b", text) and len(f.keys() - {"draft"}) > 1:
            f["match"] = "any"
    where = names(question, known)
    if where:
        f["where"] = where
    m = re.search(r"\b(?:into|against|targeting|base)\s+([\w./-]+)", text)
    if m and m[1] not in ("the", "my", "branch"):
        f["base"] = m[1]
    found = [int(n) for n in re.findall(r"#(\d+)", text)]
    if found:
        f["numbers"] = found
    if previous and re.search(r"\b(those|these|them|ones)\b|^(and|only|also|just)\b", text):
        f = {**previous, **f}
    return {"kind": "query", **f}


# --- entries: question -> labels --------------------------------------------

class Rules:
    name = "rules"
    PATTERNS = {
        "no_conflict": r"(no|without|free of) (merge )?conflict|(?<!not )mergeable|merge[sd]? cleanly",
        "conflict": r"conflict", "ready": r"ready|can (i|be) merged?",
        "changes_requested": r"changes? requested|requested changes|asked (me )?(for|to) change",
        "awaiting_review": r"need(s|ing)? (a )?review|(await|wait|pending).*review|unreviewed|not reviewed",
        "approved": r"approved", "failing": r"fail|\bred\b|broken", "passing": r"pass(ing|ed)|green",
        "running": r"(checks?|ci|build).*(running|progress|pending)",
        "unresolved": r"unresolved|open (comments|threads)", "no_draft": r"(no|not|without|exclud\w+|skip) drafts?",
        "draft": r"draft", "up_to_date": r"up.to.date|not behind", "behind": r"behind|outdated",
        "stale": r"stale|idle|inactive|no activity|not (updated|touched)",
        "attention": r"attention|should i (fix|do)|needs? me", "help": r"^help|what can (you|i)|how do i use",
        "action": r"^(please )?(merge|rebase|close|approve|comment|update|rerun|fix)\b",
        "others_prs": r"(my|for me to) review|to review|reviewer|assigned", "closed": r"(i|got|were) merged?|closed|merged prs",
        "judgement": r"risk|biggest|largest|important|summar|diff",
    }
    ABOUT_PRS = r"\bprs?\b|pull request|open|list|status|all|everything|which|#\d"
    BEATS = [("no_conflict", "conflict"), ("no_draft", "draft"), ("up_to_date", "behind"), ("ready", "closed"),
             ("ready", "no_conflict"), ("others_prs", "awaiting_review")]

    def labels(self, question):
        text = question.lower()
        found = {k for k, p in self.PATTERNS.items() if re.search(p, text)}
        for winner, loser in self.BEATS:
            if winner in found:
                found.discard(loser)
        return found or (set() if re.search(self.ABOUT_PRS, text) else {"off_topic"})


class MiniLM:
    name = "minilm"
    THRESHOLD = 0.5

    def __init__(self):
        import torch
        from sklearn.linear_model import LogisticRegression
        from transformers import AutoModel, AutoTokenizer
        self.torch = torch
        self.tokenizer = AutoTokenizer.from_pretrained(MINILM[0], revision=MINILM[1])
        self.model = AutoModel.from_pretrained(MINILM[0], revision=MINILM[1], use_safetensors=True).eval()
        data = nlu_examples.examples()
        x = self.embed([t for t, _ in data])
        self.heads = {label: LogisticRegression(C=20, class_weight="balanced", max_iter=1000)
                      .fit(x, [label in wanted for _, wanted in data]) for label in nlu_examples.LABELS}

    def embed(self, texts):
        out = []
        with self.torch.no_grad():
            for i in range(0, len(texts), 32):
                batch = self.tokenizer(texts[i:i + 32], padding=True, truncation=True, return_tensors="pt")
                hidden = self.model(**batch).last_hidden_state
                mask = batch["attention_mask"].unsqueeze(-1)
                mean = (hidden * mask).sum(1) / mask.sum(1)
                out.append(self.torch.nn.functional.normalize(mean, dim=1))
        return self.torch.cat(out).numpy()

    def labels(self, question):
        x = self.embed([question])
        return {label for label, head in self.heads.items() if head.predict_proba(x)[0][1] >= self.THRESHOLD}


class Spacy:
    name = "spacy"
    THRESHOLD = 0.5

    def __init__(self):
        import random
        import spacy
        from spacy.training import Example
        from spacy.util import fix_random_seed, minibatch
        fix_random_seed(7)
        self.nlp = spacy.blank("en")
        self.nlp.add_pipe("textcat_multilabel")
        data = [Example.from_dict(self.nlp.make_doc(text.lower()),
                                  {"cats": {label: float(label in wanted) for label in nlu_examples.LABELS}})
                for text, wanted in nlu_examples.examples()]
        self.nlp.initialize(lambda: data)
        rng = random.Random(7)
        for _ in range(15):
            rng.shuffle(data)
            for batch in minibatch(data, 16):
                self.nlp.update(batch)

    def labels(self, question):
        return {k for k, v in self.nlp(question.lower()).cats.items() if v >= self.THRESHOLD}


class Gliner:
    name = "gliner"
    THRESHOLD = 0.5
    MEANING = {
        "conflict": "has merge conflicts", "no_conflict": "has no merge conflicts, is mergeable",
        "ready": "ready to merge", "awaiting_review": "needs or awaits a review", "approved": "was approved by a reviewer",
        "changes_requested": "a reviewer requested changes", "failing": "failing checks, red CI or broken build",
        "passing": "passing checks or green CI", "running": "checks are still running",
        "unresolved": "has unresolved comments or review threads", "draft": "only draft pull requests",
        "no_draft": "excludes draft pull requests", "behind": "commits behind the base branch, outdated",
        "up_to_date": "up to date with the base branch", "stale": "not updated for a long time",
        "attention": "asks what needs my attention or fixing", "help": "asks what this bot can do",
        "action": "orders to merge, rebase, close or comment", "others_prs": "pull requests I must review for other people",
        "closed": "already merged or closed pull requests", "judgement": "asks about risk, size, importance or a summary",
        "off_topic": "not about pull requests at all"}

    def __init__(self):
        from gliner2 import AutoExtractor
        self.model = AutoExtractor.from_pretrained(GLINER[0], revision=GLINER[1], map_location="cpu")

    def labels(self, question):
        out = self.model.classify_text(question, {"topics": {
            "labels": self.MEANING, "multi_label": True, "cls_threshold": self.THRESHOLD}})
        return {x if isinstance(x, str) else x["label"] for x in out.get("topics") or []} & self.MEANING.keys()


ENTRIES = [Rules, MiniLM, Spacy, Gliner]

# --- scoring ----------------------------------------------------------------

def plain(f):
    """A filter without what does not change the list: order, display, defaults."""
    out = {}
    for k, v in f.items():
        if k in ("unsupported_part", "sort", "show_behind") or v in (None, [], "") or (k, v) == ("match", "all"):
            continue
        out[k] = sorted(pr_query.norm(x) if k == "where" else x for x in v) if isinstance(v, list) else v
    if out.get("kind") != "query":
        return {"kind": out.get("kind")}
    return out


def listed(f, prs):
    inside, _ = pr_query.scope(prs, f)
    return [(s["url"], pr_query.matches(s, f)) for s in inside if pr_query.matches(s, f) is not False]


def verdict(got, want, prs):
    """exact: same filter. same list: other filter, same non-empty answer."""
    if plain(got) == plain(want):
        return "exact"
    if prs and got.get("kind") == want.get("kind") == "query":
        a, b = listed(got, prs), listed(want, prs)
        if a and a == b:
            return "same list"
    return "missed"


def read_jsonl(path):
    if not os.path.exists(path):
        return []
    with open(path) as fh:
        return [json.loads(line) for line in fh if line.strip()]


def corrections():
    return json.load(open(CORRECTIONS)) if os.path.exists(CORRECTIONS) else {}


def known_names(prs):
    return {part.lower() for s in prs for part in (s["full"], *s["full"].split("/"))}


def ask(entry, question, previous, prs):
    started = time.monotonic()
    try:
        f = compose(question, entry.labels(question), previous, known_names(prs))
    except Exception as e:  # one bad question must not stop the rest
        f = {"kind": "error", "error": f"{type(e).__name__}: {e}"}
    return f, round(time.monotonic() - started, 3)


def run():
    questions = read_jsonl(pr_query.QUESTIONS)
    done = {(r["id"], r["entry"]) for r in read_jsonl(RESULTS) if r["version"] == VERSION}
    # Names come from the latest PR list seen: a question that Haiku refused has none.
    for make in ENTRIES:
        todo = [q for q in questions if (q["id"], make.name) not in done]
        if not todo:
            continue
        entry = make()
        entry.labels("my open PRs")  # the first call is slow; keep it out of the timings
        prs = next((q["prs"] for q in questions if q.get("prs")), [])
        with open(RESULTS, "a") as fh:
            for q in todo:
                prs = q.get("prs") or prs
                f, seconds = ask(entry, q["question"], q.get("previous"), prs)
                fh.write(json.dumps({"id": q["id"], "entry": make.name, "version": VERSION,
                                     "filter": f, "seconds": seconds}) + "\n")
        print(f"{make.name}: scored {len(todo)} question(s)")
        del entry
    if not questions:
        print("no questions logged yet")


def table(rows):
    print(f"{'':<8}{'worked':>12}{'exact':>8}{'same list':>11}{'missed':>8}{'p95 s':>8}{'max s':>8}")
    for name, verdicts, seconds in rows:
        n, good = len(verdicts), sum(v != "missed" for v in verdicts)
        s = sorted(seconds)
        p95 = s[min(len(s) - 1, int(len(s) * 0.95))] if s else 0
        print(f"{name:<8}{f'{good}/{n} {100 * good // max(n, 1)}%':>12}{verdicts.count('exact'):>8}"
              f"{verdicts.count('same list'):>11}{verdicts.count('missed'):>8}{p95:>8.2f}{s[-1] if s else 0:>8.2f}")


def report():
    questions = {q["id"]: q for q in read_jsonl(pr_query.QUESTIONS)}
    fixed = corrections()
    truth = {i: fixed.get(i, q["haiku"]) for i, q in questions.items()}
    rows = [("haiku", [verdict(q["haiku"], truth[i], q.get("prs")) for i, q in questions.items()],
             [q["haiku_s"] for q in questions.values()])]
    misses = {}
    results = [r for r in read_jsonl(RESULTS) if r["version"] == VERSION and r["id"] in questions]
    for make in ENTRIES:
        mine = [r for r in results if r["entry"] == make.name]
        verdicts = [verdict(r["filter"], truth[r["id"]], questions[r["id"]].get("prs")) for r in mine]
        rows.append((make.name, verdicts, [r["seconds"] for r in mine]))
        for r, v in zip(mine, verdicts):
            if v == "missed":
                misses.setdefault(r["id"], []).append((make.name, r["filter"]))
    print(f"{len(questions)} real questions since {min(questions)[:8] if questions else '-'}, {len(fixed)} corrected. "
          f"Haiku counts as right unless corrected.\n")
    table(rows)
    for i, entries in sorted(misses.items()):
        print(f"\n{i}  {questions[i]['question']!r}\n   {'right':<7} {json.dumps(plain(truth[i]))}")
        for name, f in entries:
            print(f"   {name:<7} {json.dumps(plain(f))}")


def phrasings():
    from test_pr_query import PHRASINGS
    known = [{"full": "HotelPlanner/reservations-itinerary"}]
    rows = []
    for make in ENTRIES:
        entry, verdicts, seconds = make(), [], []
        entry.labels("my open PRs")
        for question, previous, want in PHRASINGS:
            f, took = ask(entry, question, previous, known)
            verdicts.append(verdict(f, want, None))
            seconds.append(took)
            if verdicts[-1] == "missed":
                print(f"{make.name:<7} {question!r}\n        want {json.dumps(plain(want))}\n        got  {json.dumps(f)}")
        rows.append((make.name, verdicts, seconds))
    print()
    table(rows)


def main():
    os.umask(0o077)
    os.makedirs(STATE, exist_ok=True)
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "correct" and len(sys.argv) == 4:
        if sys.argv[2] not in {q["id"] for q in read_jsonl(pr_query.QUESTIONS)}:
            sys.exit(f"no question with id {sys.argv[2]}")
        right = {"kind": "query", **json.loads(sys.argv[3])}
        json.dump({**corrections(), sys.argv[2]: right}, open(CORRECTIONS + ".tmp", "w"), indent=1)
        os.replace(CORRECTIONS + ".tmp", CORRECTIONS)
    elif command in ("run", "report", "phrasings"):
        {"run": run, "report": report, "phrasings": phrasings}[command]()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
