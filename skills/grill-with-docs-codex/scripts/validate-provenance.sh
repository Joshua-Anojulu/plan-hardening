#!/usr/bin/env bash
# validate-provenance.sh — resolves a plan's review provenance to EXACTLY ONE state.
#
# Split out from plan-hash.sh deliberately: that script has one job, hashing canonical bytes.
# Overloading it with provenance interpretation conflated two responsibilities. This script
# never computes a hash itself — it CALLS plan-hash.sh, which remains the sole definition.
#
# Validation is ARTIFACT-ONLY. It never consults reviewer-endpoints.toml or any other mutable
# user-local state, because a validator whose answer depends on a file the user can edit after
# the fact is not reproducible. Every fact needed to judge a round is recorded in the round at
# write time: grounding, qualifying, reviewer, model.
#
# The table is ORDERED and first-match-wins, which is what guarantees exactly one state for
# every possible input. `malformed` is FIRST and BLOCKS — it must never fall through to
# "confirmation required", or a contradictory block would be softer than an absent one.
#
# Usage:  validate-provenance.sh <plan-file>
#         validate-provenance.sh <plan-file> --explain    # prints the reason too
#
# Exit codes:  0 = proceed without confirmation   (approved-final only)
#              1 = confirmation required
#              2 = hard block (malformed) / usage error
set -uo pipefail

FILE="${1:?usage: validate-provenance.sh <plan-file> [--explain]}"
MODE="${2:-plain}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

[ -f "$FILE" ] || { echo "validate-provenance: no such file: $FILE" >&2; exit 2; }

PY=python3; command -v python3 >/dev/null 2>&1 || PY=python
command -v "$PY" >/dev/null 2>&1 || {
  echo "validate-provenance: no python interpreter — failing closed" >&2; exit 2; }

# Single source of truth for the body hash.
# Invoked via `bash`, not directly: a checkout that loses the executable bit (Windows clones
# with core.filemode=false, zip downloads) would otherwise fail here with a bare "Permission
# denied" and exit 2 — which reads as "blocked", not "your scripts aren't executable".
CURRENT_HASH="$(bash "$HERE/plan-hash.sh" "$FILE")" || {
  echo "validate-provenance: plan-hash.sh failed" >&2; exit 2; }

"$PY" - "$FILE" "$CURRENT_HASH" "$MODE" <<'PYEOF'
import re
import sys

try:
    import yaml
except ImportError:
    print("malformed", file=sys.stdout)
    print("validate-provenance: PyYAML not installed — failing closed, not guessing", file=sys.stderr)
    sys.exit(2)

path, current_hash, mode = sys.argv[1], sys.argv[2], sys.argv[3]
raw = open(path, encoding="utf-8", errors="replace").read().replace("\r\n", "\n")

SCHEMA_VERSION = 2
REQUIRED_ROUND_FIELDS = ("round", "reviewer", "model", "grounding", "qualifying",
                         "verdict", "body_sha256")
# These two rows of REVIEWERS.md can never license a cross-model claim, whatever a round says about
# itself: what an arbitrary endpoint calls its model is only its own word, and the degraded reviewer
# is the same model that wrote the plan.
NEVER_QUALIFYING = ("openai-compatible", "claude-degraded")

def emit(state, code, reason):
    print(state)
    if mode == "--explain":
        print(f"  reason: {reason}", file=sys.stderr)
    sys.exit(code)

# ── Extract front matter ────────────────────────────────────────────────────────
if not raw.startswith("---\n"):
    emit("none", 1, "no YAML front matter")
end = re.compile("^---$", re.M).search(raw, 4)   # a whole line, as in plan-hash.sh
if end is None:
    emit("malformed", 2, "front matter opened but never closed")
front = raw[4:end.start()]

try:
    meta = yaml.safe_load(front)
except yaml.YAMLError as e:
    emit("malformed", 2, f"front matter is not valid YAML: {e}")

if not isinstance(meta, dict) or "review_provenance" not in meta:
    emit("none", 1, "no review_provenance block")

prov = meta["review_provenance"]
if not isinstance(prov, dict):
    emit("malformed", 2, "review_provenance is not a mapping")

status = prov.get("status")
flag = prov.get("final_body_cross_model_approved", False)
final_hash = prov.get("final_body_sha256")
rounds = prov.get("rounds") or []
degraded = prov.get("degraded_rounds") or []
schema_version = prov.get("schema_version")

if not isinstance(rounds, list):
    emit("malformed", 2, "rounds is not a list")

# ── Row 1: malformed (BLOCKS) ───────────────────────────────────────────────────
if schema_version is not None and schema_version != SCHEMA_VERSION:
    emit("malformed", 2, f"unknown schema_version {schema_version!r}")

if schema_version == SCHEMA_VERSION:
    for i, r in enumerate(rounds):
        if not isinstance(r, dict):
            emit("malformed", 2, f"round {i} is not a mapping")
        missing = [f for f in REQUIRED_ROUND_FIELDS if f not in r]
        if missing:
            emit("malformed", 2, f"round {r.get('round', i)} missing {', '.join(missing)}")
        if r["grounding"] not in ("repo", "plan-only"):
            emit("malformed", 2, f"round {r['round']} has invalid grounding {r['grounding']!r}")
        if not isinstance(r["qualifying"], bool):
            emit("malformed", 2, f"round {r['round']} qualifying is not boolean")
        if r["qualifying"] and r["reviewer"] in NEVER_QUALIFYING:
            emit("malformed", 2, f"round {r['round']} calls {r['reviewer']} qualifying, which it can never be")

approved = [r for r in rounds if isinstance(r, dict) and r.get("verdict") == "APPROVED"]

def matches_current(r):
    return r.get("body_sha256") == current_hash

# The flag may only be true when a repo-grounded, qualifying APPROVED round covers the
# CURRENT body. Anything else is a contradiction, and a contradiction blocks.
#
# These checks are gated on schema v2 ON PURPOSE. Legacy rounds have no grounding/qualifying
# fields, so evaluating them under v2 rules makes EVERY pre-existing plan look contradictory
# and hard-blocks it — punishing artifacts written before the rule existed. Legacy plans fall
# through to row 2 (confirmation required) instead, which is the migration behaviour the plan
# specifies. Caught by testing this against the previous effort's PLAN.md.
qualifying_repo_approved = [
    r for r in approved
    if r.get("grounding") == "repo" and r.get("qualifying") is True and matches_current(r)
]
if schema_version == SCHEMA_VERSION:
    if flag and not qualifying_repo_approved:
        emit("malformed", 2,
             "final_body_cross_model_approved is true with no repo-grounded qualifying "
             "APPROVED round over the current body")

    # Plan-only and non-qualifying approvals must NOT carry the flag.
    if flag and any(r.get("grounding") == "plan-only" or r.get("qualifying") is False
                    for r in approved if matches_current(r)):
        emit("malformed", 2, "flag true but an approving round is plan-only or non-qualifying")

    if final_hash is not None and flag and final_hash != current_hash and qualifying_repo_approved:
        emit("malformed", 2, "final_body_sha256 disagrees with the approving round's body_sha256")

# ── Row 2: legacy-unversioned ───────────────────────────────────────────────────
if schema_version is None:
    emit("legacy-unversioned", 1,
         "provenance predates schema_version 2; not re-interpreted silently")

# ── Row 3: none ─────────────────────────────────────────────────────────────────
if not rounds and status is None:
    emit("none", 1, "no rounds and no status")

# ── Rows 4-5: declared lifecycle states ─────────────────────────────────────────
if status == "in-progress":
    emit("in-progress", 1, "review still in progress")
if status == "aborted":
    emit("aborted", 1, "review aborted")

# ── Row 6: approved-final (the ONLY state that proceeds unattended) ─────────────
if flag and final_hash == current_hash and qualifying_repo_approved:
    emit("approved-final", 0,
         f"repo-grounded qualifying APPROVED over current body by "
         f"{qualifying_repo_approved[-1].get('reviewer')}")

# ── Row 7: approved-final-plan-only ─────────────────────────────────────────────
for r in approved:
    if (r.get("grounding") == "plan-only" and r.get("qualifying") is True
            and matches_current(r) and not flag):
        emit("approved-final-plan-only", 1,
             f"plan-only APPROVED by {r.get('reviewer')}; reviewer did not read the repo")

# ── Row 8: approved-final-non-qualifying ────────────────────────────────────────
for r in approved:
    if r.get("qualifying") is False and matches_current(r) and not flag:
        emit("approved-final-non-qualifying", 1,
             f"APPROVED by non-qualifying endpoint {r.get('reviewer')}; "
             "model identity is provider-attested only")

# ── Row 8b: approved-final-unflagged ────────────────────────────────────────────
# Found by a live plan-only review 2026-07-29. A repo-grounded, qualifying APPROVED round over
# the CURRENT body, with the cross-model flag simply not recorded, previously fell all the way
# through to `reviewed-unapproved` — a state whose text says "none APPROVED" when one plainly
# was. It fails safe (confirmation required either way), but a validator that mislabels its own
# evidence is exactly the kind of quiet lie this table exists to prevent.
for r in approved:
    if (r.get("grounding") == "repo" and r.get("qualifying") is True
            and matches_current(r) and not flag):
        emit("approved-final-unflagged", 1,
             f"repo-grounded qualifying APPROVED by {r.get('reviewer')} over the current body, "
             "but final_body_cross_model_approved was never recorded — provenance incomplete")

# ── Row 9: approved-stale (any grounding) ───────────────────────────────────────
if approved and not any(matches_current(r) for r in approved):
    emit("approved-stale", 1, "body changed since the approving round")

# ── Row 10: degraded-only ───────────────────────────────────────────────────────
if rounds and (degraded and len(degraded) == len(rounds)
               or all(r.get("reviewer") == "claude-degraded" for r in rounds)):
    emit("degraded-only", 1, "only same-model rounds; not a cross-model check")

# ── Row 11: deadlocked ──────────────────────────────────────────────────────────
if status == "deadlocked":
    emit("deadlocked", 1, "round cap reached without approval")

# ── Row 12: reviewed-unapproved ─────────────────────────────────────────────────
if rounds:
    emit("reviewed-unapproved", 1, "rounds recorded, none APPROVED over the current body")

emit("none", 1, "no usable provenance")
PYEOF
