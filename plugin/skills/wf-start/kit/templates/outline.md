# Outline: <title>

<!-- Drafted by /wf-plan, approved by the user. Vertical slices: each slice delivers one
     end-to-end, testable piece of behaviour, small enough to review in one sitting. -->

- **Work item:** <YYYY-MM-DD>-<slug>
- **Design:** ./design.md (or ./spec.md for a small change, ./bug-report.md for a bug)
- **Status:** draft | approved <YYYY-MM-DD>
- **Planning rounds:** 0   <!-- more than 3: revisit the spec -->

## Slices
| ID | Goal | Req IDs | Risk | Status | Review rounds |
|---|---|---|---|---|---|
| S1 | | | low | todo | 0/3 |
| S2 | | | med | todo | 0/3 |

<!-- Status values: todo | tests-locked | implementing | reviewing | verifying | show-me | done | escalated
     (verifying = the acceptance-verifier is checking it; show-me = waiting for the user, AUTO_APPROVE=false) -->

---

### S1: <goal in a few words>
- **Goal:** <one sentence of observable behaviour>
- **Req IDs:** <SRS-123, HAZ-045>
- **Acceptance criteria:**
  - [ ] AC1: Given <context>, when <action>, then <result>
  - [ ] AC2: ...
- **Tests to write:** <test file::test name -> which AC it proves>
- **Files likely touched:** <path>, <path>
- **Depends on:** none | S<n>
- **Risk flag:** low | med | high - <why (safety, concurrency, config, compatibility)>
- **Status:** todo
- **Review rounds:** 0/3
- **Base SHA:** <commit before this slice started>
- **Lock SHA:** <commit "test(S1): lock failing tests">
- **Verdict:** <APPROVE | FIX | ESCALATE> by <acceptance-verifier (model) | user>, <date> - <report: slice-S1-report.md>
- **Notes:** <review findings parked, decisions, links to decisions.md>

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
- **Verdict:**
- **Notes:**
