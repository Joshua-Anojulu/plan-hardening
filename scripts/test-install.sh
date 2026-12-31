#!/usr/bin/env bash
# The README's install block, run exactly as it is written, into a throwaway HOME.
#
# This test exists because the block was wrong for the whole life of the repository: it copied
# four skill directories from the repository root, where they have never been. cp reports the
# failure and carries on, so the two lines after it succeeded and the install looked fine until
# the first slash command was not there.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT

# take the lines out of the README rather than repeating them here, or the test drifts from the text
block=$(awk '/^## Install$/{f=1} f&&/^```bash$/{g=1;next} g&&/^```$/{exit} g&&f{print}' README.md)
[ -n "$block" ] || { echo "FAIL: no install block found in README.md"; exit 1; }

# everything but the clone, which would need the network and is not what is being tested
to_run=$(printf '%s\n' "$block" | grep -v '^git clone')
printf '%s\n' "  running, with HOME=$home:"; printf '%s\n' "$to_run" | sed 's/^/    /'

( export HOME="$home"; cd "$repo"; eval "$to_run" ) || { echo "FAIL: the install block itself failed"; exit 1; }

fail=0
for s in grill-me-codex grill-with-docs-codex codex-review codex-build; do
  if [ -f "$home/.claude/skills/$s/SKILL.md" ]; then echo "  ok        $s"
  else echo "  MISSING   $s/SKILL.md"; fail=1; fi
done
[ -f "$home/.claude/skills/REVIEWERS.md" ] || { echo "  MISSING   REVIEWERS.md"; fail=1; }
[ -x "$home/.claude/skills/scripts/plan-hash.sh" ] || { echo "  MISSING   scripts/plan-hash.sh (or not executable)"; fail=1; }

# the installed copy has to be usable, not merely present
( cd "$home/.claude/skills" && bash scripts/sync-reviewers.sh --check >/dev/null 2>&1 ) \
  || { echo "  FAIL      the installed bundles do not match"; fail=1; }

[ "$fail" = 0 ] && echo "INSTALL OK — the README's own commands install all four skills" || echo "INSTALL FAILED"
exit $fail
