# Outline: <title>

<!-- Drafted by /wf-plan, approved by the user, read by wf.sh: keep the field names and shapes exactly.
     Vertical slices: each delivers one end-to-end, testable piece of behaviour, small enough to review
     in one sitting. /wf-build builds them one at a time, in this order. Check with: wf.sh check-outline -->

- **Work item:** <YYYY-MM-DD>-<slug>
- **Design:** ./design.md (or ./spec.md for a small change, ./bug-report.md for a bug)
- **Status:** draft
- **Planning rounds:** 0   <!-- more than 3: revisit the spec. On approval: "approved <YYYY-MM-DD>" -->

## Slices
| ID | Goal | Req IDs | Risk | Depends on |
|---|---|---|---|---|
| S1 | | | low | none |
| S2 | | | med | S1 |

<!-- Status values (wf.sh writes them): todo | started | implementing | done (<sha>) | escalated -->

---

### S1: <goal in a few words>
- **Goal:** <one sentence of observable behaviour>
- **Req IDs:** <SRS-123, HAZ-045, or none>
- **Risk:** low | med | high - <why (safety, concurrency, config, compatibility)>
- **Depends on:** none
- **Files likely touched:** <path>, <path>
- **Acceptance criteria:**
  - AC1 (verify: test): Given <context>, when <action>, then <result>
  - AC2 (verify: run `<command that drives the real program and exits 0 only if it works>`): <observable result>
  - AC3 (verify: manual): <what the user checks at the code read, only when no test or run can show it>
- **Tests to write:**
  - <test file>::<test name> -> AC1
- **Status:** todo
- **Notes:** <decisions, links to decisions.md>

### S2: <goal>
- **Goal:**
- **Req IDs:**
- **Risk:**
- **Depends on:** S1
- **Files likely touched:**
- **Acceptance criteria:**
  - AC1 (verify: test):
- **Tests to write:**
  - <test file>::<test name> -> AC1
- **Status:** todo
- **Notes:**
