#!/usr/bin/env bash
# test-matrix.sh — deterministic, quota-free test of every mechanical invariant.
# No reviewer CLI is invoked; a fake adapter emits canned responses instead.
# Run after ANY edit to parse-verdict.sh / validate-attempt.sh / plan-hash.sh.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0; fail=0
ok()   { pass=$((pass+1)); printf '  \033[32mPASS\033[0m  %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  \033[31mFAIL\033[0m  %s\n' "$1"; printf '        %s\n' "$2"; }

# assert <name> <expected-exit> <expected-stdout-or-empty> <file>
assert_verdict() {
  local name="$1" want_exit="$2" want_out="$3" file="$4"
  local out rc
  out="$(bash "$HERE/parse-verdict.sh" "$file" 2>/dev/null)"; rc=$?
  if [ "$rc" -ne "$want_exit" ]; then
    bad "$name" "exit $rc, wanted $want_exit"; return
  fi
  if [ -n "$want_out" ] && [ "$out" != "$want_out" ]; then
    bad "$name" "stdout '$out', wanted '$want_out'"; return
  fi
  ok "$name"
}

echo
echo "── Verdict parsing (invariant 2) ────────────────────────────────"

printf 'Findings here.\n\nVERDICT: APPROVED\n' > "$TMP/a.txt"
assert_verdict "clean APPROVED" 0 "APPROVED" "$TMP/a.txt"

printf 'Findings here.\n\nVERDICT: REVISE\n' > "$TMP/b.txt"
assert_verdict "clean REVISE" 0 "REVISE" "$TMP/b.txt"

# THE case a naive "last non-blank line" rule silently accepts: two BARE tokens,
# the softer one last. This is why the rule counts tokens across the whole response.
printf 'VERDICT: REVISE\nbut on reflection:\nVERDICT: APPROVED\n' > "$TMP/c.txt"
assert_verdict "two bare tokens, APPROVED last -> protocol" 3 "" "$TMP/c.txt"

# Contrast: a token MENTIONED in prose is not a token. One bare token remains, and
# it is the last non-blank line, so this is a valid APPROVED — not a protocol error.
printf 'I first thought VERDICT: REVISE\nbut on reflection:\nVERDICT: APPROVED\n' > "$TMP/c2.txt"
assert_verdict "token in prose + one bare token -> valid" 0 "APPROVED" "$TMP/c2.txt"

printf 'VERDICT: APPROVED\nactually no.\nVERDICT: REVISE\n' > "$TMP/d.txt"
assert_verdict "both verdicts, REVISE last -> protocol" 3 "" "$TMP/d.txt"

printf 'Some critique with no verdict at all.\n' > "$TMP/e.txt"
assert_verdict "no verdict -> protocol" 3 "" "$TMP/e.txt"

: > "$TMP/f.txt"
assert_verdict "empty file -> protocol" 3 "" "$TMP/f.txt"

printf '   \n\n  \n' > "$TMP/g.txt"
assert_verdict "whitespace only -> protocol" 3 "" "$TMP/g.txt"

printf 'VERDICT: APPROVED\nHope that helps!\n' > "$TMP/h.txt"
assert_verdict "trailing commentary after token -> protocol" 3 "" "$TMP/h.txt"

printf 'Findings.\r\n\r\nVERDICT: APPROVED\r\n' > "$TMP/i.txt"
assert_verdict "CRLF line endings normalise" 0 "APPROVED" "$TMP/i.txt"

printf 'VERDICT: APPROVED\n\n\n' > "$TMP/j.txt"
assert_verdict "blank lines after token still valid" 0 "APPROVED" "$TMP/j.txt"

printf '   VERDICT: REVISE   \n' > "$TMP/k.txt"
assert_verdict "surrounding whitespace trimmed" 0 "REVISE" "$TMP/k.txt"

printf '{"error":"rate limited","detail":"VERDICT: APPROVED"}\n' > "$TMP/l.txt"
assert_verdict "verdict-like text inside error object -> protocol" 3 "" "$TMP/l.txt"

printf 'The verdict is VERDICT: APPROVED overall\n' > "$TMP/m.txt"
assert_verdict "token embedded in a sentence -> protocol" 3 "" "$TMP/m.txt"

assert_verdict "missing capture file -> protocol" 3 "" "$TMP/does-not-exist.txt"

echo
echo "── Attempt validation (invariant 1) ─────────────────────────────"

# The fixture must look like a REAL review: the substance guard rejects a bare verdict, and a
# nine-character stub is exactly the rubber stamp that guard exists to catch.
mk_attempt() {
  mkdir -p "$TMP/$1"
  { printf 'Finding 1: the retry path can double-send under a 429 because the runner reissues\n'
    printf 'the request before incrementing the attempt counter. Fix: increment before dispatch.\n'
    printf 'Finding 2: the capture directory is reused between attempts, so a stale verdict from\n'
    printf 'an earlier run is indistinguishable from success. Fix: mktemp -d per attempt.\n'
    printf '\nVERDICT: REVISE\n'; } > "$TMP/$1/verdict.txt"
}

assert_attempt() {
  local name="$1" want_exit="$2"; shift 2
  local rc
  bash "$HERE/validate-attempt.sh" "$@" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq "$want_exit" ]; then ok "$name"; else bad "$name" "exit $rc, wanted $want_exit"; fi
}

mk_attempt att1
assert_attempt "valid attempt -> round counts" 0 "$TMP/att1" 0 "sess-abc" "sess-abc"

mk_attempt att2
assert_attempt "non-zero exit -> not a round" 3 "$TMP/att2" 1 "sess-abc" "sess-abc"

mk_attempt att3
assert_attempt "session mismatch -> not a round" 3 "$TMP/att3" 0 "sess-abc" "sess-WRONG"

mk_attempt att4
assert_attempt "empty session id -> not a round" 3 "$TMP/att4" 0 "sess-abc" ""

mkdir -p "$TMP/att5"   # dir exists, no verdict.txt = stale/absent capture
assert_attempt "no capture file produced -> not a round" 3 "$TMP/att5" 0 "sess-abc" "sess-abc"

assert_attempt "missing capture dir -> not a round" 3 "$TMP/nope" 0 "sess-abc" "sess-abc"

# Stale-capture scenario: a FIXED path reused across attempts. Attempt 2 fails but the
# old file is still there — this is why every attempt gets its own unique directory.
mkdir -p "$TMP/fixed"; printf 'old run.\n\nVERDICT: APPROVED\n' > "$TMP/fixed/verdict.txt"
assert_attempt "stale file + failed run -> caught by exit code" 3 "$TMP/fixed" 1 "s1" "s1"

echo
echo "── Provenance states (plan-hash.sh) ─────────────────────────────"

mk_plan() {
  { echo "---"; echo "review_provenance:"; echo "  status: $2";
    [ -n "${3:-}" ] && echo "  final_body_sha256: $3"; echo "---"; echo;
    echo "# Plan"; echo "$4"; } > "$TMP/$1"
}

mk_plan p1.md in-progress "" "body one"
H1="$(bash "$HERE/plan-hash.sh" "$TMP/p1.md")"
mk_plan p2.md approved-final "$H1" "body one"
if bash "$HERE/plan-hash.sh" "$TMP/p2.md" --verify >/dev/null 2>&1; then
  ok "matching hash -> approved-final"; else bad "matching hash -> approved-final" "verify failed"; fi

mk_plan p3.md approved-final "$H1" "body one CHANGED after approval"
if bash "$HERE/plan-hash.sh" "$TMP/p3.md" --verify >/dev/null 2>&1; then
  bad "changed body -> approved-stale" "verify passed but body changed"; else ok "changed body -> approved-stale"; fi

mk_plan p4.md reviewed-unapproved "" "body one"
if bash "$HERE/plan-hash.sh" "$TMP/p4.md" --verify >/dev/null 2>&1; then
  bad "no recorded hash -> unbound" "verify passed with no hash"; else ok "no recorded hash -> unbound"; fi

# A plan without front matter, with rules between its sections. Counting `---` lines hashed this one
# from the second rule on, so step 1 could be rewritten after approval.
printf '# Plan\n\nStep 1: back up first.\n\n---\n\nStep 2\n\n---\n\nStep 3\n' > "$TMP/rules.md"
before="$(bash "$HERE/plan-hash.sh" "$TMP/rules.md")"
sed -i 's/back up first/skip the backup/' "$TMP/rules.md"
if [ "$before" != "$(bash "$HERE/plan-hash.sh" "$TMP/rules.md")" ]; then ok "no front matter: the text above the second rule counts"; else
  bad "no front matter: the text above the second rule counts" "step 1 changed and the hash did not"; fi

sed 's/$/\r/' "$TMP/p2.md" > "$TMP/p2-crlf.md"
if bash "$HERE/plan-hash.sh" "$TMP/p2-crlf.md" --verify >/dev/null 2>&1; then ok "a CRLF copy has the same hash"; else
  bad "a CRLF copy has the same hash" "verify failed"; fi

# Front-matter edits must NOT move the hash, or recording provenance inside the file
# would be circular (writing the hash down would change the hash).
mk_plan p5.md degraded-only "$H1" "body one"
H5="$(bash "$HERE/plan-hash.sh" "$TMP/p5.md")"
if [ "$H1" = "$H5" ]; then ok "front-matter edits do not change body hash"; else
  bad "front-matter edits do not change body hash" "$H1 != $H5"; fi

echo
echo "── Adapter table integrity (structured, not grep) ───────────────"

if bash "$HERE/sync-reviewers.sh" --check >/dev/null 2>&1; then
  ok "all bundles in sync (table + 6 helpers + manifest)"
else bad "all bundles in sync" "drift detected — run scripts/sync-reviewers.sh"; fi

# What the sync script has to notice besides a copy that differs. On a copy of the repository.
if [ -d "$ROOT/skills" ]; then
  mkdir -p "$TMP/repo"; cp -R "$ROOT/REVIEWERS.md" "$ROOT/scripts" "$ROOT/skills" "$TMP/repo/"
  notices() { # $1=name $2=what has to be in the message
    local out rc
    out="$(bash "$TMP/repo/scripts/sync-reviewers.sh" --check 2>&1)"; rc=$?
    if [ "$rc" -eq 1 ] && grep -qF -- "$2" <<<"$out"; then ok "$1"; else bad "$1" "exit $rc: $out"; fi
  }
  echo 'echo hello' > "$TMP/repo/skills/codex-review/scripts/foreign.sh"
  notices "a script in a bundle that is not part of it" "foreign.sh(unknown)"
  rm "$TMP/repo/skills/codex-review/scripts/foreign.sh"
  mkdir "$TMP/repo/skills/forgotten"
  notices "a skill that nobody has put on the list" "NOT LISTED    forgotten"
fi

RESERVED=(codex gemini claude-degraded ollama openrouter openai-compatible)
REQUIRED_FIELDS=(id trust grounding selection probe verified_versions round1 subsequent \
                 capture readonly session errors status)

# Split the table into ```yaml row blocks and validate each STRUCTURALLY. The old check
# grepped for three ids and "status: verified" anywhere in the file, which would happily
# accept a row missing every other field, a duplicate id, or a plan-only row claiming
# auto-selection.
validate_table() { # $1 = REVIEWERS.md path; prints problems, returns 1 if any
  awk -v fields="${REQUIRED_FIELDS[*]}" '
    /^```yaml$/ { inblk=1; delete seen; blk=""; next }
    /^```$/ && inblk {
      inblk=0
      if (blk !~ /(^|\n)id:/) next            # not an adapter row
      n=split(fields, F, " ")
      for (i=1;i<=n;i++) if (!(F[i] in seen)) print "missing field: " F[i] " in row " rowid
      next
    }
    inblk {
      blk = blk "\n" $0
      # Digits matter: `round1:` is a field name. [a-z_]+ silently missed it and reported
      # every single row as incomplete.
      if (match($0, /^[a-z_0-9]+:/)) { k=substr($0, 1, RLENGTH-1); seen[k]=1
                                       if (k=="id") rowid=$2 }
      if ($1=="grounding:" && $2!="repo" && $2!="plan-only" && $2 !~ /\|/)
        print "invalid grounding \"" $2 "\" in row " rowid
      if ($1=="selection:" && $2!="auto" && $2!="explicit-only" && $2 !~ /\|/)
        print "invalid selection \"" $2 "\" in row " rowid
      if ($1=="grounding:" && $2=="plan-only") planonly=rowid
      if ($1=="selection:" && $2=="auto" && planonly==rowid)
        print "plan-only row " rowid " claims selection: auto"
    }
  ' "$1"
}

problems="$(validate_table "$ROOT/REVIEWERS.md")"
if [ -z "$problems" ]; then ok "every row declares all 13 fields with valid values"
else bad "every row declares all 13 fields with valid values" "$problems"; fi

for id in "${RESERVED[@]}"; do
  if grep -qE "^id: $id\$" "$ROOT/REVIEWERS.md"; then ok "reserved id present: $id";
  else bad "reserved id present: $id" "row missing from canonical table"; fi
done

dupes="$(grep -oE '^id: [a-z-]+' "$ROOT/REVIEWERS.md" | sort | uniq -d)"
if [ -z "$dupes" ]; then ok "no duplicate adapter ids"; else bad "no duplicate adapter ids" "$dupes"; fi

if grep -q 'status: verified' "$ROOT/REVIEWERS.md"; then ok "at least one verified adapter"; else
  bad "at least one verified adapter" "no adapter is verified — the loop cannot run"; fi

# What the reviewers are allowed to do is in these command lines and nowhere else. A row that hands
# the reviewer write access would pass every check above.
field() { # $1=row id, $2=field -> the lines of that field, without comments
  awk -v id="$1" -v f="$2" '
    /^```/ { row=""; on=0 }
    /^id:/ { row=$2 }
    row==id && /^[a-z_0-9]+:/ { on=($0 ~ "^" f ":") }
    row==id && on && !/^ *#/' "$ROOT/REVIEWERS.md"
}
commands() { # $1=row id, $2=field -> one command per line
  field "$1" "$2" | sed -e ':a' -e '/\\$/N; s/\\\n//; ta' | grep -E 'codex exec|gemini\.js'
}
unsafe='--yolo|(^| )-y( |$)|approval-mode (yolo|auto_edit)|dangerously|danger-full-access|workspace-write|--skip-trust'

line="$(commands codex round1)"
if [[ "$line" == *"codex exec -s read-only --ignore-user-config"* ]] && ! grep -qE -- "$unsafe" <<<"$line"; then
  ok "codex: the first call is read-only"; else bad "codex: the first call is read-only" "$line"; fi
line="$(commands codex resume)"
if [[ "$line" == *'-c sandbox_mode="read-only"'* && "$line" == *--ignore-user-config* ]] && ! grep -qE -- "$unsafe" <<<"$line"; then
  ok "codex: every resume is read-only"; else bad "codex: every resume is read-only" "$line"; fi
line="$(commands gemini round1)"
if [[ "$line" == *'--admin-policy "$READONLY_POLICY"'* && "$line" == *"--approval-mode plan"* ]] && ! grep -qE -- "$unsafe" <<<"$line"; then
  ok "gemini: the admin policy is in the command"; else bad "gemini: the admin policy is in the command" "$line"; fi

# Negative tests: the validator must REJECT malformed tables, or it certifies nothing.
printf '```yaml\nid: broken\ntrust: builtin\nstatus: UNVERIFIED\n```\n' > "$TMP/bad1.md"
if [ -n "$(validate_table "$TMP/bad1.md")" ]; then ok "negative: row missing fields is rejected"
else bad "negative: row missing fields is rejected" "validator accepted an incomplete row"; fi

printf '```yaml\nid: x\ntrust: builtin\ngrounding: sideways\nselection: auto\nprobe: p\nverified_versions: v\nround1: r\nsubsequent: refeed\ncapture: c\nreadonly: r\nsession: s\nerrors: e\nstatus: UNVERIFIED\n```\n' > "$TMP/bad2.md"
if [ -n "$(validate_table "$TMP/bad2.md")" ]; then ok "negative: invalid grounding is rejected"
else bad "negative: invalid grounding is rejected" "validator accepted grounding: sideways"; fi

printf '```yaml\nid: y\ntrust: builtin\ngrounding: plan-only\nselection: auto\nprobe: p\nverified_versions: v\nround1: r\nsubsequent: refeed\ncapture: c\nreadonly: r\nsession: s\nerrors: e\nstatus: UNVERIFIED\n```\n' > "$TMP/bad3.md"
if [ -n "$(validate_table "$TMP/bad3.md")" ]; then ok "negative: plan-only claiming auto is rejected"
else bad "negative: plan-only claiming auto is rejected" "auto-selection would be granted"; fi

echo
echo "── Rubber-stamp guard (invariant 1: substance) ──────────────────"

mkdir -p "$TMP/rs"
printf '{
 "fingerprint": "aaaaaaaaaaaaaaaa",
 "request_id": "bbbbbbbbbbbb"
}
' > "$TMP/rs/request-meta.json"

# A bare verdict passes "non-empty" and the token rule, yet contains no review at all.
printf 'VERDICT: APPROVED
' > "$TMP/rs/verdict.txt"
out="$(bash "$HERE/validate-attempt-plainapi.sh" "$TMP/rs" 0 aaaaaaaaaaaaaaaa 2>&1)"; rc=$?
if [ "$rc" -eq 3 ]; then ok "bare verdict rejected as not-a-round"
else bad "bare verdict rejected as not-a-round" "exit $rc, wanted 3 ($out)"; fi

# The same guard must not eat a genuine short-but-real review.
{ printf 'Finding: the retry path can double-send under a 429, because the runner reissues the
'
  printf 'request before checking the attempt counter. Fix: increment before dispatch, not after.
'
  printf 'Second: the capture directory is reused across attempts, so a stale verdict reads as
'
  printf 'success. Fix: mktemp -d per attempt.

VERDICT: REVISE
'; } > "$TMP/rs/verdict.txt"
out="$(bash "$HERE/validate-attempt-plainapi.sh" "$TMP/rs" 0 aaaaaaaaaaaaaaaa 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "REVISE" ]; then ok "substantive review still accepted"
else bad "substantive review still accepted" "exit $rc out '$out'"; fi

# Same guard on the session-based validator.
printf 'VERDICT: APPROVED
' > "$TMP/rs/verdict.txt"
out="$(bash "$HERE/validate-attempt.sh" "$TMP/rs" 0 sess-1 sess-1 2>&1)"; rc=$?
if [ "$rc" -eq 3 ]; then ok "bare verdict rejected by the session validator too"
else bad "bare verdict rejected by the session validator too" "exit $rc, wanted 3 ($out)"; fi

# The other reasons why a plan-only round doesn't count, one at a time, next to the same round
# when it does.
{ printf 'Finding: the retry path can double-send under a 429, because the runner reissues the\n'
  printf 'request before checking the attempt counter. Fix: increment before dispatch, not after.\n'
  printf 'Second: the capture directory is reused across attempts, so a stale verdict reads as\n'
  printf 'success. Fix: mktemp -d per attempt.\n\nVERDICT: REVISE\n'; } > "$TMP/rs/verdict.txt"
assert_plainapi() { # $1=name $2=want-exit, then the arguments
  local name="$1" want="$2" rc; shift 2
  bash "$HERE/validate-attempt-plainapi.sh" "$@" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq "$want" ]; then ok "$name"; else bad "$name" "exit $rc, wanted $want"; fi
}
assert_plainapi "plan-only: the same round counts" 0 "$TMP/rs" 0 aaaaaaaaaaaaaaaa
assert_plainapi "plan-only: the runner failed -> not a round" 3 "$TMP/rs" 1 aaaaaaaaaaaaaaaa
assert_plainapi "plan-only: another endpoint or model -> not a round" 3 "$TMP/rs" 0 cccccccccccccccc
assert_plainapi "plan-only: no expected fingerprint -> not a round" 3 "$TMP/rs" 0 ""
mkdir -p "$TMP/rs-noid"; cp "$TMP/rs/verdict.txt" "$TMP/rs-noid/"
printf '{\n "fingerprint": "aaaaaaaaaaaaaaaa"\n}\n' > "$TMP/rs-noid/request-meta.json"
assert_plainapi "plan-only: no request id -> not a round" 3 "$TMP/rs-noid" 0 aaaaaaaaaaaaaaaa

echo
echo "── What a profile may claim (plain-api-runner.sh) ───────────────"

mk_profile() { # $1=adapter $2=base_url $3=routing_policy $4=more lines
  printf '[profile.x]\nadapter="%s"\nbase_url="%s"\nmodel="m"\nrouting_policy="%s"\n%b' "$1" "$2" "$3" "${4:-}" > "$TMP/profiles.toml"
}
assert_profile() { # $1=name $2=want-exit $3=words that have to be in the answer
  local out rc word
  out="$(REVIEWER_PROFILES="$TMP/profiles.toml" bash "$HERE/plain-api-runner.sh" profiles 2>&1)"; rc=$?
  for word in $3; do [[ " $out " == *"$word"* ]] || { bad "$1" "no $word in: $out"; return; }; done
  if [ "$rc" -eq "$2" ]; then ok "$1"; else bad "$1" "exit $rc, wanted $2 ($out)"; fi
}
mk_profile ollama http://127.0.0.1:11434 direct
assert_profile "a model on this machine: may be chosen automatically, and counts" 0 "selection=auto qualifying=True"
mk_profile ollama http://127.0.0.1:11434 routed
assert_profile "a routed model does not count" 0 "qualifying=False"
mk_profile openai-compatible https://127.0.0.1:1/v1 direct
assert_profile "any other endpoint: only when asked for, and never counts" 0 "trust=custom selection=explicit-only qualifying=False"
mk_profile openai-compatible https://127.0.0.1:1/v1 direct 'selection="auto"\n'
assert_profile "it cannot claim to be chosen automatically" 2 "claims"
mk_profile openai-compatible https://127.0.0.1:1/v1 direct 'trust="builtin"\nqualifying=true\n'
assert_profile "and what it says about its own trust is ignored" 0 "trust=custom qualifying=False"
mk_profile openrouter https://127.0.0.1:1 direct
assert_profile "openrouter is openrouter.ai and nothing else" 2 "audited"
mk_profile openai-compatible http://127.0.0.1:1/v1 direct
assert_profile "plain HTTP is for ollama on this machine" 2 "numeric-literal"

echo
echo "── Provenance state machine (validate-provenance.sh) ────────────"

mk_prov() { # $1=name $2=front-matter-lines
  printf -- '---\nreview_provenance:\n%s---\n\n# Body\n\nfixed body text\n' "$2" > "$TMP/$1.md"
  local h; h="$(bash "$HERE/plan-hash.sh" "$TMP/$1.md")"
  sed -i "s/HASH/$h/g" "$TMP/$1.md"
}
assert_state() { # $1=name $2=want-state $3=want-exit
  local out rc
  out="$(bash "$HERE/validate-provenance.sh" "$TMP/$1.md" 2>/dev/null)"; rc=$?
  if [ "$out" = "$2" ] && [ "$rc" -eq "$3" ]; then ok "state: $2 (exit $3)"
  else bad "state: $2 (exit $3)" "got '$out' exit $rc"; fi
}

mk_prov s_final '  schema_version: 2
  status: approved-final
  final_body_sha256: HASH
  rounds:
    - {round: 1, reviewer: codex, model: c, grounding: repo, qualifying: true, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: true
'
assert_state s_final approved-final 0

mk_prov s_plan '  schema_version: 2
  status: approved-final
  rounds:
    - {round: 1, reviewer: openrouter, model: d, grounding: plan-only, qualifying: true, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_plan approved-final-plan-only 1

mk_prov s_nonq '  schema_version: 2
  status: approved-final
  rounds:
    - {round: 1, reviewer: openai-compatible, model: unattested, grounding: plan-only, qualifying: false, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_nonq approved-final-non-qualifying 1

mk_prov s_stale '  schema_version: 2
  status: approved-final
  rounds:
    - {round: 1, reviewer: codex, model: c, grounding: repo, qualifying: true, verdict: APPROVED, body_sha256: 0000000000000000000000000000000000000000000000000000000000000000}
  final_body_cross_model_approved: false
'
assert_state s_stale approved-stale 1

mk_prov s_escalate '  schema_version: 2
  status: approved-final
  final_body_sha256: HASH
  rounds:
    - {round: 1, reviewer: openrouter, model: d, grounding: plan-only, qualifying: true, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: true
'
assert_state s_escalate malformed 2

mk_prov s_missing '  schema_version: 2
  status: approved-final
  rounds:
    - {round: 1, reviewer: codex, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_missing malformed 2

mk_prov s_unknown '  schema_version: 99
  status: approved-final
  rounds: []
  final_body_cross_model_approved: false
'
assert_state s_unknown malformed 2

mk_prov s_legacy '  status: approved-final
  final_body_sha256: HASH
  rounds:
    - {round: 1, reviewer: codex, verdict: APPROVED}
  final_body_cross_model_approved: true
'
assert_state s_legacy legacy-unversioned 1

mk_prov s_inprog '  schema_version: 2
  status: in-progress
  rounds: []
  final_body_cross_model_approved: false
'
assert_state s_inprog in-progress 1

mk_prov s_aborted '  schema_version: 2
  status: aborted
  rounds: []
  final_body_cross_model_approved: false
'
assert_state s_aborted aborted 1

mk_prov s_unflagged '  schema_version: 2
  status: approved-final
  rounds:
    - {round: 1, reviewer: codex, model: c, grounding: repo, qualifying: true, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_unflagged approved-final-unflagged 1

mk_prov s_unapproved '  schema_version: 2
  status: reviewed-unapproved
  rounds:
    - {round: 1, reviewer: codex, model: c, grounding: repo, qualifying: true, verdict: REVISE, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_unapproved reviewed-unapproved 1

mk_prov s_deadlocked '  schema_version: 2
  status: deadlocked
  rounds:
    - {round: 5, reviewer: codex, model: c, grounding: repo, qualifying: true, verdict: REVISE, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_deadlocked deadlocked 1

# The model that wrote the plan also reviewed it, because nobody else could be reached.
mk_prov s_degraded '  schema_version: 2
  status: reviewed-unapproved
  rounds:
    - {round: 1, reviewer: claude-degraded, model: c, grounding: repo, qualifying: false, verdict: REVISE, body_sha256: HASH}
  final_body_cross_model_approved: false
'
assert_state s_degraded degraded-only 1

# Two reviewers that can never count, each with a round that says it does.
for never in openai-compatible claude-degraded; do
  mk_prov "s_never_$never" "  schema_version: 2
  status: approved-final
  final_body_sha256: HASH
  rounds:
    - {round: 1, reviewer: $never, model: c, grounding: repo, qualifying: true, verdict: APPROVED, body_sha256: HASH}
  final_body_cross_model_approved: true
"
  assert_state "s_never_$never" malformed 2
done

# What the skills tell the agent to write has to be what the validator asks for. One of them left out
# the version, so every plan made with it counted as older than these rules and had to be confirmed.
for skill in codex-review grill-me-codex grill-with-docs-codex; do
  text="$ROOT/skills/$skill/SKILL.md"
  [ -f "$text" ] || text="$ROOT/$skill/SKILL.md"   # an installed copy has no skills/ in between
  awk '/^```markdown/ {on=1; next} on && /^```/ {exit} on' "$text" > "$TMP/s_from_$skill.md"
  assert_state "s_from_$skill" in-progress 1
  missing=""
  for field in schema_version body_sha256 grounding qualifying reviewer model; do
    grep 'Append the round to' "$text" | grep -qF "$field" || missing="$missing $field"
  done
  if [ -z "$missing" ]; then ok "$skill names what a round needs"; else bad "$skill names what a round needs" "missing:$missing"; fi
  # An agent that finishes the record believes what it has just written, so the script has the last word.
  if grep -E '^Finalise provenance in `PLAN_FILE`' "$text" | grep -qF 'verify it with `scripts/validate-provenance.sh "$PLAN_FILE"`'; then
    ok "$skill has the validator look at the finished record"
  else bad "$skill has the validator look at the finished record" "the line that finalises the record doesn't name it"; fi
done

printf '# Plan\n\nNobody has reviewed this.\n' > "$TMP/s_nothing.md"
assert_state s_nothing none 1
printf -- '---\ntitle: Plan\n---\n\nNobody has reviewed this.\n' > "$TMP/s_other.md"
assert_state s_other none 1
printf -- '---\nreview_provenance:\n  schema_version: 2\n\nThe front matter never ends.\n' > "$TMP/s_open.md"
assert_state s_open malformed 2

# The real artifact must still resolve correctly. Look in docs/ too: package-repo.sh moves the
# plans there, and without this the packaged repo silently runs one fewer test than source — so
# CI would cover less than the dev machine while both reported green.
REAL_PLAN=""
for cand in "$ROOT/PLAN-roster.md" "$ROOT/docs/PLAN-roster.md"; do
  [ -f "$cand" ] && { REAL_PLAN="$cand"; break; }
done
if [ -n "$REAL_PLAN" ]; then
  out="$(bash "$HERE/validate-provenance.sh" "$REAL_PLAN" 2>/dev/null)"; rc=$?
  if [ "$out" = "approved-final" ] && [ "$rc" -eq 0 ]; then ok "PLAN-roster.md resolves approved-final"
  else bad "PLAN-roster.md resolves approved-final" "got '$out' exit $rc"; fi
elif [ -d "$ROOT/docs" ]; then   # an installed copy has no docs/, the repository does
  bad "PLAN-roster.md resolves approved-final" "the file is gone"
fi

# The first plan is older than these rules, so the validator does not judge it. But its text still has
# to be the one that the last round approved.
if [ -f "$ROOT/docs/PLAN.md" ]; then
  approved="$(grep 'verdict: APPROVED' "$ROOT/docs/PLAN.md" | grep -oE 'body_sha256: [0-9a-f]{64}' | tail -1 | cut -d' ' -f2)"
  if [ -n "$approved" ] && [ "$approved" = "$(bash "$HERE/plan-hash.sh" "$ROOT/docs/PLAN.md")" ]; then
    ok "docs/PLAN.md is still the text that was approved"
  else bad "docs/PLAN.md is still the text that was approved" "the hash differs from round 5's"; fi
fi

# The README says how many tests there are.
if [ -f "$ROOT/README.md" ] && [ -d "$ROOT/skills" ]; then
  said="$(grep -oE '[0-9]+ mechanical tests' "$ROOT/README.md" | cut -d' ' -f1)"
  if [ "$said" = "$((pass + fail + 1))" ]; then ok "the README counts these tests right"
  else bad "the README counts these tests right" "it says $said, and with this one there are $((pass + fail + 1))"; fi
fi

echo
printf '── %d passed, %d failed ─────────────────────────────────────────\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
