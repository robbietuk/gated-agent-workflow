# Outline: <title>

<!-- Drafted by /wf-plan, approved by the user. Vertical slices: each slice delivers one
     end-to-end, testable piece of behaviour, small enough to review in one sitting. -->

- **Work item:** <YYYY-MM-DD>-<slug>
- **Design:** ./design.md (or ./spec.md for a small change, ./bug-report.md for a bug)
- **Status:** draft | approved <YYYY-MM-DD>
- **Planning rounds:** 0   <!-- more than 3: revisit the spec -->
- **Waves:** S1 | S2, S3 | S4   <!-- slices in one wave share no files and do not depend on each other, so
     /wf-build may run them in parallel, each on its own branch; waves run left to right. Approved with the outline. -->

## Slices
| ID | Goal | Req IDs | Risk | Status | Review rounds |
|---|---|---|---|---|---|
| S1 | | | low | todo | 0/3 |
| S2 | | | med | todo | 0/3 |

<!-- Status values: todo | tests-locked | resume | implementing | reviewing | verifying | approved | show-me | done | escalated
     (verifying = the acceptance-verifier is checking it; approved = committed on its branch, not merged yet;
      show-me = waiting for the user, AUTO_APPROVE=false; resume = carry on from its branch after escalation triage; done = merged into the development branch) -->

---

### S1: <goal in a few words>
- **Goal:** <one sentence of observable behaviour>
- **Req IDs:** <SRS-123, HAZ-045>
- **Acceptance criteria:**
  - [ ] AC1: Given <context>, when <action>, then <result>
  - [ ] AC2: ...
- **Tests to write:** <test file::test name -> which AC it proves>
- **Files likely touched:** <path>, <path>   <!-- exact file paths: slices that share one never run in parallel -->
- **Depends on:** none | S<n>   <!-- every slice whose code or tests this one needs -->
- **Risk flag:** low | med | high - <why (safety, concurrency, config, compatibility)>
- **Approach:** <optional: how to build it within the design; set by an escalation-triage replan when a restart was needed>
- **Status:** todo
- **Review rounds:** 0/3
- **Base SHA:** <commit before this slice started>
- **Lock SHA:** <commit "test(S1): lock failing tests">
- **Branch:** wf/<work-item>/S1   **Merge SHA:** <merge(S1) commit on the development branch>
- **Verdict:** <APPROVE | FIX | ESCALATE> by <acceptance-verifier (model) | user>, <date> - <report: slice-S1-report.md>
- **Notes:** <review findings parked, decisions, links to decisions.md; `Triage <n>: RESUME|REPLAN - <cause>` lines added by /wf-build when escalation-triage resumed or replanned this slice>

### S2: <goal>
- **Goal:**
- **Req IDs:**
- **Acceptance criteria:**
  - [ ] AC1:
- **Tests to write:**
- **Files likely touched:**
- **Depends on:**
- **Risk flag:**
- **Status:** todo
- **Review rounds:** 0/3
- **Base SHA:**
- **Lock SHA:**
- **Branch:**   **Merge SHA:**
- **Verdict:**
- **Notes:**
