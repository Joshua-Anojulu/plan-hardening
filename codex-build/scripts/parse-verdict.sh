#!/usr/bin/env bash
# parse-verdict.sh — reference implementation of REVIEWERS.md invariant 2.
#
# The rule is subtle enough that prose alone produced a wrong implementation once
# ("last non-blank line" silently accepts a response containing BOTH verdicts).
# This script is the definition; skills follow it.
#
# Rule: normalise (CRLF->LF, trim). EXACTLY ONE line in the whole response may equal
# a verdict token, AND that line must be the last non-blank line.
#
# Exit: 0 = valid verdict (prints APPROVED or REVISE)
#       3 = protocol failure (prints reason to stderr) — NOT a round
#       2 = usage error
set -euo pipefail

FILE="${1:?usage: parse-verdict.sh <capture-file>}"
[ -f "$FILE" ] || { echo "protocol: capture file does not exist: $FILE" >&2; exit 3; }

norm() { sed 's/\r$//' "$FILE" | sed 's/[[:space:]]*$//;s/^[[:space:]]*//'; }

if [ ! -s "$FILE" ] || [ -z "$(norm | tr -d '[:space:]')" ]; then
  echo "protocol: empty response" >&2; exit 3
fi

# Count lines that are EXACTLY a verdict token (after trimming).
matches="$(norm | grep -cE '^VERDICT: (APPROVED|REVISE)$' || true)"

if [ "$matches" -eq 0 ]; then
  echo "protocol: no verdict token found" >&2; exit 3
fi
if [ "$matches" -gt 1 ]; then
  echo "protocol: $matches verdict tokens found, expected exactly 1" >&2; exit 3
fi

last_nonblank="$(norm | grep -vE '^$' | tail -1)"

if ! printf '%s\n' "$last_nonblank" | grep -qE '^VERDICT: (APPROVED|REVISE)$'; then
  echo "protocol: verdict token present but not the last non-blank line" >&2
  echo "  last non-blank line was: $last_nonblank" >&2
  exit 3
fi

printf '%s\n' "${last_nonblank#VERDICT: }"
