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

# Strip everything up to and including the SECOND `---` line. A file with no front
# matter has no second `---`, so awk emits nothing and we hash the whole file instead.
body() {
  if [ "$(grep -c '^---$' "$FILE" || true)" -ge 2 ]; then
    awk 'BEGIN{c=0} /^---$/{c++; if(c==2){f=1; next}} f' "$FILE"
  else
    cat "$FILE"
  fi | sed 's/\r$//'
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
