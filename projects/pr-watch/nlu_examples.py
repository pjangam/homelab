"""Training phrases for the MiniLM entry of nlu_bench.py: our own small domain.

Never copy a question from test_pr_query.py or a real one from Discord in here
while the benchmark runs: the model would be scored on what it was taught.
"""
import random

PHRASES = {  # label: ways to say it, fitting after "show me PRs that ..." or alone
    "conflict": ["merge conflicts", "conflicting", "conflicted", "have a conflict with the base", "cannot be merged cleanly",
                 "not mergeable", "need a rebase because of conflicts", "broken merges", "conflict with main"],
    "no_conflict": ["no conflicts", "without conflicts", "merge cleanly", "mergeable", "no merge conflict", "conflict free"],
    "ready": ["ready to merge", "ready to go in", "can be merged now", "good to merge", "can I merge today",
              "mergeable and approved with green checks", "ready to land", "ready to ship"],
    "awaiting_review": ["need review", "awaiting review", "waiting for a review", "not reviewed yet", "review pending",
                        "still need an approval", "nobody has reviewed", "waiting on reviewers", "unreviewed"],
    "approved": ["approved", "have an approval", "already approved", "got approved", "reviewed and accepted"],
    "changes_requested": ["changes requested", "reviewer asked for changes", "requested changes", "rejected in review",
                          "need changes from me"],
    "failing": ["failing checks", "red CI", "broken build", "failed checks", "build failing", "tests failing", "red pipeline",
                "CI is broken"],
    "passing": ["passing checks", "green CI", "checks passed", "green build", "all tests passing"],
    "running": ["checks running", "CI in progress", "build still running", "pending checks"],
    "unresolved": ["unresolved threads", "open review threads", "unresolved comments", "comments I have not resolved",
                   "open comments", "unanswered review comments"],
    "draft": ["drafts", "draft PRs", "still in draft", "work in progress", "only draft ones"],
    "no_draft": ["not drafts", "excluding drafts", "without drafts", "skip drafts", "non draft"],
    "behind": ["behind the base", "commits behind", "behind stage", "outdated branch", "lagging behind main",
               "how far behind", "number of commits behind", "branch is out of date", "fallen behind"],
    "up_to_date": ["up to date with the base", "not behind", "current with stage", "branch is up to date", "zero commits behind"],
    "stale": ["stale", "no activity", "not touched lately", "forgotten", "gone quiet", "inactive", "idle"],
}
ALONE = {  # whole questions
    "attention": ["what should I fix", "what needs me", "anything I need to act on", "what is blocked on me", "what do I have to do",
                  "which PRs need work from me", "what needs fixing", "where should I look first", "my todo on PRs"],
    "action": ["merge it", "merge #12", "rebase my branch", "close the old ones", "comment on PR 5", "approve this pr",
               "update the branch for me", "rerun the checks", "request a review from someone", "fix the conflicts for me"],
    "others_prs": ["what do I have to review", "PRs where I am a reviewer", "review requests for me", "PRs assigned to me for review",
                   "other people's PRs", "open PRs by my teammate", "who is reviewing my PR", "which PRs did the team open"],
    "closed": ["what got merged yesterday", "merged PRs this month", "closed PRs", "what have I merged", "which PRs did I close",
               "show merged ones", "how many did I merge"],
    "judgement": ["which PR is most dangerous", "which one is the most important", "the biggest PR", "how many lines changed",
                  "what does this PR do", "summarise my PR", "which is hardest to review", "is the code any good", "largest diff"],
    "off_topic": ["what is the weather", "turn on the bedroom light", "play some music", "how hot is the server", "tell me a joke",
                  "is the backup done", "what time is it", "order a resistor", "restart the server", "what's for dinner",
                  "is plex running", "good morning", "thanks", "disk space left"],
    "help": ["help", "what can I ask", "how do I use this", "what questions do you support", "what are my options", "commands"],
    "all": ["list my PRs", "my open pull requests", "show everything open", "how many PRs do I have", "status of my PRs",
            "PRs", "what is open", "everything I have open in web", "open PRs under acme"],
}
FRAMES = ["{}", "PRs {}", "show me PRs {}", "which PRs are {}", "list my prs with {}", "which ones have {}", "any {}?",
          "{} under acme", "my acme PRs {}", "{} in the web repo", "pull requests that are {}", "do I have any {}"]
NUMBERS = {"behind": ["{} commits behind", "more than {} behind", "over {} commits behind base", "at least {} behind"],
           "stale": ["no update for {} days", "nothing new in {} days", "idle for {} weeks"]}
LABELS = [*PHRASES, *(k for k in ALONE if k != "all")]
CLASH = [{"conflict", "no_conflict"}, {"conflict", "ready"}, {"draft", "no_draft"}, {"behind", "up_to_date"},
         {"failing", "passing"}, {"no_conflict", "ready"}]


def examples(pairs=350, seed=7):
    """[(text, set of labels)], the same every run."""
    rng = random.Random(seed)
    out = []
    for label, phrases in PHRASES.items():
        for p in phrases:
            out += [(f.format(p), {label}) for f in ["{}", *rng.sample(FRAMES[1:], 4)]]
    for label, frames in NUMBERS.items():
        out += [(f.format(n), {label}) for f in frames for n in (3, 10, 50, 200)]
    for label, texts in ALONE.items():
        out += [(t, set() if label == "all" else {label}) for t in texts for _ in range(2)]
    names = list(PHRASES)
    while pairs:
        a, b = rng.sample(names, 2)
        if {a, b} in CLASH:
            continue
        text = f"{rng.choice(PHRASES[a])} {rng.choice(['and', 'or', 'but', 'and also', ','])} {rng.choice(PHRASES[b])}"
        out.append((rng.choice(FRAMES).format(text), {a, b}))
        pairs -= 1
    return out
