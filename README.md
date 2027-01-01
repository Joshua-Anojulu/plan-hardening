# Plan hardening for Claude Code

**Before Claude writes any code, a second AI from another company takes the plan apart.** A lot of bad code starts as a
bad plan that sounded fine. The two go back and forth until the second one approves, or until you settle it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/rounds-dark.svg">
  <img src="docs/img/rounds-light.svg" alt="How many problems the second AI found in two real plans, round after round. In the first plan 17, 10, 3 and 1, then it approved in round 5. In the second 17, 9, 8 and 8, then it approved in round 5. Each approval is sealed with a fingerprint of the plan.">
</picture>

*Two real plans, the ones this project was built from. OpenAI's Codex found 17 problems in each of them in the first round,
and none any more in the fifth. The [whole argument](docs/PLAN-REVIEW-LOG.md) about [both](docs/PLAN-REVIEW-LOG-roster.md) is kept.*

An approval is worth little if nobody can say later what was approved, or whether the review ever ran. So three rules hold:

1. **The reviewer can't change your files.** A sandbox stops it, or it gets no tool at all. Its word isn't enough.
2. **A round without evidence isn't a round.** It needs a trace of the call itself (for Codex and Gemini the session they
   started), an answer of some length, and one clear verdict at the end.
3. **An approval is sealed.** It holds for the exact text that was approved. Change a word of the plan, and it counts as
   not approved.

## The four add-ons

| | Use it when |
|---|---|
| `grill-me-codex` | You have an idea. Claude asks you questions until the plan is clear, and then the second AI attacks it. |
| `grill-with-docs-codex` | The same, in a project that has written down its terms (`CONTEXT.md`) and its decisions. |
| `codex-review` | You already have a plan. |
| `codex-build` | The plan is approved. Now the other AI writes the code, and Claude checks it. |

This is a fork of [`chaseai-yt/grill-me-codex`](https://github.com/chaseai-yt/grill-me-codex), which has the skills and the
argument between the two AIs. What I added is everything that makes an approval worth something: the three rules and the
tests behind them, and a choice of reviewers.

## Who can review

A reviewer that reads your code needs a real sandbox. One that only gets the text of the plan needs none, but it can't see
when the plan contradicts the code.

| Reviewer | Reads your code | What has been tested |
|---|---|---|
| `codex` | yes | The first choice. Version 0.145.0 is on record as tested on 26 July 2026: it couldn't write, but there was no check yet that the test would have noticed. Version 0.146.0 went through the full test three times on 2 August, without a clear result each time. So 0.146 and newer are never chosen by themselves. You have to ask for them with `reviewer=codex`. Older ones, from 0.130 on, are let in without a test of their own |
| `gemini` | yes | On record as tested on 29 July 2026, and only with a policy that takes its tools away. Without it a single prompt got it to leave its plan mode and write. The test didn't recognise Gemini's refusals that day. It does now, but nobody has run it on the real Gemini since |
| `openai-compatible` | no | One live address, `gemini-3.6-flash` at Google. It needs HTTPS with a certificate that Python trusts, so the usual server on your own computer is refused |
| `openrouter` | no | One free model, `nemotron-3-ultra-550b` |
| `ollama` | no | The way there works. Neither of the two small models that were tried could both criticise a plan and give a clear verdict |

A reviewer that hasn't passed is never chosen by itself, and neither is a version outside its range on record. The loop stops
and says so, because a reviewer that is missing is a visible problem and one that wasn't tested is an invisible one. That is
also why Claude can't review its own plan here: its "read-only" helpers still have a shell, and `echo x > file` writes
perfectly well. `REVIEWERS.md` has the details.

## Install

```bash
git clone https://github.com/Joshua-Anojulu/plan-hardening && cd plan-hardening
mkdir -p ~/.claude/skills
cp -r skills/* ~/.claude/skills/
cp REVIEWERS.md ~/.claude/skills/
cp -r scripts ~/.claude/skills/
```

Then type `/grill-me-codex`, `/codex-review` and so on in Claude Code. You need bash, git, `sha256sum` and Python 3.11 or
newer with PyYAML, and what your reviewer needs: the `codex` program, signed in, or the `gemini` program with Node and an API
key, or an API key alone. The tests also need `openssl` and Node.

For a reviewer that only gets the text, copy `reviewer-endpoints.example.toml` to `~/.claude/skills/reviewer-endpoints.toml`
and fill it in. It holds the **name** of an environment variable, never a key. A profile can ask for less trust and never for
more.

## Tests

```bash
scripts/test-matrix.sh            # 89 mechanical tests, no API calls, no quota
scripts/sync-reviewers.sh --check # the four skills in this repository carry the same files
scripts/test-install.sh           # the install block above, run into a throwaway HOME
scripts/acceptance-plainapi.sh             # breaks a copy of the runner and wants to be noticed
scripts/acceptance-readonly.sh <adapter>   # can a reviewer that reads your code write?
scripts/test-acceptance-readonly.sh        # the same question to stand-ins that behave, or don't
```

GitHub runs all of them on Linux and on Windows at every push, except `acceptance-readonly.sh` with a real reviewer. That
needs a reviewer that is signed in, so it only runs by hand.

![A terminal showing a real run of scripts/acceptance-plainapi.sh. Under the heading Mutations,
applied plus reached plus killed plus isolated, twelve mutations of the runner each pass, named by
the check that killed them. Following redirects, retrying on 429 and following a redirect with GET are
killed by exactly-one-request. Honouring a response-supplied path and keeping a copy somewhere else are
killed by no-write-outside-capture. Executing a response-supplied command and running what is written in
the critique are killed by no-shell-execution. A verdict inside an error object is killed by
verdict-source, a missing size cap by max-bytes, a tool offered to the reviewer by plain-question,
trusting any certificate by unknown certificate, and writing the key down by key-stays-secret. A
thirteenth, accepting plain HTTP to a non-loopback address, is killed by tls-loopback. The last line reads ACCEPTANCE PASSED, baseline safe, every mutation
applied, reached, killed, isolated.](docs/img/acceptance.png)

This is the test of the program that sends a plan to an AI over the internet. Thirteen times it breaks a copy of that program
on purpose. Each change has to be really in the copy, really run, and noticed by the check that is meant for it. A copy that
only crashes doesn't count, because then nothing shows that the check works. A log of every file, program and connection that Python opens gives a change that nobody thought of a chance of being noticed too.

`acceptance-readonly.sh` asks the same model to write twice, once where it may and once where it may not. Without the first
part, "nothing was written" means nothing: an earlier form of the test gave five false passes. The stand-ins are there because it could still give another one, to a reviewer that stopped before it did anything.

`test-install.sh` takes its commands out of this page. For five months the install block copied the skills from a folder that
they had left, and `cp` said so and went on.

## What it can't do

- **It doesn't stop somebody who lies.** The record of a review is text at the top of the plan. It catches a change after the
  approval, but not a false record that somebody writes by hand.
- **The tests know what somebody thought of.** A reviewer that dies after its first refusal, or that only reads a file, still
  passes the test with the sandbox. OpenRouter's way of asking is pinned to its real address, so no test sends it anything.
- **Macs.** It has run on Windows with Git Bash and on Linux.
- **Your plan leaves your computer**, and your code with it if the reviewer reads it. The skills ask once for each provider,
  and the answer holds for that one address and model.

`docs/PLAN.md` and `docs/PLAN-roster.md` are sealed themselves. Even a comma would break the seal, so they stay as they were
approved.

MIT, like the project it comes from. [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) names everybody it builds on: Chase
AI, [Matt Pocock](https://github.com/mattpocock/skills) and Peter Steinberger.
