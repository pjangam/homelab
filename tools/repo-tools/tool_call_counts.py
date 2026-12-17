#!/usr/bin/env python3
"""Count Bash (command + subcommand) and MCP tool calls in the newest Claude Code transcripts.

Used to pick read-only patterns for .claude/settings.json permissions.allow
(the /fewer-permission-prompts skill). Usage: tool_call_counts.py [N_FILES=50]
"""
import collections, glob, json, os, re, shlex, sys

n = int(sys.argv[1]) if len(sys.argv) > 1 else 50
files = sorted(glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")),
               key=os.path.getmtime, reverse=True)[:n]
SKIP = {"sudo", "timeout", "nice", "env", "command", "time"}
bash, mcp = collections.Counter(), collections.Counter()

def keys(cmd):
    for seg in re.split(r"\|\||&&|\||;|\n", cmd):
        try:
            toks = shlex.split(seg, comments=True)
        except ValueError:
            toks = seg.split()
        while toks and (toks[0] in SKIP or re.match(r"^\w+=", toks[0]) or toks[0].isdigit()):
            toks = toks[1:]
        if not toks:
            continue
        head = os.path.basename(toks[0])
        sub = next((t for t in toks[1:] if not t.startswith("-")), None)
        yield f"{head} {sub}" if sub and re.match(r"^[a-z][\w-]*$", sub) else head

for f in files:
    for line in open(f, errors="replace"):
        try:
            o = json.loads(line)
        except ValueError:
            continue
        if o.get("type") != "assistant":
            continue
        for c in (o.get("message") or {}).get("content") or []:
            if not isinstance(c, dict) or c.get("type") != "tool_use":
                continue
            name = c.get("name", "")
            if name == "Bash":
                for k in set(keys((c.get("input") or {}).get("command", ""))):
                    bash[k] += 1
            elif name.startswith("mcp__"):
                mcp[name] += 1

print(f"# {len(files)} transcripts")
for k, v in bash.most_common(120):
    print(f"{v:5} bash {k}")
for k, v in mcp.most_common(40):
    print(f"{v:5} mcp  {k}")
