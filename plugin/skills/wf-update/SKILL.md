---
name: wf-update
description: Update the agentic workflow kit itself. Use when the user runs /wf-update or asks whether there is a newer version of the workflow, its skills or the /wf-* commands. Checks the installed version against the latest release, shows what would change, and on the user's yes installs it in place with a backup. For local Cursor plugins and copy installs that cannot import from GitHub.
---

# wf-update: check for and install a newer kit

This skill updates the kit's own files (skills, subagents, rule, hook). It never touches product code,
`.workflow/config.env` or any work folder. It is not a workflow stage, so it does not change
`.workflow/active.env` and leaves the chat title alone (rule: **Chat titles** names stage chats only).

All the work is done by `scripts/wf-update.sh`, next to this file. Run it with bash from the repo root
(Windows: Git Bash or WSL). It prints `KEY=value` lines, then notes for the user.

## 1. Check
Run `bash <this skill's folder>/scripts/wf-update.sh check` and read the output:
- `INSTALLED`, `LATEST`, `STATUS` (`update-available` | `up-to-date` | `installed-is-newer`).
- `LAYOUT`: `cursor-local` (a local plugin in `~/.cursor/plugins/local/`) or `repo-copy` (a copy install
  in this repo's `.cursor/`) can be updated here. For `claude-code`, `source-checkout` or `plugin-other`
  the script prints how to update instead (`ERROR=managed`); tell the user that line and stop.
- `ERROR=fetch`: the download failed (often a blocked network). Tell the user, in one line, to download
  the kit as a .zip in a browser from the link the script printed, then ask for the path to the .zip or
  unpacked folder and run `check` again with `--from <path>`.
- If the user names an internal mirror, pass `--source <git URL>` (or set `WF_UPDATE_SOURCE`).

Tell the user in a few lines: installed vs latest, how it was fetched, the number of files added, changed
and removed (list them if there are 15 or fewer), and the `COMPARE_URL` if there is one, which shows the
release notes and commits. If `STATUS` is not `update-available`, say so and stop.

## 2. Ask
Ask: "Install <LATEST> now? Your current version is backed up first." Wait for a yes. Never apply without
one. If work is in progress (`PHASE=build` in `.workflow/active.env`), suggest finishing the current
slice first, since the stop hook and skills change underneath it.

## 3. Apply
Run `bash <this skill's folder>/scripts/wf-update.sh apply` with the same `--source` or `--from` as the
check. Then report `UPDATED` and `BACKUP` (to roll back, copy the backup folder back over `TARGET`), and
the script's next step:
- `cursor-local`: reload Cursor (**Developer: Reload Window**), then run `/wf-start` in each repo that uses
  the kit; it notices the new version and offers to refresh that repo's `.workflow/kit/`.
- `repo-copy`: reload Cursor. `.workflow/kit/` was refreshed already. Suggest committing the updated
  `.cursor/` and `.workflow/kit/` files so the team gets the same version.

Pass on any `note:` lines from the installer (for example an existing `.cursor/hooks.json` that was left
alone). If the script exits with an error, show its `ERROR=` line and the lines after it, and stop.

## Options
- `--version X.Y.Z` installs that release instead of the latest; add `--force` to go back to an older one.
- `--force` also reinstalls the same version (for example to repair a damaged copy).
