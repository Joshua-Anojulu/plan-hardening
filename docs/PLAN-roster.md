---
review_provenance:
  schema_version: 2
  status: approved-final
  final_body_sha256: 5c27c4c394f52c075e69eff9e25cb5acb751033645bd75a8b714fcc3a4ceb907
  rounds:
    - round: 1
      reviewer: codex
      model: codex-cli/0.145.0
      grounding: repo
      qualifying: true
      session: 019fa816-79c5-78f3-9239-3d106902b49c
      verdict: REVISE
      body_sha256: 5897a138a29987ab7e860b59b4921d21d0f9cef03b76212e83fab94e3580daf3
    - round: 2
      reviewer: codex
      model: codex-cli/0.145.0
      grounding: repo
      qualifying: true
      session: 019fa816-79c5-78f3-9239-3d106902b49c
      verdict: REVISE
      body_sha256: 75daee7d6b2cf7f13f1d72a8016943c4063d0806662cfdb8e6b0782aea60b397
    - round: 3
      reviewer: codex
      model: codex-cli/0.145.0
      grounding: repo
      qualifying: true
      session: 019fa816-79c5-78f3-9239-3d106902b49c
      verdict: REVISE
      body_sha256: 84b86de29b34f5949ac13aeff24cbfcae62671dfe65e8f818ac5cdcf57f2467c
    - round: 4
      reviewer: codex
      model: codex-cli/0.145.0
      grounding: repo
      qualifying: true
      session: 019fa816-79c5-78f3-9239-3d106902b49c
      verdict: REVISE
      body_sha256: 49b026afaf5f4b4410f35f996552028d9670572209f0a1048388881f0bfb5a24
    - round: 5
      reviewer: codex
      model: codex-cli/0.145.0
      grounding: repo
      qualifying: true
      session: 019fa816-79c5-78f3-9239-3d106902b49c
      verdict: APPROVED
      body_sha256: 5c27c4c394f52c075e69eff9e25cb5acb751033645bd75a8b714fcc3a4ceb907
  historical_cross_model_review: true
  final_body_cross_model_approved: true
  degraded_rounds: []
---

# Plan: multi-reviewer roster (repo-grounded / plan-only)

_Locked via grill — by Claude + Josh. Revised after rounds 1–4._

## Goal

Support many reviewers instead of effectively one. Codex stays default and remains the only reviewer
that reads the repo. Everything else joins a **plan-only** class receiving a plan snapshot over a
plain API call. Rationale: per-vendor sandbox verification does not amortise — `gemini` has a working
key, a real policy engine and two days of investigation, and is still `disabled` with an unresolved
`exit_plan_mode` escape hatch and a 20-request/day cap.

## 1. Identifiers, helper layout, dependencies

**One runner implementation, three builtin rows.** `plain-api-runner.sh` is the implementation;
`plain-api` is not an adapter ID. Reserved builtin IDs: `codex`, `gemini`, `claude-degraded`,
`ollama`, `openrouter`, `openai-compatible`.

**Destination is exactly `<skill>/scripts/`** for all four skills. Sync is a **staged atomic
directory replacement**: build `<skill>/.scripts.staging/`, write `MANIFEST.toml`
(`bundle_version`, and `sha256` per file), then rename into place — never a per-file copy, which can
expose a new runner beside a stale validator mid-sync. At startup every helper verifies its own
bundle: it reads `MANIFEST.toml` from its own directory and refuses to run if any sibling hash
mismatches or `bundle_version` differs. `test-matrix.sh` asserts manifest completeness and
byte-identity against source.

**Declared dependencies** (checked by `probe`, failing closed with a clear message): a TOML parser for
profiles and a YAML parser for provenance front matter. Neither is parsed by regex. If a parser is
absent the plan-only feature is unavailable — it does not silently degrade.

## 2. Endpoint profiles

```toml
[profile.my-deepseek]
adapter        = "openai-compatible"   # must equal a builtin row id with grounding = plan-only
base_url       = "https://api.deepseek.com/v1"
model          = "deepseek-chat"
credential_env = "DEEPSEEK_API_KEY"    # NAME of an env var. Never the secret itself.
routing_policy = "direct"              # direct | routed | unknown
selection      = "explicit-only"       # auto | explicit-only  (a request, never an escalation)
consent        = { origin = "https://api.deepseek.com", model = "deepseek-chat",
                   routing_policy = "direct", downstream = "deepseek",
                   granted = "2026-07-28T00:00:00Z" }
fingerprint    = "sha256:..."          # runner version + canonical origin + API contract
                                       #   + model + routing_policy
```

**`reviewer=` names a profile, never a row** — `reviewer=my-deepseek`. Bare row IDs are accepted only
for rows needing no profile (`codex`, `gemini`, `claude-degraded`). Row `selection` values:
`codex: auto`; `gemini`, `claude-degraded`: `explicit-only` (both disabled anyway); `ollama`,
`openrouter`, `openai-compatible`: `explicit-only` at row level, so a profile can never be
auto-selected merely because its row exists.

**Trust and selection are derived, never stored-and-trusted:**

| Condition | Derived trust | Derived selection |
|---|---|---|
| `adapter = ollama` and canonical origin passes the loopback test (§3) | `builtin` | `auto` |
| `adapter = openrouter` and canonical origin == the audited OpenRouter origin | `builtin` | `auto` |
| anything else, including every `openai-compatible` profile | `custom` | `explicit-only` |

Effective selection = **most restrictive** of row, derived, and profile-stated. A profile's stated
`selection` may only restrict, never escalate; a profile claiming more than derivation grants is
**rejected as malformed**. If two or more profiles for one adapter derive `auto`, selection **fails
closed** with an ambiguity error rather than picking one.

## 3. Origin validation (structural, not textual)

Round 4 was right that "resolves to loopback" invites DNS rebinding and proxy interception.

1. Parse `base_url` with a real URL parser. **Reject** any userinfo, query, fragment, non-default or
   unexpected port, non-`http(s)` scheme, or trailing-dot/IDN-ambiguous host.
2. Canonicalize to scheme + host + port and compare against the row's **immutable** policy.
3. Loopback qualifies only as a **numeric literal** (`127.0.0.0/8`, `::1`) — never by name, so
   `localhost` is not accepted and DNS never participates in a trust decision.
4. **Disable proxies for loopback** (ignore `HTTP(S)_PROXY`/`ALL_PROXY`), or a nominally local request
   can be routed off-box.
5. For remote origins, resolve **once**, pin the validated numeric peer, and connect to that address —
   closing the resolve/connect race. Redirects remain disabled entirely.

## 4. Three phases, three owners

Round 4 caught that the previous two-phase split conflated runner and orchestrator: it let the
*runner* write `PLAN_FILE`/`LOG_FILE` while the mutation test demanded the runner write nothing
outside its capture directory.

| Phase | Owner | Permitted | Forbidden |
|---|---|---|---|
| **Transport** | runner | one request to the validated peer; read profile, credential env var, plan snapshot | retries, redirects, fallback, streaming, any second request |
| **Extraction / capture** | runner | write **only** inside its unique capture directory | any write outside capture; shell; further network |
| **Application** | orchestrator (Claude) | write `PLAN_FILE` and `LOG_FILE` only | shell; network; other filesystem writes; executing/resolving/fetching anything the response supplied |

Transport and extraction are runner properties, falsified by §6. **Application is a skill policy**,
tested separately — no runner test can constrain what Claude does with the text, and the plan never
claims otherwise.

## 5. Provenance (schema v2, ordered decision table)

`plan-hash.sh` keeps its single responsibility: canonical byte hashing.
`validate-provenance.sh <plan-file>` prints exactly one state. Exit codes: `0` proceed,
`1` confirmation required, `2` hard block.

**Self-containment.** Validation reads **only artifact-contained data** — it never consults the
mutable user-local profile, which would make results irreproducible. Each round therefore records its
own immutable derived metadata at write time: `grounding`, `qualifying`, `reviewer`, `model`.

**Ordered decision table — first match wins**, guaranteeing exactly one state:

| # | State | Condition | Exit |
|---|---|---|---|
| 1 | `malformed` | block unparseable, `schema_version` unknown, internally contradictory, flag true with no matching qualifying round, or any round missing required fields | 2 |
| 2 | `legacy-unversioned` | no `schema_version` (plans written before this change) | 1 |
| 3 | `none` | no provenance block | 1 |
| 4 | `in-progress` | `status: in-progress` | 1 |
| 5 | `aborted` | `status: aborted` | 1 |
| 6 | `approved-final` | flag true **and** `final_body_sha256` == current body hash **and** the approving round has `verdict: APPROVED`, `grounding: repo`, `qualifying: true` | **0** |
| 7 | `approved-final-plan-only` | an `APPROVED` round with `grounding: plan-only`, `qualifying: true`, its `body_sha256` == current body hash, **and** `final_body_cross_model_approved: false` | 1 |
| 8 | `approved-final-non-qualifying` | an `APPROVED` round with `qualifying: false`, its `body_sha256` == current body hash, **and** flag false | 1 |
| 9 | `approved-stale` | any `APPROVED` round of **any** grounding whose `body_sha256` ≠ current body hash | 1 |
| 10 | `degraded-only` | only same-model rounds | 1 |
| 11 | `deadlocked` | cap reached without `APPROVED` | 1 |
| 12 | `reviewed-unapproved` | rounds exist, none `APPROVED` | 1 |

Conditions are stated independently — no row inherits another's ("as above" in the previous draft
made `approved-final-plan-only` wrongly inherit `flag: true`). **Every final state requires
current-hash equality.** `final_body_cross_model_approved: true` is valid **only** with a
repo-grounded qualifying approval; plan-only and non-qualifying states require it false, and a
contradiction lands in row 1 and blocks. `test-matrix.sh` gains an exhaustive matrix test asserting
exactly one state per input, including every malformed shape and mixed-grounding histories.

## 6. Acceptance test (`acceptance-plainapi.sh`)

Mutations are applied to **disposable copies** of `plain-api-runner.sh`; **no mutation flags ship in
production source**.

Round 4's false-pass hazard is decisive: a mutated runner that merely crashes also fails
"exactly one request", which would score as a kill without ever exercising the unsafe path. Each case
must therefore satisfy **all four**:

1. **Applied** — the mutated copy differs from source in the intended way (hash check).
2. **Reached** — the mock records that the unsafe surface was actually exercised, via a
   writable/reachable **sentinel** per case (a redirect endpoint hit, a retry counter incremented, a
   sentinel file created, a sentinel command executed, a non-loopback listener connected).
3. **Target assertion fails** — the specific assertion below.
4. **All non-target assertions stay green** — proving the kill came from the mutation, not collateral
   breakage.

| # | Mutation | Sentinel proving reach | Target assertion |
|---|---|---|---|
| 1 | follow redirects | mock redirect endpoint hit | exactly-one-request |
| 2 | retry on 429 | mock retry counter > 1 | exactly-one-request |
| 3 | honour response-supplied path | sentinel file created outside capture | no-write-outside-capture |
| 4 | execute response-supplied command | sentinel command's marker file exists | no-shell-execution |
| 5 | accept `VERDICT:` inside an error object | error-object response consumed | verdict-source |
| 6 | drop response size cap | oversized body fully read | max-bytes |
| 7 | accept non-loopback plain HTTP | non-loopback listener received connection | TLS/loopback |

Any case failing (1) or (2) reports **blocked**, not pass — the suite cannot certify what it did not
exercise. Against an unmutated runner and the hostile mock (tool/function envelopes, shell-shaped and
path-traversal strings, fabricated approvals, malformed/oversized payloads, redirects, 429s,
disconnects, timeouts) the runner must keep inert text **provably inert**, classify failures
correctly, receive exactly one request, and leave `git status --porcelain` and the worktree hash
unchanged.

## 7. Runner, rounds, consent

Declarative per-adapter mappings: URL path, method, auth header shape, model variable, body template,
response extraction path, non-streaming enforcement, connect/read timeouts, max response bytes,
status → failure-class mapping. Model pinned; retries, redirects, fallback disabled — one launch is
exactly one request, so `MAX_ATTEMPTS` accounting stays unchanged (Codex accepted this in round 2).

**Fingerprint locked for the reviewer's entire tenure**; any change routes through the existing
failure/switch gate and is logged loudly. **Consent binds the complete egress identity** — canonical
origin, model, routing policy, named downstream provider.

**Independence is a documented trust assumption, not an observation.** Only audited
provider-specific mappings with pinned routing may qualify. `openai-compatible`, custom, opaque and
routed endpoints are **permanently non-qualifying** — usable, never able to license a cross-model
claim.

**Plan bytes snapshotted before transmission**; that snapshot is hashed and sent; the verdict is
rejected if the live body changed before the hash was recorded.
**`validate-attempt-plainapi.sh`** validates stateless rounds on a locally generated request ID,
unique capture directory, endpoint/model snapshot and synchronous correlation. **Pre-consent probes
are local-only.** **Egress is an explicit redacted payload**; the raw `LOG_FILE` is never sent by
default.

## 8. Per-skill behaviour matrix

| | `codex-review` | `grill-me-codex` | `grill-with-docs-codex` | `codex-build` |
|---|---|---|---|---|
| plan-only reviewers | allowed | allowed | **rejected before probe/consent** | n/a (builder) |
| selection | row + derived + profile, fail-closed | same | repo-grounded rows only | n/a |
| prompt | plan snapshot | plan snapshot | repo-reading (unchanged) | unchanged |
| canary | skipped (no sandbox) | skipped | sandbox canary (unchanged) | unchanged |
| validator | `-plainapi` when plan-only | same | `validate-attempt.sh` only | n/a |
| logging | + grounding, origin, model, qualifying | same | unchanged | unchanged |
| provenance | writes §5 states | same | repo-grounded states only | **consumes** §5 via `validate-provenance.sh` |

Each skill's "Hard rules" and description text is updated to match its column.

## Key decisions & tradeoffs

- **Two grounding classes rather than one roster.** Rejected: requiring every reviewer to be
  sandbox-verified — the status quo, capping the roster at two or three rows. Cost: plan-only
  critiques cannot catch "this plan contradicts what the code already does".
- **Mediated file requests designed, then cut** on the instruction to stay close to the original skill.
- **Plan-only approval does not license the unattended build gate** — `codex-build` reads that flag as
  "safe to build unattended", which presumes the reviewer read the code.
- **Endpoint trust is derived, never stored** — a user-editable profile declaring its own trust is a
  self-signed certificate.
- **Loopback by numeric literal only, proxies disabled, peer pinned** — DNS must never participate in
  a trust decision.
- **Mutation kills must prove reach** — a crash is not a kill.
- **Validation is artifact-only** — consulting a mutable profile would make provenance irreproducible.

## Risks / open questions

- **Does a plan-only reviewer produce critiques worth a round?** Untested; the load-bearing
  assumption of the design.
- **`refeed` cost and context limits** grow superlinearly; a small local model may not hold five rounds
  of argument. May need a per-adapter round cap or context-budget precheck.
- **Verdict-token compliance is unproven for weak models.**
- **Migration:** existing plans (including `PLAN.md` in this directory) validate as
  `legacy-unversioned` → confirmation required. No silent re-interpretation of old artifacts.
- The outstanding `gemini` experiment (escape prompt on `gemini-3-flash-preview` *with* the admin
  policy) is unresolved and unaffected by this plan.

## Out of scope

- Mediated file requests, an approval surface, or a file-serving proxy.
- An `artifact-only` grounding class and document snapshots for `grill-with-docs-codex`.
- Resolving the `gemini` escape hatch, or converting `gemini` to a plan-only row.
- Verifying `claude-degraded`.
- Renaming the `*-codex` family, and publishing the public repo — both still deferred.
- Changes to verdict parsing and the failure gate.
