# Findings ledger

<!-- Repository-wide, shared by every work item: .workflow/findings-ledger.md. Commit it with the repo's
     other .workflow/ files if you keep those, so the counts survive.
     /wf-pr appends every review finding tagged "checkable" (one a lint rule, banned API, import boundary,
     type or compiler flag could catch on every future change). When the same pattern is already here it
     adds to Seen instead of a new row. /wf-rule turns rows with Seen >= RULE_THRESHOLD (config.env, default
     2) and no Rule yet into a deterministic check, and fills in Rule.
     Pattern = the mistake in general terms, not this occurrence: "catches and ignores an exception in alarm
     code", not "line 40 of alarm.cpp". Keep one row per pattern; newest first. -->

| Pattern | Tool - rule idea | Seen | Last seen (work item, date) | Examples (file:line) | Rule |
|---|---|---|---|---|---|
