#!/usr/bin/env bash
# The README's install block, run exactly as it is written, into a throwaway HOME.
#
# This test exists because the block was wrong for five months: on 30 July 2026 the four skills moved
# from the repository root into skills/, and it went on copying them from the root. cp reports the
# failure and carries on, so the two lines after it succeeded and the install looked fine until the
# first slash command was not there.
#
# So here a line that fails ends the run, and the clone line is run too. git is told to fetch an
# address that starts like this repository's from a throwaway repository on this machine, with the
# files as they are right now. A longer one finds nothing there. Any other goes to the network.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
home="$work/home"; source="$work/source"; block="$work/block.sh"
mkdir -p "$home" "$source" "$work/here"

# take the lines out of the README rather than repeating them here, or the test drifts from the text
awk '/^## /{in_it=($0=="## Install")} in_it && /^```bash$/{on=1; next} on && /^```$/{exit} on' README.md > "$block"
[ -s "$block" ] || { echo "FAIL: no \`\`\`bash block under '## Install' in README.md"; exit 1; }
grep -q '^git clone ' "$block" || { echo "FAIL: the block never says how to get the files"; exit 1; }

while IFS= read -r -d '' file; do
  [ -e "$file" ] || continue   # deleted, and not committed yet
  mkdir -p "$source/$(dirname "$file")"; cp -p "$file" "$source/$file"
done < <(git ls-files -z)
git -C "$source" init -q
git -C "$source" add -A
git -C "$source" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -qm "the files as they are"

address=https://github.com/Joshua-Anojulu/plan-hardening
source=$(git -C "$source" rev-parse --show-toplevel)   # on Windows, the path as git itself writes it
git config --file "$work/gitconfig" "url.$source.insteadOf" "$address"
git config --file "$work/gitconfig" protocol.file.allow always

echo "  running, with HOME=$home:"; sed 's/^/    /' "$block"
( cd "$work/here"
  HOME="$home" GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_TERMINAL_PROMPT=0 bash -eu "$block" ) \
  || { echo "INSTALL FAILED: a line of the block failed"; exit 1; }

fail=0
skills="$home/.claude/skills"
for s in grill-me-codex grill-with-docs-codex codex-review codex-build; do
  if grep -qx "name: $s" "$skills/$s/SKILL.md" 2>/dev/null; then echo "  ok        $s"
  else echo "  MISSING   $s/SKILL.md, or it does not start with its name"; fail=1; fi
done
cmp -s "$repo/REVIEWERS.md" "$skills/REVIEWERS.md" || { echo "  MISSING   REVIEWERS.md"; fail=1; }
[ -x "$skills/scripts/plan-hash.sh" ] || { echo "  MISSING   scripts/plan-hash.sh (or not executable)"; fail=1; }

# the installed copy has to be usable, not merely present
( cd "$skills" && bash scripts/sync-reviewers.sh --check >/dev/null 2>&1 ) \
  || { echo "  FAIL      the installed bundles do not match"; fail=1; }

if [ "$fail" = 0 ]; then echo "INSTALL OK: the README's own commands install all four skills"
else echo "INSTALL FAILED"; fi
exit "$fail"
