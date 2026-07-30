#!/usr/bin/env bash
# validate-attempt-plainapi.sh — invariant 1 for STATELESS plan-only rounds.
#
# validate-attempt.sh cannot be reused as-is: it requires expected/actual session IDs, and a
# plain API call has no server-side session to echo back. Dropping that check entirely would
# lose the property it protects (this capture belongs to THIS attempt), so it is replaced —
# not removed — by locally generated correlation:
#
#   session id      ->  request_id the RUNNER generated and wrote into request-meta.json
#   resume identity ->  endpoint + model + fingerprint snapshot, which must match what was
#                       launched, so a mid-review reroute cannot pass as the same reviewer
#
# The rest of invariant 1 is unchanged and for the same reasons: non-zero exit, a capture that
# might be stale, an empty response, and the verdict rule all fail the round.
#
# Usage: validate-attempt-plainapi.sh <capture-dir> <exit-code> <expected-fingerprint>
# Exit:  0 valid round (prints the verdict) | 3 not a round | 2 usage
set -euo pipefail

[ "$#" -eq 3 ] || {
  echo "usage: validate-attempt-plainapi.sh <capture-dir> <exit-code> <expected-fingerprint>" >&2
  exit 2
}
DIR="$1"
EXIT_CODE="$2"
EXPECTED_FP="${3-}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE="$DIR/verdict.txt"
META="$DIR/request-meta.json"

if [ "$EXIT_CODE" -ne 0 ]; then
  echo "not-a-round: runner exited $EXIT_CODE" >&2
  [ -f "$DIR/stderr.txt" ] && { echo "  stderr tail:" >&2; tail -5 "$DIR/stderr.txt" >&2; }
  exit 3
fi
[ -d "$DIR" ]     || { echo "not-a-round: capture dir missing: $DIR" >&2; exit 3; }
[ -f "$CAPTURE" ] || { echo "not-a-round: no capture file produced by this attempt" >&2; exit 3; }
[ -f "$META" ]    || { echo "not-a-round: no request-meta.json — cannot correlate" >&2; exit 3; }

# An empty fingerprint is a condition to REPORT, not to die on.
if [ -z "$EXPECTED_FP" ]; then
  echo "not-a-round: no expected fingerprint supplied" >&2; exit 3
fi

ACTUAL_FP="$(grep -oE '"fingerprint": *"[0-9a-f]+"' "$META" | grep -oE '[0-9a-f]{16,}' | head -1 || true)"
if [ -z "$ACTUAL_FP" ]; then
  echo "not-a-round: request-meta.json has no fingerprint" >&2; exit 3
fi
if [ "$EXPECTED_FP" != "$ACTUAL_FP" ]; then
  echo "not-a-round: fingerprint mismatch — launched '$EXPECTED_FP', got '$ACTUAL_FP'" >&2
  echo "  origin, model or routing changed mid-review; that is a reviewer switch, not a round." >&2
  exit 3
fi

REQUEST_ID="$(grep -oE '"request_id": *"[0-9a-f]+"' "$META" | grep -oE '[0-9a-f]+' | head -1 || true)"
if [ -z "$REQUEST_ID" ]; then
  echo "not-a-round: request-meta.json has no request_id" >&2; exit 3
fi

# A verdict with no review attached is not a round. Observed 2026-07-29: a local model, told to
# stop immediately after the verdict line, returned EXACTLY "VERDICT: APPROVED" — 17 bytes, zero
# findings — and every existing check passed it. "Non-empty" is not the same as "reviewed", and a
# bare rubber stamp is worse than no reviewer because it manufactures provenance out of nothing.
MIN_SUBSTANCE="${MIN_SUBSTANCE:-200}"
# `|| true` is load-bearing: in the exact case this check exists to catch — a file containing
# nothing BUT the verdict line — grep -v matches nothing and exits 1, which under `set -e`
# killed the script before it could report why. Rejected silently with the wrong code.
SUBSTANCE="$( { grep -viE '^[[:space:]]*VERDICT:[[:space:]]*(APPROVED|REVISE)[[:space:]]*$'                   "$CAPTURE" || true; } | tr -d '[:space:]' | wc -c )"
if [ "$SUBSTANCE" -lt "$MIN_SUBSTANCE" ]; then
  echo "not-a-round: verdict present but only $SUBSTANCE chars of review (min $MIN_SUBSTANCE)" >&2
  echo "  a bare verdict is a rubber stamp, not a review — the reviewer produced no findings." >&2
  exit 3
fi

# Delegate the verdict rule to its single definition.
bash "$HERE/parse-verdict.sh" "$CAPTURE"
