# Third-Party Notices

This project is a **fork of [`chaseai-yt/grill-me-codex`](https://github.com/chaseai-yt/grill-me-codex)**
(MIT). The three-act workflow — the grill interview, the iterative adversarial `VERDICT:
APPROVED`/`REVISE` review loop, and the role-flipped Codex-as-builder act — originates there, not
here. So do the four skills' structure, the `PLAN.md` / `PLAN-REVIEW-LOG.md` artifacts, and the
`MAX_ROUNDS` / `PLAN_FILE` / `LOG_FILE` tunables.

The upstream chain, as credited by that project:

- **Act 1** (`grill-me`, `grill-with-docs`) © **Matt Pocock** —
  https://github.com/mattpocock/skills (MIT).
- **Act 3's Codex-as-builder pattern** adapted from **Peter Steinberger's** `codex-first` —
  https://github.com/steipete/agent-scripts.
- **Act 2 (iterative Codex review), Act 3 (codex-build), and packaging** by
  **[Chase AI](https://youtube.com/@chaseai)**.

## What this fork adds

Everything below was built on top and is the only part original to this repository:

- `REVIEWERS.md` — the reviewer adapter table: trust tiers, `repo` vs `plan-only` grounding
  classes, the thirteen-field schema, and the invariants adapters are held to.
- **Multi-reviewer support.** Upstream drives Codex. This fork drives Codex, Gemini, OpenRouter,
  Ollama and any OpenAI-compatible endpoint, via `plain-api-runner.sh` and user-local endpoint
  profiles whose trust and selection are *derived*, never self-declared.
- **Hash-bound provenance.** `plan-hash.sh` plus `validate-provenance.sh`: a thirteen-state ordered
  decision table binding an approval to the exact plan bytes it approved.
- **Acceptance tests that can fail.** `acceptance-readonly.sh` (sandbox proof with a positive
  control) and `acceptance-plainapi.sh` (mutation testing of the production runner).
- **Round-validity invariants** — unique capture per attempt, identity checks, the verdict rule, and
  the substance guard that rejects a bare rubber-stamp verdict.
- Atomic bundle sync with a hashed manifest, and a 55-case mechanical test suite.

In short: upstream established *that* a second model should argue with the plan. This fork is about
*proving* the argument actually happened, and letting you choose who has it.

## Licence

Upstream is MIT and this fork remains MIT. The original copyright notices are reproduced below.

```
MIT License

Copyright (c) 2026 Matt Pocock

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

Chase AI's `grill-me-codex` is likewise MIT; see that repository's `LICENSE`.
