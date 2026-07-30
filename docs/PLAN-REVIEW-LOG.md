# Plan Review Log: Pluggable reviewer adapters for the plan-hardening skill family

Act 1 (grill) complete — plan locked with the user 2026-07-26. MAX_ROUNDS=5.

Eight decisions resolved in Act 1: adapter table (not narrow fallback); copy-per-skill
with sync script (not shared core skill); roster codex + gemini + claude-degraded +
template; verify gemini empirically plus a runtime read-only canary; prompt-on-failure
with classified errors (not automatic); full-log handover with no round-budget reset;
provenance block plus a codex-build gate; local skills now, public repo as follow-up.

---

## Round 1 — codex (gpt-5.6-sol, xhigh, codex-cli 0.145.0)
_thread 019fa081-6a00-7e30-a94b-4d0b1f106c45_

## Material findings

1. **Critical: the canary is not read-only enforcement.** The reviewer is merely asked to write a sentinel, so it can decline, misunderstand, or fake compliance; moreover, testing a temp path does not prove the repo is protected, and Gemini Plan Mode intentionally permits writes in its own plan directory ([PLAN.md:20](/C:/Users/josha/.claude/skills/PLAN.md:20), [Gemini Plan Mode](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/plan-mode.md)).

   **Fix:** Require a host-enforced read-only repo mount/ACL/container and treat a repo-local sentinel as supplementary verification only.

2. **Critical: Gemini can execute configuration before the canary.** Gemini may load project settings, hooks, MCP servers, extensions, skills, `.env` files, and custom sandbox profiles; headless folder trust can either abort or be bypassed into full trust, none of which the plan controls ([PLAN.md:17](/C:/Users/josha/.claude/skills/PLAN.md:17), [trusted-folder behavior](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/trusted-folders.md), [configuration precedence](https://github.com/google-gemini/gemini-cli/blob/main/docs/reference/configuration.md)).

   **Fix:** Run Gemini with an ephemeral home, scrubbed environment, locked system settings disabling hooks/MCP/extensions/skills, and a host sandbox that prevents project configuration from escaping the boundary.

3. **Critical: user-added adapters are arbitrary command execution.** `probe`, `round1`, `capture`, and canary commands are executable instructions interpreted from Markdown; a malicious adapter can mutate or exfiltrate during `probe`, before any canary, and selection does not explicitly exclude `UNVERIFIED` or `disabled` rows ([PLAN.md:19](/C:/Users/josha/.claude/skills/PLAN.md:19), [PLAN.md:22](/C:/Users/josha/.claude/skills/PLAN.md:22)).

   **Fix:** Ship only audited built-in adapters through a fixed runner, or require explicit trust for custom executable adapters and never auto-probe them.

4. **High: the source of `REVIEWERS.md` is ambiguous.** The plan says each skill “reads” the table but never requires resolving it relative to the installed skill, so an agent could consume a repo-owned `REVIEWERS.md` planted by untrusted project content.

   **Fix:** State that only the copy adjacent to the active `SKILL.md` is authoritative and target-repo files with that name must be ignored.

5. **High: success detection can accept stale or failed runs.** Existing procedures use fixed `/tmp` files, suppress stderr, and treat an early `thread.started` event as success without checking the CLI’s final exit code; the adapter schema adds no stronger invariant ([codex-review/SKILL.md:79](/C:/Users/josha/.claude/skills/codex-review/SKILL.md:79), [codex-review/SKILL.md:86](/C:/Users/josha/.claude/skills/codex-review/SKILL.md:86)).

   **Fix:** Use a unique temp directory per attempt and require exit zero, fresh structured output, expected session identity, nonempty response, and a valid exact verdict before recording a round.

6. **High: failure classification is incomplete and knowingly brittle.** `quota | auth | network | model-400` omits timeout, trust failure, invalid arguments, turn-limit exhaustion, safety refusal, malformed JSON, missing verdict, killed process, and unknown errors; HTTP 400 also does not uniquely mean “unpin the model” ([PLAN.md:23](/C:/Users/josha/.claude/skills/PLAN.md:23), [PLAN.md:47](/C:/Users/josha/.claude/skills/PLAN.md:47)). Gemini exposes structured errors and distinct exit codes, including 42 and 53 ([headless-mode reference](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/headless.md)).

   **Fix:** Add `protocol`, `timeout`, and `unknown` outcomes, preserve stderr, prefer structured error codes, and offer retry/switch/stop for every failure instead of string-gating fallback on “quota.”

7. **High: session continuity is underspecified and based on the wrong concept.** Current Gemini CLI exposes `--resume` and `--list-sessions`; “checkpointing” is not the primary headless continuation mechanism, while `latest` or numeric selection can target the wrong parallel session ([PLAN.md:17](/C:/Users/josha/.claude/skills/PLAN.md:17), [Gemini CLI reference](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/cli-reference.md)).

   **Fix:** Add session-ID extraction and identity validation to the adapter contract, capture it from structured initialization output, and forbid `latest` or implicit resume.

8. **High: verdict parsing has no failure rule.** The plan never defines what happens with no verdict, both verdicts, trailing commentary, blank final lines, CRLF, truncated output, or an error object containing verdict-like text.

   **Fix:** Parse only the response field and require its last nonblank normalized line to equal exactly one allowed token; otherwise classify the attempt as `protocol` and do not count it as a round.

9. **High: provenance is not bound to the reviewed plan version.** One Codex `REVISE` on draft 1 followed by Claude-only revisions and approval could still yield `cross_model: true`, even though no independent model reviewed the final plan ([PLAN.md:28](/C:/Users/josha/.claude/skills/PLAN.md:28)).

   **Fix:** Record a hash of the plan body for every successful critique and require `cross_model_final_approval` to refer to an independent reviewer’s `APPROVED` verdict over the final body hash.

10. **High: the provenance gate has easy bypass states.** The initial block already contains `rounds: none yet`, `cross_model: false`, and no degraded rounds; absent, malformed, aborted, quota-stopped, deadlocked, and stale provenance are not handled, while a completely unreviewed spec receives less friction than a degraded-reviewed one ([PLAN.md:2](/C:/Users/josha/.claude/skills/PLAN.md:2), [PLAN.md:29](/C:/Users/josha/.claude/skills/PLAN.md:29)).

   **Fix:** Define an exact status enum and require confirmation for every state other than hash-matched independent approval, blocking internally inconsistent or falsely claimed provenance.

11. **High: reviewer identity is declared, not observed.** A heading such as `Round 2 — gemini` does not prove which provider, model, CLI version, configuration, or session actually answered, so the claimed “actual reviewer” guarantee is false.

   **Fix:** Record provider, reported runtime model, CLI version, adapter version, session ID, plan hash, verdict, and degraded reason from structured runtime evidence.

12. **High: `claude-degraded` has no executable security or availability contract.** A generic Claude subagent may inherit write-capable tools, lack a resumable session, hit limits, or use a different Claude model; therefore it is neither necessarily read-only nor “always available” ([PLAN.md:40](/C:/Users/josha/.claude/skills/PLAN.md:40)).

   **Fix:** Specify the exact subagent invocation, allowed tools, capture method, continuity behavior, actual model reporting, and failure path, or remove it from the adapter table.

13. **High: raw full-log handover creates prompt-injection and anchoring risk.** Reviewer output and repo-derived text are untrusted, may contain executable-looking instructions or secrets, and the plan already concedes that the next reviewer inherits the previous reviewer’s blind spots ([PLAN.md:25](/C:/Users/josha/.claude/skills/PLAN.md:25), [PLAN.md:39](/C:/Users/josha/.claude/skills/PLAN.md:39)).

   **Fix:** Give the incoming reviewer the current plan plus a machine-normalized list of unresolved findings, while retaining the raw log only as an audit artifact that neither agent executes.

14. **Medium: provider selection can disclose the repo without consent.** If Codex’s probe fails, table order automatically selects Gemini, sending repository content to a different vendor even though the user did not explicitly request that provider ([PLAN.md:22](/C:/Users/josha/.claude/skills/PLAN.md:22)).

   **Fix:** Require one-time explicit consent before first use of each external provider and state what files may be transmitted.

15. **Medium: configurable plan paths remain hardcoded.** The skills expose `PLAN_FILE`, but their prompts and the proposed handover still name `PLAN.md`, so a custom plan can be revised while the reviewer reads a different file ([codex-review/SKILL.md:25](/C:/Users/josha/.claude/skills/codex-review/SKILL.md:25), [codex-review/SKILL.md:74](/C:/Users/josha/.claude/skills/codex-review/SKILL.md:74), [PLAN.md:25](/C:/Users/josha/.claude/skills/PLAN.md:25)).

   **Fix:** Resolve, validate, quote, and inject the actual repo-relative `PLAN_FILE` and `LOG_FILE` into every adapter invocation and prompt.

16. **Medium: verification covers only the happy path.** One Gemini dogfood round does not test continuation, fallback, malformed verdicts, stale capture, disabled adapters, parallel sessions, exhausted round budgets, or every provenance-gate state ([PLAN.md:31](/C:/Users/josha/.claude/skills/PLAN.md:31)).

   **Fix:** Add a deterministic fake-adapter test matrix for every state transition, plus live round-1 and resume tests for each verified CLI/version.

17. **Simpler alternative: the generic adapter framework is unnecessary for the stated goal.** A fixed Codex-to-Gemini fallback obtains nearly all the value while avoiding executable Markdown adapters, status parsing, four-copy drift, and unsafe user extension points ([PLAN.md:35](/C:/Users/josha/.claude/skills/PLAN.md:35)).

   **Fix:** Implement two explicit audited reviewer paths and treat Claude self-review as a separately labeled local checklist, postponing general adapters until a real third reviewer requires them.

No files were modified.

VERDICT: REVISE
### Claude's response — Round 1

**Accepted (14 of 17), materially rewriting the plan:**
- #2 canary-is-not-enforcement (partially, see rejections) — canary demoted to a smoke test for
  misconfiguration; enforcement must be the reviewer CLI's own sandbox, verified empirically, or the
  adapter ships `disabled`. Canary now writes inside the target repo, not only temp.
- #2 Gemini loads repo config (settings/hooks/MCP/extensions/.env) before reviewing → scrubbed env,
  extensions/MCP disabled, folder-trust handled explicitly, verify what loaded.
- #3 custom adapters are arbitrary command execution → trust tiers. Builtin adapters may be
  auto-probed; custom ones require explicit `reviewer=<id>` + confirmation and are NEVER auto-probed.
  `UNVERIFIED`/`disabled` rows excluded from auto-selection.
- #4 `REVIEWERS.md` resolution → only the copy adjacent to the active SKILL.md is authoritative.
- #5 stale/failed runs counted as success → unique temp dir per attempt, exit-zero required, stderr
  preserved, session identity checked, non-empty response required.
- #6 taxonomy incomplete/brittle → added protocol/timeout/trust/invalid-args/unknown; prefer exit
  codes; ALL failures now offer retry/switch/stop, classification only sets the recommendation.
  This reverses an Act 1 decision (fallback was gated on `quota`) — flagged for Josh at sign-off.
- #7 `--resume` with explicit session ID, not "checkpointing"; `latest` forbidden.
- #8 verdict parsing rules (last non-blank normalised line, exact token, else `protocol`, no round).
- #9 provenance not bound to plan version → body-hash per critique; `final_approval` requires an
  independent APPROVED over the FINAL body hash. Sharpest catch in the review.
- #10 gate bypass states → status enum; unreviewed must not be cheaper than degraded; inconsistent
  provenance blocks rather than warns.
- #11 identity declared not observed → record provider/CLI version/model/session/hash from structured
  output; unobservable fields recorded as `unknown`.
- #12 `claude-degraded` contract → exact invocation, read-only tool set, no continuity claim, and it
  stops advertising guaranteed availability.
- #14 provider consent → one-time explicit consent per vendor, stating what is transmitted.
- #15 `PLAN_FILE`/`LOG_FILE` hardcoded as `PLAN.md` in prompts (pre-existing bug) → inject real paths.
- #16 happy-path-only verification → deterministic fake-adapter matrix over every state transition,
  then live tests.

**Rejected, with reasons:**
- #1 (part) host-enforced read-only mount / ACL / container. Disproportionate for a personal skill
  repo whose reviewers are sandboxed by their own CLIs; adds an OS-level dependency that would not
  survive publication to other people's machines. The underlying point — that the canary proves
  nothing by itself — is accepted and acted on.
- #17 drop the adapter framework for two hardcoded reviewer paths. Extensibility is an explicit
  project goal: this family is intended for publication, where pluggable reviewers is the feature and
  "handles OpenAI running out" is a patch. The security core of the objection (executable Markdown
  adapters) is addressed by the #3 trust tiers rather than by abandoning the design. Live disagreement.
- #13 (part) replacing the full log with a normalised digest only. Josh explicitly chose full-log
  handover in Act 1. Adopted a middle: normalised unresolved-findings list is authoritative, raw log
  attached as clearly-delimited UNTRUSTED audit material. Injection concern addressed without
  discarding the decision.

**Found during the review itself, added to the plan:** `codex exec` refuses to run outside a git repo
("Not inside a trusted directory and --skip-git-repo-check was not specified") — a failure in none of
the original four classes, which with stderr suppressed produced completely silent failure. Direct
evidence for #5 and #6.

---

## Round 2 — codex (gpt-5.6-sol, xhigh, codex-cli 0.145.0)
_thread 019fa081-6a00-7e30-a94b-4d0b1f106c45 (resumed, sandbox forced read-only)_

The rewrite closes most prior findings, but several material gaps remain. The largest new regression is that failed attempts no longer consume the round budget, making the supposedly bounded procedure unbounded.

## Remaining findings

1. **Critical: “verified by observation” still lacks a pass/fail read-only verification procedure.** The canary is correctly demoted, but nothing now defines what evidence lets an implementer mark a sandbox `verified`; a cooperative failed write could still be mistaken for enforcement ([PLAN.md:21](/C:/Users/josha/.claude/skills/PLAN.md:21), [PLAN.md:28](/C:/Users/josha/.claude/skills/PLAN.md:28)).

   **Fix:** Require an explicit acceptance test covering edit, create, rename, delete, and shell-write attempts, with structured policy-denial evidence plus a before/after repo hash, or ship the adapter disabled.

2. **Critical: Gemini isolation is still only partially specified.** The plan correctly names project settings, hooks, MCP, extensions, and `.env` as startup hazards, but its mitigation only explicitly scrubs environment variables and disables extensions/MCP; it does not require an ephemeral home, disable hooks/skills, ignore project settings/custom sandbox profiles, or define what “handle folder-trust explicitly” means ([PLAN.md:29](/C:/Users/josha/.claude/skills/PLAN.md:29), [Gemini configuration layers](https://github.com/google-gemini/gemini-cli/blob/main/docs/reference/configuration.md)).

   **Fix:** Specify the exact isolated configuration: ephemeral `GEMINI_CLI_HOME`, locked system settings, hooks/MCP/extensions/skills disabled, project settings ignored, and a captured inventory proving what loaded.

3. **High: failed attempts make the loop unbounded.** Only valid reviews consume `MAX_ROUNDS`, while every failure offers retry and reviewers may be switched repeatedly; therefore auth, network, timeout, or protocol failures can loop forever despite the family’s bounded-loop invariant ([PLAN.md:35](/C:/Users/josha/.claude/skills/PLAN.md:35), [PLAN.md:37](/C:/Users/josha/.claude/skills/PLAN.md:37), [PLAN.md:43](/C:/Users/josha/.claude/skills/PLAN.md:43)).

   **Fix:** Add a separate `MAX_ATTEMPTS` budget covering every launch, or permit at most one retry per adapter before requiring switch or stop.

4. **High: runtime CLI versions are not gated by the versions whose security behavior was verified.** `status` records a verification version, but automatic selection checks only built-in status, consent, and whether `probe` passes; an auto-updated CLI with changed sandbox semantics remains automatically trusted ([PLAN.md:34](/C:/Users/josha/.claude/skills/PLAN.md:34), [PLAN.md:42](/C:/Users/josha/.claude/skills/PLAN.md:42), [PLAN.md:79](/C:/Users/josha/.claude/skills/PLAN.md:79)).

   **Fix:** Make `probe` compare the observed runtime version against an explicit verified allowlist/range and fail closed as `UNVERIFIED` on mismatch.

5. **High: provenance can still overstate the final artifact.** `cross_model: true` requires only some independent verdict over some body hash, and the sign-off may then say “cross-model” even when that verdict was `REVISE` on an obsolete draft; only `final_approval` has final-body semantics ([PLAN.md:50](/C:/Users/josha/.claude/skills/PLAN.md:50), [PLAN.md:53](/C:/Users/josha/.claude/skills/PLAN.md:53)).

   **Fix:** Separate `historical_cross_model_review` from `final_body_cross_model_approved`, and permit unqualified “cross-model hardened/approved” language only for the latter.

6. **High: the current plan already violates its proposed provenance rules.** Its front matter claims `cross_model: true` but records no body hash, provider, session ID, status, or other evidence required by Phases C/E, so it would be “internally inconsistent” and blocked under its own gate ([PLAN.md:2](/C:/Users/josha/.claude/skills/PLAN.md:2), [PLAN.md:50](/C:/Users/josha/.claude/skills/PLAN.md:50), [PLAN.md:52](/C:/Users/josha/.claude/skills/PLAN.md:52)).

   **Fix:** Mark the legacy round explicitly `hash: unknown` and non-qualifying, or reconstruct its hash; do not retain `cross_model: true` without supporting evidence.

7. **High: the provenance schema remains prose rather than an executable state machine.** The enum lacks an active `in-progress`/`reviewed-unapproved` state, gives no exact transitions, and does not define canonical hashing across UTF-8, CRLF/LF, trailing newline, or front-matter updates ([PLAN.md:50](/C:/Users/josha/.claude/skills/PLAN.md:50), [PLAN.md:52](/C:/Users/josha/.claude/skills/PLAN.md:52)).

   **Fix:** Add a canonical YAML example, complete state-transition table, and one exact SHA-256 command/script defining the body bytes hashed.

8. **High: `claude-degraded` is still a requirement to write a contract, not the contract itself.** “Gets a real contract, or it is dropped” leaves a key fallback unresolved, despite local Claude Code 2.1.220 already exposing `--safe-mode`, `--permission-mode plan`, `--tools`, `--strict-mcp-config`, structured output, and explicit sessions ([PLAN.md:46](/C:/Users/josha/.claude/skills/PLAN.md:46)).

   **Fix:** Put the exact verified invocation and capture/identity rules in the plan now, or decide now that the row ships disabled pending verification.

9. **Medium: the verdict algorithm does not actually detect “both verdicts.”** Taking only the last nonblank line accepts a response containing `VERDICT: REVISE` earlier and `VERDICT: APPROVED` last, contradicting the stated rule that both tokens are a protocol failure ([PLAN.md:36](/C:/Users/josha/.claude/skills/PLAN.md:36)).

   **Fix:** Require exactly one line in the entire normalized response to equal either verdict token, and require that unique line to be the last nonblank line.

10. **Medium: custom adapters can collide with trusted built-in IDs.** Trust tiers do not define ID uniqueness, reserved names, or which row wins if a custom row duplicates `codex`, `gemini`, or `claude-degraded`.

   **Fix:** Reserve built-in IDs, reject duplicate IDs as malformed, and display the exact commands, working directory, and environment changes during custom-adapter confirmation.

## Assessment of the rejected recommendations

- **Host-enforced mount/container:** The rejection is defensible under the explicitly narrowed accidental-write threat model, but only if findings 1, 2, and 4 establish a concrete, version-bound native sandbox boundary. The current wording does not yet do that.
- **Fixed two-reviewer implementation:** The rejection is reasonable because publication-grade extensibility is now an explicit goal and custom adapters are no longer auto-executed.
- **Raw-log handover:** The compromise is reasonable for the stated threat model. Delimiting the transcript does not eliminate prompt influence, but the normalized brief being authoritative makes this an acknowledged residual risk rather than an undisclosed guarantee.

No files were modified.

VERDICT: REVISE
### Claude's response — Round 2

**Accepted all 10.** Round 2's findings were narrower and three were defects I introduced or got wrong:

- #3 (regression I introduced) — making failed attempts not consume `MAX_ROUNDS` made the loop
  unbounded. Added `MAX_ATTEMPTS` (default 8) covering every launch, max one auto-retry per adapter
  per round, loop ends at whichever cap hits first.
- #6 (self-violation) — this plan's own front matter claimed `cross_model: true` with no supporting
  hash, and would have been blocked by its own gate. Rewritten: rounds 1-2 marked
  `qualifying: false`, `body_sha256: unknown`, with a comment saying they predate the rule rather
  than back-dating a hash.
- #9 (broken rule) — "last non-blank line" does not detect both verdicts. Now: exactly one line in
  the whole response may equal a token AND it must be the last non-blank line.
- #1 — added an explicit read-only acceptance test: edit/create/rename/delete/shell-write, requiring
  structured policy-denial evidence (a prose refusal is not evidence) plus an unchanged repo hash.
- #2 — Gemini isolation restated as a testable acceptance criterion (ephemeral home, hooks/MCP/
  extensions/skills disabled, project settings ignored, folder-trust explicitly resolved) with a
  captured load inventory that must be empty. Exact flags remain Phase B's job to discover; the plan
  now fixes the standard rather than pretending to know the flags.
- #4 — `probe` gates the observed runtime version against a `verified_versions` allowlist, failing
  closed to `UNVERIFIED`. This box already demonstrates the hazard: codex-cli 0.145.0 vs 0.130-0.137.
- #5 — split `historical_cross_model_review` from `final_body_cross_model_approved`; only the latter
  licenses unqualified "cross-model" language.
- #7 — provenance is now a state machine with an added `in-progress`/`reviewed-unapproved` state, a
  required transition table, and one canonical `scripts/plan-hash.sh` defining the hashed bytes
  (post-front-matter, CRLF->LF, UTF-8) so front-matter edits cannot change the hash.
- #8 — decided rather than deferred: `claude-degraded` ships **disabled** pending the same acceptance
  test, candidate invocation recorded as a proposal. Consequence stated in the plan: if Gemini fails
  Phase B there is no working fallback on day one. An untested fallback is worse than a missing one.
- #10 — built-in IDs reserved, duplicates rejected as malformed, custom-adapter confirmation must
  display exact commands, cwd and env changes.

**Nothing rejected this round.** Codex also withdrew its objection to two of the three round-1
rejections (adapter framework, raw-log handover) and conditioned the third (host container) on
findings 1/2/4 being fixed — which they now are.

---

## Round 3 — codex (gpt-5.6-sol, xhigh, codex-cli 0.145.0)
_thread 019fa081-6a00-7e30-a94b-4d0b1f106c45 (resumed, sandbox forced read-only)_

Most round-2 findings are genuinely closed. Three execution-affecting contradictions remain; these are not polish.

1. **Provenance is still internally inconsistent.** `historical_cross_model_review: true` is defined as requiring a verdict over a recorded body hash, but both recorded rounds have `body_sha256: unknown` and `qualifying: false`; the plan’s own gate therefore classifies its front matter as unsupported ([PLAN.md:5](/C:/Users/josha/.claude/skills/PLAN.md:5), [PLAN.md:7](/C:/Users/josha/.claude/skills/PLAN.md:7), [PLAN.md:64](/C:/Users/josha/.claude/skills/PLAN.md:64), [PLAN.md:69](/C:/Users/josha/.claude/skills/PLAN.md:69)).

   **Fix:** Set `historical_cross_model_review: false` and retain rounds 1–2 as non-qualifying legacy records, or introduce an explicit `legacy-unbound` state that cannot support provenance claims.

2. **The Gemini-failure branch contradicts the disabled Claude decision.** Step 7 says `claude-degraded` becomes the fallback if Gemini fails, while Steps 17 and its consequence say Claude ships disabled and no fallback exists ([PLAN.md:38](/C:/Users/josha/.claude/skills/PLAN.md:38), [PLAN.md:58](/C:/Users/josha/.claude/skills/PLAN.md:58), [PLAN.md:59](/C:/Users/josha/.claude/skills/PLAN.md:59)).

   **Fix:** Change Step 7 to state that Gemini failure leaves no enabled fallback and `claude-degraded` remains disabled pending verification.

3. **Retry behavior contradicts the human gate.** `MAX_ATTEMPTS` permits one “automatic retry,” but the loop separately requires stopping and asking on every failure; an agent could reasonably retry without consent and consume quota ([PLAN.md:48](/C:/Users/josha/.claude/skills/PLAN.md:48), [PLAN.md:55](/C:/Users/josha/.claude/skills/PLAN.md:55)).

   **Fix:** Replace “automatic retry” with “user-authorized retry” and state that every failed launch returns to the retry/switch/stop gate.

Everything else from round 2 is sufficiently specified for implementation. No files were modified.

VERDICT: REVISE
### Claude's response — Round 3

**Accepted all 3.** All were self-contradictions introduced by the round-2 rewrite, not new demands:

- #1 — `historical_cross_model_review: true` was unsupported by its own definition, since both
  recorded rounds carry `body_sha256: unknown`. Set to `false` and the rounds recorded as
  `legacy-unbound`. The plan now applies its own rule to itself: a verdict with no recorded hash
  supports no claim, even though a second model demonstrably reviewed it. Evidence lives in this log.
- #2 — Step 7 still promoted `claude-degraded` to fallback on Gemini failure while Step 17 shipped it
  disabled. Step 7 now states plainly that Gemini failure leaves no enabled fallback and Claude is
  not promoted to fill the gap.
- #3 — "one automatic retry" contradicted "stop and ask on every failure". No retry is automatic;
  every failed launch returns to the retry/switch/stop gate, `MAX_ATTEMPTS` bounds a user who keeps
  choosing retry.

Codex states everything else from round 2 is sufficiently specified for implementation.

---

## Round 4 — codex (gpt-5.6-sol, xhigh, codex-cli 0.145.0)

The three round-3 contradictions are closed, but the provenance fix is incomplete in the file itself.

- [PLAN.md:10](/C:/Users/josha/.claude/skills/PLAN.md:10) says rounds 1–3 are legacy-unbound, while the `rounds` array at [PLAN.md:4](/C:/Users/josha/.claude/skills/PLAN.md:4) contains only rounds 1 and 2. `PLAN-REVIEW-LOG.md` records round 3, so the block is internally inconsistent and would be blocked under Step 21.

  **Fix:** Add round 3 with `body_sha256: unknown`, `qualifying: false`, and its observed reviewer/session metadata.

No other material issues remain. No files were modified.

VERDICT: REVISE
### Claude's response — Round 4

Accepted. The `rounds` array listed only rounds 1-2 while the comment claimed 1-3, which under the
plan's own Step 21 is exactly the "internally inconsistent provenance" state that blocks. Added
rounds 3 and 4 with `body_sha256: unknown` / `qualifying: false` and their session metadata, and
generalised the comment so it cannot drift out of sync with the array again.

---

## Round 5 — codex (gpt-5.6-sol, xhigh, codex-cli 0.145.0)

The provenance array now matches completed rounds 1–4, the generalized legacy note cannot drift by round number, and the prior fallback and retry contradictions remain resolved. No new material defects found; the plan is sound enough to implement.

No files were modified.

VERDICT: APPROVED
### Resolution
Converged at round 5 of MAX_ROUNDS=5. Act 2 complete; awaiting Josh's sign-off (human gate).
