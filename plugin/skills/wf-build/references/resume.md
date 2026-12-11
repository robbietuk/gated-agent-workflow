# Resuming a slice after escalation triage (slice-loop.md step 1)

Read only when the prompt says `RESUME=yes`.

**Resumed slice** (`RESUME=yes`, after escalation triage): `HEAD` is the tip of `BRANCH`, which already
holds the slice's locked tests and its work so far (ending in a `wip(...)` commit). Do not start
again: run `WORKTREE_SETUP_CMD` if it is set (slice-loop.md step 1), then go to slice-loop.md step 3 and
launch a fresh builder (the earlier one's context is gone) as a fix round scoped to
the `Triage guidance` (the smallest change that resolves it). With `UPDATE_FROM` set (a clash with
another slice), the builder's first job is `git merge --no-ff <UPDATE_FROM>` in `WORKTREE`, resolving
any conflict so both slices' behaviour and every locked test of the merged slices still hold (an
override only the recorded way), committed as `merge(<UPDATE_FROM>) into <SLICE>`; the reviewers get
that merge's diff too. The review and stop-hook budgets start
again for this attempt; the triage round cap limits how often that can happen.
