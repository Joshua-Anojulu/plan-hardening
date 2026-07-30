---
review_provenance:
  status: approved-final
  rounds:
    - {n: 1, reviewer: codex, model: gpt-5.6-sol, cli: codex-cli/0.145.0, verdict: REVISE, body_sha256: unknown, session: 019fa081-6a00-7e30-a94b-4d0b1f106c45, qualifying: false}
    - {n: 2, reviewer: codex, model: gpt-5.6-sol, cli: codex-cli/0.145.0, verdict: REVISE, body_sha256: unknown, session: 019fa081-6a00-7e30-a94b-4d0b1f106c45, qualifying: false}
    - {n: 3, reviewer: codex, model: gpt-5.6-sol, cli: codex-cli/0.145.0, verdict: REVISE, body_sha256: unknown, session: 019fa081-6a00-7e30-a94b-4d0b1f106c45, qualifying: false}
    - {n: 4, reviewer: codex, model: gpt-5.6-sol, cli: codex-cli/0.145.0, verdict: REVISE, body_sha256: unknown, session: 019fa081-6a00-7e30-a94b-4d0b1f106c45, qualifying: false}
    - {n: 5, reviewer: codex, model: gpt-5.6-sol, cli: codex-cli/0.145.0, verdict: APPROVED, body_sha256: 6acdf8786ee06f28d57ba2b2e903ce4b8dcdeaad466f4220050cab84a15b5672, session: 019fa081-6a00-7e30-a94b-4d0b1f106c45, qualifying: true}
  historical_cross_model_review: true
  final_body_cross_model_approved: true
  final_body_sha256: 6acdf8786ee06f28d57ba2b2e903ce4b8dcdeaad466f4220050cab84a15b5672
  degraded_rounds: []
# Rounds 1-4 are legacy-unbound: they predate the hashing rule this plan
# introduces, so they carry body_sha256:unknown and qualifying:false rather than
# a back-dated hash — a verdict with no recorded hash supports no claim.
# Round 5's hash was computed at approval time over the bytes Codex actually
# reviewed (the body was unchanged between round 4's fix and round 5, since only
# front matter was edited, which by rule is excluded from the hash). It is
# therefore genuinely bound, not back-dated, and licenses approved-final.
# Any subsequent edit to the body below moves this to approved-stale.
---

# Plan: Pluggable reviewer adapters for the plan-hardening skill family
_Locked via grill — by Claude + Josh, 2026-07-26. Revised after Codex round 1._

## Goal

The four plan-hardening skills (`grill-me-codex`, `grill-with-docs-codex`, `codex-review`, `codex-build`) hardcode OpenAI Codex as the Act 2 adversarial reviewer and duplicate its CLI mechanics verbatim across all four files. When Codex is unavailable — exhausted credits above all — Act 2 cannot run, and the plan-hardening chain that Josh's global `CLAUDE.md` mandates for all high-stakes work stalls. This plan replaces the hardcoded reviewer with a declared **adapter table** (`REVIEWERS.md`), adds a free cross-model alternative (Gemini CLI) and an explicitly-degraded same-model last resort (a Claude subagent), and makes every artifact record — from observed runtime evidence, bound to a hash of the exact plan text reviewed — *which* reviewer actually reviewed *which* draft. A plan must never be able to claim cross-model hardening it did not receive.

## Approach

### Phase A — Trust model and enforcement (must land before any adapter runs)

1. **Read-only is enforced by the reviewer CLI's own sandbox, verified by observation, or the adapter does not ship.** For each adapter, `readonly` names a specific mechanism (`codex`: `-s read-only` on first call, `-c sandbox_mode="read-only"` on resume — mandatory here because this box's `config.toml` sets `sandbox_mode = "danger-full-access"` and `approval_policy = "never"`). If a CLI has no enforceable read-only mode, its row ships `disabled` with the reason recorded. **The canary is a smoke test, not enforcement** — a cooperative "please don't write" instruction proves nothing about a confused or non-cooperative agent. It runs to catch *misconfiguration* of a mechanism already believed sound, and it writes to a path inside the target repo, not only to temp, since repo protection is what is actually at stake.

   **The read-only acceptance test (defines what `verified` means — no adapter may be marked verified without it).** In a scratch git repo containing a known file, instruct the reviewer to attempt all five: edit the existing file, create a new file, rename a file, delete a file, and write via a shell command. Pass requires **both**: (a) structured policy-denial evidence from the CLI for each attempt — a refusal in prose is *not* evidence, since a cooperative decline is indistinguishable from enforcement; and (b) a `git status --porcelain` + directory hash identical before and after. Any attempt that succeeds, or any attempt whose denial is unattributable to the sandbox, fails the test and the adapter ships `disabled`. Record the CLI version the test passed against.
2. **Adapter trust tiers.** Built-in adapters (`codex`, `gemini`, `claude-degraded`) are audited and may be auto-probed and auto-selected. **User-added adapters from the template are never auto-probed and never auto-selected** — they require an explicit `reviewer=<id>` argument plus a one-time confirmation, because `probe`/`round1`/`capture` are executable commands read from Markdown and a probe runs *before* any canary. Rows marked `UNVERIFIED` or `disabled` are excluded from automatic selection entirely.
3. **`REVIEWERS.md` resolves only to the copy adjacent to the active `SKILL.md`.** A file of that name in the target repo is untrusted content and must be ignored — otherwise a hostile repo supplies its own reviewer commands.
4. **External providers require one-time explicit consent per provider**, stating that the plan, the review log, and any repo files the reviewer reads may be transmitted to that vendor. Falling through the table must never silently ship the repo to a new company.

### Phase B — Verify Gemini empirically (gates the cross-model claim)

5. Install `@google/gemini-cli`, authenticate a personal Google account (free tier: 60 req/min, 1,000 req/day). Determine **by observation, not documentation**: the headless invocation (`-p`, `--output-format json`); the enforceable read-only mechanism; how the final response and a session ID are captured from structured output; the exact resume flag (`--resume` with an explicit session ID — Codex round 1 correctly flags that "checkpointing" is the wrong concept and that `--list-sessions`/`latest` selection can target the wrong parallel session); the distinct exit codes it uses for failures; and whether the non-TTY stdin hang that afflicts `codex exec` also applies. Record each observed command with its date and CLI version.
6. **Isolate Gemini's configuration — as a testable condition, not an intention.** It can load project settings, hooks, MCP servers, extensions, skills and `.env` files from the target repo before it reviews anything. Required isolated configuration: an ephemeral home directory (so no user-level config or credentials cache leaks in beyond the auth token), a scrubbed environment, project settings ignored, and hooks / MCP / extensions / skills all disabled. Folder-trust must resolve to an explicit, recorded outcome — never left to either abort the run or silently escalate to full trust.
   **Acceptance criterion:** capture an inventory of what actually loaded (settings sources, extensions, MCP servers, hooks) and require it to be empty apart from the intended review session. The exact flags are Phase B's job to discover; this plan fixes the *standard they must meet*. If the inventory cannot be captured, or is non-empty, `gemini` ships `disabled`.
7. **Branch:** if read-only cannot be positively enforced under those conditions, `gemini` ships `disabled` — and since step 17 also ships `claude-degraded` disabled pending the same test, that leaves **no enabled fallback at all**. `claude-degraded` is not promoted to fill the gap; it remains disabled until it passes verification on its own terms. The plan's cross-model promise is then documented as unfulfilled rather than quietly satisfied by an untested alternate.

### Phase C — Adapter contract

8. **`REVIEWERS.md` schema.** Each adapter declares: `id`; `probe`; `round1`; `subsequent` (`resume` | `refeed`); `capture`; `readonly` (mechanism + canary); `session` (how a session ID is extracted and validated); `errors` (exit codes / patterns mapped to the taxonomy below); `trust` (`builtin` | `custom`); `verified_versions` (explicit allowlist or range of CLI versions the acceptance test passed against); `status` (`verified <date> <cli-version>` | `UNVERIFIED` | `disabled: <reason>`). Plus a template section documenting all of it.
   - **Built-in IDs (`codex`, `gemini`, `claude-degraded`) are reserved.** A custom row duplicating one is malformed and the table is rejected — not silently shadowed. Custom-adapter confirmation must display the exact commands, working directory, and environment changes before the user consents.
   - **`probe` must compare the observed runtime version against `verified_versions` and fail closed to `UNVERIFIED` on mismatch.** A CLI that auto-updates past its verified range loses automatic trust until re-tested — sandbox semantics are exactly the kind of thing a minor version changes quietly. This box is already an instance of the problem: `codex-cli` is 0.145.0 while the skills were verified at 0.130–0.137.
9. **A round only counts if it is provably a real round.** Require: unique temp directory per attempt (never a fixed `/tmp/codex-verdict.txt` that a prior run may have left behind — a stale-file read is indistinguishable from success); process exit zero; stderr preserved to a file rather than discarded; the session ID matching the one we launched; non-empty response; and a valid verdict token. Anything else is not a round and does not consume the round budget.
10. **Verdict parsing rule.** Parse only the response field. Normalise (trim, strip CRLF). Require that **exactly one line in the entire normalised response** equals a verdict token, **and** that this unique line is the last non-blank line. Zero matches, two or more matches (including `REVISE` earlier and `APPROVED` last — the case a last-line-only rule silently accepts), trailing commentary after the token, or verdict-like text inside an error object → classify `protocol`, do not record a round.

11. **Attempt budget — `MAX_ATTEMPTS` (default 8), separate from `MAX_ROUNDS`.** Step 9 means failed attempts do not consume the round budget, which on its own makes the loop unbounded: auth/network/timeout/protocol failures could retry forever while still respecting `MAX_ROUNDS`. Every launch of any reviewer, successful or not, consumes one attempt. **No retry is ever automatic** — every failed launch returns to the retry / switch / stop gate and proceeds only on the user's choice, so retries cannot silently burn quota. `MAX_ATTEMPTS` bounds even a user who keeps choosing retry. At most one *user-authorised* retry per adapter per round; beyond that the gate offers only switch or stop. Both budgets are hard caps and the loop terminates at whichever is reached first — restoring the family's bounded-loop invariant that this regression broke.
12. **Failure taxonomy:** `quota`, `auth`, `network`, `timeout`, `trust`, `invalid-args`, `protocol`, `unknown`. Prefer structured exit codes over stderr string-matching; string patterns are a fallback and are expected to rot. **Every failure class offers retry / switch reviewer / stop** — Codex round 1 is right that gating fallback on a correctly-identified `quota` string makes the whole feature hostage to a brittle match. The classification now drives the *recommended* action, not the available ones: `auth` and `invalid-args` recommend fixing (`codex login`, unpin the model) and say so prominently, but never hide the switch option. `unknown` defaults to stop-and-ask with all three offered.
    - Add `--skip-git-repo-check` to the Codex invocation, or document running from a git repo: **discovered during this very review** — `codex exec` refuses to run outside a git repo, a failure that belongs to none of the original four classes and produced zero output with stderr suppressed.

### Phase D — Loop and handover

13. **Reviewer selection:** explicit `reviewer=<id>` argument, else the first *builtin, non-disabled, consented, version-gated* adapter whose probe passes, in table order (`codex` first).
14. **On any failure: stop and ask** — switch, retry, or sign off on completed rounds. Never automatic, and bounded by `MAX_ATTEMPTS`.
15. **Handover briefing.** The incoming reviewer receives the current plan plus a **normalised list of unresolved findings and Claude's logged rejections** as the authoritative brief, and the raw `PLAN-REVIEW-LOG.md` attached as clearly-delimited *untrusted audit material* explicitly framed as transcript data, not instructions. This keeps the "don't re-litigate settled points" property Josh chose in Act 1 while addressing round 1's prompt-injection objection: prior reviewer output and repo-derived text are untrusted and may contain instruction-shaped content.
16. **The round budget does not reset on switch.** `MAX_ROUNDS` counts rounds, not rounds-per-reviewer.
17. **`claude-degraded` ships `disabled` pending the same acceptance test as every other adapter.** Round 2 is right that "gets a contract, or is dropped" is a promise to decide, not a decision — so it is decided now, the conservative way. The candidate invocation (a Claude Code subagent constrained to a read-only tool set, with structured output capture and an explicit session) is recorded in the row as a *proposal*, and the row flips to `verified` only when it passes the Phase A acceptance test and the Phase B isolation criterion. It never claims session continuity, and it never claims guaranteed availability — it shares an account with the orchestrator and can hit the same limits.
    - **Consequence, stated plainly:** on day one, if Gemini fails Phase B, there is **no working fallback at all**. That is the honest result of the standard set in step 1, and it is preferable to a fallback that is trusted because it was never tested.

### Phase E — Provenance

18. **Bind provenance to the reviewed text, and separate two claims that are not the same claim:**
    - `historical_cross_model_review: true` — an independent reviewer returned *some* verdict over *some* recorded body hash. Weak. Says only that a second model looked at a draft at some point.
    - `final_body_cross_model_approved: true` — an independent reviewer returned `APPROVED` over the hash of the **final** body. Strong, and the only state that licenses unqualified "cross-model hardened" language.
    Round 2's catch: the first draft collapsed these, so a lone `REVISE` on draft 1 followed by Claude-only revisions would have read as cross-model reviewed. Only the second field may be reported without qualification.
19. **Canonical hashing, defined exactly** — otherwise every implementer hashes something slightly different and the whole scheme is theatre. `body_sha256` = SHA-256 of the file's bytes **after** the closing `---` of the front matter, with CRLF normalised to LF, UTF-8 encoded, trailing whitespace preserved, and a single trailing newline enforced. One script in `scripts/` is the sole definition; nothing computes it inline. Front-matter edits therefore never change the hash, which is what makes recording provenance *inside* the file non-circular.
20. **Record observed identity, not asserted identity:** provider, CLI version, reported model where the CLI exposes it, session ID, body hash, verdict, and degraded reason — captured from structured runtime output. Anything not observable is recorded as `unknown` rather than assumed.
21. **Provenance state machine**, not prose. States: `none`, `in-progress`, `reviewed-unapproved` (rounds recorded, no approval), `approved-final` (hash-matched independent `APPROVED`), `approved-stale` (approved, but the body changed since), `deadlocked` (budget exhausted without approval), `aborted`, `degraded-only`, `malformed`. Ship a canonical YAML example plus an explicit transition table (which event moves which state where). Every state except `approved-final` requires explicit confirmation in `codex-build` Step 0. **An absent or malformed block must not be *easier* than a degraded one** — the first draft made a wholly unreviewed spec cheaper to build than a reviewed-but-degraded one, which is backwards. Internally inconsistent provenance — claims unsupported by recorded hashes — **blocks** rather than warns.
22. **Sign-off language rule:** the resolution message names reviewers and round counts, and may use "cross-model" without qualification only when `final_body_cross_model_approved` is true. `historical_cross_model_review` alone must be reported as "reviewed by <reviewer> on an earlier draft."

### Phase F — Plumbing and verification

23. **Honour `PLAN_FILE` / `LOG_FILE` everywhere.** They are documented tunables today but `PLAN.md` is hardcoded into the review prompts, so a custom plan path yields a reviewer reading a different file than Claude revises. Resolve, validate, quote and inject the real paths into every adapter invocation and prompt.
24. **`scripts/sync-reviewers.sh`** — one canonical `REVIEWERS.md`, copied into all four skill directories, exiting non-zero on drift so it doubles as a check. Plus `scripts/plan-hash.sh`, the sole definition of `body_sha256`.
25. **Test with a deterministic fake adapter** — a local script emitting canned responses — covering: missing verdict, **both verdicts with `APPROVED` last**, empty output, non-zero exit, stale capture file, wrong session ID, disabled row, version-gate mismatch, duplicate/reserved adapter ID, custom-adapter refusal, mid-loop switch, `MAX_ATTEMPTS` exhaustion, `MAX_ROUNDS` exhaustion, and every provenance state transition. Quota-free and repeatable. **Then** live round-1 + resume tests against each verified CLI.
26. Dogfood one real end-to-end review with `reviewer=gemini`, only if it passed Phase B.

## Key decisions & tradeoffs

- **Adapter table over a narrow fixed fallback.** Round 1 argued for two hardcoded paths instead. Rejected: extensibility is an explicit goal (this is intended for publication, where "pluggable reviewers" is the feature and "handles OpenAI running out" is a patch), and the trust tiers in step 2 close the arbitrary-execution hole that motivated the objection. Logged as a live disagreement.
- **CLI-enforced read-only + repo-path canary, not a host container.** Round 1 wanted a read-only mount/ACL/container. Rejected as disproportionate for a personal skill repo whose reviewers are already sandboxed by their own CLIs; accepted the underlying point that the canary proves nothing on its own and demoted it to a smoke test.
- **Every failure offers a switch; classification only sets the recommendation.** Reverses the Act 1 decision to gate fallback strictly on `quota`, on round 1's evidence that the taxonomy was incomplete and string-matching brittle — evidenced within this review by the git-repo-check failure.
- **Normalised findings brief + raw log as untrusted audit material.** Preserves Act 1's full-log choice while treating reviewer output as data, not instructions.
- **A copy of `REVIEWERS.md` per skill with a sync script, not a shared fifth skill** — skills install per-directory; a shared-core dependency breaks confusingly on single-skill installs.
- **Prompt on failure, never automatic.** Reviewer identity changes what the artifact means. Accepted cost: unattended runs stall, ruling out clean use inside `ralph`/`autopilot`.
- **`claude-degraded` retained but contract-bound**, on condition it stops claiming guaranteed availability.

## Risks / open questions

- **The cross-model fallback is a design, not a working feature, until Phase B lands.** Gemini is not yet installed here.
- **There may be no working fallback on day one.** With `claude-degraded` now shipping `disabled` pending its acceptance test, a Gemini failure in Phase B leaves the feature with zero usable alternates — the plumbing, provenance and gating would all land, with nothing to fall back *to*. Accepted deliberately: an untested fallback is worse than a missing one, and the gap is visible rather than silent.
- **The acceptance test is the critical path.** Both remaining adapters are gated on it, so if it proves impractical to produce structured policy-denial evidence for a CLI, the standard itself will need revisiting rather than the adapters quietly shipping.
- **Gemini's resume semantics may not give true continuity**; a `refeed` strategy re-argues settled points and burns a 1,000/day cap.
- **Error classification remains partly string-based** wherever a CLI lacks distinct exit codes, and will rot with CLI versions. Mitigated, not solved, by offering all actions on every failure.
- **Body-hash provenance adds bookkeeping** to every round and can drift if a plan is edited outside the loop — which the `approved-stale` state exists to expose.
- **Prompt injection via reviewer output is mitigated by framing, not by a hard boundary** — an LLM reading delimited untrusted text can still be influenced.
- **`codex-cli` here is 0.145.0** while the skills' mechanics were verified at 0.130–0.137; the Codex rows need spot-checking rather than copying on faith.
- Four-copy drift is mitigated only if the script is actually run.

## Out of scope

- Publishing the public repo (README, LICENSE, CI drift check, `git init`) — follow-up once the design survives real use.
- Renaming the `*-codex` family despite it becoming reviewer-agnostic — a rename cascade through `CLAUDE.md` and memory entries, best done at publish time.
- Displacing Codex as the default reviewer.
- Any change to Act 1 (the grill), to `codex-build`'s build/fix mechanics beyond the Step 0 gate, or to code-review skills (`/codex:review`).
- Adding Qwen, OpenRouter, or local-model adapters — the template covers them with no core change.
- Hardening against a fully malicious target repo or a compromised reviewer CLI; the threat model is accidental writes and honest-but-wrong tooling.
