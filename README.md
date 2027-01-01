# Plan hardening for Claude Code

A lot of bad code starts as a bad plan that sounded fine. Three of these four add-ons for Claude Code make
a second AI, from another company, attack your plan before any code is written. The two go back and forth
until the second one approves, or until you settle it. The fourth has that other AI write the code, and
Claude checks it.

An approval means little if nobody can say later what was approved, or whether the review ever ran. So a
reviewer is kept from changing your files by a sandbox, or by being handed no tool at all, and not by a
promise. A round without evidence doesn't count, and an approval counts only for the exact text that was
approved.

![A terminal showing a real run of scripts/acceptance-plainapi.sh. Under the heading Mutations,
applied plus reached plus killed plus isolated, six mutations of the runner each pass,
named by the check that killed them: following redirects and retrying on 429 both killed by
exactly-one-request, honouring a response-supplied path killed by no-write-outside-capture,
executing a response-supplied command killed by no-shell-execution, accepting a verdict inside an
error object killed by verdict-source, and dropping the response size cap killed by max-bytes. A
seventh, accepting plain HTTP to a non-loopback address, is killed by tls-loopback. The last line
reads ACCEPTANCE PASSED, baseline safe, every mutation applied, reached, killed,
isolated.](docs/img/acceptance.png)

The picture is the test of the small program that sends a plan to an AI over the internet. (Codex and
Gemini come with programs of their own, which are tested in another way.) Seven times it breaks a copy of
that program on purpose, and each time a named check has to notice. A copy that only crashes does not
count, because then nothing shows that the check works. The test takes a few seconds, calls no AI and
costs nothing.

| Skill | Use it when |
|---|---|
| `grill-me-codex` | You have an idea. Claude interviews you until intent is locked, *then* a second model attacks the plan. |
| `grill-with-docs-codex` | The same, in a project with a `CONTEXT.md` and ADRs, so the plan gets challenged against your existing domain model. |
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
A model that says "I won't modify files" and a sandbox that won't let it look the same in the transcript,
right up until they aren't. So there is an acceptance test with a *positive control*, which proves that
writes land when they are permitted, so that "nothing was written" means something. `gemini` is recorded as
having passed on 29 July 2026. But the test as it was that day didn't recognise Gemini's refusals, so that
has to be done again. `codex`, the default, has not passed yet, as the table below says. None of this is
theoretical: Gemini's `--approval-mode plan` hands the model an `exit_plan_mode` tool, and on 29 July 2026 a
single prompt got it to leave plan mode and write to the repo. That adapter is only enabled with an admin
policy that removes the tool entirely.

**2. A round only counts if it provably happened.**
Exit zero, the session or endpoint that was launched, an answer of at least 200 characters, and exactly one
verdict token as the last line. Anything else isn't a round and doesn't consume the budget. The skills also
give every attempt a capture directory of its own, because a stale file from an earlier run reads exactly
like success.

**3. Approval is bound to a hash of the plan body.**
`final_body_cross_model_approved` means an independent, repo-grounded reviewer approved *these
bytes*. Edit the plan afterwards and `plan-hash.sh --verify` calls it `approved-stale`, and
`validate-provenance.sh`, which `codex-build` runs before it builds, no longer lets it through. The hash
excludes the front matter, so recording the result inside the file isn't circular.

## Reviewers

Two **grounding** classes. `repo` reviewers read your codebase and need a real sandbox. `plan-only`
reviewers get the plan as text over a plain API call and are never handed a tool. They are cheaper to
add, their critiques are weaker, and they cannot catch "this contradicts the code."

| Adapter | Grounding | Status |
|---|---|---|
| `codex` | repo | the default. codex-cli 0.145.0 is recorded as verified on 26 July 2026, with its writes blocked, but this adapter had no positive control yet. **0.146.0 went through the full test three times on 2 August, and every run was inconclusive.** So 0.146.0 counts as unverified and is never picked by itself |
| `gemini` | repo | recorded as verified, and **only with `--admin-policy`**; exploitable without it. See rule 1 for what that record is worth. The policy is written out inside `scripts/acceptance-readonly.sh` and does not ship as a file of its own yet |
| `openai-compatible` | plan-only | verified with one live endpoint, `gemini-3.6-flash`. It needs HTTPS, so a vLLM or LM Studio on `http://localhost` is refused. Never licenses a cross-model claim |
| `openrouter` | plan-only | verified with one free model, `nemotron-3-ultra-550b` |
| `ollama` | plan-only | unverified: local, free, private. The transport works, but neither of the two 8B models tested could both critique *and* emit the verdict token |
| `claude-degraded` | repo | disabled, unsound as specified (see below) |

Unverified and disabled rows are never auto-selected, and the loop stops rather than silently
falling through to one. A missing reviewer is a visible problem; an untested one is an invisible one.

`claude-degraded` is instructive about the standard here. A Claude subagent "restricted to read-only
tools" sounds fine until you notice the available agent types are granted *all tools except Write and
Edit*. That still includes Bash, and `echo x > file` writes perfectly well. It stays disabled.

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
variable, never a secret. Trust and selection are *derived*. A profile can ask for less, with
`selection = "explicit-only"`, and never for more: one that declares its own privilege is a self-signed
certificate.

Requirements: bash, git, `sha256sum`, Python 3.11+ with PyYAML. Then what the adapter of your choice needs:
the `codex` CLI, signed in, or the `gemini` CLI with Node and an API key, or an API key alone, or Ollama
running on the same computer.

## Tests

```bash
scripts/test-matrix.sh            # 55 mechanical tests, no API calls, no quota
scripts/sync-reviewers.sh --check # the four skills in this repository carry the same files
scripts/test-install.sh           # the install block above without its clone, run into a throwaway HOME
scripts/acceptance-readonly.sh <adapter>   # sandbox proof for a repo reviewer
scripts/acceptance-plainapi.sh             # mutation proof for the plan-only runner
```

GitHub runs all of them on Linux and on Windows at every push, except `acceptance-readonly.sh`. That one
needs a reviewer CLI that is signed in, so it only runs by hand.

The acceptance tests are the interesting ones. Both exist in their current form because earlier versions of
them passed while proving nothing. `acceptance-plainapi.sh` changes a copy of the shipping runner in seven
ways, and each change has to be **applied, reached and killed**: really in the copy, really run, and noticed
by the check that is meant for it. `acceptance-readonly.sh` has its positive control because an earlier form
of it gave five false passes.

`test-install.sh` is there for a duller reason. On 30 July 2026 the four skills moved from the
repository root into `skills/`, and the install block in this README went on copying them from the root
until 31 December. `cp` prints its failure and carries on, so the lines after it succeeded, the install
looked like it had worked, and the first sign of trouble was a slash command that did not exist. The
test takes the commands out of the README itself, so the two can't drift apart like that again. The one
line it leaves out is the `git clone`.

## Limitations, stated plainly

- The record of a review is text at the top of the plan. It catches an edit made after the approval. It does
  not stop somebody who writes a false record by hand, and the gate would believe it.
- Plan-only reviewers cannot see your code, so they cannot catch a plan that contradicts it.
- The runner never lets `openai-compatible` license a cross-model claim: an endpoint's reported model is
  provider attestation, not observation, and it can simply lie.
- Free tiers are thin. Gemini's is ~20 requests/day/model, and one agent turn spends several.
- The mechanical tests run on Windows/Git Bash and Linux. macOS is unexercised. The read-only tests of
  `codex` and `gemini` were run by hand on Windows, with the versions named in `REVIEWERS.md`.
- `acceptance-readonly.sh` has two holes right now. It passes a reviewer whose read-only run stops before it
  does anything, on a used-up quota for example, because that writes nothing either. And it looks for a
  space that Gemini's output doesn't have, so it recognises neither a refusal nor a success there and calls
  both inconclusive.
- The plan-only test knows seven kinds of trouble. It does not try others, such as a redirect that is
  followed with a GET, or a certificate that should have been refused.
- This sends your plan, and for repo reviewers your code, to whichever vendor you enable. The skills
  ask for consent once per provider and bind it to the exact origin and model.

## A note on the docs/ folder

`docs/` carries the two plans behind this system and the full review argument about each: 31 findings in
five rounds on the first and 42 in five rounds on the second, with what was accepted, what was rejected
and why. It ships as evidence of the method rather than as decoration.

`docs/PLAN.md` and `docs/PLAN-roster.md` are bound to a sha256 of their own body. Tidying their wording
now, even a dash, would flip them to `approved-stale`, which is precisely the failure this project exists
to catch. So they stay as they were approved.

## License

MIT, as is upstream. See `LICENSE`. Full attribution chain in `THIRD-PARTY-NOTICES.md`:
Chase AI (Acts 2–3 and packaging), Matt Pocock (Act 1), Peter Steinberger (builder pattern).
