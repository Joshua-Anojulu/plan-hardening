#!/usr/bin/env bash
# plan-hash.sh — THE sole definition of `body_sha256` for review provenance.
#
# Nothing else may compute this hash inline. If two implementations disagree about
# which bytes are hashed, the whole provenance scheme is theatre.
#
# Canonical body = the file's bytes AFTER the closing `---` of the YAML front matter,
# with CRLF normalised to LF, UTF-8. Front matter is excluded deliberately: provenance
# is recorded *inside* the file it describes, so including it would be circular —
# writing the hash down would change the hash.
#
# Usage:  plan-hash.sh PLAN.md            -> prints the 64-char hex digest
#         plan-hash.sh PLAN.md --verify   -> compares against final_body_sha256 in
#                                            the front matter; exit 0 match, 1 drift
set -euo pipefail

FILE="${1:?usage: plan-hash.sh <plan-file> [--verify]}"
MODE="${2:-print}"

[ -f "$FILE" ] || { echo "plan-hash: no such file: $FILE" >&2; exit 2; }

# Front matter is only there if the FIRST line is `---`, and it ends at the next one. Two things
# follow, and both were wrong here once. A plan without front matter may use `---` as a rule
# between its sections: counting rules hashed it from the second one on, so everything above
# could be changed after approval. And the CR has to go before the lines are compared, or a CRLF
# copy has no front matter at all and hashes to something else.
body() {
  sed 's/\r$//' "$FILE" | awk '
    { line[NR] = $0 }
    NR > 1 && !end && line[1] == "---" && $0 == "---" { end = NR }
    END { for (i = end + 1; i <= NR; i++) print line[i] }'
}

HASH="$(body | sha256sum | cut -c1-64)"

case "$MODE" in
  print)
    echo "$HASH"
    ;;
  --verify)
    RECORDED="$(grep -m1 -oE 'final_body_sha256: *[0-9a-f]{64}' "$FILE" \
                 | grep -oE '[0-9a-f]{64}' || true)"
    if [ -z "$RECORDED" ]; then
      echo "UNBOUND: no final_body_sha256 recorded in $FILE" >&2
      echo "  computed: $HASH" >&2
      exit 1
    fi
    if [ "$HASH" = "$RECORDED" ]; then
      echo "approved-final: body matches recorded hash ($HASH)"
      exit 0
    fi
    echo "approved-stale: body changed since approval" >&2
    echo "  recorded: $RECORDED" >&2
    echo "  computed: $HASH" >&2
    exit 1
    ;;
  *)
    echo "plan-hash: unknown mode '$MODE' (expected --verify)" >&2
    exit 2
    ;;
esac
