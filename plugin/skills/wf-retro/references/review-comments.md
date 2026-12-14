# Review comments from people

Read from `/wf-retro` step 1 when the PR is on GitHub and `gh` works. No `gh`, no PR, or another host: skip
this silently. `<RETRO>` is `bash <wf-retro skill folder>/scripts/retro.sh`, as in `SKILL.md`.

Human review is the richest source of repeat mistakes, and the code read is only one reviewer. Read the PR's
review comments (`gh api repos/<owner>/<repo>/pulls/<n>/comments` and `.../reviews`), leave out bots and your
own, and record each one that names a kind of mistake (not a one-off taste call) with
`wf.sh record review <short-kebab-key> "<the comment, in general terms>"`, reusing existing keys. Then run
`<RETRO>` again.
