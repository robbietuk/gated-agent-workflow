# Lessons beyond this repo

Read from `/wf-retro` step 8 when `LESSONS_EXPORT_DIR` is set, when SHARED LESSONS or BUGBOT lists anything, or
when the user says the repo uses Cursor Bugbot. `<RETRO>` is `bash <wf-retro skill folder>/scripts/retro.sh`, as in `SKILL.md`.

- **Export (opt-in, off by default).** With `LESSONS_EXPORT_DIR` set, a repo lesson or rule that is
  `WORKING` across at least `RETRO_MIN_ITEMS x 2` work items may be offered for the shared template:
  "Export this lesson to <dir>/<tag>.md for other <language> repos?" On a yes:
  `<RETRO> --export <tag> "<the lesson line>"`. It writes the folder only; the user commits it there.
- **Import.** SHARED LESSONS lists lessons other repos exported that this repo does not have. Offer at most
  2 per run that fit this repo's languages and folders, as normal proposals: each needs a yes, and is
  rewritten to this repo's scope before it goes into `.workflow/lessons.md`.
- **Cursor Bugbot.** When BUGBOT lists files, or the user says the repo uses Bugbot: read the `BUGBOT.md`
  files, and ask the user once to paste Bugbot's learned rules (they live in Cursor's Bugbot dashboard,
  not in the repo, as far as we know). List any that contradict `.workflow/lessons.md` or `rules.tsv` (one
  says do X, the other forbids it) as proposals: which one wins, and the edit to the other. Contradictions
  make agents flip between fixes.
