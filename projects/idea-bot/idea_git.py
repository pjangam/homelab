#!/usr/bin/env python3
"""The only way the idea bot's Claude run may commit (bot.py, ALLOWED_TOOLS).

  idea_git.py save "<subject>" ["<body>" ...] -- tracker/<slug>.md [...]
      stage the files, regenerate PROJECTS.md, commit only those, push
  idea_git.py push                    push again (after a failed push)
  idea_git.py log  [tracker/<slug>.md]    last 10 commits
  idea_git.py diff [tracker/<slug>.md]    uncommitted changes in tracker/

Plain git is not on the bot's allowlist because its options reach other files:
staging, reading and writing by path. Here every path must be a regular
tracker/<slug>.md file and no option is passed through.
Test: projects/idea-bot/test_idea_git.sh
"""
import os
import re
import subprocess
import sys

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.realpath(__file__)), "../.."))
TRACKER_FILE = re.compile(r"tracker/[A-Za-z0-9][A-Za-z0-9_-]*\.md")


def die(why):
    sys.exit(f"idea_git: {why}")


def git(*args):
    return subprocess.run(["git", *args], cwd=REPO).returncode


def checked(paths):
    for p in paths:
        full = os.path.join(REPO, p)
        if not TRACKER_FILE.fullmatch(p):
            die(f"refused path {p!r}: only tracker/<slug>.md")
        if os.path.islink(full) or not os.path.isfile(full) or os.stat(full).st_nlink != 1:
            die(f"refused path {p!r}: not a regular file")
    return paths


def on_main():
    r = subprocess.run(["git", "branch", "--show-current"], cwd=REPO,
                       capture_output=True, text=True)
    if r.stdout.strip() != "main":
        die("the checkout is not on main; nothing done")


def push():
    on_main()
    if git("push", "origin", "main") == 0:
        return 0
    print("idea_git: push failed; trying once more after a rebase", file=sys.stderr)
    if git("pull", "--rebase", "origin", "main") != 0:
        die("committed, but not pushed: the rebase failed. Say so in the summary.")
    return git("push", "origin", "main")


def save(args):
    if "--" not in args:
        die('usage: save "<subject>" ["<body>" ...] -- tracker/<slug>.md [...]')
    cut = args.index("--")
    messages, files = args[:cut], checked(args[cut + 1:])
    if not messages or not files:
        die("a commit message and at least one tracker file are needed")
    on_main()
    commit = ["commit"] + [a for m in messages for a in ("-m", m)]
    # Twice: the pre-commit hook may fix the file's Open items in the working
    # tree and stop, asking for the same commit again.
    for _ in range(2):
        if git("add", "--", *files) != 0:
            die("git add failed")
        subprocess.run([sys.executable, "tools/repo-tools/tracker.py", "index", "--staged"],
                       cwd=REPO, check=True)
        if git(*commit, "--", *files, "PROJECTS.md") == 0:
            git("log", "-1", "--format=committed %h %s")
            return push()
    die("the commit was refused twice; see the hook's output above")


def main(argv):
    cmd, args = (argv[0] if argv else ""), argv[1:]
    if cmd == "save":
        return save(args)
    if cmd == "push" and not args:
        return push()
    if cmd == "log":
        return git("--no-pager", "log", "-10", "--format=%h %ad %s", "--date=short",
                   "--", *(checked(args) or ["."]))
    if cmd == "diff":
        return git("--no-pager", "diff", "--no-ext-diff", "HEAD", "--",
                   *(checked(args) or ["tracker"]))
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
