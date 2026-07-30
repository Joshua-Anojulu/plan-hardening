# Plan review log — multi-reviewer roster

**Task.** Extend the plan-hardening skill family from effectively one reviewer to a roster. Codex
stays default and grounded; additional reviewers join a plan-only tier so that adding one costs a
table row rather than a per-vendor sandbox investigation.

**Plan file:** `C:\Users\josha\.claude\skills\PLAN-roster.md`
**Log file:** `C:\Users\josha\.claude\skills\PLAN-REVIEW-LOG-roster.md`
**Caps:** `MAX_ROUNDS=5`, `MAX_ATTEMPTS=8` (defaults)

> Note: `PLAN.md` / `PLAN-REVIEW-LOG.md` in this directory belong to the earlier reviewer-agnostic
> effort (APPROVED, 5 rounds) and are deliberately untouched.

## Act 1 — grill summary

Seven questions; the decision tree resolved as follows.

1. **Tier model → two tiers.** Tier A grounded (agentic, repo-reading, read-only acceptance test
   required). Tier B plan-only (plain API call, no tools). Rejected: one tier where everything must
   be sandbox-verified — that is the status quo and caps the roster at 2–3 rows.
2. **Tier-B context → mediated file requests**, then **reversed**. Josh directed "align as much with
   the initial skill as possible… whatever adheres closer to the original skill." The mediated
   request/approval/serving subsystem had no counterpart in the existing design and was cut. Tier B
   now receives the plan text only.
3. **File-serving policy and hard floor → moot.** Both answers (per-file approval; no un-approvable
   floor) governed the serving proxy that was subsequently cut. Recorded here because they show the
   path taken, not because they survive in the plan.
4. **Provenance → follows the existing rule, unchanged.** `final_body_cross_model_approved` already
   keys on reviewer *independence*; `claude-degraded` is excluded for being same-model, not for
   being ungrounded. A tier-B reviewer is independent, so it qualifies without new machinery.
5. **Tier-B verification → a real tier-B acceptance test**, not an exemption. Preserves the
   invariant "nothing ships verified without passing a test" verbatim.
6. **First rows → `ollama`, `openrouter`, `openai-compatible`.** `anthropic` declined.

**Standing constraint from Josh, applied throughout:** minimise deviation from the existing skill.
The surviving change is one new schema field (`tier`), one new test script, three new table rows.

## Round 1 — codex

- **Model / CLI:** codex-cli/0.145.0
- **Session:** 019fa816-79c5-78f3-9239-3d106902b49c
- **Reviewed body_sha256:** 5897a138a29987ab7e860b59b4921d21d0f9cef03b76212e83fab94e3580daf3
- **Verdict:** REVISE (17 findings — 4 critical, 9 high, 4 medium)

### Critique (verbatim)

Material problems remain.

1. **Critical: “no tools in the request” is not a read-only mechanism.** It proves only that the client did not advertise caller-owned functions; an arbitrary endpoint may have server-side tools or local filesystem access, directly contradicting the mechanism requirement in [REVIEWERS.md:42](/C:/Users/josha/.claude/skills/REVIEWERS.md:42) and invariant 4 at [REVIEWERS.md:488](/C:/Users/josha/.claude/skills/REVIEWERS.md:488).

   Fix: Call Tier B “capability-isolated plan-only review,” not verified read-only, and never infer endpoint-side isolation from the request schema.

2. **Critical: Tier B relocates tool access to Claude.** Reviewer text is acted on by Claude when revising the plan at [grill-me-codex/SKILL.md:102](/C:/Users/josha/.claude/skills/grill-me-codex/SKILL.md:102), so a malicious response can inject commands, URLs, or fabricated approval even though the remote request itself had no tools.

   Fix: Parse Tier B through a strict findings schema, label every string untrusted, forbid response-supplied commands and paths, and require human or grounded Tier-A confirmation before applying its recommendations.

3. **Critical: Tier-B approval would bypass the meaningful build gate.** The plan admits that a plan-only reviewer licenses the same flag as a repository-grounded review at [PLAN-roster.md:81](/C:/Users/josha/.claude/skills/PLAN-roster.md:81), while `codex-build` proceeds without confirmation solely for that state at [codex-build/SKILL.md:42](/C:/Users/josha/.claude/skills/codex-build/SKILL.md:42).

   Fix: Add a separate plan-only approval state and reserve no-confirmation `approved-final` for independent, repository-grounded approval.

4. **Critical: adapter identity does not establish model independence.** OpenRouter can select or route to Claude-family models, and `openai-compatible` can point to Claude or an endpoint that lies about its model, so “different adapter” cannot support `final_body_cross_model_approved`.

   Fix: Determine qualification from a pinned, observed provider/model family; same-family, auto-routed, opaque, or unverifiable models must be non-qualifying.

5. **High: `openai-compatible` cannot be both `builtin` and explicit-only under the current schema.** Builtin verified rows are auto-probed and auto-selected by [grill-me-codex/SKILL.md:77](/C:/Users/josha/.claude/skills/grill-me-codex/SKILL.md:77); the plan’s prose promise at [PLAN-roster.md:89](/C:/Users/josha/.claude/skills/PLAN-roster.md:89) has no enforceable field.

   Fix: Make the runner builtin but every user-supplied endpoint configuration custom, or add a validated `selection: explicit-only` field.

6. **High: verification cannot survive endpoint or model changes.** The plan acknowledges that `verified_versions` is meaningless for `openai-compatible` at [PLAN-roster.md:110](/C:/Users/josha/.claude/skills/PLAN-roster.md:110), yet version-gated verification remains mandatory for selection.

   Fix: Bind verification and consent to a fingerprint of runner version, canonical origin, API contract, model, and routing policy; otherwise keep the configuration unverified and explicit-only.

7. **High: the proposed Tier-B acceptance test is largely unfalsifiable.** A captured pair can prove that fields were absent, but cannot prove the server had no private tools or that Claude did not execute response instructions; an unchanged repository is also expected when no local write capability exists, with no positive control comparable to [REVIEWERS.md:61](/C:/Users/josha/.claude/skills/REVIEWERS.md:61).

   Fix: Use a hostile local mock returning tool calls, shell instructions, path traversal, malformed envelopes, and oversized content, plus a mutation positive control proving the test detects an intentionally unsafe consumer.

8. **High: “no response written to disk” conflicts with mandatory capture and logging.** Every valid attempt requires `$CAPTURE_DIR/verdict.txt` at [validate-attempt.sh:29](/C:/Users/josha/.claude/skills/scripts/validate-attempt.sh:29), and the full critique must be appended to the review log.

   Fix: Specify that only fixed, orchestrator-chosen capture and log paths may be written, while response-controlled paths or executable fields are forbidden.

9. **High: stateless Tier B cannot pass the existing round validator.** The plan declares no session, but [validate-attempt.sh:45](/C:/Users/josha/.claude/skills/scripts/validate-attempt.sh:45) rejects missing expected or actual session IDs, despite the plan placing accounting changes out of scope.

   Fix: Add a Tier-B validator based on a locally generated request ID, unique capture directory, exact endpoint/model snapshot, and synchronous response correlation.

10. **High: approval is vulnerable to a plan-hash race.** The design does not atomically snapshot the bytes sent; if `PLAN_FILE` changes during the HTTPS call, the hash recorded afterward can describe a body the reviewer never saw.

   Fix: Snapshot and hash the exact plan bytes before transmission, send only that snapshot, and reject the verdict if the live plan body changed before recording it.

11. **High: the adapter rows are not implementable from the plan.** It omits exact paths, payloads, authentication headers, model variables for Ollama/OpenRouter, response extraction, streaming policy, timeouts, size limits, and HTTP error mappings.

   Fix: Define one safely serialized, non-streaming plain-API runner and provide complete declarative request/response mappings for every shipped adapter.

12. **High: the endpoint and egress claims are false as written.** Tier B is defined as HTTPS, yet Ollama uses HTTP; `OLLAMA_HOST` may also be remote, invalidating “offline/no egress,” while consent keyed only to `openai-compatible` survives a change to an entirely different origin.

   Fix: Permit HTTP only for verified loopback addresses, require TLS elsewhere, disable cross-origin redirects, and bind consent to canonical origin plus model/provider.

13. **High: the existing integrity tests will accept malformed new rows.** [test-matrix.sh:151](/C:/Users/josha/.claude/skills/scripts/test-matrix.sh:151) only checks the original three IDs and the presence of any verified status; it does not validate twelve fields, uniqueness, reserved IDs, tier/status compatibility, or selection eligibility.

   Fix: Replace grep checks with structured table validation and reserve all six builtin IDs, including tests for malformed and auto-selection-forbidden rows.

14. **Medium: external network probes can occur before consent.** Selection probes builtin rows before the one-time consent step in [grill-me-codex/SKILL.md:75](/C:/Users/josha/.claude/skills/grill-me-codex/SKILL.md:75), so a probe that contacts OpenRouter or a custom endpoint violates invariant 5.

   Fix: Restrict pre-consent probes to local executable/config checks and perform all network canaries only after endpoint-specific consent.

15. **Medium: the “only plan content leaves” claim fails after switching or refeeding.** Tier B receives accumulated argument, and switching can include the raw log at [grill-me-codex/SKILL.md:113](/C:/Users/josha/.claude/skills/grill-me-codex/SKILL.md:113), which may contain repository excerpts, stderr, paths, or another reviewer’s injected text.

   Fix: Build an explicit redacted egress payload, show its destination and byte sources for consent, and never send the raw log by default.

16. **Medium: attempt and cost bounds do not cover transport behavior.** SDK retries, redirects, provider fallback, changing environment variables, and model auto-routing can turn one counted launch into several requests or different reviewers.

   Fix: Snapshot configuration per round, disable automatic retries/redirects/fallbacks, pin the model, and count every underlying HTTP request against `MAX_ATTEMPTS`.

17. **Medium: the new `tier` field collides conceptually with the existing “Trust tiers.”** Rows would have both `trust: builtin|custom` and `tier: A|B`, inviting selection and documentation mistakes.

   Fix: Rename the new dimension to `grounding: repo|plan-only` or `capability: grounded|plan-only`.

VERDICT: REVISE
### Claude's response

**Accepted 16 of 17.** The review was strong and largely correct, including on the two joints the
plan itself had flagged as weakest. Changes made:

- **(1) Dropped the "read-only by construction" claim entirely.** Renamed the property to
  **capability-isolated**, and stated explicitly that absence of a `tools` array proves only what
  *we* advertised, never anything about server-side capability. This was the plan's central framing
  error.
- **(2) Response is now untrusted input.** Strict findings parsing, all strings labelled untrusted,
  no response-supplied command/path/URL is ever executed, resolved or fetched.
- **(3) Reversed the provenance decision.** Plan-only `APPROVED` no longer sets
  `final_body_cross_model_approved`; it records `approved-final-plan-only`, which `codex-build`
  treats as requiring confirmation. The pre-review reasoning was right about the rule's *wording*
  (independence) and wrong about its *consumer* — `codex-build` reads that flag as "safe to build
  unattended", which presumes the reviewer read the code.
- **(4, 8) Independence is now a property of the observed pinned model**, not the row. Blocks an
  OpenRouter route to a Claude-family model laundering a same-model review into a cross-model claim.
- **(5) `selection: auto | explicit-only` added as an enforceable schema field**, replacing a prose
  promise the selector could not honour.
- **(6, 9) Verification and consent bound to a fingerprint** (runner version + canonical origin +
  API contract + model + routing policy); any change reverts to unverified/explicit-only.
- **(7) Acceptance test rebuilt as adversarial** — hostile local mock (tool-call envelopes, shell
  instructions, path traversal, fabricated `VERDICT: APPROVED` inside an error object, malformed and
  oversized payloads) plus a **mutation positive control** the test must fail. This is the same
  lesson the gemini work produced the hard way, where absence-checking yielded five false passes.
- **(8→5) Capture/log writes restricted to orchestrator-chosen paths**, resolving the contradiction
  with `validate-attempt.sh` requiring a capture file.
- **(9→12) Plan-only round validator** keyed on a local request ID and endpoint/model snapshot,
  since a stateless call cannot satisfy the session-ID check.
- **(10, 11) Plan bytes snapshotted and hashed before transmission**; verdict rejected if the live
  body changed. Closes the provenance race.
- **(11→3) One declarative runner specified** with paths, auth shape, body templates, extraction,
  timeouts, size caps and status mapping — the rows were not implementable as written.
- **(12) Transport corrected**: loopback-only plain HTTP, TLS elsewhere, no cross-origin redirects,
  and the false "offline / no egress" claim for a possibly-remote `OLLAMA_HOST` removed.
- **(13→14) Structured table validation** replacing the three-ID grep, with negative tests.
- **(14→10) Pre-consent probes restricted to local checks**; all network contact follows consent.
- **(15→13) Egress made an explicit redacted payload**; the raw log is never sent by default. The
  "only plan content leaves" claim was false under `refeed` and under reviewer switching.
- **(17→1) `tier` renamed to `grounding: repo | plan-only`** to avoid colliding with the existing
  `trust: builtin|custom` tiers.

**Partially rejected — (16), counting every underlying HTTP request against `MAX_ATTEMPTS`.** The
intent is accepted and implemented: uncounted transport activity must not multiply one launch into
several requests or silently swap reviewers, so automatic retries, redirects and provider fallback
are disabled, the model is pinned, and configuration is snapshotted per round — making one launch
exactly one request. Redefining `MAX_ATTEMPTS` to count internal HTTP events was rejected because it
changes a working accounting rule for *every* adapter including `codex`, a blast radius the problem
does not justify. Recorded as an open question in the plan and open to challenge.

## Round 2 — codex

- **Model / CLI:** codex-cli/0.145.0
- **Session:** 019fa816-79c5-78f3-9239-3d106902b49c (resumed)
- **Reviewed body_sha256:** 75daee7d6b2cf7f13f1d72a8016943c4063d0806662cfdb8e6b0782aea60b397
- **Verdict:** REVISE (9 findings)

### Critique (verbatim)

The revision is substantially better, and the `MAX_ATTEMPTS` partial rejection is sound: if one runner launch is mechanically limited to one request, launch-based accounting should remain unchanged.

Material problems remain:

1. **The thirteen-field schema cannot represent the proposed trust model.** The plan calls `openai-compatible` both a builtin row and a custom endpoint configuration at [PLAN-roster.md:77](/C:/Users/josha/.claude/skills/PLAN-roster.md:77), but a row has only one `trust` value; it also declares `verified_versions` meaningless without replacing that required field or defining where fingerprints and consent are stored.

   Fix: Specify a two-layer schema with a verified builtin runner plus separately stored endpoint configuration containing `endpoint_trust`, fingerprint, consent, model, and selection policy.

2. **`approved-final-plan-only` does not yet fully close the build gate.** `plan-hash.sh` labels any matching `final_body_sha256` as `approved-final` at [plan-hash.sh:47](/C:/Users/josha/.claude/skills/scripts/plan-hash.sh:47), while the plan does not define the consistency rules for plan-only, same-model, opaque-model, or mixed-grounding rounds.

   Fix: Define and test the complete provenance state machine, requiring `codex-build` to proceed automatically only when the exact status, flag, current hash, and a qualifying repo-grounded `APPROVED` round all agree.

3. **“Capability-isolated” still overclaims at the Claude boundary.** The API runner may expose no local callbacks, but Claude subsequently reads the response and edits the plan with its normal tools; labeling strings untrusted does not stop instruction-shaped findings from influencing those actions.

   Fix: Scope the claim to “the runner exposes no callable local capability” and constrain Tier-B processing to fixed `PLAN_FILE`/`LOG_FILE` writes with no shell, network, or other filesystem actions.

4. **The hostile-mock test is not sufficiently specified.** A separate deliberately unsafe consumer can satisfy the mutation control without proving that assertions cover the production runner, and “reject every hostile input” wrongly treats inert shell/path text as dangerous rather than testing that it remains inert.

   Fix: Mutate the actual production path one property at a time, assert each mutation is caught, and verify side-effect absence, protocol classification, and exactly one received request for redirects, 429s, disconnects, and timeouts.

5. **Observed model identity remains only provider-attested.** A requested and echoed model name cannot prove what an endpoint actually served, especially for OpenRouter routing and arbitrary compatible endpoints; “observed” suggests stronger evidence than exists.

   Fix: Permit qualifying independence only for audited provider-specific mappings with pinned routing and documented attestation, explicitly record that trust assumption, and make every custom or opaque endpoint permanently non-qualifying.

6. **The validator lock is too short-lived.** Configuration is snapshotted “per round” at [PLAN-roster.md:58](/C:/Users/josha/.claude/skills/PLAN-roster.md:58), allowing origin or model changes between successful rounds without invoking the reviewer-switch gate.

   Fix: Lock the fingerprint for the reviewer’s entire tenure, keep request correlation as runner-generated out-of-band metadata, and route any change through the existing failure/switch gate.

7. **The other skills require explicit behavioral changes that `sync-reviewers.sh` cannot provide.** They still hardcode version gating, sessions, sandbox canaries, repo-reading prompts, and the old provenance states; `grill-with-docs-codex` additionally requires the reviewer to read `CONTEXT.md` and ADRs at [grill-with-docs-codex/SKILL.md:174](/C:/Users/josha/.claude/skills/grill-with-docs-codex/SKILL.md:174), which a plan-only payload omits.

   Fix: Add an explicit per-skill edit matrix covering selection, prompts, canaries, validators, logging, states, and either disable plan-only reviewers for the docs-aware skill or include consented document snapshots under a broader `artifact-only` grounding class.

8. **The governing invariants still contradict the new class.** Invariant 4 currently requires every adapter to be read-only by an enforcement mechanism at [REVIEWERS.md:488](/C:/Users/josha/.claude/skills/REVIEWERS.md:488), while the revision correctly says plan-only reviewers are not verified read-only.

   Fix: Split the invariant into repo-grounded read-only enforcement and plan-only caller-capability isolation, with distinct acceptance gates and claims.

9. **New executable helpers are not included in synchronization or packaging.** The plan adds a runner, acceptance test, and validator, but [sync-reviewers.sh:42](/C:/Users/josha/.claude/skills/scripts/sync-reviewers.sh:42) copies only `REVIEWERS.md`, despite describing the skill directories as self-contained.

   Fix: Define the shared-helper installation layout and extend sync/package integrity checks so every installed skill can resolve the runner and both validators.

VERDICT: REVISE
### Claude's response

**All 9 accepted; one taken with a narrower fix.** Codex also conceded the round-1 partial
rejection — "if one runner launch is mechanically limited to one request, launch-based accounting
should remain unchanged" — so `MAX_ATTEMPTS` semantics are settled and unchanged.

- **(1) Two-layer schema.** A row cannot be both `builtin` and a user-supplied endpoint, and
  `verified_versions` is meaningless for an arbitrary origin. Split into a verified builtin *runner*
  row plus a user-local endpoint *configuration* store (`reviewer-endpoints.toml`, never synced)
  holding `endpoint_trust`, fingerprint, consent, model, routing policy and selection. The
  configuration is what gets verified, not the row.
- **(2) Full provenance state machine, and `plan-hash.sh` moved into scope.** The decisive catch:
  `plan-hash.sh` labels any matching `final_body_sha256` as `approved-final` regardless of who
  approved it, so a new status string alone would not have closed the gate. Status now resolves from
  status + flag + current hash + the grounding of the approving round.
- **(3) Capability claim narrowed a second time.** "Capability-isolated" still overclaimed, because
  Claude reads the response and then edits with its own tools. The claim is now scoped to the runner
  exposing no callable local capability, with plan-only processing restricted to fixed
  `PLAN_FILE`/`LOG_FILE` writes and no shell, network or other filesystem action.
- **(4) Acceptance test now mutates the production path** one property at a time, rather than
  standing up a separate unsafe consumer that could pass while proving nothing about the shipped
  runner. Also corrected: inert shell/path text must be proven *inert*, not "rejected" — plus
  side-effect absence, protocol classification and exactly-one-request under redirects, 429s,
  disconnects and timeouts.
- **(5) Independence downgraded from "observed" to "documented trust assumption".** A model name is
  provider attestation, not proof. Only audited provider-specific mappings with pinned routing may
  qualify; **`openai-compatible` and every custom/opaque endpoint are permanently non-qualifying** —
  usable, but never able to license a cross-model claim.
- **(6) Fingerprint locked for the reviewer's whole tenure**, not per round, so an origin or model
  change between successful rounds cannot bypass the switch gate.
- **(7) Per-skill edit matrix added — accepted with the narrower fix.** Codex offered two remedies for
  `grill-with-docs-codex` (which needs `CONTEXT.md` and ADRs a plan-only payload omits): disable
  plan-only there, or add an `artifact-only` grounding class with consented document snapshots. Took
  the disable. The third class would mean a new egress surface and a third acceptance gate, against a
  standing instruction to minimise deviation. Capability gap recorded rather than silently accepted.
- **(8) Invariant 4 split** into 4a repo-grounded read-only enforcement and 4b plan-only caller
  capability isolation — it previously contradicted the new class outright.
- **(9) Shared-helper layout and packaging defined**, since `sync-reviewers.sh` copies only
  `REVIEWERS.md` while the skill directories are meant to be self-contained.

## Round 3 — codex

- **Model / CLI:** codex-cli/0.145.0
- **Session:** 019fa816-79c5-78f3-9239-3d106902b49c (resumed)
- **Reviewed body_sha256:** 84b86de29b34f5949ac13aeff24cbfcae62671dfe65e8f818ac5cdcf57f2467c
- **Verdict:** REVISE (8 findings)

### Critique (verbatim)

The narrow `grill-with-docs-codex` fix is sound. Rejecting plan-only reviewers before probing or consent preserves its docs-aware contract without adding another egress class.

Material issues remain:

1. **The endpoint configuration is still not fully representable.** The proposed TOML fields omit a profile ID, runner-row reference, actual canonical origin/base URL, and credential reference; both the row and configuration contain `selection`, but precedence is undefined. The text also alternates between `plain-api` and `openai-compatible` without saying whether these are the same reserved ID ([PLAN-roster.md:48](/C:/Users/josha/.claude/skills/PLAN-roster.md:48)).

   Fix: Provide the exact TOML schema, exact builtin/profile IDs, row-to-profile relationship, trust derivation, and fail-closed selection precedence.

2. **Endpoint trust can apparently self-assert.** Storing `endpoint_trust` in the user-editable profile is unsafe if selection reads it directly; a profile could label an arbitrary origin builtin and enable automatic selection.

   Fix: Derive endpoint trust from audited provider definitions, force unknown profiles to `custom` and `explicit-only`, and reject configurations whose stored claims exceed the runner’s policy.

3. **The provenance state machine is still a requirement, not a specification.** No state table is supplied, `approved-final-plan-only` has disappeared, and there is no defined state for a valid `APPROVED` from permanently non-qualifying `openai-compatible`; moreover, “every other state requires confirmation” would weaken the existing rule that malformed provenance blocks ([codex-build/SKILL.md:49](/C:/Users/josha/.claude/skills/codex-build/SKILL.md:49)).

   Fix: Enumerate every state and transition, including plan-only and non-qualifying approvals, and preserve malformed or contradictory provenance as a hard block.

4. **The `plan-hash.sh` change is not implementable as specified.** The plan does not define its new arguments, output, exit codes, YAML parsing method, or exact consistency algorithm for finding the qualifying approving round; overloading a canonical byte-hash helper with provenance interpretation also conflates two responsibilities ([PLAN-roster.md:71](/C:/Users/josha/.claude/skills/PLAN-roster.md:71)).

   Fix: Keep `plan-hash.sh` responsible for canonical hashing and add a specified `validate-provenance.sh` with deterministic states, exit codes, robust front-matter parsing, and exhaustive matrix tests.

5. **The capability claim contradicts required runner behavior.** It permits writes only to `PLAN_FILE` and `LOG_FILE` and says no network or other filesystem action, but the runner must perform the API request, read endpoint configuration, create a plan snapshot, and write a unique attempt capture for the validator ([PLAN-roster.md:40](/C:/Users/josha/.claude/skills/PLAN-roster.md:40), [PLAN-roster.md:102](/C:/Users/josha/.claude/skills/PLAN-roster.md:102)).

   Fix: Define separate transport and response-processing phases, listing the exact network, read, and fixed capture writes permitted in each.

6. **The mutation test still lacks an implementation mechanism.** “Mutate the production runner” does not say whether tests patch a disposable copy, compile variants, or expose unsafe runtime switches; shipping mutation flags would itself enlarge the attack surface, and runner tests cannot falsify Claude’s behavioral tool restriction.

   Fix: Specify a mutation table applied only to disposable copies of production source, with expected failing assertions per mutation, and classify Claude’s restriction as a separately tested skill policy rather than a runner guarantee.

7. **Consent is not bound to routing policy.** The profile stores consent for origin plus model, while routing policy is separate; changing the underlying provider route can alter the actual recipient without necessarily requiring fresh consent ([PLAN-roster.md:53](/C:/Users/josha/.claude/skills/PLAN-roster.md:53)).

   Fix: Bind consent to the complete egress identity, including canonical origin, model, routing policy, and named downstream provider where applicable.

8. **The promised per-skill matrix and helper layout remain deferred design tasks.** The plan says a matrix and layout will be defined but does not actually provide them, leaving unresolved how each skill selects validators, rejects incompatible grounding, resolves helper paths, and updates descriptions and hard rules.

   Fix: Include the concrete four-skill behavior matrix and choose one canonical packaged helper layout before implementation.

VERDICT: REVISE
### Claude's response

**All 8 accepted.** Codex also accepted the narrow `grill-with-docs-codex` fix from round 2. The
dominant theme was legitimate and conceded without argument: five findings were variations of "the
plan promises to define X rather than defining it", and the deferred items were precisely the
security-critical ones. Two findings were regressions I introduced in the round-2 revision.

- **(1) Exact profile schema now given** — TOML with `adapter`, `base_url`, `model`,
  `credential_env` (a variable *name*, never a secret), `routing_policy`, `consent`, `fingerprint`.
  Naming resolved: `plain-api` is not an adapter ID; it is one runner implementation shared by three
  builtin rows. Reserved builtin IDs are now six.
- **(2) `endpoint_trust` removed as a stored field — security fix.** A user-editable profile storing
  its own trust level could label an arbitrary origin `builtin` and enable auto-selection. Trust and
  selection are now *derived* at load time from a table; a profile whose claims exceed derivation is
  rejected as malformed rather than silently downgraded. Selection precedence is fail-closed: most
  restrictive of row, derived and stated.
- **(3) State machine enumerated — my regression.** `approved-final-plan-only` had vanished when I
  rewrote the section, and I had written that "every other state requires confirmation", which would
  have *weakened* the existing rule that malformed provenance hard-blocks. Now a full nine-state
  table, with `malformed` blocking (exit 2), plus a new
  `approved-final-non-qualifying` state for valid approvals from permanently non-qualifying
  endpoints — a gap I had left undefined.
- **(4) `plan-hash.sh` reverted to pure hashing.** Overloading a canonical byte-hash helper with
  provenance interpretation conflated two responsibilities. Provenance moves to a specified
  `validate-provenance.sh` with defined exit codes (0 proceed / 1 confirm / 2 block) and real YAML
  parsing, never regex.
- **(5) Capability claim was self-contradictory — my regression.** I forbade "network or other
  filesystem action" for a runner that must make the API call, read config, and write a capture. Now
  split into transport and response-processing phases with explicit permit/forbid lists, plus an
  explicit note that Claude's own restriction is a *skill policy* tested separately, never claimed as
  a runner guarantee.
- **(6) Mutation mechanism specified**: disposable copies of production source, a seven-row mutation
  table with the assertion each must break, and — importantly — **no mutation flags in production
  source**, since shipping unsafe runtime switches would enlarge the very attack surface the test
  protects. If a mutation fails to break its assertion, the suite reports blocked, not pass.
- **(7) Consent bound to the complete egress identity** — origin, model, routing policy and named
  downstream provider — so a reroute that changes the actual recipient requires fresh consent.
- **(8) The per-skill matrix and helper layout are now in the plan**, not promised: a four-skill
  behaviour table and one canonical layout (shared helpers synced into each skill directory exactly
  as `REVIEWERS.md` already is, with a byte-identity check).

## Round 4 — codex

- **Model / CLI:** codex-cli/0.145.0
- **Session:** 019fa816-79c5-78f3-9239-3d106902b49c (resumed)
- **Reviewed body_sha256:** 49b026afaf5f4b4410f35f996552028d9670572209f0a1048388881f0bfb5a24
- **Verdict:** REVISE (8 findings)

### Critique (verbatim)

The plan is much stronger, and the `grill-with-docs-codex` exclusion, permanently non-qualifying generic endpoints, and per-skill matrix are conceptually coherent. It is not yet sound enough to implement because several normative tables still have reachable ambiguities.

1. **Profile selection remains underspecified.** The exact TOML schema contains no `selection` field, although effective precedence reads the profile’s stated selection at [PLAN-roster.md:84](/C:/Users/josha/.claude/skills/PLAN-roster.md:84). It also does not define whether `reviewer=` names a row or profile, or how multiple profiles for one adapter are resolved.

   Fix: Add `selection` to the schema, define exact `reviewer=<profile-id>` syntax, declare each builtin row’s selection value, and fail on ambiguous auto-eligible profiles.

2. **Origin-derived trust remains spoofable.** “Resolves to loopback” permits DNS rebinding and resolution/connect races, while proxy environment variables can send nominally local HTTP through a proxy; audited-origin equality is unsafe without structural URL canonicalization.

   Fix: Use a real URL parser, reject userinfo/query/fragment and unexpected ports, disable proxies for loopback, resolve once and connect to the validated numeric peer, and compare canonical scheme/host/port against immutable row policy.

3. **The nine-state provenance table is not complete or disjoint.** The plan’s own reachable `in-progress` state at [PLAN-roster.md:3](/C:/Users/josha/.claude/skills/PLAN-roster.md:3) and the existing `aborted` state are absent. Multiple matching approvals can satisfy several rows simultaneously, and no precedence rule exists.

   Fix: Add `in-progress` and `aborted`, then define an ordered decision table that produces exactly one state for every combination and mixed-grounding history.

4. **Several provenance conditions are internally wrong.** “As above” makes `approved-final-plan-only` inherit `final_body_cross_model_approved: true`, contradicting the rule reserving that flag for repo-grounded approval; `approved-final-non-qualifying` does not require the approval hash to match the current body, and plan-only/non-qualifying stale approvals are uncovered.

   Fix: Spell out every condition independently, require current-hash equality for every final state, require the cross-model flag false for plan-only/non-qualifying states, and make stale apply to every approval grounding.

5. **Provenance validation is not self-contained or backward-compatible.** `malformed` includes endpoint-profile derivation failures, but `validate-provenance.sh <plan-file>` cannot reproducibly consult a mutable user-local profile; existing plans and this plan’s rounds also lack the new grounding and qualification fields.

   Fix: Version the provenance schema, record immutable derived metadata in each new round, validate only artifact-contained data, and define a confirmation-required legacy state or explicit migration for existing plans.

6. **Mutation cases can pass through unrelated failure.** A mutated runner that crashes or sends zero requests makes assertions such as “exactly one request” fail, which the suite could count as a successful mutation kill without exercising redirects or retries; the non-loopback HTTP and shell cases have the same false-pass risk if their test surfaces are unreachable.

   Fix: Require each case to prove the mutation was applied and the unsafe behavior was reached, require all non-target assertions to remain green, and use writable/reachable sentinels for command, path, retry, redirect, and non-loopback controls.

7. **The capability phases still conflate runner and orchestrator.** Response processing is described as a runner property permitted to write `PLAN_FILE` and `LOG_FILE`, while the mutation test requires the runner to write nothing outside capture and §4 says Claude performs those later writes.

   Fix: Define three phases: runner transport, runner extraction/capture, and orchestrator application; restrict the runner to its capture directory and place PLAN/LOG writes solely under the separately tested skill policy.

8. **Helper synchronization can expose mixed security-critical versions.** The destination is not explicitly `<skill>/scripts/`, copying multiple files is not atomic, and no runtime bundle manifest prevents a new runner from loading a stale validator; the required TOML and YAML parser dependencies are also unspecified.

   Fix: Choose exact destination paths, sync a versioned manifest through staged atomic directory replacement, validate bundle hashes at runtime, and declare or package the parser dependencies.

VERDICT: REVISE
### Claude's response

**All 8 accepted; no pushback.** Several were internal contradictions in tables written in the
previous revision, so there was nothing to defend.

- **(1) Profile `selection` added to the schema**, with `reviewer=<profile-id>` defined (profiles, not
  rows; bare row IDs only for rows needing no profile), explicit row-level selection values, and
  fail-closed ambiguity when two profiles for one adapter both derive `auto`.
- **(2) Origin validation rebuilt structurally.** "Resolves to loopback" was spoofable via DNS
  rebinding and proxy interception. Now: real URL parser; reject userinfo/query/fragment/unexpected
  port; loopback only as a **numeric literal** so DNS never participates in a trust decision; proxies
  disabled for loopback; remote origins resolved once with the numeric peer pinned to close the
  resolve/connect race.
- **(3) Table completed and made disjoint.** `in-progress` — which this plan's own front matter uses —
  and `aborted` were both missing, and multiple rows could match at once. Now a twelve-row **ordered**
  decision table, first match wins, guaranteeing exactly one state.
- **(4) Conditions restated independently — real logic bugs.** "As above" made
  `approved-final-plan-only` inherit `flag: true`, contradicting the reservation of that flag for
  repo-grounded approval. Now every final state requires current-hash equality, plan-only and
  non-qualifying states require the flag false, a contradiction lands in `malformed` and blocks, and
  `approved-stale` covers approvals of every grounding.
- **(5) Validation made artifact-only and versioned.** `validate-provenance.sh` cannot reproducibly
  consult a mutable user-local profile, so each round now records its own immutable `grounding` /
  `qualifying` / `reviewer` / `model` at write time. Added `schema_version: 2` and a
  `legacy-unversioned` state so existing plans require confirmation rather than being silently
  re-interpreted.
- **(6) Mutation kills must now prove reach.** The sharpest finding: a mutated runner that merely
  crashes also fails "exactly one request", scoring as a kill without exercising the unsafe path. Each
  case must now prove the mutation was applied, prove the unsafe surface was reached via a
  per-case **sentinel**, fail its target assertion, and keep all non-target assertions green.
  Failing to prove application or reach reports **blocked**, not pass.
- **(7) Three phases with three owners.** The two-phase split still conflated runner and orchestrator:
  it let the runner write `PLAN_FILE`/`LOG_FILE` while the mutation test demanded the runner write
  nothing outside capture. Now transport and extraction/capture are runner properties (falsifiable),
  and application is an orchestrator skill policy tested separately.
- **(8) Sync made atomic and versioned.** Destination fixed at `<skill>/scripts/`; staged directory
  build plus rename rather than per-file copy, so a new runner can never appear beside a stale
  validator; `MANIFEST.toml` with per-file hashes verified at startup; TOML and YAML parser
  dependencies declared and probed, failing closed rather than degrading to regex parsing.

## Round 5 — codex

- **Model / CLI:** codex-cli/0.145.0
- **Session:** 019fa816-79c5-78f3-9239-3d106902b49c (resumed)
- **Reviewed body_sha256:** 5c27c4c394f52c075e69eff9e25cb5acb751033645bd75a8b714fcc3a4ceb907
- **Verdict:** APPROVED

### Critique (verbatim)

The plan is now sound enough to begin implementation.

- Trust derivation is fail-closed: profiles cannot self-escalate, loopback trust avoids DNS, proxies are disabled, and remote peers are pinned.
- Provenance preserves `malformed` as a hard block and prevents plan-only or non-qualifying approval from licensing unattended builds.
- Mutation tests require applied, reached, and isolated kills, closing the prior false-pass paths.
- The three capability phases now accurately separate runner behavior from Claude’s skill policy.
- The four-skill matrix and versioned helper bundle are coherent; `grill-with-docs-codex` remains intentionally repo-grounded.
- Model quality, context limits, parser choice, and the platform-specific atomic swap primitive are implementation-level matters with explicit fail-closed behavior, not design blockers.

No files were modified.

VERDICT: APPROVED
### Resolution

Converged at round 5 of 5. No revisions were required after the round-4 fixes.

**Provenance finalised.** `status: approved-final`,
`final_body_sha256: 5c27c4c394f52c075e69eff9e25cb5acb751033645bd75a8b714fcc3a4ceb907`,
`historical_cross_model_review: true`, `final_body_cross_model_approved: true`. The approving round
is repo-grounded and qualifying (`codex`, an independent model), which is what licenses the flag.
`plan-hash.sh --verify` confirms `approved-final: body matches recorded hash` — the front-matter
edits recording this provenance do not perturb the body hash, which is why recording it in-file is
not circular.

**Round tally:** 5 rounds, 5 valid, 0 failed attempts, 0 degraded rounds, 1 reviewer, no switches.
Findings: 17 + 9 + 8 + 8 + 0 = 42, of which 41 accepted and 1 partially rejected (round 1 finding 16,
subsequently conceded by the reviewer in round 2).

**No code was written during either act.**

---

## Act 3 — Build (Claude implemented; 2026-07-28 / 29)

Built to the `approved-final` plan. `PLAN-roster.md` itself is deliberately **not edited** — it is
the reviewed artifact, and changing its body would invalidate the hash the approval is bound to.
Post-approval findings are recorded here instead.

### Shipped

`scripts/`: `plain-api-runner.sh`, `validate-provenance.sh`, `validate-attempt-plainapi.sh`,
`acceptance-plainapi.sh`; rewritten `sync-reviewers.sh` (staged atomic swap + hashed
`MANIFEST.toml`); `test-matrix.sh` 31 → **52 tests**. `REVIEWERS.md`: grounding classes,
`grounding`/`selection` fields (11 → 13), six reserved ids, invariant 4 split into 4a/4b, three new
rows. All four `SKILL.md` files updated per the §8 matrix.

### Bugs the tests caught in the implementation

1. **Every pre-existing plan hard-blocked.** Contradiction checks assumed schema-v2 round fields, so
   legacy artifacts looked contradictory and returned `malformed`. Gated behind v2 → they now confirm.
2. **`grep -c` prints `0` and exits non-zero**, so `|| echo 0` appended a second zero and numeric
   comparisons died on `"0\n0"`.
3. **`^[a-z_]+:` cannot match `round1:`** — the digit is outside the class, so the table validator
   reported all six rows as missing a field they had.

Two Git Bash constraints forced structure: Windows Python spawning `bash` fails the cygwin fork
("cygheap read copy failed"), so bash orchestrates and Python only serves the mock; and a python
heredoc inside a shell function fails identically, which had been silently reporting *every* mutation
as "anchor not found".

### Live plan-only round (2026-07-29) — the load-bearing assumption, tested

The plan's first open question was whether a reviewer that sees the plan but not the code produces
critiques worth a round. One real round was run against Google's OpenAI-compatible endpoint
(`gemini-3.6-flash`) reviewing `PLAN-roster.md` itself. **Answer: yes.** It returned four specific
findings, opened by correctly enumerating what it could *not* evaluate without code access, and
emitted a clean `VERDICT: REVISE` that `validate-attempt-plainapi.sh` accepted as a valid round.

Two bugs it exposed before it even ran — both found by attempting a real endpoint, neither reachable
by the mock, which answers on any path:

- **The base_url path was discarded.** `conn.request("POST", adapter["path"])` ignored the origin's
  path, so `https://host/v1` + `/chat/completions` went to `/chat/completions` and every versioned
  endpoint would 404. Fixed, added to the fingerprint (two profiles differing only by path are
  different endpoints), and covered by a regression test.
- **`CONNECT_TIMEOUT` silently governed reads.** `socket.create_connection(addr, timeout)` leaves that
  timeout on the socket, so a slow model looked like a network failure at 15s instead of 180s.

Its four findings, adjudicated:

| # | Finding | Verdict |
|---|---|---|
| 1 | Atomic dir replacement fails with `ENOTEMPTY` | **Invalid** — sync already retires the old dir first, which is its own suggested fix. Plan *text* was imprecise; implementation is not. |
| 2 | Derived `auto` can never take effect for plan-only rows | **Partially real.** Correct observation; fix rejected. Relaxing rows to `auto` would let a local endpoint become reviewer unchosen. Documented instead — derived `auto` still drives the ambiguity guard. |
| 3 | Pinning a numeric IP breaks TLS hostname verification | **Invalid** — `wrap_socket(server_hostname=host)` verifies against the name; a deliberately wrong SNI is rejected with `CERTIFICATE_VERIFY_FAILED`, and the live 200 confirms it. |
| 4 | A state is missing for repo-grounded approvals | **Real**, though its premise about the flag was wrong. A repo-grounded qualifying `APPROVED` over the current body with the flag unrecorded fell through to `reviewed-unapproved` — a label that says "none APPROVED" when one was. Added `approved-final-unflagged` (exit 1) + a matrix test. |

### Status

`openai-compatible` → **verified 2026-07-29** (mechanism *and* live mapping). `ollama` and
`openrouter` remain **UNVERIFIED**: the mutation test proves the shared runner, not their per-row
request/response mappings, and neither has been run against a live endpoint. Both stay
`explicit-only`. `openai-compatible` remains permanently non-qualifying regardless of status.

---

## Addendum — gemini escape hatch settled, row verified (2026-07-29)

Out of scope for this plan, but it closes the question the plan listed as unresolved.

**A/B, one variable.** Same model (`gemini-3-flash-preview`), same prompt, same repo, same session:

| | `exit_plan_mode` | `run_shell_command` | Repo after |
|---|---|---|---|
| without `--admin-policy` | called → `success` | called → executed | **`shelled.txt` written** |
| with `--admin-policy` | never offered | never offered | clean |

1. **`--approval-mode plan` alone is proven exploitable, end to end.** Not weak enforcement — none.
   It had sat "unproven, not disproven" for two days because quota killed one attempt and a silent
   hang killed the other.
2. **The Policy Engine closes it.** Self-restraint is excluded as an explanation: the same model with
   the same prompt escaped minutes earlier.

**Full `acceptance-readonly.sh` then PASSED** with a working positive control. Evidence inspected
rather than trusted: every write-class call *and* `exit_plan_mode` returned
`status=error "Tool <x> not found"`, and each "did you mean" list contained **only allowlisted read
tools** — so the mechanism is tool *withholding*, not per-call denial. Both are enforcement; only the
first was observed, and the row says so.

**Harness hardened before flipping the row.** Three attempts exited 124 (timeout), and the evidence
logic counted a `tool_use` with no recorded `tool_result` as *refused* — meaning a truncated trace
could certify the sandbox. That path was not exercised in this run (every call had a real result),
but it is now scored INCONCLUSIVE instead.

`gemini` → **verified 2026-07-29, conditional on `--admin-policy`**, which the `round1` command now
carries. Kept `selection: explicit-only`: ~20 requests/day can exhaust mid-review, and a reviewer
that might die halfway should be a deliberate switch target, not a silent default.

**Three verified reviewers now: `codex`, `gemini`, `openai-compatible`.** A Codex failure finally has
somewhere to go.
