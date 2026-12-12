---
name: wf-plan
description: Planning loop of the agentic workflow. Use when the user runs /wf-plan after design approval (feature) or after /wf-start (small change). Drafts outline.md as vertical slices with req IDs, acceptance criteria (verify: test, run or manual), tests to write, files likely touched and risk; checks it with wf.sh check-outline; revises with the user until approved, then hands off to /wf-build (which switches PHASE to build).
---

# wf-plan: vertical slices the user approves

The outline is the set of decisions the implementer cannot make alone: which slices, in which order,
proven by which tests. It is not the code. A plan longer than the code it describes has written the code.

## Preconditions
Read `.workflow/active.env`, then `design.md` (feature), or `spec.md` (small), or `bug-report.md` (bug,
when /wf-debug sends you here for a multi-slice fix), plus `research.md` and `decisions.md` if present,
and `.workflow/lessons.md` (repo lessons from `/wf-retro`: plan around them, e.g. add the run check a
lesson asks for to every slice it covers).
- Feature without an approved design.md: stop, "Run `/wf-brainstorm` first."
- Set `PHASE=plan`. Name this chat for this stage (rule: **Chat titles**).

## 1. Slice it
Copy `.workflow/kit/templates/outline.md` to `$WORK_DIR/outline.md` and fill it.
- **Vertical slices:** each slice delivers one end-to-end, observable piece of behaviour (through every
  layer it needs), not a layer ("all the models", "all the UI"). Each can be tested and reviewed alone.
- **Right-size:** one slice = one test cycle worth a fresh reviewer's gate, typically 1-5 files and
  reviewable in one sitting. Fold scaffolding/config into the slice that needs it.
- **Order:** riskiest or most-depended-on first. `/wf-build` builds slices one at a time in this order;
  mark `Depends on` on every slice (earlier slices whose code or tests it needs; `none` when it needs none).
- **Small change track:** exactly one slice (S1). If it will not fit in one, tell the user it is not a
  small change and suggest the feature track.

## 2. Per slice, fill every field
The build reads the outline with a script (`wf.sh`), so keep the template's exact field names and shapes.
- `Req IDs`: every ID in the spec's (or bug report's) ID line must land on at least one slice; `none`
  when a slice has none.
- `Acceptance criteria`: one line each, `AC<n> (verify: test): Given/When/Then`, observable, using the
  spec's exact values (limits, units, text). Prefer evidence from the real program over self-report:
  `(verify: run \`<cmd>\`)` when a command can drive the built app, CLI or service and exit 0 only if
  the behaviour is there (a self-test flag, a CLI call, a headless UI script, a request to a local
  server); every gate runs it. Mark a criterion `(verify: manual)` only when neither a test nor a run can
  show it (a visual detail, a feel); it goes to the user's code read instead.
- `Tests to write`: one line per test, `<file>::<test name> -> AC<n>`; every `verify: test` criterion needs
  one. These become the slice's **locked tests**, so they must be specific enough to write before the
  code and to fail without it.
- `Files likely touched`: exact paths. `Risk`: `low`, `med` or `high` with the reason (safety,
  concurrency, config, compatibility). `Status: todo`.

## 3. Self-review before showing it
1. **Coverage:** every spec item and design risk/hazard maps to a slice and a test. List gaps.
2. **Decides something:** no "TBD", "handle edge cases", "add validation", "write tests for the above".
3. **Consistency:** names, types and signatures match across slices and the design.
4. **Unhappy paths:** for each slice, the most likely bad input or failure the spec implies but does not
   state has a criterion and a test (or an explicit "out of scope").
5. **Proportion:** outline shorter than the code it describes; signatures and test names, not bodies.
Fix inline. Then run `bash <wf-build skill folder>/scripts/wf.sh check-outline` (copy install:
`.cursor/skills/wf-build/scripts/wf.sh`) and fix every PROBLEM it lists: a criterion without a test, an ID
that is in the spec but on no slice, a dependency on a later slice. Show the user only an outline it passes.

## 4. Planning loop with the user
Show the slice table, the order, any `verify: manual` criteria (the user will check those in the code
read), and the riskiest slice in full. Ask about gaps and real choices **one question at a time** (ordering, scope of a slice, a value the spec does not pin). Increment `Planning rounds` each time
you revise. Responses:
- **Approve** -> step 5.
- **Revise** -> change outline.md, show the diff, ask again. More than 3 rounds: say so and suggest
  revisiting `spec.md`.
- **Rework** (the design is wrong) -> append a dated entry to `decisions.md`, set `PHASE=brainstorm`,
  Ask: "Continue with `/wf-brainstorm` now?"

## 5. Hand off (on approval only)
- Outline `Status: approved <date>`; dated entry in `decisions.md`.
- **Replanned after an escalation:** set every slice that was `escalated`, or that you changed, back to
  `Status: todo`, and delete its `$WORK_DIR/slices/<S>.env` so `wf.sh` starts it fresh (its earlier work
  stays on its `wf-backup/...` branch). Leave `done` slices as they are. On the bug track keep S1's
  locked regression test (`slices/S1.env` from `/wf-debug`).
- In `.workflow/active.env` keep `PHASE=plan`. Do **not** set `PHASE=build` here: `/wf-build` does that
  when it starts, so the stop hook never fires at the end of a planning turn.
- Recommend where to build (rule: **Hand-off**), then ask:
  "Recommended: start a new chat named `<topic> · /wf-build` and run `/wf-build` (it needs only the outline, and builds the slices one at a
  time). Or continue here now?"

## Never
- Write product code or tests in this skill.
- Leave a req ID without a slice, or a slice without tests.
- Approve the outline on the user's behalf.

Adapted from obra/superpowers writing-plans (MIT).
