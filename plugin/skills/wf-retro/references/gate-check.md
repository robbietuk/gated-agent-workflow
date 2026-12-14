# Checking the gate itself

Read from `/wf-retro` step 7 when GATE CHECK says `DUE`, or the user asks. `<RETRO>` is `bash <wf-retro skill folder>/scripts/retro.sh`, as in `SKILL.md`.

Every check in the workflow trusts the gate; built-in gates miss their own defects. Run `<RETRO> --gate`
and launch the `verifier` subagent (read-only) with `SCOPE=gate` and that output as its packet. Its
findings are proposals in the same numbered list, at most 3 in after-PR mode, each a change that
**tightens** the gate (a `pipefail`, a test folder added, a stale suppression decision reopened). Then add
a dated entry to `.workflow/gate-audit.md` (create it with a `# Gate checks` heading):
`## <YYYY-MM-DD> - verifier: <HOLES n | NO HOLES FOUND>`, one line per finding and the user's answer. That date
resets the count. Medical-device repos: a changed gate command is a verification-toolchain change.
