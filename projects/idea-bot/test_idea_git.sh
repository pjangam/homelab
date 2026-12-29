#!/usr/bin/env bash
# Offline test of idea_git.py in a throwaway clone with its own bare remote.
# The push hook (gitleaks over the full history) is left out to stay quick.
set -uo pipefail
SRC=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git clone -q --bare "$SRC" "$T/remote.git" && git clone -q -b main "$T/remote.git" "$T/repo" || exit 1
cp "$SRC/projects/idea-bot/idea_git.py" "$T/repo/projects/idea-bot/"
cd "$T/repo" || exit 1
mkdir "$T/hooks"; cp .githooks/pre-commit "$T/hooks/"; git config core.hooksPath "$T/hooks"
for k in user.name user.email; do git config $k "$(git -C "$SRC" config $k)"; done
G=projects/idea-bot/idea_git.py; bad=0
ok()     { if "${@:2}" >"$T/out" 2>&1; then echo "ok   $1"; else echo "FAIL $1"; tail -5 "$T/out"; bad=1; fi; }
refuse() { if "${@:2}" >"$T/out" 2>&1; then echo "FAIL $1 (was allowed)"; bad=1; else echo "ok   $1"; fi; }
echo "SECRET=canary" > .env; F=tracker/idea-bot.md; H=$(git rev-parse HEAD)
ln -s ../.env tracker/link.md; ln .env tracker/hard.md
refuse "secret file"        $G save m -- .env
refuse "secret beside file" $G save m -- $F .env
refuse "path climbing out"  $G save m -- tracker/../.env
refuse "symlink"            $G save m -- tracker/link.md
refuse "hard link"          $G save m -- tracker/hard.md
refuse "option as path"     $G save m -- --output=x
refuse "diff option"        $G diff --no-index
refuse "log option"         $G log "--output=$T/w"
refuse "other command"      $G reset
rm tracker/link.md tracker/hard.md
ok "nothing committed or staged so far" test "$(git rev-parse HEAD)$(git diff --cached --name-only)" = "$H"
echo "- test line" >> $F; echo x >> Readme.md; git add Readme.md
ok "save a tracker file"    $G save "Test subject" "Body, --amend is only text" -- $F
ok "only tracker + index in it" test -z "$(git diff --name-only "$H" HEAD | grep -vxE "$F|PROJECTS.md")"
ok "pushed"                 test "$(git rev-parse HEAD)" = "$(git -C "$T/remote.git" rev-parse main)"
ok "log and diff"           sh -c "$G log $F && $G diff"
exit $bad
