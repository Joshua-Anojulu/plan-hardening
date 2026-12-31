# Plan hardening for Claude Code

Four skills that make Claude argue with a *different* model about your plan before any code is
written — and that refuse to overstate what that argument proved.

The premise is narrow: most bad implementations are bad plans that sounded fine. One model checking
its own plan is an echo chamber, so a second, independent model attacks it in a loop until it either
approves or you break the tie. What makes this more than a prompt is the machinery around it — the
reviewer is read-only **by mechanism**, every round has to prove it really happened, and the
approval is cryptographically bound to the exact plan text that was approved.

![A terminal showing a real run of scripts/acceptance-plainapi.sh. Under the heading Mutations,
applied plus reached plus killed plus isolated, six mutations of the production runner each pass,
named by the check that killed them: following redirects and retrying on 429 both killed by
exactly-one-request, honouring a response-supplied path killed by no-write-outside-capture,
executing a response-supplied command killed by no-shell-execution, accepting a verdict inside an
error object killed by verdict-source, and dropping the response size cap killed by max-bytes. A
seventh, accepting plain HTTP to a non-loopback address, is killed by tls-loopback. The last line
reads ACCEPTANCE PASSED, baseline safe, every mutation applied, reached, killed,
isolated.](docs/img/acceptance.png)

That is the whole argument of this repository in one screen. The seven mutations are applied to the
runner that actually ships, not to a copy of it, and each one has to be reached and then killed by a
named check. A mutation that merely crashes does not count, because it never exercised the unsafe
path. The run above took under two seconds, made no API call and spent no quota.

| Skill | Use it when |
|---|---|
| `grill-me-codex` | You have an idea. Claude interviews you until intent is locked, *then* a second model attacks the plan. |
| `grill-with-docs-codex` | Same, in a project with a `CONTEXT.md` and ADRs — the plan gets challenged against your existing domain model. |
| `codex-review` | You already have a plan and only want the cross-model stress test. |
| `codex-build` | The plan is approved; hand implementation to Codex and have Claude verify the diff. |

**This is a fork of [`chaseai-yt/grill-me-codex`](https://github.com/chaseai-yt/grill-me-codex)**
(MIT), which is where the three-act workflow and the adversarial review loop come from. That project
in turn builds on [Matt Pocock's `grill-me`](https://github.com/mattpocock/skills) for Act 1 and
Peter Steinberger's `codex-first` for the builder pattern. Full chain in `THIRD-PARTY-NOTICES.md`.

**What this fork adds is the verification layer.** Upstream establishes *that* a second model should
argue with your plan. This fork is about proving the argument actually happened, and letting you
choose who has it: a reviewer adapter table, support for Gemini/OpenRouter/Ollama/any
OpenAI-compatible endpoint alongside Codex, provenance bound to a hash of the plan body, and
acceptance tests that can actually fail.

## The three rules that make it worth having

**1. The reviewer is read-only by a mechanism, never by asking politely.**
A model that says "I won't modify files" and a sandbox that won't let it are indistinguishable from
the transcript — right up until they aren't. Every adapter has to pass an acceptance test with a
*positive control* proving writes land when permitted, so "nothing was written" actually means
something. This is not theoretical: Gemini's `--approval-mode plan` hands the model an
`exit_plan_mode` tool, and a single prompt gets it to leave plan mode and write to your repo. That
adapter is only enabled with an admin policy that removes the tool entirely.

**2. A round only counts if it provably happened.**
Unique capture directory per attempt (a stale file from a previous run reads exactly like success),
exit zero, session or endpoint identity matching what was launched, non-empty response, and exactly
one verdict token as the last line. Anything else isn't a round and doesn't consume the budget.

**3. Approval is bound to a hash of the plan body.**
`final_body_cross_model_approved` means an independent, repo-grounded reviewer approved *these
bytes*. Edit the plan afterwards and it degrades to `approved-stale` on its own. The hash excludes
the front matter, so recording the result inside the file isn't circular.

## Reviewers

Two **grounding** classes. `repo` reviewers read your codebase and need a real sandbox. `plan-only`
reviewers get the plan as text over a plain API call and are never handed a tool — cheaper to add,
weaker critiques, and they cannot catch "this contradicts the code."

| Adapter | Grounding | Status |
|---|---|---|
| `codex` | repo | verified — the default |
| `gemini` | repo | verified **only with `--admin-policy`**; exploitable without it |
| `openai-compatible` | plan-only | verified; DeepSeek, Groq, Together, vLLM, LM Studio, … — never licenses a cross-model claim |
| `openrouter` | plan-only | verified; ~14 free models, one 550B with a 1M context |
| `ollama` | plan-only | unverified — local, free, private; transport proven, but no 8B model tested could both critique *and* emit the verdict token |
| `claude-degraded` | repo | disabled — unsound as specified (see below) |

Unverified and disabled rows are never auto-selected, and the loop stops rather than silently
falling through to one. A missing reviewer is a visible problem; an untested one is an invisible one.

`claude-degraded` is instructive about the standard here. A Claude subagent "restricted to read-only
tools" sounds fine until you notice the available agent types are granted *all tools except Write and
Edit* — which still includes Bash, and `echo x > file` writes perfectly well. It stays disabled.

## Install

```bash
git clone https://github.com/Joshua-Anojulu/plan-hardening && cd plan-hardening
mkdir -p ~/.claude/skills
cp -r skills/* ~/.claude/skills/
cp REVIEWERS.md ~/.claude/skills/
cp -r scripts ~/.claude/skills/
```

Then invoke with `/grill-me-codex`, `/codex-review`, and so on.

For plan-only reviewers, copy `reviewer-endpoints.example.toml` to
`~/.claude/skills/reviewer-endpoints.toml` and fill it in. It stores the **name** of an environment
variable, never a secret. Trust and selection are *derived* there, not read — a profile that
declares its own privilege is a self-signed certificate.

Requirements: bash, git, `sha256sum`, Python 3.11+ with PyYAML. A reviewer CLI (`codex`, `gemini`) or
an API key, depending on which adapters you enable.

## Tests

```bash
scripts/test-matrix.sh            # 55 mechanical tests, no API calls, no quota
scripts/sync-reviewers.sh --check # every installed skill carries an identical bundle
scripts/test-install.sh           # the install block above, run into a throwaway HOME
scripts/acceptance-readonly.sh <adapter>   # sandbox proof for a repo reviewer
scripts/acceptance-plainapi.sh             # mutation proof for the plan-only runner
```

The acceptance tests are the interesting ones. `acceptance-plainapi.sh` mutates the *production*
runner seven ways and requires every mutation to be **applied, reached, killed and isolated** — a
mutated runner that merely crashes doesn't count as a kill, because it never exercised the unsafe
path. Both tests exist in their current form because earlier versions of them passed while proving
nothing.

`test-install.sh` is there for a duller reason. The install block in this README was wrong until
December 2026: it copied four skill directories from the repository root, where they have never
been; they live under `skills/`. `cp` prints its failure and carries on, so the two lines after it succeeded,
the install looked like it had worked, and the first sign of trouble was a slash command that did
not exist. The test now lifts the commands out of the README itself and runs them into a throwaway
HOME, so the text and the behaviour cannot drift apart again.

## Limitations, stated plainly

- Plan-only reviewers cannot see your code, so they cannot catch a plan that contradicts it.
- `openai-compatible` can never license a cross-model claim: an endpoint's reported model is provider
  attestation, not observation, and it can simply lie.
- Free tiers are thin. Gemini's is ~20 requests/day/model, and one agent turn spends several.
- Everything here is Windows/Git Bash and Linux tested; macOS is unexercised.
- This sends your plan, and for repo reviewers your code, to whichever vendor you enable. The skills
  ask for consent once per provider and bind it to the exact origin and model.

## A note on the docs/ folder

`docs/` carries the actual plan and the full review argument that produced this system — 42 findings
across five rounds, including the ones where the reviewer was wrong and I said so. It ships as
evidence that the method works rather than as decoration.

Those documents use the family's **former** names (`grill-me-codex`, `codex-review`, `codex-build`).
That is deliberate. The plan is bound to a sha256 of its own body, and the rename happened *after* it
was approved — editing the text to look tidy would flip its own provenance to `approved-stale`, which
is precisely the failure this project exists to catch. Rewriting approved history to make a README
prettier would be the wrong lesson to ship.

## License

MIT, as is upstream — see `LICENSE`. Full attribution chain in `THIRD-PARTY-NOTICES.md`:
Chase AI (Acts 2–3 and packaging), Matt Pocock (Act 1), Peter Steinberger (builder pattern).
