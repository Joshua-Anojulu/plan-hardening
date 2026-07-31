#!/usr/bin/env bash
# package-repo.sh — assemble the publishable subset into a clean git repo directory.
#
# WHY A DERIVED REPO. The live install at ~/.claude/skills holds ~40 unrelated skills, symlinks
# into ~/.agents/skills, .omc runtime state and a .backup-* directory. `git init` there is one
# mistake away from committing unrelated or private material to a public repo, and that error is
# permanent once pushed. So the install stays canonical and the repo is assembled from it.
#
# The obvious risk of a derived copy is silent drift, which `--check` exists to catch: it diffs
# every packaged file against its source and fails on any difference. Same approach
# sync-reviewers.sh already uses for the four skill bundles.
#
# EXCLUDED ON PURPOSE: reviewer-endpoints.toml (real endpoint config — the .example goes instead).
#
# Usage:  package-repo.sh [target-dir]           assemble / refresh
#         package-repo.sh [target-dir] --check   exit non-zero if the repo differs from source
# Exit:   0 ok | 1 drift | 2 blocked
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-$HOME/OneDrive/Documents/plan-hardening}"
MODE="${2:-package}"
[ "$TARGET" = "--check" ] && { TARGET="$HOME/OneDrive/Documents/plan-hardening"; MODE="--check"; }

SKILLS=(codex-review grill-me-codex grill-with-docs-codex codex-build)
SCRIPTS=(plan-hash.sh parse-verdict.sh validate-attempt.sh validate-attempt-plainapi.sh
         validate-provenance.sh plain-api-runner.sh sync-reviewers.sh test-matrix.sh
         acceptance-readonly.sh acceptance-plainapi.sh package-repo.sh)
DOCS=(PLAN-roster.md PLAN-REVIEW-LOG-roster.md PLAN.md PLAN-REVIEW-LOG.md)

[ -d "$ROOT/packaging" ] || { echo "package-repo: no packaging/ sources at $ROOT" >&2; exit 2; }

drift=0
copy() { # $1=src $2=dest
  if [ "$MODE" = "--check" ]; then
    if [ ! -f "$2" ]; then echo "MISSING   ${2#$TARGET/}" >&2; drift=$((drift+1))
    elif ! cmp -s "$1" "$2"; then echo "DRIFT     ${2#$TARGET/}" >&2; drift=$((drift+1)); fi
  else
    mkdir -p "$(dirname "$2")"; cp "$1" "$2"
  fi
}

[ "$MODE" = "--check" ] || mkdir -p "$TARGET"

# Repo-only files, canonical in packaging/
copy "$ROOT/packaging/README.md"                      "$TARGET/README.md"
copy "$ROOT/packaging/LICENSE"                        "$TARGET/LICENSE"
copy "$ROOT/packaging/THIRD-PARTY-NOTICES.md"         "$TARGET/THIRD-PARTY-NOTICES.md"
copy "$ROOT/packaging/gitignore"                      "$TARGET/.gitignore"
copy "$ROOT/packaging/gitattributes"                   "$TARGET/.gitattributes"
copy "$ROOT/packaging/reviewer-endpoints.example.toml" "$TARGET/reviewer-endpoints.example.toml"
copy "$ROOT/packaging/workflows/drift-check.yml"      "$TARGET/.github/workflows/drift-check.yml"

# The adapter table and the helper scripts
copy "$ROOT/REVIEWERS.md" "$TARGET/REVIEWERS.md"
for s in "${SCRIPTS[@]}"; do copy "$ROOT/scripts/$s" "$TARGET/scripts/$s"; done

# The four skills, each with its synced bundle. Published under skills/<name>/ to MIRROR
# upstream chaseai-yt/grill-me-codex, so a PR against it reads as additive rather than as a
# reorganisation. The live install stays flat because Claude Code loads <skills>/<name>/SKILL.md.
for sk in "${SKILLS[@]}"; do
  # Copy EVERY top-level file in the skill dir, not a hand-maintained list. The fixed list
  # silently dropped grill-with-docs' ADR-FORMAT.md and CONTEXT-FORMAT.md — files its own
  # SKILL.md links to — so the published skill shipped with broken references while the local
  # install was fine. A whitelist that must be remembered is a whitelist that will be forgotten.
  for f in "$ROOT/$sk"/*; do
    [ -f "$f" ] && copy "$f" "$TARGET/skills/$sk/$(basename "$f")"
  done
  for f in "$ROOT/$sk/scripts/"*; do
    [ -f "$f" ] && copy "$f" "$TARGET/skills/$sk/scripts/$(basename "$f")"
  done
done

# The plan + full review argument. These are the evidence that the method works, so they ship
# as documentation rather than being tidied away — but SCRUBBED. The reviewer cited files by
# absolute path, so the raw logs carry ~80 occurrences of the author's home directory. That is
# permanent once public, so the transform happens HERE, on the way out: the local originals keep
# full fidelity as dev artifacts, and only sanitised copies are published.
scrub_doc() { # $1=src  -> writes sanitised content to stdout
  sed -e 's#[A-Za-z]:[\/]Users[\/][^ )"`]*[\/]\.claude[\/]skills#<skills-dir>#g'       -e 's#/[A-Za-z]:/Users/[^ )"`]*/\.claude/skills#<skills-dir>#g'       -e 's#[A-Za-z]:[\/]Users[\/][A-Za-z0-9._-]*#<home>#g'       -e 's#/[A-Za-z]:/Users/[A-Za-z0-9._-]*#<home>#g' "$1"
}
for d in "${DOCS[@]}"; do
  [ -f "$ROOT/$d" ] || continue
  if [ "$MODE" = "--check" ]; then
    if [ ! -f "$TARGET/docs/$d" ]; then echo "MISSING   docs/$d" >&2; drift=$((drift+1))
    elif ! scrub_doc "$ROOT/$d" | cmp -s - "$TARGET/docs/$d"; then
      echo "DRIFT     docs/$d" >&2; drift=$((drift+1)); fi
  else
    mkdir -p "$TARGET/docs"; scrub_doc "$ROOT/$d" > "$TARGET/docs/$d"
  fi
done

if [ "$MODE" = "--check" ]; then
  if [ "$drift" -gt 0 ]; then
    echo "package-repo: $drift file(s) differ — run scripts/package-repo.sh to refresh" >&2
    exit 1
  fi
  echo "package-repo: repo at $TARGET matches source"
  exit 0
fi

chmod +x "$TARGET/scripts/"*.sh 2>/dev/null
for sk in "${SKILLS[@]}"; do chmod +x "$TARGET/skills/$sk/scripts/"*.sh 2>/dev/null; done

# Fail loudly rather than shipping a secret-bearing file by accident.
if [ -e "$TARGET/reviewer-endpoints.toml" ]; then
  echo "package-repo: REFUSING — real reviewer-endpoints.toml is present in $TARGET" >&2
  exit 2
fi

echo "package-repo: assembled $(find "$TARGET" -type f -not -path '*/.git/*' | wc -l) files into $TARGET"
echo "  next: cd \"$TARGET\" && git init && git add -A && git commit"
