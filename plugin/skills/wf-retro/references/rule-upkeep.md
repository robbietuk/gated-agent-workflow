# Keeping the rules adaptive and few

Read from `/wf-retro` step 6 when RULES shows a rule that is `NOT WORKING`, `COSTLY`, `QUIET` or `CANDIDATE`,
when rules or lessons overlap, when a removal comes up, or when housekeeping is due. Each item below is a
numbered proposal in the same list as the offenders, inside the mode's cap. `<RETRO>` is `bash <wf-retro skill folder>/scripts/retro.sh`, as in `SKILL.md`.

After the offender proposals, add numbered items for:
- **`NOT WORKING`**: its targets still come back. Propose the next stronger layer or a sharper version
  (a lesson becomes a check; a check gets a wider scope or a message that names the fix), never a second
  rule for the same key. An accepted remedy that is `REGRESSED` is the same case.
- **`COSTLY`**: agents trip on it in most work items, so each costs a red gate and a fix. The rule is
  usually right and its message is not steering them: propose a rewrite of the message that names the
  approved pattern, or a repo lesson that `/wf-plan` reads, never a weaker rule.
- **`QUIET`**: run `retro.sh --replay` for it, with the check command and decoys recorded for that rule in
  `.workflow/rules-log.md` (`/wf-rule` writes them there). Still flags its old failures: it is preventing them, keep it.
  Flags nothing (not running, or the code it guarded is gone): say so; that is evidence for the user, not a
  removal.
- **`CANDIDATE`**: a rule in its trial (new or changed code only, or a warning, for `RULE_TRIAL_ITEMS`
  work items). `READY TO PROMOTE`: propose making it an error on all code (`retro.sh --rule-promote <id>`,
  a normal yes). `FALSE ALARMS`: it flagged good code (`review:false-alarm-<id>` keys): propose a narrower
  version and a new replay, never promotion. Narrowing a **candidate** for its recorded false alarms is
  the one allowed narrowing: it has not yet become a check the repo relies on. A false alarm a person points out at the code read or in a
  PR reply to a bot is recorded the same way (`wf.sh record review false-alarm-<id> "<text>"`).
- **Wording and overlap:** rules or lessons that say the same thing, or say it at length. Propose a merge
  (`retro.sh --rule-merge <id> <into>`: the merged rule covers both scopes, never less than either) or a shorter wording (`--rule-edit`).
  Lessons: at most 15 lines, each one line. More than 15 active rules: propose merges.
These need a yes like any other item. Rewording, merging and moving to a stronger layer are normal changes.

**Removing a rule is hard on purpose.** A rule is never removed because it is inconvenient, costly or
quiet. Only when the user, asked about that one rule on its own (never inside the after-PR batch, never
bundled with other items), answers with an explicit yes: show the rule, its RULES line, its replay result
and why removal is proposed (a type or a stronger check now makes the mistake impossible, or the code it
guarded is gone), and ask "Remove rule <id>? This needs your explicit yes." Then record it with
`retro.sh --rule-retire <id> --approved-by "<the name the user gives when asked, or user>" "<reason>"` (refused during `PHASE=build`) and remove it
from the tool's config in its own commit, with a `decisions.md` entry. Show the user the line it prints.
The name alone proves nothing, so the change also shows up where a person reads: the diff guard reports
every `retired:` status in `rules.tsv` and every deleted line of `.workflow/lessons.md` as a `project-rule`
finding, and so does a rule row deleted outright or merged away (and a removed check as loosened lint), so it is in front of the user at the code read unless
their decision is in the allow-file. Deleting a lesson follows the same rule.

**Housekeeping:** `wf.sh` keeps the failing code of each red gate under local `refs/wf/snap/` (the files as
they were, untracked non-ignored ones included) and each work item's head under `refs/wf/head/`, for the
replay. When more than 20 work items have them, propose `<RETRO> --prune-snaps --keep 20` as a numbered
item and run it only on a yes. It deletes only those local refs, never branches or history.
