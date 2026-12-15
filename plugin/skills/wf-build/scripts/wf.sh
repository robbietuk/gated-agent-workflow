#!/usr/bin/env bash
# wf.sh - the deterministic half of the gated agent workflow.
#
# The agent decides what code to write; this script does everything that has a right answer: slice
# state, locking tests, the gate (build, tests, lint, locked tests, diff guard), refusing a commit that is
# not green on the current tree, the escalation brief skeleton, traceability and the build report.
# Agents call it instead of following pages of procedure. Each command prints a short result and exits
# non-zero with a reason when it refuses.
#
# Usage: bash wf.sh <command> [args]          (run from anywhere inside the repo)
#   state                          where the work item stands and the next action
#   check-outline                  validate outline.md before it is approved (exit 1 = problems listed)
#                                  criteria are verified by a locked test, a run of the real program
#                                  ("verify: run `<cmd>`", run by every gate) or the user (verify: manual)
#   slice-start <S>                start slice S: clean tree, base commit, prints the slice block
#   lock <S> <test>... [-- <stub>...]  run the tests (they must fail), commit them, lock them
#   gate [<S>] [--reuse]           build, tests, lint, run checks, locked tests, diff guard; logs the tree hash
#   evidence <S>                   the verifier's packet: slice block, commits, locked tests, gate result
#   verdict <S> PASS|FIX|STOP [why]  record the verifier's verdict; FIX counts a round (cap: MAX_VERIFY_ROUNDS)
#   note <S> <text>                park a minor finding for the PR description
#   note <S> premise "<premise> - <probe> - held|false"
#                                  after a failed fix (2nd red run on): the assumption it rested on and the
#                                  probe that tested it (goes into the brief; false ones into the history)
#   commit <S> <summary>           commit the slice, only if PASS and the gate is green on this tree
#   brief <S|PR> <reason>          keep the work on a backup branch, write the brief skeleton into
#                                  decisions.md with the context, progress, attempts and evidence filled in
#   unfilled [brief|summary|<file>]  list '<...>' fields still to fill (exit 1 if any): run before showing
#   pr                             traceability matrix, manual checks, whole-branch diff guard
#   pr-check [<file>]              check pr-description.md is a short briefing: template headings in order,
#                                  at most 40 lines above the traceability block, no '<...>' left, every
#                                  req/hazard ID from traceability.md named (exit 1 = problems listed)
#   report                         build report from the event log
#   summary                        the closing work item summary ($WORK_DIR/summary.md) from the kit's
#                                  template, with what was done, decisions and checks filled in
#   observe <S|PR> <area> <key> <text>  an agent's own observation (a redo, friction, a trend) for /wf-retro,
#                                  kept apart from measured failures
#   keys <log> [step]              print the failure keys the gate would record for a log (to check parsing)
#   record <area> <key> <text>     add a failure found outside the gate (final CI, the user's code read) to
#                                  the repo's failure history, for /wf-retro (with a snapshot of the code)
#   usage <tokens> [note]          record the tokens this work item used, for /wf-retro's measurements
#
# Exit codes: 0 ok / green; 1 refused or red (reason printed); 2 cannot run (setup or usage);
#             3 a locked test changed; 4 the red-run cap is reached (run `brief`).
# State: .workflow/active.env (WORK_DIR, PHASE, SLICE, ...), $WORK_DIR/slices/<S>.env (script-owned),
#        $WORK_DIR/locked-tests.txt ("<S>|<path>"), $WORK_DIR/runs/ (gate logs), $WORK_DIR/build-log.tsv.
#        Repo-wide: .workflow/failure-history.tsv, one line per failure key (red gates, FIX verdicts, briefs,
#        recorded CI and code-read findings), kept across work items and read by /wf-retro. Commit it.
#        .workflow/work-items.tsv, one row per work item at the PR stage (head commit, tokens). Commit it.
#        Each red gate and record keeps the failing code as a local commit under refs/wf/snap/ (not pushed).
# Dependencies: bash (3.2+), git, sed, grep, awk, sort, paste, mktemp, cksum. No jq, no python.

set -u
WF_SELF="${BASH_SOURCE[0]}"
WF_DIR="$(cd "$(dirname "$WF_SELF")" 2>/dev/null && pwd)"

die()  { echo "wf: $*" >&2; exit 2; }
fail() { echo "REFUSED: $*"; exit 1; }

# ---- repo, config, state ------------------------------------------------------------------------------
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
cd "$ROOT" || die "cannot enter $ROOT"
ACTIVE=".workflow/active.env"

kv_get() { # $1 file, $2 key: last KEY=value, quotes and trailing comments stripped, never executed
  [ -f "$1" ] || return 0
  sed -n "s/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}$2=//p" "$1" | tail -n 1 \
    | sed -e 's/^"\([^"]*\)".*$/\1/' -e "s/^'\([^']*\)'.*\$/\1/" -e 's/[[:space:]]#.*$//' \
          -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}
kv_set() { # $1 file, $2 key, $3 value: replace or append KEY=value
  local f="$1" k="$2" v="$3" tmp
  mkdir -p "$(dirname "$f")" 2>/dev/null
  touch "$f" 2>/dev/null || die "cannot write $f"
  tmp="$(mktemp)" || die "mktemp failed"
  KV="$v" awk -v k="$k" 'BEGIN{d=0; v=ENVIRON["KV"]} $0 ~ "^[[:space:]]*(export[[:space:]]+)?" k "=" { if (!d) print k "=" v; d=1; next } {print} END{ if (!d) print k "=" v }' "$f" > "$tmp" \
    && cat "$tmp" > "$f"
  rm -f "$tmp"
}

SELF_AUDIT=""; BUILD_CMD=""; TEST_CMD=""; LINT_CMD=""; DIFF_GUARD=""; DIFF_GUARD_EXCLUDE=""; DIFF_GUARD_EXTRA=""
MAX_STOP_RUNS=""; MAX_SAME_FAILURE=""; MAX_VERIFY_ROUNDS=""; REUSE_GREEN_RUNS=""; BASE_BRANCH=""
# shellcheck disable=SC1091
[ -f .workflow/config.env ] && . .workflow/config.env
case "${MAX_STOP_RUNS:-}" in ''|*[!0-9]*) MAX_STOP_RUNS=3 ;; esac
case "${MAX_SAME_FAILURE:-}" in ''|*[!0-9]*) MAX_SAME_FAILURE=3 ;; esac
case "${MAX_VERIFY_ROUNDS:-}" in ''|*[!0-9]*) MAX_VERIFY_ROUNDS=1 ;; esac
[ "$MAX_STOP_RUNS" -ge 1 ] || MAX_STOP_RUNS=1

WORK_DIR="$(kv_get "$ACTIVE" WORK_DIR)"
need_work() {
  [ -f "$ACTIVE" ] || die "no .workflow/active.env: run /wf-start first"
  [ -n "$WORK_DIR" ] || die "WORK_DIR is empty in .workflow/active.env"
  mkdir -p "$WORK_DIR/slices" "$WORK_DIR/runs" 2>/dev/null || die "cannot create $WORK_DIR/slices"
}
OUTLINE() { echo "$WORK_DIR/outline.md"; }
safe() { printf '%s' "$1" | tr -cd 'A-Za-z0-9_.-'; }
slice_env() { echo "$WORK_DIR/slices/$(safe "$1").env"; }
sget() { kv_get "$(slice_env "$1")" "$2"; }
sset() { kv_set "$(slice_env "$1")" "$2" "$3"; }
log_event() { # slice, event, detail
  printf '%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" "${3:-}" >> "$WORK_DIR/build-log.tsv" 2>/dev/null || true
}
HISTORY=".workflow/failure-history.tsv"
audit_on() { # tolerant: a Windows (CRLF) config.env, quotes, or "False" still switch it off, as in retro.sh
  case "$(printf '%s' "${SELF_AUDIT:-true}" | tr -d '\r"'"'"' ' | tr 'A-Z' 'a-z')" in false) return 1 ;; esac; return 0; }   # SELF_AUDIT=false: no history, snapshots or work-item rows
history_add() { # source, slice, key, detail: one line in the repo-wide failure history (never fails the caller)
  audit_on || return 0
  # Column 7 (snapshot) is the commit that holds the failing code, when the caller set HIST_SNAP: /wf-retro
  # --replay runs a proposed rule against it. Older 6-column lines stay valid.
  local d; d="$(printf '%s' "${4:-}" | tr '\t\r\n' '   ' | cut -c1-200)"
  [ -f "$HISTORY" ] || printf 'date\twork_item\tslice\tsource\tkey\tdetail\tsnapshot\n' > "$HISTORY" 2>/dev/null || return 0
  # Append-only and committed from every branch: union-merge it so two branches never conflict on it.
  [ -f .workflow/.gitattributes ] || printf '*.tsv merge=union text eol=lf\n' > .workflow/.gitattributes 2>/dev/null || true
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$(basename "${WORK_DIR:-none}")" "$2" "$1" \
    "$(printf '%s' "$3" | tr '\t\r\n ' '____' | cut -c1-120)" "$d" "${HIST_SNAP:-}" >> "$HISTORY" 2>/dev/null || true
}
# The code as it is now (uncommitted and untracked files too, .workflow/ left out) as a commit on top of
# HEAD, built from a temporary index: the working tree and the index are not touched. Kept reachable by a
# local ref refs/wf/snap/<work item>/<sha> (never pushed; delete them with
# `git for-each-ref --format='%(refname)' refs/wf/snap | xargs -n1 git update-ref -d`). Prints the sha, or
# nothing when it cannot. Clean tree: HEAD.
snapshot_tree() {
  local idx tr c=""
  audit_on || return 0
  git rev-parse -q --verify HEAD >/dev/null 2>&1 || return 0
  if dirty_outside_workflow; then
    idx="$(mktemp)" || return 0
    cp "$(git rev-parse --git-path index)" "$idx" 2>/dev/null || true
    tr="$(GIT_INDEX_FILE="$idx" sh -c 'git add -A -- . ":(exclude).workflow" && git write-tree' 2>/dev/null)"
    rm -f "$idx"
    [ -n "$tr" ] && c="$(git commit-tree "$tr" -p HEAD -m "wf: failing code kept for /wf-retro --replay" 2>/dev/null)"
  else c="$(git rev-parse HEAD 2>/dev/null)"; fi
  [ -n "$c" ] || return 0
  git update-ref "refs/wf/snap/$(safe "$(basename "${WORK_DIR:-none}")")/$c" "$c" >/dev/null 2>&1 || true
  printf '%s' "$c"
}
# Stable keys for what failed in a gate log, so the same mistake counts as the same thing across work items:
# a lint/type rule id, a compiler diagnostic, a failing test, a diff-guard kind. Prints "key<TAB>example",
# at most 8 keys. Pure text matching on common tool output (ruff full and concise, ast-grep, pyrefly, mypy, eslint, tsc, clang-tidy,
# gcc/clang, MSVC, dotnet, pytest, ctest, jest); anything else falls back to "<step>:unclassified".
failure_keys() { # $1 log, $2 step
  # CR is dropped first: native Windows tools print CRLF, and a trailing \r breaks every end-of-line anchor.
  tr -d '\r' < "$1" 2>/dev/null | grep -v -e '^# ' -e '^\$ ' | awk -v step="$2" '
    function add(k, ex,   b) {
      # A banned-API hit names what is banned, so two ban rules can be told apart: lint:TID251:time.sleep.
      if (k == "lint:TID251" && match(ex, /`[^`]+` is banned/)) { b = substr(ex, RSTART + 1, RLENGTH - 1); sub(/`.*$/, "", b); k = k ":" b }
      if (k == "" || (k in seen) || n >= 8) return; seen[k] = 1; n++; sub(/^[ \t]+/, "", ex); printf "%s\t%s\n", k, substr(ex, 1, 160) }
    {
      line = $0
      if (match(line, /^(suppression|skipped-test|weakened-ci|loosened-lint|project-rule) /)) { add("guard:" substr(line, 1, RLENGTH - 1), line); next }
      if (match(line, /^(FAILED|FAIL|ERROR)[ :]+[^ ]+(::|\.py|\.ts|\.js|\.sh|Test|_test|test_)[^ ]*/)) {
        t = substr(line, RSTART, RLENGTH); sub(/^(FAILED|FAIL|ERROR)[ :]+/, "", t); sub(/\[.*$/, "", t); add("test:" t, line); next }
      if (match(line, /[0-9]+\/[0-9]+ Test +#[0-9]+: [^ ]+ .*(Failed|\*\*\*)/)) {
        t = line; sub(/^.*Test +#[0-9]+: /, "", t); sub(/ .*$/, "", t); add("test:" t, line); next }
      if (match(line, /^ *(✕|×) /)) { t = line; sub(/^ *(✕|×) /, "", t); sub(/ \([0-9]+ ?m?s\)$/, "", t); add("test:" t, line); next }
      if (match(line, /^(error|warning|help|hint|info|note)\[[A-Za-z0-9_.-]+\]: /)) { t = substr(line, RSTART, RLENGTH); sub(/^[a-z]+\[/, "", t); sub(/\]: $/, "", t); add("lint:" t, line); next }
      if (match(line, /^[A-Z]+[0-9]+ (\[\*\] )?[A-Z`]/)) { t = line; sub(/ .*$/, "", t); add("lint:" t, line); next }
      if (match(line, /\[-W[a-zA-Z0-9=_-]+\]/)) { add("build:" substr(line, RSTART + 1, RLENGTH - 2), line); next }
      if (match(line, /(error|warning) (C|CS|LNK|MSB|NU|CA|IDE|TS)[0-9]+/)) { t = substr(line, RSTART, RLENGTH); sub(/^(error|warning) /, "", t)
        add((t ~ /^TS/ ? "types:" : (t ~ /^(CA|IDE)/ ? "lint:" : "build:")) t, line); next }
      if (match(line, /:[0-9]+:[0-9]+: [A-Z]+[0-9]+ /)) { t = substr(line, RSTART, RLENGTH); sub(/^:[0-9]+:[0-9]+: /, "", t); sub(/ $/, "", t); add("lint:" t, line); next }
      if (match(line, /^ *[0-9]+:[0-9]+ +(error|warning) +.* [@a-z0-9\/-]+$/)) { t = line; sub(/^.* /, "", t); add("lint:" t, line); next }
      if (match(line, /\[[a-z][a-z0-9]*(-[a-z0-9]+)+(\.[a-z0-9-]+)*(,[a-z0-9.-]+)*\] *$/)) { t = substr(line, RSTART + 1, RLENGTH - 1); sub(/\] *$/, "", t); sub(/,.*$/, "", t)
        add((line ~ /^(ERROR|WARN)[ :]/ ? "types:" : (line ~ /\.(c|cc|cpp|cxx|h|hpp):/ || step == "lint" ? "lint:" : "types:")) t, line); next }
      if (match(line, /error: [^[]*\[[a-z-]+\] *$/)) { t = substr(line, RSTART, RLENGTH); sub(/^.*\[/, "", t); sub(/\].*$/, "", t); add("types:" t, line); next }
    }
    END { if (n == 0) printf "%s:unclassified\t\n", step }'
}
need_slice_arg() {
  [ -n "${1:-}" ] || die "missing slice id (e.g. S1)"
  [ "$(safe "$1")" = "$1" ] || die "bad slice id: $1"
}

# Hash of the working tree's files (tracked + untracked-not-ignored, .workflow/ left out). Same content,
# same hash, committed or not. Read-only. Logged in each gate log as "# tree <hash>".
tree_hash() {
  local lst
  lst="$(mktemp)" || return 0
  { git ls-files -z -c -- . ':(exclude).workflow'; git ls-files -z -o --exclude-standard -- . ':(exclude).workflow'; } 2>/dev/null \
    | sort -zu | while IFS= read -r -d '' f; do [ -f "$f" ] && printf '%s\n' "$f"; done > "$lst"
  if [ -s "$lst" ]; then paste "$lst" <(git hash-object --stdin-paths < "$lst" 2>/dev/null) | git hash-object --stdin 2>/dev/null; fi
  rm -f "$lst"
}
dirty_outside_workflow() { git status --porcelain -- . ':(exclude).workflow' 2>/dev/null | grep -q .; }

# ---- outline parsing -----------------------------------------------------------------------------------
slice_ids() { [ -f "$(OUTLINE)" ] && sed -n 's/^###[[:space:]]\{1,\}\(S[0-9][0-9]*\)[:[:space:]].*/\1/p' "$(OUTLINE)"; }
slice_block() { # $1 slice id: the "### S1: ..." block, up to the next ### or ## heading
  [ -f "$(OUTLINE)" ] || return 0
  awk -v s="$1" '
    $0 ~ "^###[[:space:]]+" s "([:[:space:]]|$)" { on = 1; print; next }
    on && /^##/ { exit }
    on { print }' "$(OUTLINE)"
}
field() { # $1 block text, $2 field name: the text after "- **Name:**"
  printf '%s\n' "$1" | sed -n "s/^[[:space:]]*-[[:space:]]*\*\*$2:\*\*[[:space:]]*//p" | head -n 1 | sed 's/[[:space:]]*<!--.*$//; s/[[:space:]]*$//'
}
ac_lines()   { printf '%s\n' "$1" | grep -E '^[[:space:]]+-[[:space:]]+(\[[ xX]\][[:space:]]+)?AC[0-9]+' || true; }
run_cmds()   { printf '%s\n' "$1" | sed -n 's/.*verify: run `\([^`]*\)`.*/\1/p'; }  # AC "(verify: run `<cmd>`)"
test_lines() { printf '%s\n' "$1" | awk '/\*\*Tests to write:\*\*/{on=1; next} on && /^[[:space:]]*-[[:space:]]*\*\*/{exit} on && /^[[:space:]]+-[[:space:]]+[^[:space:]]/{print}'; }
ids_in() { grep -oE '[A-Z][A-Z0-9]*-[0-9][0-9A-Za-z.]*' | sed 's/\.$//' | sort -u; }
set_outline_status() { # $1 slice, $2 status
  local f tmp; f="$(OUTLINE)"; [ -f "$f" ] || return 0
  tmp="$(mktemp)" || return 0
  awk -v s="$1" -v st="$2" '
    $0 ~ "^###[[:space:]]+" s "([:[:space:]]|$)" { on = 1; print; next }
    on && /^##/ { on = 0 }
    on && /^[[:space:]]*-[[:space:]]*\*\*Status:\*\*/ { sub(/\*\*Status:\*\*.*/, "**Status:** " st) }
    { print }' "$f" > "$tmp" && cat "$tmp" > "$f"
  rm -f "$tmp"
}

# ---- commands ------------------------------------------------------------------------------------------
cmd_state() {
  need_work
  local phase s st next=""
  phase="$(kv_get "$ACTIVE" PHASE)"
  echo "WORK_DIR=$WORK_DIR"
  echo "PHASE=${phase:-?}"
  echo "BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  echo "OUTLINE=$(grep -m1 -E '^- \*\*Status:\*\*' "$(OUTLINE)" 2>/dev/null | sed 's/^- \*\*Status:\*\*[[:space:]]*//')"
  for s in $(slice_ids); do
    st="$(sget "$s" STATUS)"; [ -n "$st" ] || st=todo
    echo "SLICE $s $st rounds=$(sget "$s" VERIFY_ROUNDS) commit=$(sget "$s" COMMIT_SHA)"
    if [ -z "$next" ] && [ "$st" != done ]; then next="$s"; fi
  done
  dirty_outside_workflow && echo "TREE=dirty" || echo "TREE=clean"
  if [ -z "$next" ]; then echo "NEXT=all slices done: /wf-pr"
  else
    case "$(sget "$next" STATUS)" in
      implementing) echo "NEXT=$next is implementing: finish it, gate, verify, commit" ;;
      escalated)    echo "NEXT=$next is escalated: answer the brief in decisions.md (/wf-escalate)" ;;
      *)            echo "NEXT=wf.sh slice-start $next" ;;
    esac
  fi
}

cmd_check_outline() {
  need_work
  local f problems=0 ids s blk v acs tests ac n dep spec_ids slice_req_all="" seen=" " id
  f="$(OUTLINE)"
  [ -f "$f" ] || { echo "PROBLEM: $f does not exist"; exit 1; }
  p() { echo "PROBLEM: $*"; problems=$((problems + 1)); }
  ids="$(slice_ids)"
  [ -n "$ids" ] || p "no slices (headings like '### S1: <goal>')"
  for s in $ids; do
    case "$seen" in *" $s "*) p "$s appears twice" ;; esac
    blk="$(slice_block "$s")"
    v="$(field "$blk" Goal)";  { [ -n "$v" ] && [ "${v#<}" = "$v" ]; } || p "$s: Goal is empty"
    v="$(field "$blk" Risk)";  case "$v" in low*|med*|high*) ;; *) p "$s: Risk must start with low, med or high" ;; esac
    v="$(field "$blk" 'Req IDs')"; [ -n "$v" ] || p "$s: Req IDs is empty (write 'none' if there are none)"
    slice_req_all="$slice_req_all $v"
    dep="$(field "$blk" 'Depends on')"
    [ -n "$dep" ] || p "$s: Depends on is empty (write 'none')"
    for d in $(printf '%s' "$dep" | grep -oE 'S[0-9]+'); do
      case "$seen" in *" $d "*) ;; *) p "$s depends on $d, which is not an earlier slice" ;; esac
    done
    acs="$(ac_lines "$blk")"
    [ -n "$acs" ] || p "$s: no acceptance criteria (lines like '  - AC1 (verify: test): Given ...')"
    tests="$(test_lines "$blk")"
    while IFS= read -r ac; do
      [ -n "$ac" ] || continue
      n="$(printf '%s' "$ac" | grep -oE 'AC[0-9]+' | head -n 1)"
      case "$ac" in
        *'verify: manual'*) ;;
        *'verify: run `'*'`'*) ;;
        *'verify: run'*) p "$s: $n is 'verify: run' but has no command in backticks, e.g. (verify: run \`./app --selftest\`)" ;;
        *'verify: test'*)
          printf '%s\n' "$tests" | grep -Eq -- "->.*(^|[^A-Za-z0-9])$n([^0-9]|\$)" || p "$s: $n is 'verify: test' but no line under Tests to write ends '-> $n'" ;;
        *) p "$s: $n has no '(verify: test)', '(verify: run \`<cmd>\`)' or '(verify: manual)'" ;;
      esac
    done <<EOF_ACS
$acs
EOF_ACS
    while IFS= read -r t; do
      [ -n "$t" ] || continue
      case "$t" in *'->'*) ;; *) p "$s: test line has no '-> ACn': $(printf '%s' "$t" | sed 's/^[[:space:]]*//')" ;; esac
    done <<EOF_TESTS
$tests
EOF_TESTS
    seen="$seen$s "
  done
  # Every requirement / hazard ID named in the spec (or bug report) lands on a slice, and back.
  spec_ids="$(for x in "$WORK_DIR/spec.md" "$WORK_DIR/bug-report.md"; do
      [ -f "$x" ] || continue
      grep -E '^\- \*\*(Requirement / hazard IDs|Linked requirement / hazard IDs):\*\*|^- \[[ xX]\] ' "$x" | grep -v '<'
    done | ids_in)"
  for id in $spec_ids; do
    printf '%s' "$slice_req_all" | grep -qw -- "$id" || p "$id is in the spec but on no slice's Req IDs"
  done
  if [ -n "$spec_ids" ]; then
    for id in $(printf '%s' "$slice_req_all" | ids_in); do
      printf '%s\n' "$spec_ids" | grep -qx -- "$id" || p "$id is on a slice but not in the spec's ID list"
    done
  fi
  if [ "$problems" -gt 0 ]; then echo "check-outline: $problems problem(s)"; exit 1; fi
  echo "check-outline: OK ($(printf '%s\n' "$ids" | grep -c .) slices)"
}

cmd_slice_start() {
  need_work; need_slice_arg "${1:-}"
  local s="$1" blk st dep d dst base
  [ -f "$(OUTLINE)" ] || fail "no outline.md"
  grep -qE '^- \*\*Status:\*\*[[:space:]]*approved' "$(OUTLINE)" || fail "outline.md is not approved"
  blk="$(slice_block "$s")"; [ -n "$blk" ] || fail "no slice $s in outline.md"
  [ "$(kv_get "$ACTIVE" PHASE)" = build ] || fail "PHASE is not build (/wf-build sets it)"
  st="$(sget "$s" STATUS)"
  [ "$st" = done ] && fail "$s is already done ($(sget "$s" COMMIT_SHA))"
  dep="$(field "$blk" 'Depends on')"
  for d in $(printf '%s' "$dep" | grep -oE 'S[0-9]+'); do
    dst="$(sget "$d" STATUS)"; [ "$dst" = done ] || fail "$s depends on $d, which is ${dst:-todo}"
  done
  for d in $(slice_ids); do
    [ "$d" = "$s" ] && continue
    [ "$(sget "$d" STATUS)" = implementing ] && fail "$d is still implementing: commit or brief it first"
  done
  if [ "$st" = implementing ] || [ "$st" = started ] || [ "$st" = escalated ] || [ -n "$(sget "$s" LOCK_SHA)" ]; then
    # Resuming, or tests locked earlier (bug track: /wf-debug locked the regression test).
    base="$(sget "$s" BASE_SHA)"
    [ -n "$base" ] || { base="$(git rev-parse "$(sget "$s" LOCK_SHA)^" 2>/dev/null)"; sset "$s" BASE_SHA "$base"; }
    if [ "$st" = escalated ]; then
      # The user answered a brief with "resume": a fresh budget, the same work.
      sset "$s" RED_RUNS 0; sset "$s" VERIFY_ROUNDS 0; sset "$s" VERDICT ""
      log_event "$s" resume "after brief"
    fi
    if [ -n "$(sget "$s" LOCK_SHA)" ]; then sset "$s" STATUS implementing; set_outline_status "$s" implementing
    else sset "$s" STATUS started; set_outline_status "$s" started; fi
    echo "RESUME $s (base ${base:0:12}, lock $(sget "$s" LOCK_SHA | cut -c1-12))"
  else
    dirty_outside_workflow && fail "the working tree has uncommitted changes outside .workflow/: commit or stash them first"
    base="$(git rev-parse HEAD)"
    sset "$s" BASE_SHA "$base"; sset "$s" STATUS started; sset "$s" LOCK_SHA ""
    sset "$s" VERIFY_ROUNDS 0; sset "$s" RED_RUNS 0
    set_outline_status "$s" started
    log_event "$s" start "$base"
  fi
  kv_set "$ACTIVE" SLICE "$s"; kv_set "$ACTIVE" BASE_SHA "$base"; kv_set "$ACTIVE" LOCK_SHA "$(sget "$s" LOCK_SHA)"
  rm -f "$WORK_DIR/runs/.same-$s" 2>/dev/null
  echo "SLICE $s  base $(git rev-parse --short "$base")  branch $(git rev-parse --abbrev-ref HEAD)"
  echo "---- slice block (outline.md) ----"
  printf '%s\n' "$blk"
  echo "---- design constraints: read 'Patterns to follow', 'Interfaces and data' and 'Risks and hazards' in"
  for d in design.md spec.md bug-report.md; do [ -f "$WORK_DIR/$d" ] && echo "     $WORK_DIR/$d"; done
  if [ -s .workflow/lessons.md ]; then
    echo "---- repo lessons (.workflow/lessons.md, from /wf-retro: mistakes that kept coming back here) ----"
    grep -E '^[[:space:]]*- ' .workflow/lessons.md | head -n 20
  fi
  echo "NEXT: write the failing tests listed above, then: wf.sh lock $s <test files>"
}

cmd_lock() {
  need_work; need_slice_arg "${1:-}"
  local s="$1"; shift
  local tests=() stubs=() mode=t a rc ids msg base lockf
  for a in "$@"; do
    if [ "$a" = "--" ]; then mode=s; continue; fi
    [ -e "$a" ] || fail "$a does not exist"
    if [ "$mode" = t ]; then tests+=("$a"); else stubs+=("$a"); fi
  done
  [ "${#tests[@]}" -gt 0 ] || die "usage: wf.sh lock <S> <test file>... [-- <stub file>...]"
  [ -z "$(sget "$s" LOCK_SHA)" ] || fail "$s already has locked tests ($(sget "$s" LOCK_SHA | cut -c1-12))"
  [ -n "${TEST_CMD:-}" ] || die "TEST_CMD is empty in .workflow/config.env"
  base="$(sget "$s" BASE_SHA)"
  if [ -z "$base" ]; then base="$(git rev-parse HEAD)"; sset "$s" BASE_SHA "$base"; fi
  # Only the tests (and stubs) may be in this commit.
  git diff --cached --quiet || fail "the index has staged changes: unstage them, lock commits only the tests"
  lockf="$WORK_DIR/runs/lock-$s.log"
  { echo "# lock $s | $(date '+%Y-%m-%d %H:%M:%S') | TEST_CMD=$TEST_CMD"; } > "$lockf"
  if [ -n "${BUILD_CMD:-}" ]; then
    ( bash -c "$BUILD_CMD" ) >> "$lockf" 2>&1 </dev/null || true   # a missing symbol may fail the build: that is a failing test too
  fi
  ( bash -c "$TEST_CMD" ) >> "$lockf" 2>&1 </dev/null; rc=$?
  echo "# exit $rc" >> "$lockf"
  if [ "$rc" -eq 0 ]; then
    fail "TEST_CMD passes with the new tests, so they do not test missing behaviour yet. Make each one fail for the expected reason first. Log: $lockf"
  fi
  ids="$(field "$(slice_block "$s")" 'Req IDs')"
  git add -- "${tests[@]}" ${stubs[@]+"${stubs[@]}"} || fail "git add failed"
  msg="test($s): lock failing tests"; [ -n "$ids" ] && [ "$ids" != none ] && msg="$msg [$ids]"
  git commit -q -m "$msg" -- "${tests[@]}" ${stubs[@]+"${stubs[@]}"} || fail "git commit failed"
  sset "$s" LOCK_SHA "$(git rev-parse HEAD)"; sset "$s" STATUS implementing
  [ -n "$(sget "$s" VERIFY_ROUNDS)" ] || sset "$s" VERIFY_ROUNDS 0
  for a in "${tests[@]}"; do echo "$s|$a" >> "$WORK_DIR/locked-tests.txt"; done
  kv_set "$ACTIVE" SLICE "$s"; kv_set "$ACTIVE" LOCK_SHA "$(git rev-parse HEAD)"
  set_outline_status "$s" implementing
  log_event "$s" lock "$(git rev-parse --short HEAD) ${tests[*]}"
  echo "LOCKED $s at $(git rev-parse --short HEAD): ${tests[*]}"
  echo "Failing run (first lines of the failure are in $lockf):"
  grep -iE 'fail|error|assert' "$lockf" | head -n 8
  echo "NEXT: implement until the gate is green: wf.sh gate $s"
}

# Locked tests: every path in locked-tests.txt must be unchanged since this slice's lock commit (or its
# base, before it locks). Sequential slices: the current branch holds every earlier lock.
check_locks() { # $1 slice (unused but kept for the call shape); prints changed paths, returns 1 if any
  # Every locked path is compared with the lock commit of the slice that locked it, so the check covers
  # earlier slices' tests too and works for the branch-level gate (gate PR).
  local line o p ref out="" c
  [ -f "$WORK_DIR/locked-tests.txt" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | sed -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *'|'*) o="${line%%|*}"; p="${line#*|}" ;; *) o="${1:-}"; p="$line" ;; esac
    [ -n "$p" ] || continue
    ref="$(sget "$o" LOCK_SHA)"; [ -n "$ref" ] || ref="$(sget "$o" BASE_SHA)"
    [ -n "$ref" ] || continue
    c="$(git diff --name-only "$ref" -- "$p" 2>/dev/null)"
    [ -n "$c" ] && out="$out$c
"
  done < "$WORK_DIR/locked-tests.txt"
  [ -z "$out" ] && return 0
  printf '%s' "$out" | sort -u; return 1
}

lock_ref_of() { # $1 path, $2 fallback slice: the lock commit of the slice that locked the path
  local o ref
  o="$(grep -F "|$1" "$WORK_DIR/locked-tests.txt" 2>/dev/null | head -n 1 | cut -d'|' -f1)"; [ -n "$o" ] || o="$2"
  ref="$(sget "$o" LOCK_SHA)"; [ -n "$ref" ] || ref="$(sget "$o" BASE_SHA)"
  printf '%s' "${ref:-HEAD}"
}

cmd_gate() {
  need_work
  local s="" reuse=false a c
  for a in "$@"; do
    case "$a" in --reuse) reuse=true ;; -*) die "unknown option $a" ;; *) s="$a" ;; esac
  done
  [ -n "$s" ] || s="$(kv_get "$ACTIVE" SLICE)"
  need_slice_arg "$s"
  local log="$WORK_DIR/runs/gate-$s.log" tree rc=0 step="" runfail="" changed base reds sig prev pn same=1 guard skipped
  tree="$(tree_hash)"
  # Reuse a green run of exactly these files.
  if [ "$reuse" = true ] && [ "${REUSE_GREEN_RUNS:-true}" != false ] && [ -f "$log" ] \
     && grep -q "^# tree ${tree} " "$log" && [ "$(grep '^# exit ' "$log" | tail -n 1)" = "# exit 0" ]; then
    echo "GREEN (reused: $log, tree ${tree:0:12})"; log_event "$s" gate-reuse "${tree:0:12}"; exit 0
  fi
  # 1. Locked tests.
  if ! changed="$(check_locks "$s")"; then
    { echo "# gate $s | $(date '+%Y-%m-%d %H:%M:%S')"; echo "# tree ${tree:-unknown} | HEAD $(git rev-parse HEAD)"; echo "locked tests changed:"; echo "$changed"; echo "# exit 3"; } > "$log"
    log_event "$s" gate-locked "$(printf '%s' "$changed" | tr '\n' ' ')"
    HIST_SNAP="$(snapshot_tree)"
    printf '%s\n' "$changed" | while IFS= read -r c; do [ -n "$c" ] && history_add gate-locked "$s" "locked:$c" "locked test edited"; done
    echo "LOCKED-TEST-CHANGED $s:"; printf '%s\n' "$changed"
    echo "Locked tests define done. Keep your edit in a stash, then restore them:"
    echo "  git stash push -m 'wf: locked-test edit $s' -- $(printf '%s' "$changed" | tr '\n' ' ')"
    printf '%s\n' "$changed" | while IFS= read -r c; do
      [ -n "$c" ] && echo "  git checkout $(lock_ref_of "$c" "$s") -- $c"
    done
    echo "Then fix the production code. If a locked test itself is wrong: wf.sh brief $s \"locked test wrong\"."
    exit 3
  fi
  [ -n "${BUILD_CMD:-}${TEST_CMD:-}" ] || die "BUILD_CMD and TEST_CMD are both empty in .workflow/config.env"
  # 2. Build, tests, lint.
  { echo "# gate $s | $(date '+%Y-%m-%d %H:%M:%S')"
    echo "# tree ${tree:-unknown} | HEAD $(git rev-parse HEAD)"
    echo "# cmd BUILD_CMD=${BUILD_CMD:-} | TEST_CMD=${TEST_CMD:-} | LINT_CMD=${LINT_CMD:-}"; } > "$log"
  for a in BUILD TEST LINT; do
    eval "c=\${${a}_CMD:-}"
    [ -n "$c" ] || continue
    echo "\$ $c" >> "$log"
    ( bash -c "$c" ) >> "$log" 2>&1 </dev/null; rc=$?
    if [ "$rc" -ne 0 ]; then step="$(printf '%s' "$a" | tr 'A-Z' 'a-z')"; [ "$step" = test ] && step=tests; break; fi
  done
  # 2b. Run checks: each "verify: run `<cmd>`" criterion drives the real program and must exit 0
  #     (the slice's own; for the branch gate PR, every slice's).
  if [ "$rc" -eq 0 ] && [ -f "$(OUTLINE)" ]; then
    local rs rcmd rlist=""
    if [ "$s" = PR ]; then for rs in $(slice_ids); do rlist="$rlist$(run_cmds "$(slice_block "$rs")")
"; done
    else rlist="$(run_cmds "$(slice_block "$s")")"; fi
    while IFS= read -r rcmd; do
      [ -n "$rcmd" ] || continue
      echo "\$ $rcmd   # verify: run" >> "$log"
      ( bash -c "$rcmd" ) >> "$log" 2>&1 </dev/null; rc=$?
      [ "$rc" -eq 0 ] || { step="run-check"; runfail="$rcmd"; break; }
    done <<EOF_RUNS
$rlist
EOF_RUNS
  fi
  # 3. Diff guard against the slice's base.
  if [ "$rc" -eq 0 ] && [ "${DIFF_GUARD:-true}" != false ]; then
    base="$(sget "$s" BASE_SHA)"
    guard="$WF_DIR/../../../hooks/diff-guard.sh"
    if [ -z "$base" ]; then echo "# diff-guard skipped: no BASE_SHA for $s" >> "$log"
    elif [ ! -f "$guard" ]; then echo "# diff-guard skipped: $guard not found" >> "$log"
    else
      echo "\$ diff-guard.sh $base" >> "$log"
      DIFF_GUARD_EXCLUDE="${DIFF_GUARD_EXCLUDE:-}" DIFF_GUARD_EXTRA="${DIFF_GUARD_EXTRA:-}" \
        bash "$guard" "$ROOT" "$base" "$ROOT/$WORK_DIR/allowed-suppressions.txt" >> "$log" 2>&1 </dev/null
      a=$?
      if [ "$a" -eq 1 ]; then rc=1; step=diff-guard; elif [ "$a" -ne 0 ]; then echo "# diff-guard could not run (exit $a)" >> "$log"; fi
    fi
  fi
  echo "# exit $rc" >> "$log"
  if [ "$rc" -eq 0 ]; then
    sset "$s" RED_RUNS 0; rm -f "$WORK_DIR/runs/.same-$s"
    log_event "$s" gate-green "${tree:0:12}"
    echo "GREEN $s (tree ${tree:0:12}, log $log)"
    exit 0
  fi
  # Red: count it, and spot the same failure coming back.
  reds="$(sget "$s" RED_RUNS)"; case "$reds" in ''|*[!0-9]*) reds=0 ;; esac
  reds=$((reds + 1)); sset "$s" RED_RUNS "$reds"
  sig="$(grep -v -e '^# ' -e '^\$ ' "$log" | grep -iE 'fail|error|assert|panic|exception|^(suppression|skipped-test|weakened-ci|loosened-lint|project-rule) ' \
        | sed -E 's/0x[0-9a-fA-F]+/H/g; s/[0-9]+/N/g' | sort -u | cksum | tr -d ' ')"
  sig="${step}:${sig:-none}"
  if [ -f "$WORK_DIR/runs/.same-$s" ]; then
    read -r prev pn < "$WORK_DIR/runs/.same-$s" 2>/dev/null || prev=""
    case "${pn:-}" in ''|*[!0-9]*) pn=0 ;; esac
    [ "$prev" = "$sig" ] && same=$((pn + 1))
  fi
  echo "$sig $same" > "$WORK_DIR/runs/.same-$s"
  # The last red run asked for the premise (it was red run 2 or later, not the diff guard): was one recorded
  # before this fix? A warning, not a refusal: the gate never blocks on paperwork.
  skipped=""
  if [ "$reds" -ge 3 ]; then
    skipped="$(awk -F'\t' -v s="$s" '$2 == s && $3 == "gate-red" { r = ($4 !~ /^diff-guard /); p = 0 } $2 == s && $3 == "premise" { p = 1 } END { if (r && !p) print "yes" }' "$WORK_DIR/build-log.tsv" 2>/dev/null)"
  fi
  log_event "$s" gate-red "$step run $reds"
  HIST_SNAP="$(snapshot_tree)"
  if [ "$step" = run-check ]; then
    history_add gate-run-check "$s" "run:$runfail" "verify: run check failed"
  else
    failure_keys "$log" "$step" | while IFS="$(printf '\t')" read -r a c; do history_add "gate-$step" "$s" "$a" "$c"; done
  fi
  if [ "$reds" -ge "$MAX_STOP_RUNS" ] || { [ "$MAX_SAME_FAILURE" -gt 0 ] && [ "$same" -ge "$MAX_SAME_FAILURE" ]; }; then
    HIST_SNAP="" history_add cap "$s" "process:cap-$step" "gate capped after $reds red runs"
    if [ "$reds" -ge "$MAX_STOP_RUNS" ]; then echo "CAP $s: red $reds runs in a row (MAX_STOP_RUNS=$MAX_STOP_RUNS)."
    else echo "CAP $s: the same $step failure $same runs in a row (MAX_SAME_FAILURE=$MAX_SAME_FAILURE): retrying is not converging."; fi
    [ -n "$skipped" ] && premise_skipped "$s"
    [ "$step" = diff-guard ] || [ "$reds" -lt 2 ] || premise_step "$s" "$same" cap
    echo "Stop changing code and keep the work as it is. Run: wf.sh brief $s \"<what you tried and why it does not converge>\""
    echo "Failed step: $step. Log: $log. Last lines:"; tail -n 30 "$log"
    exit 4
  fi
  if [ "$step" = diff-guard ]; then
    echo "RED $s: diff guard (run $reds of $MAX_STOP_RUNS). The change adds a line that switches a check off (suppression, skipped test, weakened CI, loosened lint). Remove it and fix the cause. Only the user can allow an exception (decisions.md, then allowed-suppressions.txt)."
  else
    echo "RED $s: $step failed (run $reds of $MAX_STOP_RUNS). Fix the code, not the tests; never silence a check."
  fi
  [ -n "$skipped" ] && premise_skipped "$s"
  [ "$step" = diff-guard ] || [ "$reds" -lt 2 ] || premise_step "$s" "$same" fix
  echo "Log: $log. Last lines:"; tail -n 40 "$log"
  exit 1
}

# A fix that did not make the gate green rested on something that is not true, and the next fix built on
# the same assumption fails too. From the second red run on, name it and test it before fixing again
# (pstack's principle-attack-the-premise). The first red run is a plain fix: most have an obvious cause.
# Not for the diff guard: there the cause is the line it names.
premise_step() { # $1 slice, $2 runs of the same failure, $3 fix|cap
  if [ "$2" -ge 2 ]; then echo "PREMISE $1: the same failure $2 runs in a row, so the last fix rested on a wrong assumption. Before another fix:"
  else echo "PREMISE $1: your last fix did not make the gate green, so it rested on something that is not true. Before another fix:"; fi
  echo "  1. Write down the premise: the one sentence your last fix assumed was true."
  echo "  2. Test it directly with a probe that would come out differently if it were false (a print, an assert,"
  echo "     a one-line run). A probe is a check, not a fix: take it out afterwards. Look at where the failures"
  echo "     fall (which test, input, platform, run), not only how far off they are."
  echo "  3. Record it: wf.sh note $1 premise \"<premise> - <probe> - held|false\""
  if [ "$3" = cap ]; then echo "  Do this before the brief (if you have not for this failure): the brief then says what was assumed and checked."
  else
    echo "  False: fix from what the failures share that the premise did not predict. If one part always ends up on"
    echo "  the losing side, change what puts it there; do not add something that cleans up after it (a retry, a"
    echo "  sleep, a catch-and-ignore). Held: the cause is elsewhere; name the next assumption and probe that."
  fi
}
premise_skipped() { # $1 slice: the last red run asked for the premise and none was recorded before this fix
  log_event "$1" premise-skipped ""
  echo "WARNING $1: the last red run asked for the premise, and this fix went ahead without one (no wf.sh note $1 premise)."
}

cmd_evidence() {
  need_work; need_slice_arg "${1:-}"
  local s="$1" base lock log tree last
  base="$(sget "$s" BASE_SHA)"; lock="$(sget "$s" LOCK_SHA)"
  [ -n "$base" ] || fail "$s has not started"
  log="$WORK_DIR/runs/gate-$s.log"; tree="$(tree_hash)"
  echo "== Evidence packet for $s (give this to the verifier verbatim) =="
  echo "SCOPE=slice  SLICE=$s  WORK_DIR=$WORK_DIR"
  echo "BASE_SHA=$base  LOCK_SHA=${lock:-none}  HEAD=$(git rev-parse HEAD)  (diff: git diff $base)"
  echo "Design: $(for d in design.md spec.md bug-report.md; do [ -f "$WORK_DIR/$d" ] && printf '%s ' "$WORK_DIR/$d"; done)"
  echo "Locked tests of this slice: $(grep "^$s|" "$WORK_DIR/locked-tests.txt" 2>/dev/null | cut -d'|' -f2- | tr '\n' ' ')"
  echo "Changed files:"; git diff --stat "$base" -- . ':(exclude).workflow' | tail -n 25
  if [ -f "$log" ]; then
    last="$(grep '^# exit ' "$log" | tail -n 1)"
    if grep -q "^# tree ${tree} " "$log" && [ "$last" = "# exit 0" ]; then
      echo "Gate: GREEN on this exact tree (build, tests, lint, locked tests, diff guard). Log: $log"
    else
      echo "Gate: NOT GREEN on this tree ($last; the files changed since, or it failed). Run wf.sh gate $s before verifying."
    fi
  else echo "Gate: never run. Run wf.sh gate $s before verifying."
  fi
  echo "Verify rounds used: $(sget "$s" VERIFY_ROUNDS)/$MAX_VERIFY_ROUNDS"
  echo "Notes already parked: $(grep -c "^- \[$s\]" "$WORK_DIR/notes.md" 2>/dev/null || echo 0)"
  echo "---- slice block ----"; slice_block "$s"
}

cmd_verdict() {
  need_work; need_slice_arg "${1:-}"
  local s="$1" v="${2:-}" n why
  case "$v" in PASS|FIX|STOP) ;; *) die "usage: wf.sh verdict <S> PASS|FIX|STOP [<one-line reason>]" ;; esac
  shift 2; why="$*"
  n="$(sget "$s" VERIFY_ROUNDS)"; case "$n" in ''|*[!0-9]*) n=0 ;; esac
  sset "$s" VERDICT "$v"
  [ "$v" = PASS ] && sset "$s" VERDICT_TREE "$(tree_hash)"
  log_event "$s" "verdict-$v" "round $n"
  [ "$v" = PASS ] || sset "$s" LAST_FINDING "$(printf '%s' "${why:-}" | tr '\t\r\n' '   ' | cut -c1-200)"
  case "$v" in FIX|STOP) history_add "verify-$v" "$s" "process:verifier-$(printf '%s' "$v" | tr 'A-Z' 'a-z')" "${why:-verifier verdict $v}" ;; esac
  case "$v" in
    PASS) echo "PASS recorded for $s. NEXT: wf.sh commit $s \"<summary>\"" ;;
    STOP) echo "STOP recorded for $s. NEXT: wf.sh brief $s \"<the plan issue>\"" ;;
    FIX)
      n=$((n + 1)); sset "$s" VERIFY_ROUNDS "$n"
      if [ "$n" -gt "$MAX_VERIFY_ROUNDS" ]; then
        echo "CAP $s: verifier still says FIX after $MAX_VERIFY_ROUNDS fix rounds. NEXT: wf.sh brief $s \"verify-round cap\""; exit 4
      fi
      echo "FIX round $n of $MAX_VERIFY_ROUNDS for $s. Fix the BLOCKER/IMPORTANT findings, run wf.sh gate $s, then resume the same verifier with only those findings." ;;
  esac
}

cmd_note() {
  need_work; need_slice_arg "${1:-}"
  local s="$1"; shift
  [ -n "$*" ] || die "usage: wf.sh note <S> <text>"
  if [ "$1" = premise ]; then shift; note_premise "$s" "$*"; return; fi
  [ -f "$WORK_DIR/notes.md" ] || printf '# Parked findings (minor, for the code read)\n\n' > "$WORK_DIR/notes.md"
  printf -- '- [%s] %s\n' "$s" "$*" >> "$WORK_DIR/notes.md"
  log_event "$s" note "$*"
  echo "NOTED for the PR description: [$s] $*"
}

# A premise and its probe, after a red gate. Kept in the event log for the brief; a false one also
# goes into the failure history (source premise), where /wf-retro lists it as a rule candidate.
note_premise() { # $1 slice, $2 "<premise> - <probe> - held|false"
  local s="$1" t r use='usage: wf.sh note <S> premise "<premise> - <probe> - held|false"'
  t="$(printf '%s' "$2" | tr '\t\r\n' '   ' | sed 's/[[:space:]]*$//')"
  case "$t" in *" - "*" - "*) ;; *) die "$use" ;; esac
  r="$(printf '%s' "${t##* - }" | tr 'A-Z' 'a-z')"
  case "$r" in held|false) ;; *) die "$use (the last part must be held or false, not '${t##* - }')" ;; esac
  log_event "$s" premise "$t"
  if [ "$r" = false ]; then
    history_add premise "$s" "premise:false" "$t"
    echo "PREMISE recorded for $s: false. The next fix starts from what the probe showed, not from the old premise."
  else
    echo "PREMISE recorded for $s: held. Name the next assumption the fixes share and probe that before fixing again."
  fi
}

cmd_commit() {
  need_work; need_slice_arg "${1:-}"
  local s="$1"; shift
  local summary="$*" log tree ids msg sha blk rounds
  [ -n "$summary" ] || die "usage: wf.sh commit <S> <one-line summary>"
  [ "$(sget "$s" STATUS)" = implementing ] || fail "$s is not implementing (status: $(sget "$s" STATUS))"
  [ "$(sget "$s" VERDICT)" = PASS ] || fail "$s has no PASS verdict from the verifier (wf.sh verdict $s PASS)"
  log="$WORK_DIR/runs/gate-$s.log"; tree="$(tree_hash)"
  if ! { [ -f "$log" ] && grep -q "^# tree ${tree} " "$log" && [ "$(grep '^# exit ' "$log" | tail -n 1)" = "# exit 0" ]; }; then
    fail "the gate is not green on this exact tree (files changed since the last green run): run wf.sh gate $s"
  fi
  [ "$(sget "$s" VERDICT_TREE)" = "$tree" ] || fail "files changed after the verifier's PASS: run wf.sh gate $s and verify again"
  blk="$(slice_block "$s")"; ids="$(field "$blk" 'Req IDs')"
  msg="feat($s): $summary"; [ -n "$ids" ] && [ "$ids" != none ] && msg="$msg [$ids]"
  rounds="$(sget "$s" VERIFY_ROUNDS)"
  git add -A -- . ':(exclude).workflow' || fail "git add failed"
  git commit -q -m "$msg" -m "Req-IDs: ${ids:-none}
Verified-by: verifier (fix rounds ${rounds:-0}/$MAX_VERIFY_ROUNDS)
Gate: green on tree ${tree:0:12}" || fail "git commit failed (nothing to commit?)"
  sha="$(git rev-parse HEAD)"
  sset "$s" COMMIT_SHA "$sha"; sset "$s" STATUS done
  set_outline_status "$s" "done ($(git rev-parse --short HEAD))"
  log_event "$s" commit "$(git rev-parse --short HEAD) $summary"
  write_slice_report "$s" "$summary"
  kv_set "$ACTIVE" LOCK_SHA ""
  echo "COMMITTED $s as $(git rev-parse --short HEAD). Report: $WORK_DIR/slice-$s-report.md"
  local nxt=""; for x in $(slice_ids); do [ "$(sget "$x" STATUS)" = done ] || { nxt="$x"; break; }; done
  if [ -n "$nxt" ]; then echo "NEXT: wf.sh slice-start $nxt"; else echo "NEXT: all slices done: branch check (2+ slices), then /wf-pr"; fi
}

write_slice_report() { # $1 slice, $2 summary
  local s="$1" f="$WORK_DIR/slice-$1-report.md" blk
  blk="$(slice_block "$s")"
  {
    echo "# Slice report: $s - $(field "$blk" Goal)"
    echo
    echo "<!-- Written by wf.sh commit. Facts from the event log and git; the summary is the agent's. -->"
    echo
    echo "- **Summary:** $2"
    echo "- **Req IDs:** $(field "$blk" 'Req IDs')"
    echo "- **Commits:** base $(sget "$s" BASE_SHA | cut -c1-12), lock $(sget "$s" LOCK_SHA | cut -c1-12), slice $(sget "$s" COMMIT_SHA | cut -c1-12)"
    echo "- **Gate:** $(grep -c "	$s	gate-red	" "$WORK_DIR/build-log.tsv" 2>/dev/null) red run(s), then green on the committed tree"
    echo "- **Verifier:** PASS after $(sget "$s" VERIFY_ROUNDS) fix round(s)"
    echo "- **Locked tests:** $(grep "^$s|" "$WORK_DIR/locked-tests.txt" 2>/dev/null | cut -d'|' -f2- | tr '\n' ' ')"
    echo "- **Manual checks for the code read:** $(ac_lines "$blk" | grep 'verify: manual' | sed 's/^[[:space:]]*-[[:space:]]*//' | tr '\n' ';' | sed 's/;$//')"
    echo "- **Parked notes:** $(grep -c "^- \[$s\]" "$WORK_DIR/notes.md" 2>/dev/null || echo 0)"
    echo
    echo '## Changed files'
    echo '```'
    git diff --stat "$(sget "$s" BASE_SHA)" "$(sget "$s" COMMIT_SHA)" -- . ':(exclude).workflow' | tail -n 30
    echo '```'
  } > "$f"
}

# ---- brief and summary helpers ------------------------------------------------------------------------
# One line: work item, track, stage, which slice of how many, its goal, the branch. For someone coming back cold.
brief_context() { # $1 slice or PR
  local s="$1" n=0 i=0 x g track
  for x in $(slice_ids); do n=$((n + 1)); [ "$x" = "$s" ] && i="$n"; done
  track="$(kv_get "$ACTIVE" TRACK)"
  if [ "$s" = PR ]; then g="the whole branch ($n slice(s)), at the PR stage"
  else g="slice $s ($i of $n): $(field "$(slice_block "$s")" Goal)"; fi
  printf 'Work item %s%s, %s. Branch `%s`.' "$(basename "$WORK_DIR")" "${track:+ ($track)}" "$g" \
    "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
}
# One bullet per slice: done with commit and summary, this one, or still to do.
brief_progress() { # $1 the slice being briefed
  local x st sm
  for x in $(slice_ids); do
    st="$(sget "$x" STATUS)"; [ -n "$st" ] || st=todo
    sm="$(sed -n 's/^- \*\*Summary:\*\* //p' "$WORK_DIR/slice-$x-report.md" 2>/dev/null | head -n 1)"
    if [ "$x" = "$1" ]; then echo "- $x: this slice, stopped here. <what is in place so far>"
    elif [ "$st" = done ]; then echo "- $x: done ($(sget "$x" COMMIT_SHA | cut -c1-7))${sm:+ - $sm}"
    else echo "- $x: $st"; fi
  done
}
brief_attempts() { # $1 slice: counts from build-log.tsv
  local s="$1"
  c() { grep -c "	$s	$1	" "$WORK_DIR/build-log.tsv" 2>/dev/null || true; }
  printf '%s red gate run(s) and %s green (cap %s); verifier %s FIX / %s PASS / %s STOP (cap %s fix round(s)); %s earlier brief(s).' \
    "$(c gate-red)" "$(c gate-green)" "$MAX_STOP_RUNS" "$(c verdict-FIX)" "$(c verdict-PASS)" "$(c verdict-STOP)" \
    "$MAX_VERIFY_ROUNDS" "$(c brief)"
}
# The evidence itself, not only a path: the verifier's last finding and the failing lines of the last gate run.
brief_evidence() { # $1 slice
  local s="$1" log="$WORK_DIR/runs/gate-$1.log" f lines p pn
  f="$(sget "$s" LAST_FINDING)"
  [ -n "$f" ] && echo "- Verifier's last finding: $f"
  # Premises tested after a red gate: what was assumed and what the probe showed.
  p="$(awk -F'\t' -v s="$s" '$2 == s && $3 == "premise" { print "- Premise checked: " $4 }' "$WORK_DIR/build-log.tsv" 2>/dev/null)"
  if [ -n "$p" ]; then printf '%s\n' "$p"
  else
    pn="$(sget "$s" RED_RUNS)"; case "$pn" in ''|*[!0-9]*) pn=0 ;; esac
    case "$(cut -d: -f1 "$WORK_DIR/runs/.same-$s" 2>/dev/null)" in ''|diff-guard) ;;
      *) [ "$pn" -ge 2 ] && echo "- Premise checked: <the one sentence the failed fix assumed - the probe that tested it - held or false>" ;; esac
  fi
  if [ -f "$log" ] && [ "$(grep '^# exit ' "$log" | tail -n 1)" != "# exit 0" ]; then
    lines="$(tr -d '\r' < "$log" | grep -v -e '^# ' -e '^\$ ' | grep -iE 'fail|error|assert|panic|exception|changed|^(suppression|skipped-test|weakened-ci|loosened-lint|project-rule) |^ *(✕|×) ' | tail -n 8)"
    [ -n "$lines" ] || lines="$(tr -d '\r' < "$log" | grep -v -e '^# ' -e '^\$ ' | tail -n 8)"
    echo "- Last gate run failed ($log):"
    echo '```'; printf '%s\n' "$lines"; echo '```'
  elif [ -z "$f" ]; then
    echo "- Evidence: <the lines that show it: a failing test, a finding, a quote from the spec>"
  fi
}
# '<...>' fields still to fill: a '<' followed by a lower-case word and a space, up to '>'.
cmd_unfilled() {
  need_work
  local what="${1:-brief}" f txt
  case "$what" in
    brief)   f="$WORK_DIR/decisions.md"; [ -f "$f" ] || fail "no decisions.md"
             txt="$(awk '/^## .* - Brief: /{buf=""; on=1} on{buf=buf $0 "\n"} END{printf "%s", buf}' "$f" | grep -v '^- Decision: ')" ;;
    summary) f="$WORK_DIR/summary.md"; [ -f "$f" ] || fail "no summary.md: run wf.sh summary"; txt="$(cat "$f")" ;;
    *)       f="$what"; [ -f "$f" ] || fail "no such file: $f"; txt="$(cat "$f")" ;;
  esac
  [ -n "$txt" ] || fail "nothing to check in $f"
  local left; left="$(printf '%s\n' "$txt" | grep -v '^[[:space:]]*<!--' | grep -oE '<[a-z][^<>]* [^<>]*>' || true)"
  if [ -n "$left" ]; then
    echo "UNFILLED in $f ($(printf '%s\n' "$left" | grep -c .)):"; printf '%s\n' "$left" | sed 's/^/  /'
    exit 1
  fi
  echo "FILLED: $f has no '<...>' fields left"
}

# The PR description is a one-minute briefing (Why, What changed, Scope, Tradeoffs, Blast Radius,
# Verification) of at most PR_BRIEF_MAX lines; the traceability table sits below it, folded, and must still
# name every requirement/hazard ID from traceability.md.
PR_BRIEF_MAX=40
PR_HEADINGS="Why|What changed|Scope|Tradeoffs|Blast Radius|Verification|Traceability and evidence"
cmd_pr_check() {
  need_work
  local f="${1:-$WORK_DIR/pr-description.md}" brief n h got want left id probs=""
  [ -f "$f" ] || fail "no $f: fill it from .workflow/kit/templates/pr-description.md"
  brief="$(awk '/^## Traceability and evidence[[:space:]]*$/{exit} {print}' "$f")"
  n="$(printf '%s\n' "$brief" | grep -v '^[[:space:]]*$' | grep -v '^[[:space:]]*<!--' | grep -vc '^# ' || true)"
  [ "$n" -le "$PR_BRIEF_MAX" ] || probs="$probs
LONG: $n lines above '## Traceability and evidence' (max $PR_BRIEF_MAX). Link logs, tables and long lists instead of pasting them."
  for h in "Why" "What changed" "Verification" "Traceability and evidence"; do
    grep -qx "## $h[[:space:]]*" "$f" || probs="$probs
MISSING heading: ## $h"
  done
  while IFS= read -r h; do
    case "|$PR_HEADINGS|" in *"|$h|"*) ;; *) probs="$probs
UNKNOWN heading: ## $h (use the template's headings: ${PR_HEADINGS//|/, })" ;; esac
  done <<EOF_H
$(printf '%s\n' "$brief" | sed -n 's/^## \(.*[^[:space:]]\)[[:space:]]*$/\1/p')
EOF_H
  got="$(sed -n 's/^## \(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$f" | grep -xF "$(printf '%s\n' "$PR_HEADINGS" | tr '|' '\n')" | tr '\n' '|')"
  want="$(printf '%s\n' "$PR_HEADINGS" | tr '|' '\n' | grep -xF "$(printf '%s' "$got" | tr '|' '\n')" | tr '\n' '|')"
  [ "$got" = "$want" ] || probs="$probs
ORDER: headings must run ${PR_HEADINGS//|/, }"
  left="$(grep -v '^[[:space:]]*<!--' "$f" | grep -oE '<[a-z][^<>]* [^<>]*>' || true)"
  [ -z "$left" ] || probs="$probs
UNFILLED: $(printf '%s\n' "$left" | grep -c .) field(s), e.g. $(printf '%s\n' "$left" | head -n 1)"
  if [ -f "$WORK_DIR/traceability.md" ]; then
    for id in $(grep -E '^\| [^|]+ \| S[0-9]+ \|' "$WORK_DIR/traceability.md" | cut -d'|' -f2 | tr -d ' ' | grep -vx none | sort -u); do
      grep -qF -- "$id" "$f" || probs="$probs
NO TRACE: $id is in traceability.md but not in the PR description"
    done
  fi
  if [ -n "$probs" ]; then echo "PR DESCRIPTION NEEDS WORK: $f$probs"; exit 1; fi
  echo "PR DESCRIPTION OK: $f ($n briefing lines, max $PR_BRIEF_MAX)"
}

cmd_brief() {
  need_work
  local s="${1:-}"; shift || true
  local reason="$*" n=1 br stash wd
  [ -n "$s" ] && [ -n "$reason" ] || die "usage: wf.sh brief <S|PR> <reason>"
  wd="$(basename "$WORK_DIR")"
  while git rev-parse -q --verify "refs/heads/wf-backup/$wd/$s-$n" >/dev/null 2>&1; do n=$((n + 1)); done
  br="wf-backup/$wd/$s-$n"
  # Keep the work, committed or not (untracked files too), without touching the working tree or the index:
  # a commit built from a temporary index, on top of HEAD.
  stash=""
  if dirty_outside_workflow; then
    local idx tr; idx="$(mktemp)" || fail "mktemp failed"
    cp "$(git rev-parse --git-path index)" "$idx" 2>/dev/null || true
    tr="$(GIT_INDEX_FILE="$idx" sh -c 'git add -A -- . ":(exclude).workflow" && git write-tree' 2>/dev/null)"
    rm -f "$idx"
    [ -n "$tr" ] && stash="$(git commit-tree "$tr" -p HEAD -m "wip($s): work kept by wf.sh brief" 2>/dev/null)"
  fi
  git branch "$br" "${stash:-HEAD}" >/dev/null 2>&1 || fail "could not create $br"
  [ "$s" = PR ] || { sset "$s" STATUS escalated; set_outline_status "$s" escalated; }
  kv_set "$ACTIVE" PHASE escalated
  [ -f "$WORK_DIR/decisions.md" ] || printf '# Decisions\n' > "$WORK_DIR/decisions.md"
  # The user may come to this cold, from other work: context first, then progress, the blocker and why,
  # and the decision last. wf.sh fills what it knows; the agent fills the '<...>' fields.
  {
    echo
    echo "## $(date '+%Y-%m-%d') - Brief: $s - $reason"
    echo "- Status: waiting for the user"
    echo
    echo "**What we're doing.** $(brief_context "$s")"
    echo
    echo "**What we've done.**"
    brief_progress "$s"
    echo "- Attempts on $s (from the event log): $(brief_attempts "$s")"
    echo "- Tried: <each attempt and why it did not work; or \"Not attempted: needs your call because ...\">"
    echo
    echo "**What we're stuck on.** <the blocker in one or two plain sentences>"
    brief_evidence "$s"
    echo
    echo "**Why we're stuck.** <why the agents cannot settle it themselves (opinion)>"
    echo
    echo "**What we need from you.** <the decision, as one statement>"
    echo "1. <option 1> (recommended) - <what happens next, and the /wf-* command>"
    echo "2. <option 2> - <what happens next>"
    echo "3. <option 3> - <what happens next>"
    echo "Or reply with your own instruction. Safe: the work is kept on \`$br\`${stash:+ (uncommitted changes too)}; nothing was reset or deleted."
    echo
    echo "- Decision: <filled by /wf-escalate with the user's answer>"
  } >> "$WORK_DIR/decisions.md"
  log_event "$s" brief "$reason"
  history_add brief "$s" "process:brief" "$reason"
  echo "BRIEF started for $s. Work kept on $br. PHASE=escalated (the stop hook is now silent)."
  echo "NEXT: fill the '<...>' fields of the last entry in $WORK_DIR/decisions.md (all but Decision), check with"
  echo "      wf.sh unfilled brief, show it to the user as it is, and stop. They answer with a number or their own words."
}

cmd_pr() {
  need_work
  local base mb s blk ids id t out="$WORK_DIR/traceability.md" g open=0
  base="${BASE_BRANCH:-}"
  [ -n "$base" ] || base="$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)"
  [ -n "$base" ] || die "BASE_BRANCH is empty and the branch has no upstream: set BASE_BRANCH in .workflow/config.env"
  mb="$(git merge-base "$base" HEAD 2>/dev/null)" || die "no merge base with $base"
  for s in $(slice_ids); do [ "$(sget "$s" STATUS)" = done ] || { echo "OPEN: $s is $(sget "$s" STATUS)"; open=1; }; done
  [ "$open" -eq 0 ] || fail "every slice must be done before the PR stage"
  {
    echo "# Traceability: $(basename "$WORK_DIR")"
    echo
    echo "<!-- Written by wf.sh pr from outline.md, locked-tests.txt and git. -->"
    echo
    echo "| Req / hazard ID | Slice | Tests (locked) | Commit |"
    echo "|---|---|---|---|"
    for s in $(slice_ids); do
      blk="$(slice_block "$s")"; ids="$(field "$blk" 'Req IDs')"
      t="$(grep "^$s|" "$WORK_DIR/locked-tests.txt" 2>/dev/null | cut -d'|' -f2- | tr '\n' ' ' | sed 's/ $//')"
      for id in $(printf '%s' "$ids" | ids_in); do echo "| $id | $s | ${t:-none} | $(sget "$s" COMMIT_SHA | cut -c1-12) |"; done
      [ -n "$(printf '%s' "$ids" | ids_in)" ] || echo "| none | $s | ${t:-none} | $(sget "$s" COMMIT_SHA | cut -c1-12) |"
    done
    echo
    echo "## Manual checks for the code read"
    for s in $(slice_ids); do ac_lines "$(slice_block "$s")" | grep 'verify: manual' | sed "s/^[[:space:]]*-[[:space:]]*/- [$s] /"; done
    echo
    echo "## Parked notes"
    grep '^- \[' "$WORK_DIR/notes.md" 2>/dev/null || echo "None."
    echo
    echo "## Allowed exceptions to the diff guard (check each against decisions.md at the code read)"
    grep -v '^[[:space:]]*\(#\|$\)' "$WORK_DIR/allowed-suppressions.txt" 2>/dev/null | sed 's/^/- /' | grep . || echo "None."
  } > "$out"
  echo "MERGE_BASE=$mb ($base)"
  echo "TRACEABILITY=$out"
  # Every slice commit carries the gate trailer (it went through wf.sh commit).
  for s in $(slice_ids); do
    git log -1 --format=%B "$(sget "$s" COMMIT_SHA)" 2>/dev/null | grep -q '^Gate: green on tree ' \
      || echo "WARNING: $s's commit has no Gate trailer: it did not go through wf.sh commit"
  done
  if [ "${DIFF_GUARD:-true}" != false ]; then
    g="$WF_DIR/../../../hooks/diff-guard.sh"
    if [ -f "$g" ]; then
      if DIFF_GUARD_EXCLUDE="${DIFF_GUARD_EXCLUDE:-}" DIFF_GUARD_EXTRA="${DIFF_GUARD_EXTRA:-}" bash "$g" "$ROOT" "$mb" "$ROOT/$WORK_DIR/allowed-suppressions.txt"; then
        echo "DIFF-GUARD: clean on the whole branch"
      else echo "DIFF-GUARD: findings above are IMPORTANT findings for the branch check"; fi
    fi
  fi
  audit_on && item_row head "$(git rev-parse HEAD)"
  # Keep the head reachable after a squash merge and branch delete, for /wf-retro --replay (local ref only).
  audit_on && git update-ref "refs/wf/head/$(safe "$(basename "$WORK_DIR")")" HEAD >/dev/null 2>&1 || true
  log_event PR pr "$mb"
}

# .workflow/work-items.tsv: one row per work item that reached the PR stage (date, work item, head commit,
# tokens, note). Every work item counts, clean ones too, so /wf-retro can measure a failure rate per work
# item before and after each decision, and replay a new rule against merged code. Commit it.
ITEMS=".workflow/work-items.tsv"
item_row() { # field (head|tokens|note), value: set it on the active work item's row, adding the row if needed
  local wi f="$1" v tmp; v="$(printf '%s' "$2" | tr '\t\r\n' '   ')"
  wi="$(basename "${WORK_DIR:-}")"; [ -n "$wi" ] || return 1
  [ -f "$ITEMS" ] || printf 'date\twork_item\thead\ttokens\tnote\n' > "$ITEMS" 2>/dev/null || return 1
  tmp="$(mktemp)" || return 1
  IV="$v" awk -F'\t' -v OFS='\t' -v wi="$wi" -v f="$f" -v d="$(date '+%Y-%m-%d')" '
    BEGIN { c = (f == "head" ? 3 : (f == "tokens" ? 4 : 5)); v = ENVIRON["IV"] }   # ENVIRON: awk -v would turn \t in a path into a tab
    NR > 1 && $2 == wi { $c = v; if (f == "head") $1 = d; found = 1 }
    { print }
    END { if (!found) { r[1] = d; r[2] = wi; r[3] = ""; r[4] = ""; r[5] = ""; r[c] = v; print r[1], r[2], r[3], r[4], r[5] } }' "$ITEMS" > "$tmp" \
    && cat "$tmp" > "$ITEMS"
  rm -f "$tmp"
}

cmd_usage() {
  audit_on || { echo "SKIPPED: SELF_AUDIT=false in .workflow/config.env (the self-correcting audit is off)"; exit 0; }
  need_work
  local t="${1:-}"; shift 2>/dev/null || true
  case "$t" in ''|*[!0-9]*) die "usage: wf.sh usage <tokens> [note]   (whole number, e.g. from your editor's usage view)" ;; esac
  item_row tokens "$t" || die "cannot write $ITEMS"
  [ -n "$*" ] && item_row note "$*"
  log_event PR usage "$t"
  echo "RECORDED $t tokens for $(basename "$WORK_DIR") in $ITEMS"
}

cmd_report() {
  need_work
  local f="$WORK_DIR/build-report.md" s
  {
    echo "# Build report: $(basename "$WORK_DIR")"
    echo
    echo "<!-- Written by wf.sh report from build-log.tsv: exact counts, not estimates. -->"
    echo
    echo "| Slice | Status | Gate runs (red / green / reused) | Verifier verdicts (FIX / PASS / STOP) | Notes | Briefs | Commit |"
    echo "|---|---|---|---|---|---|---|"
    for s in $(slice_ids); do
      c() { grep -c "	$s	$1	" "$WORK_DIR/build-log.tsv" 2>/dev/null || true; }
      echo "| $s | $(sget "$s" STATUS) | $(c gate-red) / $(c gate-green) / $(c gate-reuse) | $(c verdict-FIX) / $(c verdict-PASS) / $(c verdict-STOP) | $(c note) | $(c brief) | $(sget "$s" COMMIT_SHA | cut -c1-12) |"
    done
    echo
    echo "Subagents: one verifier per slice (resumed for fix rounds), plus one branch check when there are 2 or more slices."
    echo "Event log: $WORK_DIR/build-log.tsv"
  } > "$f"
  cat "$f"
}

# The closing work item summary, from the kit's template (.workflow/kit/templates/summary.md, else the copy
# next to this script). A template line that is only @@NAME@@ is replaced by facts from the work item's files.
summary_block() { # $1 name
  local x st sm n
  case "$1" in
    SLICES)
      echo "| Slice | Goal | Result | Commit | Fix rounds |"
      echo "|---|---|---|---|---|"
      for x in $(slice_ids); do
        st="$(sget "$x" STATUS)"; sm="$(sed -n 's/^- \*\*Summary:\*\* //p' "$WORK_DIR/slice-$x-report.md" 2>/dev/null | head -n 1)"
        echo "| $x | $(field "$(slice_block "$x")" Goal) | ${sm:-${st:-todo}} | $(sget "$x" COMMIT_SHA | cut -c1-7) | $(r="$(sget "$x" VERIFY_ROUNDS)"; echo "${r:-0}") |"
      done ;;
    DECISIONS)
      n="$(grep -c '^## ' "$WORK_DIR/decisions.md" 2>/dev/null || true)"
      # Each entry's title, with how it was decided when the entry says so.
      if [ "${n:-0}" -gt 0 ]; then awk '
          function out() { if (t != "") print "- " t (d != "" ? ": " d : "") }
          /^## / { out(); t = substr($0, 4); d = ""; next }
          /^- (\*\*)?Decision:(\*\*)? / && $0 !~ /<[a-z]/ { d = $0; sub(/^- (\*\*)?Decision:(\*\*)? */, "", d) }
          END { out() }' "$WORK_DIR/decisions.md"
      else echo "- None recorded."; fi
      echo "- Parked minor findings: $(grep -c '^- \[' "$WORK_DIR/notes.md" 2>/dev/null || echo 0) (in the PR description)" ;;
    CHECKS)
      local g="$WORK_DIR/runs/gate-PR.log" red=0 fixes=0 ids=0 man
      if [ -f "$g" ]; then echo "- Final gate: $(grep '^# exit ' "$g" | tail -n 1 | sed 's/^# exit 0$/green/; s/^# exit .*/NOT green/') on tree $(sed -n 's/^# tree \([0-9a-f]\{12\}\).*/\1/p' "$g" | tail -n 1) ($g)"
      else echo "- Final gate: not run (wf.sh gate PR)"; fi
      red="$(awk -F'\t' '$3=="gate-red"' "$WORK_DIR/build-log.tsv" 2>/dev/null | grep -c . || true)"
      fixes="$(awk -F'\t' '$3=="verdict-FIX"' "$WORK_DIR/build-log.tsv" 2>/dev/null | grep -c . || true)"
      echo "- Along the way: ${red:-0} red gate run(s), ${fixes:-0} verifier fix round(s), $(awk -F'\t' '$3=="brief"' "$WORK_DIR/build-log.tsv" 2>/dev/null | grep -c . || true) brief(s)"
      ids="$(grep -E '^\| [^|]+ \| S[0-9]+ \|' "$WORK_DIR/traceability.md" 2>/dev/null | grep -vc '^| none |' || true)"
      echo "- Traceability: ${ids:-0} requirement/hazard ID(s) mapped to locked tests ($WORK_DIR/traceability.md)"
      man="$(for x in $(slice_ids); do ac_lines "$(slice_block "$x")" | grep 'verify: manual' | sed "s/^[[:space:]]*-[[:space:]]*/  - [$x] /"; done)"
      if [ -n "$man" ]; then echo "- Manual checks:"; printf '%s\n' "$man"; else echo "- Manual checks: none"; fi ;;
  esac
}
cmd_summary() {
  need_work
  local t=".workflow/kit/templates/summary.md" out="$WORK_DIR/summary.md" tmp name track
  [ -f "$t" ] || t="$WF_DIR/../../wf-start/kit/templates/summary.md"
  [ -f "$t" ] || die "no summary template (.workflow/kit/templates/summary.md): run /wf-update"
  track="$(kv_get "$ACTIVE" TRACK)"
  tmp="$(mktemp)" || die "mktemp failed"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      @@*@@) name="${line#@@}"; name="${name%@@}"; summary_block "$name" ;;
      *) line="${line//@@WORK_ITEM@@/$(basename "$WORK_DIR")}"; line="${line//@@TRACK@@/${track:-?}}"
         line="${line//@@BRANCH@@/$(git rev-parse --abbrev-ref HEAD 2>/dev/null)}"; line="${line//@@DATE@@/$(date '+%Y-%m-%d')}"
         printf '%s\n' "$line" ;;
    esac
  done < "$t" > "$tmp"
  cat "$tmp" > "$out"; rm -f "$tmp"
  log_event PR summary "$out"
  echo "SUMMARY=$out"
  echo "NEXT: fill its '<...>' fields (wf.sh unfilled summary lists them), then show it to the user as it is."
}

cmd_record() {
  audit_on || { echo "SKIPPED: SELF_AUDIT=false in .workflow/config.env (the self-correcting audit is off)"; exit 0; }
  local area="${1:-}" key="${2:-}"; shift 2 2>/dev/null || true
  case "$area" in ci|review|ui|test|lint|types|build|process) ;;
    *) die "usage: wf.sh record ci|review|ui|test|lint|types|build|process <key> <text>   (key: a stable name, e.g. the CI check, rule id or test)" ;; esac
  [ -n "$key" ] && [ -n "$*" ] || die "usage: wf.sh record <area> <key> <text>"
  mkdir -p .workflow 2>/dev/null || die "cannot create .workflow"
  local sl; sl="$(kv_get "$ACTIVE" SLICE)"; [ -n "$sl" ] || sl=PR
  HIST_SNAP="$(snapshot_tree)" history_add "record-$area" "$sl" "$area:$key" "$*"
  [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ] && log_event "$sl" record "$area:$key $*"
  echo "RECORDED in $HISTORY: $area:$key"
}

# An agent's own observation, written while the chat is still in its context: a redo, a wrong first
# approach, friction with a tool or the plan (slice writer), or a trend across the work item (PR stage).
# Kept apart from measured failures (source observe-*): /wf-retro weighs it as weaker evidence.
OBS_AREAS="ci|review|ui|test|lint|types|build|process|plan|tooling|docs"
cmd_observe() {
  audit_on || { echo "SKIPPED: SELF_AUDIT=false in .workflow/config.env (the self-correcting audit is off)"; exit 0; }
  local sl="${1:-}" area="${2:-}" key="${3:-}"; shift 3 2>/dev/null || true
  local use="usage: wf.sh observe <S|PR> $OBS_AREAS <short-kebab-key> <what happened and what it cost>"
  [ -n "$sl" ] && [ "$(safe "$sl")" = "$sl" ] || die "$use"
  case "|$OBS_AREAS|" in *"|$area|"*) ;; *) die "$use" ;; esac
  [ -n "$key" ] && [ -n "$*" ] || die "$use"
  case "$key" in *[!a-z0-9_.:/-]*) die "key must be lower-case kebab-case (a-z 0-9 - _ . : /), e.g. retry-on-qt-event-loop" ;; esac
  mkdir -p .workflow 2>/dev/null || die "cannot create .workflow"
  history_add "observe-$area" "$sl" "$area:$key" "$*"
  [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ] && log_event "$sl" observe "$area:$key $*"
  echo "OBSERVED in $HISTORY: $area:$key"
}

# ---- dispatch ------------------------------------------------------------------------------------------
cmd="${1:-}"; shift || true
case "$cmd" in
  state)         cmd_state "$@" ;;
  check-outline) cmd_check_outline "$@" ;;
  slice-start)   cmd_slice_start "$@" ;;
  lock)          cmd_lock "$@" ;;
  gate)          cmd_gate "$@" ;;
  evidence)      cmd_evidence "$@" ;;
  verdict)       cmd_verdict "$@" ;;
  note)          cmd_note "$@" ;;
  commit)        cmd_commit "$@" ;;
  brief)         cmd_brief "$@" ;;
  pr)            cmd_pr "$@" ;;
  pr-check)      cmd_pr_check "$@" ;;
  report)        cmd_report "$@" ;;
  summary)       cmd_summary "$@" ;;
  unfilled)      cmd_unfilled "$@" ;;
  record)        cmd_record "$@" ;;
  observe)       cmd_observe "$@" ;;
  usage)         cmd_usage "$@" ;;
  keys)          [ -f "${1:-}" ] || die "usage: wf.sh keys <gate log> [step]"; failure_keys "$1" "${2:-lint}" ;;
  tree)          tree_hash ;;
  ''|-h|--help|help) sed -n "2,$(grep -n '^# Dependencies' "$WF_SELF" | head -n 1 | cut -d: -f1)p" "$WF_SELF" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command: $cmd (wf.sh help)" ;;
esac
