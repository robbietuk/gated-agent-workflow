#!/usr/bin/env bash
# wf-update.sh - check for and install a newer version of the gated-agent-workflow kit, in place.
#
# For machines that cannot import plugins from GitHub (no team marketplace): it updates a local Grok Build
# plugin (~/.cursor/plugins/local/gated-agent-workflow) or a copy install (<repo>/.cursor/skills/...).
#
# Usage:
#   wf-update.sh check [options]   find the latest version and show what would change (changes nothing)
#   wf-update.sh apply [options]   back up the installed copy, then install the new version
# Options:
#   --source URL       git repository to update from (default: $WF_UPDATE_SOURCE, else the GitHub repo)
#   --from PATH        update from a folder, .zip or .tar.gz you downloaded yourself (no network)
#   --version X.Y.Z    install this version instead of the latest (with --force to go back a version)
#   --force            apply even if the installed version is the same or newer
#
# Output: KEY=value lines (INSTALLED, LATEST, LAYOUT, TARGET, STATUS, ...) followed by notes for the user.
# Exit codes: 0 ok, 1 cannot update this install / fetch failed, 2 usage error.
set -euo pipefail

DEFAULT_SOURCE="https://github.com/robbietuk/gated-agent-workflow"

die()  { echo "ERROR=$1"; [ -n "${2:-}" ] && printf '%s\n' "$2"; exit "${3:-1}"; }
note() { printf '%s\n' "$*"; }

# --- where this copy is installed -------------------------------------------------------------------
# `apply` replaces the folder this script lives in, so it runs from a temporary copy of itself.
if [ -n "${WF_UPDATE_SKILL_DIR:-}" ]; then
  SKILL_DIR="$WF_UPDATE_SKILL_DIR"
else
  SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
SKILLS_DIR="$(dirname "$SKILL_DIR")"

# --- arguments --------------------------------------------------------------------------------------
MODE="${1:-}"; [ $# -gt 0 ] && shift
case "$MODE" in check|apply) ;; *) die usage "usage: wf-update.sh check|apply [--source URL] [--from PATH] [--version X.Y.Z] [--force]" 2 ;; esac
SOURCE="${WF_UPDATE_SOURCE:-$DEFAULT_SOURCE}"; FROM=""; WANT=""; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --source)  SOURCE="${2:?--source needs a URL}"; shift 2 ;;
    --from)    FROM="${2:?--from needs a path}"; shift 2 ;;
    --version) WANT="${2:?--version needs X.Y.Z}"; WANT="${WANT#v}"; shift 2 ;;
    --force)   FORCE=1; shift ;;
    *) die usage "unknown option: $1" 2 ;;
  esac
done

if [ "$MODE" = apply ] && [ -z "${WF_UPDATE_SKILL_DIR:-}" ]; then
  COPY="$(mktemp "${TMPDIR:-/tmp}/wf-update.XXXXXX")"
  cp "${BASH_SOURCE[0]}" "$COPY"
  WF_UPDATE_SKILL_DIR="$SKILL_DIR" WF_UPDATE_SELF_COPY="$COPY" exec bash "$COPY" apply \
    ${FROM:+--from "$FROM"} ${WANT:+--version "$WANT"} --source "$SOURCE" $([ "$FORCE" = 1 ] && echo --force)
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wf-update.XXXXXX")"
cleanup() { rm -rf "$WORK"; [ -n "${WF_UPDATE_SELF_COPY:-}" ] && rm -f "$WF_UPDATE_SELF_COPY"; return 0; }
trap cleanup EXIT

# vercmp A B -> prints -1, 0 or 1 (numeric X.Y.Z comparison)
vercmp() {
  local IFS=. i a b; local -a x y
  read -r -a x <<< "$1"; read -r -a y <<< "$2"
  for i in 0 1 2; do
    a="${x[$i]:-0}"; b="${y[$i]:-0}"
    if [ "$((10#$a))" -lt "$((10#$b))" ]; then echo -1; return; fi
    if [ "$((10#$a))" -gt "$((10#$b))" ]; then echo 1; return; fi
  done
  echo 0
}
is_version() { printf '%s' "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; }

INSTALLED="$(tr -d '[:space:]' < "$SKILLS_DIR/wf-start/kit/VERSION" 2>/dev/null || true)"
[ -n "$INSTALLED" ] || die no-version "Cannot read the installed version ($SKILLS_DIR/wf-start/kit/VERSION is missing)."

LAYOUT=""; TARGET=""
if [ -f "$SKILLS_DIR/../.cursor-plugin/plugin.json" ]; then
  TARGET="$(cd "$SKILLS_DIR/.." && pwd)"
  case "$TARGET" in
    */.claude/plugins/*)  LAYOUT=claude-code ;;
    */plugins/local/*)    LAYOUT=cursor-local ;;
    *) if [ -f "$TARGET/../tools/install-into-repo.sh" ]; then LAYOUT=source-checkout; else LAYOUT=plugin-other; fi ;;
  esac
elif [ "$(basename "$SKILLS_DIR")" = skills ] && [ "$(basename "$(dirname "$SKILLS_DIR")")" = .cursor ]; then
  LAYOUT=repo-copy
  TARGET="$(cd "$SKILLS_DIR/../.." && pwd)"
else
  LAYOUT=unknown; TARGET="$SKILLS_DIR"
fi
echo "INSTALLED=$INSTALLED"
echo "LAYOUT=$LAYOUT"
echo "TARGET=$TARGET"

case "$LAYOUT" in
  claude-code)
    die managed "Claude Code manages this copy. Update it with: /plugin marketplace update gated-agent-workflow" ;;
  source-checkout)
    die managed "This is a clone of the kit's own repository. Update it with: git -C \"$(dirname "$TARGET")\" pull" ;;
  unknown)
    die unknown-layout "This copy is not in a layout wf-update knows (a local Grok Build plugin in ~/.cursor/plugins/local/, or a copy install in <repo>/.cursor/skills/). Update it by hand from the README." ;;
  plugin-other)
    if [ "$FORCE" != 1 ]; then
      die managed "This copy is not in ~/.cursor/plugins/local/, so a Grok Build marketplace probably manages it and would undo a manual update. Update it from Grok Build's plugin settings, or run again with --force to replace it anyway."
    fi ;;
esac

# --- fetch the new version into $WORK/src -------------------------------------------------------------
# find_kit DIR -> prints the folder under DIR that holds plugin/skills/wf-start/kit/VERSION (DIR or one level down)
find_kit() {
  local d
  for d in "$1" "$1"/*/; do
    d="${d%/}"
    [ -f "$d/plugin/skills/wf-start/kit/VERSION" ] && { echo "$d"; return 0; }
  done
  return 1
}

GITHUB_SLUG=""
case "$SOURCE" in
  https://github.com/*) GITHUB_SLUG="${SOURCE#https://github.com/}"; GITHUB_SLUG="${GITHUB_SLUG%.git}"; GITHUB_SLUG="${GITHUB_SLUG%/}" ;;
esac

SRC=""; FETCHED_VIA=""
if [ -n "$FROM" ]; then
  [ -e "$FROM" ] || die fetch "--from: $FROM does not exist."
  if [ -d "$FROM" ]; then
    SRC="$(find_kit "$FROM")" || die fetch "--from: $FROM does not contain the kit (expected plugin/skills/wf-start/kit/VERSION)."
  else
    mkdir -p "$WORK/x"
    case "$FROM" in
      *.zip)
        if command -v unzip >/dev/null 2>&1; then unzip -q "$FROM" -d "$WORK/x"
        else python3 -m zipfile -e "$FROM" "$WORK/x"; fi ;;
      *.tar.gz|*.tgz) tar -xzf "$FROM" -C "$WORK/x" ;;
      *) die fetch "--from: expected a folder, .zip or .tar.gz, got $FROM" ;;
    esac
    SRC="$(find_kit "$WORK/x")" || die fetch "--from: the archive does not contain the kit (expected plugin/skills/wf-start/kit/VERSION)."
  fi
  FETCHED_VIA="folder or archive"
else
  # 1. git: works for GitHub and internal mirrors, with the user's git proxy and credentials.
  TAG=""
  if command -v git >/dev/null 2>&1 && TAGS="$(GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs "$SOURCE" 'v*' 2>"$WORK/git.err")"; then
    if [ -n "$WANT" ]; then
      printf '%s\n' "$TAGS" | grep -q "refs/tags/v$WANT\$" && TAG="v$WANT" || die fetch "Version $WANT is not tagged in $SOURCE."
    else
      BEST=""
      for t in $(printf '%s\n' "$TAGS" | sed -n 's#.*refs/tags/v##p'); do
        is_version "$t" || continue
        if [ -z "$BEST" ] || [ "$(vercmp "$t" "$BEST")" = 1 ]; then BEST="$t"; fi
      done
      [ -n "$BEST" ] && TAG="v$BEST"
    fi
    if GIT_TERMINAL_PROMPT=0 git -c advice.detachedHead=false clone -q --depth 1 ${TAG:+--branch "$TAG"} "$SOURCE" "$WORK/src" 2>>"$WORK/git.err"; then
      SRC="$WORK/src"; FETCHED_VIA="git ${TAG:-default branch}"
    fi
  fi
  # 2. plain HTTPS download from GitHub (no git, or git blocked).
  if [ -z "$SRC" ] && [ -n "$GITHUB_SLUG" ] && command -v curl >/dev/null 2>&1; then
    REF=""
    if [ -n "$WANT" ]; then REF="refs/tags/v$WANT"
    else
      V="$(curl -fsSL "https://raw.githubusercontent.com/$GITHUB_SLUG/main/plugin/skills/wf-start/kit/VERSION" 2>>"$WORK/curl.err" | tr -d '[:space:]' || true)"
      is_version "$V" && REF="refs/tags/v$V"
    fi
    mkdir -p "$WORK/x"
    for r in $REF refs/heads/main; do
      if curl -fsSL "https://codeload.github.com/$GITHUB_SLUG/tar.gz/$r" -o "$WORK/src.tgz" 2>>"$WORK/curl.err"; then
        tar -xzf "$WORK/src.tgz" -C "$WORK/x" && SRC="$(find_kit "$WORK/x")" && FETCHED_VIA="https download ${r#refs/*/}" && break
      fi
      [ -n "$WANT" ] && break
    done
  fi
  if [ -z "$SRC" ]; then
    MANUAL="$SOURCE"; [ -n "$GITHUB_SLUG" ] && MANUAL="https://github.com/$GITHUB_SLUG/releases (or Code -> Download ZIP on https://github.com/$GITHUB_SLUG)"
    die fetch "Could not download the kit from $SOURCE.
$(tail -3 "$WORK/git.err" 2>/dev/null || true)
$(tail -2 "$WORK/curl.err" 2>/dev/null || true)
Download it in a browser from $MANUAL, then run again with --from <the .zip or unpacked folder>."
  fi
fi

LATEST="$(tr -d '[:space:]' < "$SRC/plugin/skills/wf-start/kit/VERSION")"
is_version "$LATEST" || die fetch "The downloaded kit has no valid version ($LATEST)."
[ -z "$WANT" ] || [ "$WANT" = "$LATEST" ] || die fetch "Asked for $WANT but the download is $LATEST."
echo "LATEST=$LATEST"
echo "FETCHED_VIA=$FETCHED_VIA"

CMP="$(vercmp "$LATEST" "$INSTALLED")"
if [ "$CMP" = 1 ]; then STATUS=update-available
elif [ "$CMP" = 0 ]; then STATUS=up-to-date
else STATUS=installed-is-newer; fi
echo "STATUS=$STATUS"

# --- what would change ------------------------------------------------------------------------------
# Compare the installed copy with the new one, as the same set of files.
NEW_PLUGIN="$SRC/plugin"
list_changes() {  # $1 = installed tree, $2 = new tree
  ( cd "$1" && find . -type f | sort ) > "$WORK/old.lst"
  ( cd "$2" && find . -type f | sort ) > "$WORK/new.lst"
  comm -13 "$WORK/old.lst" "$WORK/new.lst" | sed 's#^\./#  added    #'
  comm -23 "$WORK/old.lst" "$WORK/new.lst" | sed 's#^\./#  removed  #'
  comm -12 "$WORK/old.lst" "$WORK/new.lst" | while IFS= read -r f; do
    cmp -s "$1/$f" "$2/$f" || echo "  changed  ${f#./}"
  done
}
if [ "$LAYOUT" = repo-copy ]; then
  # A copy install spreads the plugin over .cursor/; compare the skills, which carry most changes.
  CHANGES="$(list_changes "$TARGET/.cursor/skills" "$NEW_PLUGIN/skills" | sed 's#  \([a-z]*\) *#  \1  skills/#')"
else
  CHANGES="$(list_changes "$TARGET" "$NEW_PLUGIN")"
fi
COMPARE=""
[ -n "$GITHUB_SLUG" ] && [ "$STATUS" = update-available ] && COMPARE="https://github.com/$GITHUB_SLUG/compare/v$INSTALLED...v$LATEST"
[ -n "$COMPARE" ] && echo "COMPARE_URL=$COMPARE"
echo
if [ -n "$CHANGES" ]; then
  echo "Files that differ between $INSTALLED (installed) and $LATEST:"
  printf '%s\n' "$CHANGES"
else
  echo "No file differences between the installed copy and $LATEST."
fi

if [ "$MODE" = check ]; then
  echo
  case "$STATUS" in
    update-available)   note "Version $LATEST is available (installed: $INSTALLED). Run 'wf-update.sh apply' to install it." ;;
    up-to-date)         note "Up to date ($INSTALLED)." ;;
    installed-is-newer) note "The installed copy ($INSTALLED) is newer than $LATEST. Nothing to do." ;;
  esac
  exit 0
fi

# --- apply ------------------------------------------------------------------------------------------
if [ "$STATUS" != update-available ] && [ "$FORCE" != 1 ]; then
  echo; note "Nothing installed: $INSTALLED is already installed (latest is $LATEST). Use --force to reinstall."
  exit 0
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_ROOT="${WF_UPDATE_BACKUP_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/gated-agent-workflow/backups}"
BACKUP="$BACKUP_ROOT/$INSTALLED-$STAMP"
mkdir -p "$BACKUP"

if [ "$LAYOUT" = repo-copy ]; then
  # Back up what the installer replaces, then let the new version's own installer do the update.
  for p in .cursor/skills .cursor/agents .cursor/rules .cursor/hooks .workflow/kit; do
    [ -e "$TARGET/$p" ] && mkdir -p "$BACKUP/$(dirname "$p")" && cp -R "$TARGET/$p" "$BACKUP/$p"
  done
  bash "$SRC/tools/install-into-repo.sh" "$TARGET" > "$WORK/install.log" 2>&1 \
    || die install "The installer failed; your previous files are in $BACKUP.
$(tail -5 "$WORK/install.log")"
  grep '^note:' "$WORK/install.log" || true
else
  # Local plugin: replace the whole folder. The backup is outside ~/.cursor/plugins so Grok Build never loads it.
  [ -f "$TARGET/.cursor-plugin/plugin.json" ] || die install "Refusing to replace $TARGET: it does not look like the plugin folder."
  cp -R "$TARGET/." "$BACKUP/"
  rm -rf "$TARGET"
  if ! cp -R "$NEW_PLUGIN" "$TARGET"; then
    rm -rf "$TARGET"; cp -R "$BACKUP" "$TARGET"
    die install "Copying the new version failed; the previous version was put back."
  fi
  chmod +x "$TARGET"/hooks/*.sh "$TARGET"/skills/wf-update/scripts/*.sh 2>/dev/null || true
fi

NOW="$(tr -d '[:space:]' < "$SKILLS_DIR/wf-start/kit/VERSION" 2>/dev/null || true)"
[ "$NOW" = "$LATEST" ] || die install "After installing, the version reads '$NOW', not $LATEST. The previous files are in $BACKUP."
echo
echo "UPDATED=$INSTALLED->$LATEST"
echo "BACKUP=$BACKUP"
note "Installed $LATEST (was $INSTALLED). The previous version is backed up in $BACKUP."
if [ "$LAYOUT" = repo-copy ]; then
  note "Next: reload Grok Build (Developer: Reload Window). .workflow/kit/ was refreshed; .workflow/config.env was not touched."
else
  note "Next: reload Grok Build (Developer: Reload Window), then run /wf-start in each repo to refresh its .workflow/kit/."
fi
