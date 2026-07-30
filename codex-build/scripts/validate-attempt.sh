#!/usr/bin/env bash
# validate-attempt.sh — reference implementation of REVIEWERS.md invariant 1.
#
# "A round only counts if it is provably a real round."  Every check here exists
# because its absence makes a failure look like a success:
#   - non-zero exit          : the run failed, but a leftover file still parses
#   - capture outside its own unique dir : a STALE file from a previous attempt is
#                                          indistinguishable from a fresh success
#   - session mismatch       : a resume can silently target the wrong session
#   - empty response         : parses to nothing, reads as "no findings"
#
# Usage: validate-attempt.sh <capture-dir> <exit-code> <expected-session> <actual-session>
# Exit:  0 valid round  (prints the verdict)
#        3 not a round  (prints reason to stderr) — does NOT consume MAX_ROUNDS
set -euo pipefail

[ "$#" -eq 4 ] || {
  echo "usage: validate-attempt.sh <capture-dir> <exit-code> <expected-session> <actual-session>" >&2
  exit 2
}
DIR="$1"
EXIT_CODE="$2"
# NOT ${3:?} — an EMPTY session id is a condition this script must REPORT as
# not-a-round, not a usage error it dies on before reaching the check.
EXPECTED_SESSION="${3-}"
ACTUAL_SESSION="${4-}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE="$DIR/verdict.txt"

if [ "$EXIT_CODE" -ne 0 ]; then
  echo "not-a-round: reviewer exited $EXIT_CODE" >&2
  [ -f "$DIR/stderr.txt" ] && { echo "  stderr tail:" >&2; tail -5 "$DIR/stderr.txt" >&2; }
  exit 3
fi

if [ ! -d "$DIR" ]; then
  echo "not-a-round: capture dir missing: $DIR" >&2; exit 3
fi

if [ ! -f "$CAPTURE" ]; then
  echo "not-a-round: no capture file produced by this attempt" >&2; exit 3
fi

if [ -z "$EXPECTED_SESSION" ] || [ -z "$ACTUAL_SESSION" ]; then
  echo "not-a-round: session id missing (expected='$EXPECTED_SESSION' actual='$ACTUAL_SESSION')" >&2
  exit 3
fi

if [ "$EXPECTED_SESSION" != "$ACTUAL_SESSION" ]; then
  echo "not-a-round: session mismatch — launched '$EXPECTED_SESSION', got '$ACTUAL_SESSION'" >&2
  echo "  a resume that silently retargets looks exactly like success. Never use 'latest'." >&2
  exit 3
fi

# Delegate the verdict rule to its single definition.
bash "$HERE/parse-verdict.sh" "$CAPTURE"
