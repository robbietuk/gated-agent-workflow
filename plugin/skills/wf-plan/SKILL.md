---
name: wf-plan
description: Planning loop of the agentic workflow. Use when the user runs /wf-plan after design approval (feature) or after /wf-start (small change). Drafts outline.md as vertical slices with req IDs, acceptance criteria, tests to write, files likely touched and risk flags; revises with the user until approved, then hands off to /wf-build (which switches PHASE to build).
---

# wf-plan: vertical slices the user approves

The outline is the set of decisions the implementer cannot make alone: which slices, in which order,
proven by which tests. It is not the code. A plan longer than the code it describes has written the code.

## Preconditions
Read `.workflow/active.env`, then `design.md` (feature), or `spec.md` (small), or `bug-report.md` (bug,
when /wf-debug sends you here for a multi-slice fix), plus `research.md` and `decisions.md` if present.
- Feature without an approved design.md: stop, "Run `/wf-brainstorm` first."
- Set `PHASE=plan`. Name this chat for this stage (rule: **Chat titles**).

## 1. Slice it
Copy `.workflow/kit/templates/outline.md` to `$WORK_DIR/outline.md` and fill it.
- **Vertical slices:** each slice delivers one end-to-end, observable piece of behaviour (through every
  layer it needs), not a layer ("all the models", "all the UI"). Each can be tested and reviewed alone.
- **Right-size:** one slice = one test cycle worth a fresh reviewer's gate, typically 1-5 files and
  reviewable in one sitting. Fold scaffolding/config into the slice that needs it.
- **Order:** riskiest or most-depended-on first; mark `Depends on` on every slice (every slice whose code
  or tests it needs; `none` when it needs none).
- **Waves:** fill the outline's `Waves:` line. Slices in one wave do not depend on each other, share no
  path in `Files likely touched`, and touch no file in `PARALLEL_SHARED_FILES`; `/wf-build` may run them in
  parallel, each on its own branch, and merges them in outline order. Put high-risk or hazard-ID slices in
  a wave of their own (unless `PARALLEL_HIGH_RISK=true`). Waves run left to right. If
  `PARALLEL_SLICES=off`, still fill it (one slice per wave is fine).
- **Small change track:** exactly one slice (S1). If it will not fit in one, tell the user it is not a
  small change and suggest the feature track.

## 2. Per slice, fill every field
- `Req IDs`: every spec "done when" / req / hazard ID must land on at least one slice.
- `Acceptance criteria`: Given/When/Then, observable, using the spec's exact values (limits, units, text).
- `Tests to write`: test file and test name per criterion; these become the slice's **locked tests**, so
  they must be specific enough to write before the code and to fail without it.
- `Files likely touched`: exact file paths, no folders, globs or "TBD" (a slice with a vague list always
  runs alone). `Risk flag` (low/med/high with the reason: safety, concurrency, config, compat).
- `Status: todo`, `Review rounds: 0/<MAX_REVIEW_ROUNDS>` (from `.workflow/config.env`, default 3).

## 3. Self-review before showing it
1. **Coverage:** every spec item and design risk/hazard maps to a slice and a test. List gaps.
2. **Decides something:** no "TBD", "handle edge cases", "add validation", "write tests for the above".
3. **Consistency:** names, types and signatures match across slices and the design.
4. **Unhappy paths:** for each slice, the most likely bad input or failure the spec implies but does not
   state has a criterion and a test (or an explicit "out of scope").
5. **Proportion:** outline shorter than the code it describes; signatures and test names, not bodies.
Fix inline.

## 4. Planning loop with the user
Show the slice table, the `Waves:` line (say which slices would run in parallel and why that is safe),
and the riskiest slice in full. The user approves the waves with the outline: `/wf-build` never runs a
wider grouping. Ask about gaps and real choices **one question at a
time** (ordering, scope of a slice, a value the spec does not pin). Increment `Planning rounds` each time
you revise. Responses:
- **Approve** -> step 5.
- **Revise** -> change outline.md, show the diff, ask again. More than 3 rounds: say so and suggest
  revisiting `spec.md`.
- **Rework** (the design is wrong) -> append a dated entry to `decisions.md`, set `PHASE=brainstorm`,
  Ask: "Continue with `/wf-brainstorm` now?"

## 5. Hand off (on approval only)
- Outline `Status: approved <date>`; dated entry in `decisions.md`.
- **Replanned after an escalation:** set every slice that was `escalated`, or that you changed, back to
  `Status: todo` (bug track: `tests-locked` if its locked regression test still stands) and clear its
  `Lock SHA` (unless kept), `Branch`, `Merge SHA`, `Verdict` and `Review rounds`. Leave `done` slices as
  they are. Its old branch stays as history; `/wf-build` renames it to `wf-backup/...` when the slice reruns.
- In `.workflow/active.env`: keep `PHASE=plan`, set `SLICE=S1`, `LOCK_SHA=` (empty until wf-build locks
  tests; on the bug track keep the LOCK_SHA from /wf-debug and keep S1 as `tests-locked`). Do **not** set
  `PHASE=build` here: `/wf-build` does that when it starts, so the stop hook never fires at the end of a
  planning turn.
- Recommend where to build (rule: **Hand-off**), then ask. With `BUILD_MODE=nested` the build runs in
  subagents, so recommend this chat: "Continue with `/wf-build` now? It runs the slices in waves (independent
  ones in parallel, each with its own orchestrator and branch) and comes back with one report." With `BUILD_MODE=inline`:
  "Recommended: start a new chat named `<topic> · /wf-build` and run `/wf-build` (it starts with S1 and
  only needs the outline). Or continue here now?" Once `/wf-build` starts, the stop hook runs build + tests after each builder run.

## Never
- Write product code or tests in this skill.
- Leave a req ID without a slice, or a slice without tests.
- Approve the outline on the user's behalf.

Adapted from obra/superpowers writing-plans (MIT).
