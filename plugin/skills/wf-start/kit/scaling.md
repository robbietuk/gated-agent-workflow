# Scaling research and verification to the size of the work

One source of truth for how many subagents to run and how deep they go. Read by `/wf-research` and
`/wf-build`. Thresholds live in `.workflow/config.env`; change them there, not here.

Size the work first, then pick the plan from the tables below. Say which tier you chose in one line.

## 1. Measure

**Diff size** (review): run `git diff --shortstat <base>` and `git diff --name-only <base>` where `<base>` is
the slice's `BASE_SHA` (slice check) or `MERGE_BASE` (branch check). Count **changed files** and
**changed lines** (insertions + deletions). Leave out lockfiles, generated code, vendored code, snapshots
and binary assets, and say what you left out.

**Risk** (review): the slice's `Risk`, the req / hazard IDs in scope, and what the diff touches. Treat as
**high risk** any of: risk flag `high`; hazard IDs in scope; changes to threading, locking, timing or
interrupt code; alarm, limit or safety-related logic; config schema or persisted data formats; interfaces
that are device-facing, persisted, or published for other teams or products. An internal call between this
repo's own modules or services (wiring a feature into an existing service, say) is **not** high risk on
its own: the branch check looks at it, not a tier bump.

**Breadth** (research): the number of questions in `questions.md` and the number of distinct code areas they
touch (a top-level module, component or service counts as one area).

## 2. Pick the tier

| Tier | Changed lines | Changed files | Typical case |
|---|---|---|---|
| **XS** | up to `TIER_XS_LINES` (50) | up to 2 | typo, one-line fix, a constant |
| **S** | up to `TIER_S_LINES` (400) | up to 10 | a normal slice, a small change, most bug fixes |
| **M** | up to `TIER_M_LINES` (2,000) | up to 40 | a whole feature branch of a few slices |
| **L** | more than M | more than 40 | a large branch, a cross-cutting change |

Use whichever of lines or files gives the **larger** tier. **High risk moves the tier up one step**
(XS becomes S, and so on; L stays L). Never move a tier down for a deadline.

## 3. Verification plan (`/wf-build`)

Since v3 the number of checking agents does not grow with the diff: the gate (`wf.sh gate`: build, tests,
`LINT_CMD`, locked tests, diff guard) does the checks that have a right answer, and **one** read-only
`verifier` judges what the gate cannot. The tier decides only what it reads closely.

| Tier | Slice check | Notes |
|---|---|---|
| XS, S | 1 `verifier`, `SCOPE=slice` | Reads the slice diff once; opens other files only for a named risk |
| M | 1 `verifier`, `SCOPE=slice` | Tell it which files carry the risk so it reads those first |
| L | Stop: `wf.sh brief <S> "slice too large"` | A slice this big is a planning problem; recommend a replan that splits it |

**Branch check:** one `verifier`, `SCOPE=branch`, after the last slice, only when there are two or more
slices (with one slice the slice check already read the same diff). A tier L branch: also tell the user
it is large and suggest splitting the PR.

Rules for every tier:
- Hazard IDs in scope or a high risk flag: say so in the verifier's prompt; it reads the safety lens first.
- **MINOR findings never start a fix round**: `wf.sh note` parks them for the code read.
- Fix rounds are capped at `MAX_VERIFY_ROUNDS` (2). A fix round **resumes the same verifier** with only its
  open findings and the fix diff; it does not start a new one.

## 5. Research plan (`/wf-research`, and `/wf-debug` when it researches)

| Questions | Areas | Researchers |
|---|---|---|
| up to 5 | 1 | 1 `researcher` |
| up to 15 | up to 2 | 1 `researcher`; 2 in parallel if the areas are unrelated |
| more than 15, or 3+ areas | 3+ | 1 per area, up to `MAX_RESEARCHERS` (4), each with a disjoint subset of the questions |

Every researcher still sees only its questions, never the spec. A small change with no questions skips
research. More than about 25 questions usually means the spec is too broad: say so before researching.

## 6. Why it scales this way

- Each subagent starts with a fresh context and reads the code itself, so each one costs tokens (Grok
  Build / Cursor: five parallel subagents use roughly five times the tokens of one). Resume an agent that
  already read the code (fix rounds) rather than launching a new one.
- More LLM reviewers do not make a strong gate: reviewers from the same model family miss the same things.
  Deterministic checks (tests, lint, the diff guard) are the gate; the one verifier is a fresh second
  reader for what they cannot see, and the user's code read is the final check.
