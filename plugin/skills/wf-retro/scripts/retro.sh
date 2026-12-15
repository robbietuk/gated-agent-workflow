#!/usr/bin/env bash
# retro.sh - rank the failures that keep coming back in this repository, for /wf-retro.
#
# Reads what the workflow already records and never changes anything:
#   .workflow/failure-history.tsv   one line per failure key, written by wf.sh (red gates, locked-test edits,
#                                   caps, verifier FIX/STOP, briefs) and by `wf.sh record` (final CI, code read)
#   .workflow/findings-ledger.md    checkable review findings counted by /wf-pr
#   .workflow/retro-decisions.tsv   what the user decided at earlier retros (accepted / rejected / later)
#   .workflow/config.env            RETRO_MIN_ITEMS, RETRO_UI_PATTERN, RULE_THRESHOLD
#
# Usage: bash retro.sh [--item <work item folder name>] [--since YYYY-MM-DD] [<repo dir>]
#   --item   the work item whose PR was just handed over: its hits are marked, and listed on their own
#   --since  only count history from this date on (default: all of it)
#        bash retro.sh --decide <key> accepted|rejected|later <remedy or reason>
#            records the user's answer in .workflow/retro-decisions.tsv (the one thing this script writes).
#            rejected / later keys stay quiet until they hit RETRO_MIN_ITEMS more work items; accepted keys
#            come back as REGRESSED if they fail again after the decision. Dates are timestamps
#            (YYYY-MM-DDTHH:MM:SS), so a failure later on the day of a decision counts as after it.
#        bash retro.sh --replay --key <key>[,<key>...] [--items N] [--with "<paths>"] [--expect <regex>]
#                     [--decoy "<cmd>"]... [--min-flagged N] [--new-only] -- <check>
#            replay test for a new rule: runs <check> in a throwaway worktree at each kept snapshot of those
#            keys' failures in the last N work items (default 5; it must flag them), then at those work
#            items' heads and the current HEAD (it must pass). --with copies the rule's files (config,
#            rules/) from this tree into each worktree first. --expect: a hit counts only if the output
#            matches the regex. --decoy: a command that runs the rule on look-alike code that must pass (its
#            good examples, rule-tests' valid cases): the falsification probes, at least one needed for KEEP.
#            --min-flagged (default 2): old failures it must flag before a KEEP. --new-only: the rule will run
#            on new or changed code only (warning first), so hits in today's code are a backlog for a cleanup
#            work item, not a refusal. Exit 0 = KEEP, 1 = WEAK or REFUSE, 2 = cannot run or nothing to replay.
#        bash retro.sh --rule-add <id> <fires key,...> <target key,...|-> <summary>   (starts as a candidate)
#        bash retro.sh --rule-promote <id>                  (candidate -> active, after its trial)
#        bash retro.sh --rule-revise <id> [--fires k,...] [--targets k,...|-] --note "<why>" <new summary>
#            a candidate rewritten to fit its intent better: a fresh trial (counters from now, revision +1);
#            the old version, the note and the earlier false alarms stay in rules-log.md and the history
#        bash retro.sh --rule-show <id>                     (the rule, its log and every false alarm: for a revision)
#        bash retro.sh --rule-edit <id> <new summary>       (reworded or simplified)
#        bash retro.sh --rule-merge <id> <into id>          (two rules become one; keys move to <into id>)
#        bash retro.sh --rule-retire <id> --approved-by <person> <reason>
#            the adaptive rule ledger, .workflow/rules.tsv. "fires" are the history keys the rule produces
#            when it trips (e.g. lint:TID251); "targets" the keys it was added to stop (e.g. review:sleep-in-ui).
#            Every run re-evaluates each active rule (## RULES). Retiring needs a named person's approval.
#        bash retro.sh --prune-snaps [--keep N]
#            delete the local refs/wf/snap/ and refs/wf/head/ refs of all but the last N work items (default 20).
#        bash retro.sh --gate
#            facts for the independent gate check: the gate commands and settings, scripted SUSPECT lines
#            (an exit code that can be hidden, no tests or lint in the gate, ...), files to read.
#        bash retro.sh --export <tag> <lesson>
#            copy a proven lesson to LESSONS_EXPORT_DIR/<tag>.md (opt-in shared template; off when empty).
# Output: plain text sections (# wf-retro, ## SUMMARY, ## OFFENDERS, ## EXAMPLES, ## THIS WORK ITEM, ## OBSERVED, ## PREMISES,
#         ## DECIDED, ## RULES, ## MEASURE, ## GATE CHECK, ## SHARED LESSONS / ## BUGBOT when there are any, and
#         ## LEDGER). OFFENDERS and SUMMARY count measured failures only; agent observations (wf.sh
#         observe) are listed in OBSERVED as weaker evidence. EXAMPLES lists the kit's example rules
#         (wf-rule/examples/index.tsv) whose pattern fits an offender. Exit 0, or 2 when it cannot run. Dependencies: bash, git, awk, sed, sort.
set -u
ITEM=""; SINCE=""; DIR="."
# Master switch: SELF_AUDIT=false in .workflow/config.env turns the whole audit off (every mode of this script).
# Read from the repo given as <repo dir> (the last argument of a report run), else the current one. Accepts
# "export SELF_AUDIT=false", any case and Windows line endings, the same way wf.sh reads it.
case "${1:-}" in -h|--help) sed -n '2,/^set -u/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit 0 ;; esac
_d="."; case "${1:-}" in --*|"") ;; *) _d="$1" ;; esac
for _a in "$@"; do case "$_a" in --*) ;; *) [ -d "$_a" ] && _d="$_a" ;; esac; done
_sa="$(git -C "$_d" rev-parse --show-toplevel 2>/dev/null)/.workflow/config.env"
if [ -f "$_sa" ] && [ "$(tr -d '\r' < "$_sa" | sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}SELF_AUDIT=["'"'"']\{0,1\}\([A-Za-z]*\).*/\2/p' | tail -n 1 | tr 'A-Z' 'a-z')" = false ]; then
  echo "# wf-retro"; echo "OFF: SELF_AUDIT=false in .workflow/config.env. Nothing was read or written. Set SELF_AUDIT=true to turn the audit on."
  # OFF is not a result: a replay, ledger change or export did not happen, so it must not read as KEEP (exit 0).
  case "${1:-}" in --replay|--rule-*|--export|--decide|--prune-snaps|--gate) exit 2 ;; esac
  exit 0
fi
kv() { # last KEY=value in config.env, never executed
  [ -f .workflow/config.env ] || return 0
  sed -n "s/^[[:space:]]*$1=//p" .workflow/config.env | tail -n 1 \
    | sed -e 's/^"\([^"]*\)".*$/\1/' -e "s/^'\([^']*\)'.*\$/\1/" -e 's/[[:space:]]#.*$//' -e 's/[[:space:]]*$//'
}
if [ "${1:-}" = --decide ]; then
  shift
  key="${1:-}"; dec="${2:-}"; shift 2 2>/dev/null || true
  case "$dec" in accepted|rejected|later) ;; *) echo "usage: retro.sh --decide <key> accepted|rejected|later <remedy or reason>" >&2; exit 2 ;; esac
  [ -n "$key" ] && [ -n "$*" ] || { echo "usage: retro.sh --decide <key> accepted|rejected|later <remedy or reason>" >&2; exit 2; }
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "retro: not inside a git repository" >&2; exit 2; }
  cd "$ROOT" && mkdir -p .workflow || exit 2
  F=.workflow/retro-decisions.tsv
  [ -f "$F" ] || printf 'date\tkey\tdecision\tseen_items\tremedy\n' > "$F"
  [ -f .workflow/.gitattributes ] || printf '*.tsv merge=union text eol=lf\n' > .workflow/.gitattributes
  n="$( [ -f .workflow/failure-history.tsv ] && awk -F'\t' -v k="$key" 'NR > 1 && $5 == k { s[$2] = 1 } END { c = 0; for (i in s) c++; print c }' .workflow/failure-history.tsv)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$key" "$dec" "${n:-0}" "$(printf '%s' "$*" | tr '\t\r\n' '   ')" >> "$F"
  echo "DECIDED $key: $dec (seen in ${n:-0} work items) -> $F"
  exit 0
fi
here() { ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "retro: not inside a git repository" >&2; exit 2; }; cd "$ROOT" || exit 2; }
RULES=.workflow/rules.tsv
RULES_HEAD='added	id	fires	targets	status	summary	trial_from	revision'
rules_set() { # id, column number, value: change one field of a rule's row
  local tmp; tmp="$(mktemp)" || exit 2
  RV="$3" awk -F'\t' -v OFS='\t' -v id="$1" -v c="$2" 'NR > 1 && $2 == id { $c = ENVIRON["RV"] } { print }' "$RULES" > "$tmp" && cat "$tmp" > "$RULES"
  rm -f "$tmp"
}
rule_field() { awk -F'\t' -v id="$1" -v c="$2" 'NR > 1 && $2 == id { v = $c } END { print v }' "$RULES" 2>/dev/null; }
trial_start() { local t; t="$(rule_field "$1" 7)"; [ -n "$t" ] && printf '%s' "$t" || rule_field "$1" 1; } # current trial: since the last revision, else since added
rules_log() { printf -- '- %s %s\n' "$(date '+%Y-%m-%d')" "$*" >> .workflow/rules-log.md; }
clean() { printf '%s' "$*" | tr '\t\r\n' '   '; }

case "${1:-}" in
  # ---- the adaptive rule ledger ------------------------------------------------------------------------
  --rule-add)
    shift; here; mkdir -p .workflow || exit 2
    id="${1:-}"; fires="${2:-}"; targets="${3:-}"; shift 3 2>/dev/null || true
    [ -n "$id" ] && [ -n "$fires" ] && [ -n "$targets" ] && [ -n "$*" ] \
      || { echo "usage: retro.sh --rule-add <id> <fires key,...> <target key,...|-> <summary>" >&2; exit 2; }
    [ -f "$RULES" ] || printf '%s\n' "$RULES_HEAD" > "$RULES"
    [ -z "$(rule_field "$id" 2)" ] || { echo "retro: rule $id is already in $RULES (use --rule-edit)" >&2; exit 2; }
    printf '%s\t%s\t%s\t%s\tcandidate\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$id" "$(clean "$fires" | tr -d ' ')" "$(clean "$targets" | tr -d ' ')" "$(clean "$*")" >> "$RULES"
    rules_log "added rule $id as a candidate (fires $fires, targets $targets): $*"
    echo "RULE ADDED $id -> $RULES as a candidate: run it on new code only or as a warning for its trial (RULE_TRIAL_ITEMS work items), then --rule-promote."; exit 0 ;;
  --rule-promote)
    # A candidate becomes active (an error everywhere) after a trial with no false alarms: a normal yes.
    shift; here; id="${1:-}"
    [ -n "$id" ] || { echo "usage: retro.sh --rule-promote <id>" >&2; exit 2; }
    [ "$(rule_field "$id" 5)" = candidate ] || { echo "retro: no candidate rule $id in $RULES" >&2; exit 2; }
    trial="$(kv RULE_TRIAL_ITEMS)"; case "$trial" in ''|*[!0-9]*) trial=3 ;; esac
    added="$(trial_start "$id")"
    since="$( { [ -f .workflow/failure-history.tsv ] && awk -F'\t' 'NR > 1 && NF >= 5 { print $1 "\t" $2 }' .workflow/failure-history.tsv; [ -f .workflow/work-items.tsv ] && awk -F'\t' 'NR > 1 && $2 != "" { print $1 "\t" $2 }' .workflow/work-items.tsv; } \
      | sort | awk -F'\t' -v a="$added" '!s[$2]++ && $1 > a { c++ } END { print c + 0 }')"
    [ "$since" -ge "$trial" ] || { echo "retro: $id has had $since of $trial trial work items (RULE_TRIAL_ITEMS): too early to promote" >&2; exit 2; }
    fa="$( [ -f .workflow/failure-history.tsv ] && awk -F'\t' -v k="review:false-alarm-$id" -v a="$added" 'NR > 1 && $5 == k && $1 > a { c++ } END { print c + 0 }' .workflow/failure-history.tsv)"
    [ "${fa:-0}" -eq 0 ] || { echo "retro: $id has ${fa} false alarms (review:false-alarm-$id) in its trial: revise it (--rule-revise, after a new replay) before promoting" >&2; exit 2; }
    rules_set "$id" 5 active; rules_log "promoted rule $id to active after $since trial work items"
    echo "RULE PROMOTED $id: make it an error on all code now (its own commit)."; exit 0 ;;
  --rule-revise)
    # A candidate that does not yet match its intent is rewritten and goes back into a fresh trial: its
    # counters start again from now (column 7) and its revision goes up (column 8). Nothing is lost: the
    # old version, the reason and the false alarms of the earlier trial go to rules-log.md, and the history
    # keeps every review:false-alarm-<id> line. Active rules are not revised here: sending one back to a
    # trial would loosen a check the repo relies on (sharpen it with --rule-edit or a stronger layer).
    shift; here; id="${1:-}"; shift 2>/dev/null || true
    fires=""; targets=""; note=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --fires) fires="${2:-}"; shift 2 2>/dev/null || shift ;;
        --targets) targets="${2:-}"; shift 2 2>/dev/null || shift ;;
        --note) note="${2:-}"; shift 2 2>/dev/null || shift ;;
        *) break ;;
      esac
    done
    [ -n "$id" ] && [ -n "$note" ] && [ -n "$*" ] \
      || { echo "usage: retro.sh --rule-revise <id> [--fires key,...] [--targets key,...|-] --note \"<why: the person's words>\" <new summary>" >&2; exit 2; }
    st="$(rule_field "$id" 5)"
    [ "$st" = candidate ] || { [ "$st" = active ] && echo "retro: $id is active: an active rule is not sent back to a trial (that loosens it); sharpen it with --rule-edit or a stronger layer" >&2 || echo "retro: no candidate rule $id in $RULES" >&2; exit 2; }
    from="$(trial_start "$id")"; rev="$(rule_field "$id" 8)"; case "$rev" in ''|*[!0-9]*) rev=0 ;; esac
    fa="$( [ -f .workflow/failure-history.tsv ] && awk -F'\t' -v k="review:false-alarm-$id" -v a="$from" 'NR > 1 && $5 == k && $1 > a { c++ } END { print c + 0 }' .workflow/failure-history.tsv)"
    old="$(rule_field "$id" 6) | fires $(rule_field "$id" 3) | targets $(rule_field "$id" 4)"
    [ -n "$fires" ] && rules_set "$id" 3 "$(clean "$fires" | tr -d ' ')"
    [ -n "$targets" ] && rules_set "$id" 4 "$(clean "$targets" | tr -d ' ')"
    rules_set "$id" 6 "$(clean "$*")"
    now="$(date '+%Y-%m-%dT%H:%M:%S')"
    rules_set "$id" 7 "$now"; rules_set "$id" 8 "$((rev + 1))"
    rules_log "REVISED rule $id (revision $((rev + 1))), back to a fresh trial from $now. Was: $old; ${fa:-0} false alarms in that trial (since $from). Why: $(clean "$note"). Now: $(rule_field "$id" 6) | fires $(rule_field "$id" 3) | targets $(rule_field "$id" 4)"
    echo "RULE REVISED $id (revision $((rev + 1))): a fresh trial of RULE_TRIAL_ITEMS work items starts now (new code only or a warning); earlier false alarms are kept in the history and rules-log.md but no longer count."
    echo "Change the rule in the tool's config to match, in its own commit, after its replay (retro.sh --replay with the old false alarms as decoys)."
    exit 0 ;;
  --rule-show)
    # Everything needed to draft a revision: the rule, its log lines and every false alarm recorded for it.
    shift; here; id="${1:-}"
    [ -n "$id" ] || { echo "usage: retro.sh --rule-show <id>" >&2; exit 2; }
    [ -n "$(rule_field "$id" 2)" ] || { echo "retro: no rule $id in $RULES" >&2; exit 2; }
    rev="$(rule_field "$id" 8)"
    echo "RULE $id: $(rule_field "$id" 6)"
    echo "  status $(rule_field "$id" 5) | fires $(rule_field "$id" 3) | targets $(rule_field "$id" 4) | added $(rule_field "$id" 1) | trial from $(trial_start "$id") | revision ${rev:-0}"
    echo "LOG (.workflow/rules-log.md):"
    { [ -f .workflow/rules-log.md ] && grep -F -e " rule $id " -e " rule $id," -e " rule $id:" -e " rule $id (" .workflow/rules-log.md; } || echo "  none"
    echo "FALSE ALARMS (review:false-alarm-$id: date | work item | what it flagged | in the current trial?):"
    out="$( [ -f .workflow/failure-history.tsv ] && awk -F'\t' -v k="review:false-alarm-$id" -v a="$(trial_start "$id")" 'NR > 1 && $5 == k { printf "  %s | %s | %s | %s\n", $1, $2, $6, ($1 > a ? "yes" : "no, an earlier trial") }' .workflow/failure-history.tsv)"
    [ -n "$out" ] && printf '%s\n' "$out" || echo "  none"
    exit 0 ;;
  --rule-edit)
    shift; here; id="${1:-}"; shift 2>/dev/null || true
    [ -n "$id" ] && [ -n "$*" ] || { echo "usage: retro.sh --rule-edit <id> <new summary>" >&2; exit 2; }
    case "$(rule_field "$id" 5)" in active|candidate) ;; *) echo "retro: no active or candidate rule $id in $RULES" >&2; exit 2 ;; esac
    rules_set "$id" 6 "$(clean "$*")"; rules_log "reworded rule $id: $*"
    echo "RULE EDITED $id"; exit 0 ;;
  --rule-merge)
    shift; here; from="${1:-}"; into="${2:-}"
    [ -n "$from" ] && [ -n "$into" ] && [ "$from" != "$into" ] || { echo "usage: retro.sh --rule-merge <id> <into id>" >&2; exit 2; }
    case "$(rule_field "$from" 5) $(rule_field "$into" 5)" in active\ active|candidate\ active|active\ candidate|candidate\ candidate) ;; *) echo "retro: both rules must be active or candidate in $RULES" >&2; exit 2 ;; esac
    for c in 3 4; do
      v="$(printf '%s,%s\n' "$(rule_field "$into" $c)" "$(rule_field "$from" $c)" | tr ',' '\n' | grep -v -e '^$' -e '^-$' | awk '!s[$0]++' | paste -sd, -)"
      rules_set "$into" $c "${v:--}"
    done
    rules_set "$from" 5 "merged:$into"; rules_log "merged rule $from into $into (its keys now count for $into)"
    echo "RULE MERGED $from -> $into"; exit 0 ;;
  --rule-retire)
    # Removing a rule is the one hard step: a named person's explicit approval, recorded. Never in a batch.
    shift; here; id="${1:-}"; by=""
    [ "${2:-}" = --approved-by ] && by="${3:-}"
    shift 3 2>/dev/null || true
    [ -n "$id" ] && [ -n "$by" ] && [ -n "$*" ] \
      || { echo "usage: retro.sh --rule-retire <id> --approved-by <person> <reason>   (needs that person's explicit yes to removing this one rule)" >&2; exit 2; }
    case "$(rule_field "$id" 5)" in active|candidate) ;; *) echo "retro: no active or candidate rule $id in $RULES" >&2; exit 2 ;; esac
    ph="$( [ -f .workflow/active.env ] && sed -n 's/^PHASE=//p' .workflow/active.env | tail -n 1)"
    [ "$ph" != build ] || { echo "retro: refused during PHASE=build: rules are not removed in the middle of a build" >&2; exit 2; }
    rules_set "$id" 5 "retired:$(date '+%Y-%m-%d'):$(clean "$by" | tr ' :' '__')"
    rules_log "RETIRED rule $id, approved by $by: $*"
    echo "RULE RETIRED $id (approved by $by). Remove it from the tool's config in its own commit; the diff guard will ask for a decisions.md entry."
    echo "FOR THE PERSON TO CONFIRM (the diff guard shows this change at the code read):"
    echo "  rule $id: $(rule_field "$id" 6) | fires $(rule_field "$id" 3) | targets $(rule_field "$id" 4) | retired by $by: $*"
    exit 0 ;;

  # ---- replay test for a proposed rule --------------------------------------------------------------------
  --replay)
    shift; here
    keys=""; n=5; with=""; expect=""; minf=2; newonly=0; decoys=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --key) keys="${2:-}"; shift 2 ;;
        --decoy) decoys="$decoys${2:-}
"; shift 2 ;;
        --min-flagged) minf="${2:-}"; shift 2 ;;
        --new-only) newonly=1; shift ;;
        --items) n="${2:-}"; shift 2 ;;
        --with) with="${2:-}"; shift 2 ;;
        --expect) expect="${2:-}"; shift 2 ;;
        --) shift; break ;;
        *) echo "retro: unknown --replay option $1" >&2; exit 2 ;;
      esac
    done
    cmd="$*"
    case "$n" in ''|*[!0-9]*) n=5 ;; esac
    case "$minf" in ''|*[!0-9]*) minf=2 ;; esac
    [ -n "$keys" ] && [ -n "$cmd" ] || { echo "usage: retro.sh --replay --key <key>[,<key>...] [--items N] [--with \"<paths>\"] [--expect <regex>] [--decoy \"<cmd>\"]... [--min-flagged N] [--new-only] -- <check command>" >&2; exit 2; }
    H=.workflow/failure-history.tsv; IT=.workflow/work-items.tsv
    # The last N work items, by first date seen; then their snapshots of these keys, and their heads.
    recent="$( { [ -f "$H" ] && awk -F'\t' 'NR > 1 && NF >= 5 { print $1 "\t" $2 }' "$H"; [ -f "$IT" ] && awk -F'\t' 'NR > 1 && $2 != "" { print $1 "\t" $2 }' "$IT"; } \
      | sort | awk -F'\t' '!s[$2]++ { print $2 }' | tail -n "$n")"
    bad="$( [ -f "$H" ] && printf '%s\n' "$recent" | awk -F'\t' -v keys=",$keys," 'FNR == NR { r[$1] = 1; next } FNR > 1 && ($2 in r) && index(keys, "," $5 ",") && $7 != "" && !s[$7]++ { print $7 "\t" $2 " " $5 }' - "$H")"
    good="$( { [ -f "$IT" ] && printf '%s\n' "$recent" | awk -F'\t' 'FNR == NR { r[$1] = 1; next } FNR > 1 && ($2 in r) && $3 != "" { print $3 "\t" $2 " head" }' - "$IT"; printf '%s\tcurrent HEAD\n' "$(git rev-parse HEAD)"; } | awk -F'\t' '!s[$1]++' \
      | awk -F'\t' -v bad="$(printf '%s\n' "$bad" | cut -f1 | paste -sd, -)" 'index("," bad ",", "," $1 ",") == 0')"
    [ -n "$bad" ] || { echo "REPLAY: nothing to replay: no kept snapshot of $keys in the last $n work items (snapshots are kept from v3.2.0 on, in this clone only)."; exit 2; }
    echo "# wf-retro replay: $cmd"
    echo "Keys: $keys  Work items: last $n  With: ${with:-nothing, each snapshot keeps its own config}  Expect: ${expect:-any failure}"
    echo "Decoys: $(printf '%s' "$decoys" | grep -c .)  Min flagged: $minf  Mode: $([ "$newonly" = 1 ] && echo 'new code only (existing hits = backlog)' || echo 'whole code')"
    WT="$(mktemp -d)" || exit 2
    trap 'git worktree remove --force "$WT/w" >/dev/null 2>&1; rm -rf "$WT"' EXIT
    run_at() { # sha -> prints "HIT" or "PASS" or "SKIP <why>"
      git cat-file -e "$1^{commit}" 2>/dev/null || { echo "SKIP not in this clone"; return; }
      git worktree remove --force "$WT/w" >/dev/null 2>&1; rm -rf "$WT/w"
      git worktree add -q --detach "$WT/w" "$1" >/dev/null 2>&1 || { echo "SKIP worktree failed"; return; }
      for p in $with; do [ -e "$ROOT/$p" ] && { mkdir -p "$WT/w/$(dirname "$p")"; rm -rf "$WT/w/$p"; cp -R "$ROOT/$p" "$WT/w/$p"; }; done
      ( cd "$WT/w" && bash -c "$cmd" ) > "$WT/out" 2>&1 </dev/null; rc=$?
      if [ "$rc" -ne 0 ] && { [ -z "$expect" ] || grep -Eq -- "$expect" "$WT/out"; }; then echo HIT; else echo PASS; fi
    }
    caught=0; missed=0; alarms=0; clean_runs=0; skipped=0; headbad=0
    while IFS="$(printf '\t')" read -r sha what; do
      [ -n "$sha" ] || continue
      r="$(run_at "$sha")"
      case "$r" in HIT) caught=$((caught + 1)); echo "FLAGGED  old failure  ${sha:0:12}  $what" ;;
        PASS) missed=$((missed + 1)); echo "MISSED   old failure  ${sha:0:12}  $what"; tail -n 5 "$WT/out" | sed 's/^/         | /' ;;
        *) skipped=$((skipped + 1)); echo "SKIPPED  ${sha:0:12}  $what ($r)" ;; esac
    done <<EOF_BAD
$bad
EOF_BAD
    while IFS="$(printf '\t')" read -r sha what; do
      [ -n "$sha" ] || continue
      r="$(run_at "$sha")"
      case "$r" in PASS) clean_runs=$((clean_runs + 1)); echo "PASSED   merged code  ${sha:0:12}  $what" ;;
        HIT) if [ "$sha" = "$(git rev-parse HEAD)" ]; then headbad=1
               echo "BACKLOG  current code ${sha:0:12}  $what   <- existing cases (or false alarms): look"
             else alarms=$((alarms + 1))
               echo "HIT      merged code  ${sha:0:12}  $what   <- false alarm, or a real case that was merged: look"; fi
             tail -n 5 "$WT/out" | sed 's/^/         | /' ;;
        *) skipped=$((skipped + 1)); echo "SKIPPED  ${sha:0:12}  $what ($r)" ;; esac
    done <<EOF_GOOD
$good
EOF_GOOD
    # Falsification probes: look-alike code the rule must leave alone (arXiv 2611.14326: without them harmful
    # updates rose from 3.6% to 10.6%). Run from the repo, where --with's files already are.
    nd=0; dfail=0
    while IFS= read -r dc; do
      [ -n "$dc" ] || continue
      case "$(printf '%s' "$dc" | tr -d ' ')" in true|:|exit0|'exit"0"') echo "IGNORED  decoy        $dc   <- runs no check: a decoy runs the rule on look-alike code"; continue ;; esac
      nd=$((nd + 1))
      if ( cd "$ROOT" && bash -c "$dc" ) > "$WT/out" 2>&1 </dev/null; then echo "PASSED   decoy        $dc"
      else dfail=$((dfail + 1)); echo "ALARM    decoy        $dc   <- flags look-alike code it must pass"; tail -n 5 "$WT/out" | sed 's/^/         | /'; fi
    done <<EOF_DECOY
$decoys
EOF_DECOY
    echo
    echo "Old failures flagged: $caught of $((caught + missed))   Merged code passed: $clean_runs of $((clean_runs + alarms))   Decoys passed: $((nd - dfail)) of $nd   Current code: $([ "$headbad" = 1 ] && echo hits || echo clean)   Skipped: $skipped"
    if [ "$caught" -eq 0 ]; then echo "REPLAY: REFUSE - the rule flags none of the failures it is meant to stop."; exit 1
    elif [ "$headbad" = 1 ] && [ "$newonly" != 1 ]; then echo "REPLAY: WEAK - today's code already has hits: adopt it on new code only (--new-only, warning first) with a cleanup work item, or narrow it."; exit 1
    elif [ "$dfail" -gt 0 ]; then echo "REPLAY: WEAK - it flags look-alike code it must pass (decoys): narrow it."; exit 1
    elif [ "$missed" -gt 0 ] || [ "$alarms" -gt 0 ]; then echo "REPLAY: WEAK - it misses some old failures or hits merged code: narrow or sharpen it, or explain each line."; exit 1
    elif [ "$clean_runs" -eq 0 ]; then echo "REPLAY: WEAK - no merged code passed, so nothing shows it leaves good code alone: replay after more work items."; exit 1
    elif [ "$nd" -eq 0 ]; then echo "REPLAY: WEAK - no decoys: add --decoy with look-alike code it must pass (its good examples) before keeping it."; exit 1
    elif [ "$caught" -lt "$minf" ]; then echo "REPLAY: WEAK - too few old failures to prove it ($caught flagged, --min-flagged $minf): keep it as a candidate and replay later."; exit 1
    elif [ "$headbad" = 1 ]; then echo "REPLAY: KEEP (new code only) - it flags every old failure, passes merged code and decoys; today's hits are a backlog: open a cleanup work item."; exit 0
    else echo "REPLAY: KEEP - it flags every old failure, passes the merged code and every decoy."; exit 0; fi ;;

  # ---- prune kept snapshots ------------------------------------------------------------------------------
  --prune-snaps)
    shift; here; keep=20
    [ "${1:-}" = --keep ] && keep="${2:-}"
    case "$keep" in ''|*[!0-9]*) echo "usage: retro.sh --prune-snaps [--keep <work items, default 20>]" >&2; exit 2 ;; esac
    H=.workflow/failure-history.tsv; IT=.workflow/work-items.tsv
    recent="$( { [ -f "$H" ] && awk -F'\t' 'NR > 1 && NF >= 5 { print $1 "\t" $2 }' "$H"; [ -f "$IT" ] && awk -F'\t' 'NR > 1 && $2 != "" { print $1 "\t" $2 }' "$IT"; } \
      | sort | awk -F'\t' '!s[$2]++ { print $2 }' | tail -n "$keep")"
    gone=0; kept=0
    for r in $(git for-each-ref --format='%(refname)' refs/wf/snap refs/wf/head); do
      wi="${r#refs/wf/snap/}"; wi="${wi#refs/wf/head/}"; wi="${wi%%/*}"
      if printf '%s\n' "$recent" | tr -cd 'A-Za-z0-9_.\n-' | grep -qxF "$wi"; then kept=$((kept + 1)); else git update-ref -d "$r" && gone=$((gone + 1)); fi
    done
    echo "PRUNED $gone snapshot refs of work items older than the last $keep; kept $kept. (Only local refs/wf/ refs; branches and history are untouched.)"
    exit 0 ;;

  # ---- facts for the independent gate check -------------------------------------------------------------
  --gate)
    shift; here
    echo "# wf-retro gate check"
    echo "Repo: $(basename "$ROOT")  Commit: $(git rev-parse --short HEAD 2>/dev/null || echo none)  Date: $(date '+%Y-%m-%d')"
    echo
    echo "## GATE (from .workflow/config.env)"
    for k in BUILD_CMD TEST_CMD LINT_CMD CI_CMD FINAL_CI DIFF_GUARD DIFF_GUARD_EXCLUDE DIFF_GUARD_EXTRA REUSE_GREEN_RUNS MAX_STOP_RUNS MAX_SAME_FAILURE MAX_VERIFY_ROUNDS; do
      printf '%s=%s\n' "$k" "$(kv "$k")"
    done
    echo
    echo "## SUSPECT (scripted; the verifier looks for what a script cannot see)"
    ns=0
    sus() { ns=$((ns + 1)); echo "SUSPECT $*"; }
    [ -n "$(kv TEST_CMD)" ] || sus "TEST_CMD is empty: the gate runs no tests"
    [ -n "$(kv LINT_CMD)" ] || sus "LINT_CMD is empty: no static analysis in the gate (/wf-audit suggests one)"
    [ "$(kv DIFF_GUARD)" = false ] && sus "DIFF_GUARD=false: added suppressions and skipped tests are not caught"
    for k in BUILD_CMD TEST_CMD LINT_CMD CI_CMD; do
      v="$(kv "$k")"; [ -n "$v" ] || continue
      printf '%s' "$v" | grep -Eq '\|\|[[:space:]]*(true|:)|;[[:space:]]*(true|:)([[:space:]]|$)|--exit-zero|exit[[:space:]]+0' && sus "$k can pass when it fails (|| true, ; true, --exit-zero, exit 0): $v"
      printf '%s' "$v" | grep -Eq '(^|[[:space:]])(-k|--deselect|--lf|--last-failed|--ignore|--ignore-glob|--testmatch|--gtest_filter|-R)([[:space:]=]|$)' && sus "$k selects or leaves out tests: check that nothing that matters is left out: $v"
      printf '%s' "$v" | sed 's/||//g' | grep -q '|' && ! printf '%s' "$v" | grep -q pipefail && sus "$k pipes into another command without set -o pipefail: the exit code is the last command's: $v"
      printf '%s' "$v" | grep -Eq '(^|[[:space:]])(--fix|--write|format)([[:space:]]|$)' && ! printf '%s' "$v" | grep -Eq -- '--check|--diff' && sus "$k may rewrite files instead of failing on them: $v"
    done
    [ "$(kv FINAL_CI)" != remote ] && [ -z "$(kv CI_CMD)" ] && [ ! -f .workflow/ci-checks.md ] && sus "FINAL_CI=local but no CI_CMD and no .workflow/ci-checks.md: the final CI has nothing to run"
    for f in .github/workflows/*.yml .github/workflows/*.yaml .gitlab-ci.yml azure-pipelines.yml Jenkinsfile; do
      [ -f "$f" ] || continue
      grep -nE 'continue-on-error:[[:space:]]*true|\|\|[[:space:]]*true|allow_failure:[[:space:]]*true' "$f" | head -n 5 | while IFS= read -r l; do echo "SUSPECT $f:$l"; done
    done
    n_allowed="$(cat .workflow/*/allowed-suppressions.txt 2>/dev/null | grep -cv '^[[:space:]]*\(#\|$\)')"
    echo "Allowed suppressions across work items: ${n_allowed:-0}"
    [ "$ns" -gt 0 ] || echo "None from the script."
    echo
    echo "## FILES TO READ"
    ls -1 .github/workflows/*.y*ml .gitlab-ci.yml azure-pipelines.yml Jenkinsfile Makefile pyproject.toml ruff.toml setup.cfg tox.ini .clang-tidy CMakeLists.txt package.json .workflow/ci-checks.md 2>/dev/null | sed 's/^/- /'
    echo
    echo "## LAST GATE CHECKS"
    if [ -f .workflow/gate-audit.md ]; then grep '^## ' .workflow/gate-audit.md | tail -n 3; else echo "None yet (.workflow/gate-audit.md)."; fi
    exit 0 ;;

  # ---- opt-in export of a proven lesson to a shared template ----------------------------------------------
  --export)
    shift; here
    tag="$(printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9_.-')"; shift 2>/dev/null || true
    dir="$(kv LESSONS_EXPORT_DIR)"
    [ -n "$tag" ] && [ -n "$*" ] || { echo "usage: retro.sh --export <tag, e.g. python> <lesson line>" >&2; exit 2; }
    [ -n "$dir" ] || { echo "retro: LESSONS_EXPORT_DIR is empty in .workflow/config.env: export is off (repo-only)" >&2; exit 2; }
    [ -d "$dir" ] || { echo "retro: LESSONS_EXPORT_DIR $dir is not a folder" >&2; exit 2; }
    f="$dir/$tag.md"; line="$(clean "$*" | sed 's/^- //')"
    [ -f "$f" ] || printf '# Shared lessons: %s\n\nExported by /wf-retro from repos where the lesson was proven. Each repo adopts a line only on its own yes.\n\n' "$tag" > "$f" || exit 2
    if grep -qF -- "$line" "$f"; then echo "EXPORT: already in $f"; exit 0; fi
    printf -- '- %s (from %s, %s)\n' "$line" "$(basename "$ROOT")" "$(date '+%Y-%m-%d')" >> "$f"
    echo "EXPORTED to $f (not committed: commit it in that folder's repo yourself)"; exit 0 ;;
esac

while [ $# -gt 0 ]; do
  case "$1" in
    --item) ITEM="${2:-}"; shift 2 ;;
    --since) SINCE="${2:-}"; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"; exit 0 ;;
    -*) echo "retro: unknown option $1" >&2; exit 2 ;;
    *) DIR="$1"; shift ;;
  esac
done
ROOT="$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)" || { echo "retro: $DIR is not inside a git repository" >&2; exit 2; }
cd "$ROOT" || exit 2
case "$SINCE" in ''|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) echo "retro: --since wants YYYY-MM-DD" >&2; exit 2 ;; esac

MIN_ITEMS="$(kv RETRO_MIN_ITEMS)"; case "$MIN_ITEMS" in ''|*[!0-9]*) MIN_ITEMS=2 ;; esac
UI_PAT="$(kv RETRO_UI_PATTERN)"
[ -n "$UI_PAT" ] || UI_PAT='(^|[/_:.-])(ui|gui|view|views|widget|widgets|qml|frontend|components|screens|pages|e2e|playwright|visual)([/_:.-]|$)|\.(qml|ui|tsx|jsx|vue|svelte|css|scss|xaml)([^a-z]|$)'
RULE_T="$(kv RULE_THRESHOLD)"; case "$RULE_T" in ''|*[!0-9]*) RULE_T=2 ;; esac

# The kit's example rules, next to this skill in both installs (plugin and .cursor/skills copy).
IDX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../wf-rule/examples/index.tsv"
[ -f "$IDX" ] || IDX=""

H=.workflow/failure-history.tsv
DEC=.workflow/retro-decisions.tsv
LEDGER=.workflow/findings-ledger.md

echo "# wf-retro"
echo "Repo: $(basename "$ROOT")  Commit: $(git rev-parse --short HEAD 2>/dev/null || echo none)  Date: $(date '+%Y-%m-%d')"
if [ ! -s "$H" ] || [ "$(wc -l < "$H")" -le 1 ]; then
  echo "History: none yet ($H is missing or empty). wf.sh writes it from v3.2.0 on: every red gate, FIX verdict,"
  echo "brief, and every 'wf.sh record' from /wf-pr. Run /wf-retro again after a few work items."
  HAVE=0
else HAVE=1; fi
LAST="$( [ -f "$DEC" ] && awk -F'\t' 'NR>1 && $1 ~ /^[0-9]/ {d=substr($1, 1, 10)} END{print d}' "$DEC")"
echo "Last retro: ${LAST:-never}  Work item: ${ITEM:-none given}  Since: ${SINCE:-all history}  RETRO_MIN_ITEMS=$MIN_ITEMS"

if [ "$HAVE" = 1 ]; then
  # One awk pass: aggregate per key, then print the sections. Decisions are read first (file 1).
  EMPTY="$(mktemp -d)" || exit 2; trap 'rm -rf "$EMPTY"' EXIT
  [ -f "$DEC" ] || { DEC="$EMPTY/decisions.tsv"; printf 'date\tkey\tdecision\n' > "$DEC"; }
  UIPAT="$UI_PAT" awk -F'\t' -v idx="$IDX" -v item="$ITEM" -v since="$SINCE" -v minitems="$MIN_ITEMS" '
    function sortdesc(nm, v, n,   i, j, tn, tv) { # insertion sort, largest value first; ties keep input order
      for (i = 2; i <= n; i++) { tn = nm[i]; tv = v[i]; j = i - 1
        while (j > 0 && v[j] < tv) { nm[j + 1] = nm[j]; v[j + 1] = v[j]; j-- }
        nm[j + 1] = tn; v[j + 1] = tv }
    }
    function area(k, d,   p) {
      p = k; sub(/:.*/, "", p)
      if (p == "test" || p == "run" || p == "ci" || p == "review") { if (tolower(k " " d) ~ uipat) return "ui" }
      if (p == "test") return "test";   if (p == "lint") return "lint";   if (p == "types") return "types"
      if (p == "build") return "build"; if (p == "guard") return "guard"; if (p == "locked") return "locked-test"
      if (p == "run") return "run-check"; if (p == "ci") return "ci"; if (p == "ui") return "ui"
      if (p == "review") return "review"; if (p == "plan") return "plan"; if (p == "tooling") return "tooling"
      if (p == "docs") return "docs"
      return "process"
    }
    BEGIN { uipat = ENVIRON["UIPAT"]; nx = 0
      if (idx != "") while ((getline ln < idx) > 0) {
        if (ln ~ /^#/ || ln ~ /^id\t/ || ln == "") continue
        split(ln, c, "\t"); nx++; xid[nx] = c[1]; xlayer[nx] = c[3]; xre[nx] = c[4]; xwhat[nx] = c[5] } }
    FILENAME == ARGV[1] { if (FNR > 1 && NF >= 3) { dk[$2] = $3; dd[$2] = $1; ds[$2] = $4 + 0 } ; next }
    FNR == 1 { next }
    NF < 5 { next }
    since != "" && $1 < since { next }
    $4 == "premise" {   # a premise that a probe proved false after a repeated failure: listed on its own
      np++; pdt[np] = $1; pit[np] = $2; psl[np] = $3; ptx[np] = $6
      next
    }
    $4 ~ /^observe/ {   # agent observations: weaker evidence, counted on their own
      k = $5; nobs++
      if (!(k in otimes)) { oorder[++nok] = k }
      otimes[k]++; olast[k] = $1
      if (!((k SUBSEP $2) in oseen)) { oseen[k SUBSEP $2] = 1; oitems[k]++ }
      if (oex[k] == "") oex[k] = $6
      if (item != "" && $2 == item) { oinitem[k]++ }
      next
    }
    {
      k = $5; total++
      if (!(k in times)) { order[++nk] = k; first[k] = $1 }
      times[k]++; last[k] = $1
      if (!((k SUBSEP $2) in seenitem)) { seenitem[k SUBSEP $2] = 1; items[k]++ }
      if (!($2 in allitems)) { allitems[$2] = 1; nitems++; itemfirst[$2] = $1; if (minday == "" || $1 < minday) minday = $1 }
      if ($1 > maxday) maxday = $1
      if ($6 != "" && ex[k] == "") ex[k] = $6
      a = area(k, $6); ar[k] = a; atimes[a]++
      if (!((a SUBSEP $2) in aitem)) { aitem[a SUBSEP $2] = 1; aitems[a]++ }
      if (item != "" && $2 == item) { initem[k]++ }
      if ((k in dk) && $1 > dd[k]) { after[k]++; if (!((k SUBSEP $2) in aftit)) { aftit[k SUBSEP $2] = 1; afteritems[k]++ } }
    }
    END {
      printf "History: %d failure lines (+%d agent observations), %d work items, %s to %s\n\n", total, nobs, nitems, substr(minday, 1, 10), substr(maxday, 1, 10)
      print "## SUMMARY (area | failure lines | work items hit)"
      na = 0; for (a in atimes) { na++; an[na] = a; av[na] = atimes[a] * 1000 + aitems[a] }
      sortdesc(an, av, na)
      for (i = 1; i <= na; i++) printf "%s | %d | %d\n", an[i], atimes[an[i]], aitems[an[i]]
      print ""
      print "## OFFENDERS (open: hit in >= " minitems " work items, or >= 3 times; most work items first)"
      print "# | key | area | work items | times | last seen | in this work item | status | example"
      n = 0
      for (i = 1; i <= nk; i++) {
        k = order[i]
        if (k ~ /^process:/) continue   # briefs, caps, verifier verdicts: counted in SUMMARY, causes are in the other keys
        if (items[k] < minitems && times[k] < 3) continue
        st = "open"
        if (k in dk) {
          if (dk[k] == "accepted") { if (after[k] > 0) st = "REGRESSED (accepted " substr(dd[k], 1, 10) ", " after[k] " hits since)"; else continue }
          else if (dk[k] == "rejected" || dk[k] == "later") { if (afteritems[k] >= minitems) st = "REOPENED (" dk[k] " " substr(dd[k], 1, 10) ", " afteritems[k] " work items since)"; else continue }
        }
        n++; on[n] = k; ov[n] = items[k] * 100000 + times[k]; okst[k] = st
      }
      sortdesc(on, ov, n)
      for (i = 1; i <= n; i++) { k = on[i]; printf "%d | %s | %s | %d | %d | %s | %d | %s | %s\n", i, k, ar[k], items[k], times[k], substr(last[k], 1, 10), initem[k] + 0, okst[k], ex[k] }
      if (n == 0) print "None: nothing has come back often enough yet."
      print ""
      print "## EXAMPLES (shipped example rules that fit an offender: offender # | example | layer | what it adds; README: wf-rule/examples/<example>/)"
      e = 0
      for (i = 1; i <= n; i++) { line = tolower(on[i] " " ex[on[i]])
        for (j = 1; j <= nx; j++) if (line ~ xre[j]) { printf "%d | %s | %s | %s\n", i, xid[j], xlayer[j], xwhat[j]; e++ } }
      if (e == 0) print (nx == 0 ? "None (the example index was not found next to this skill)." : "None fit.")
      print ""
      print "## THIS WORK ITEM" (item == "" ? " (no --item given)" : " (" item ": key | area | times here | work items repo-wide)")
      m = 0
      if (item != "") for (i = 1; i <= nk; i++) { k = order[i]; if (initem[k] > 0) { printf "%s | %s | %d | %d\n", k, ar[k], initem[k], items[k]; m++ } }
      if (item != "") for (i = 1; i <= nok; i++) { k = oorder[i]; if (oinitem[k] > 0) { printf "%s | %s (observed) | %d | %d\n", k, area(k, oex[k]), oinitem[k], oitems[k]; m++ } }
      if (item != "" && m == 0) print "No failures recorded for this work item."
      print ""
      print "## OBSERVED (agent observations in >= " minitems " work items, weaker evidence: key | area | work items | times | measured failures in work items | last seen | example)"
      n = 0
      for (i = 1; i <= nok; i++) { k = oorder[i]; if (oitems[k] < minitems) continue; if ((k in dk) && dk[k] != "accepted") continue
        n++; obn[n] = k; obv[n] = oitems[k] * 100000 + otimes[k] }
      sortdesc(obn, obv, n)
      for (i = 1; i <= n; i++) { k = obn[i]; printf "%d | %s | %s | %d | %d | %d | %s | %s\n", i, k, area(k, oex[k]), oitems[k], otimes[k], items[k] + 0, substr(olast[k], 1, 10), oex[k] }
      if (n == 0) print "None."
      print ""
      print "## PREMISES (false premises found after the same failure twice: rule candidates; latest 10: date | work item | slice | premise - probe - result)"
      for (i = np; i >= 1 && i > np - 10; i--) printf "%s | %s | %s | %s\n", substr(pdt[i], 1, 10), pit[i], psl[i], ptx[i]
      if (np == 0) print "None."
      print ""
      print "## DECIDED (earlier retros, still quiet: key | decision | date | hits since | work items since)"
      q = 0
      for (k in dk) { if (k in times) { if ((dk[k] == "accepted" && after[k] == 0) || (dk[k] != "accepted" && afteritems[k] < minitems)) {
        w = 0; for (it in itemfirst) if (itemfirst[it] > dd[k]) w++
        printf "%s | %s | %s | %d | %d\n", k, dk[k], substr(dd[k], 1, 10), after[k] + 0, w; q++ } } }
      if (q == 0) print "None."
    }' "$DEC" "$H"
fi

if [ "$HAVE" = 1 ]; then
  # The adaptive rule ledger, the before/after of each decision, the trend per work item, and whether the
  # gate is due an independent check. Work items come from the history and from work-items.tsv (clean ones too).
  RF=.workflow/rules.tsv; [ -f "$RF" ] || { RF="$EMPTY/rules.tsv"; printf '%s\n' "$RULES_HEAD" > "$RF"; }
  IT=.workflow/work-items.tsv; [ -f "$IT" ] || { IT="$EMPTY/work-items.tsv"; printf 'date\titem\thead\ttokens\n' > "$IT"; }
  GA="$( [ -f .workflow/gate-audit.md ] && sed -n 's/^## \([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\).*/\1/p' .workflow/gate-audit.md | tail -n 1)"
  GE="$(kv GATE_AUDIT_EVERY)"; case "$GE" in ''|*[!0-9]*) GE=10 ;; esac
  TRIAL="$(kv RULE_TRIAL_ITEMS)"; case "$TRIAL" in ''|*[!0-9]*) TRIAL=3 ;; esac
  awk -F'\t' -v trial="$TRIAL" -v decf="$DEC" -v rulef="$RF" -v itf="$IT" -v lastaudit="$GA" -v every="$GE" '
    function rate(h, n) { return n > 0 ? sprintf("%.2f", h / n) : "-" }
    function haskey(list, k,   n, i, a) { # k is listed, or a listed key is a prefix of k ("lint:TID251" covers "lint:TID251:time.sleep")
      n = split(list, a, ","); for (i = 1; i <= n; i++) if (a[i] != "" && (k == a[i] || index(k, a[i] ":") == 1)) return 1
      return 0 }
    function hits(list, from, to,   i, it, h, kk) { # hits of any key in list, in work items dated (from, to]
      h = 0; for (i = 1; i <= ni; i++) { it = itn[i]; if (idate[it] > from && (to == "" || idate[it] <= to)) for (kk in khit) { split(kk, p, SUBSEP); if (p[2] == it && haskey(list, p[1])) h += khit[kk] } }
      return h }
    function items(from, to,   i, c) { c = 0; for (i = 1; i <= ni; i++) if (idate[itn[i]] > from && (to == "" || idate[itn[i]] <= to)) c++; return c }
    function fireditems(list, from,   i, it, kk, c, hit) { c = 0
      for (i = 1; i <= ni; i++) { it = itn[i]; if (idate[it] <= from) continue; hit = 0
        for (kk in khit) { split(kk, p, SUBSEP); if (p[2] == it && haskey(list, p[1])) hit = 1 }
        c += hit }
      return c }
    FNR == 1 { next }
    FILENAME == decf { if (NF >= 3) { dk[$2] = $3; dd[$2] = $1 } next }
    FILENAME == rulef { if (NF >= 5) { nr++; rid[nr] = $2; radd[nr] = $1; rf[nr] = $3; rt[nr] = $4; rst[nr] = $5; rtr[nr] = (NF >= 7 && $7 != "" ? $7 : $1); rrv[nr] = (NF >= 8 ? $8 + 0 : 0) } next }
    FILENAME == itf { if ($2 != "") { if (!($2 in idate) || $1 < idate[$2]) idate[$2] = $1; if ($4 ~ /^[0-9]+$/) tok[$2] = $4 } next }
    NF >= 5 { if (!($2 in idate) || $1 < idate[$2]) idate[$2] = $1
              if ($4 ~ /^observe/ || $4 == "premise") next   # observations, false premises: a work item, never a rule hit or a failure line
              khit[$5 SUBSEP $2]++; if ($5 !~ /^process:/) fl[$2]++ }
    END {
      ni = 0; for (it in idate) { ni++; itn[ni] = it }
      for (i = 2; i <= ni; i++) { t = itn[i]; j = i - 1; while (j > 0 && (idate[itn[j]] > idate[t] || (idate[itn[j]] == idate[t] && itn[j] > t))) { itn[j + 1] = itn[j]; j-- } itn[j + 1] = t }
      print ""
      act = 0; cand = 0; for (r = 1; r <= nr; r++) { if (rst[r] == "active") act++; if (rst[r] == "candidate") cand++ }
      print "## RULES (adaptive ledger, " act " active, " cand " candidate: id | added | work items since | fired: times / work items | targets per work item before -> after | verdict)"
      for (r = 1; r <= nr; r++) {
        if (rst[r] != "active" && rst[r] != "candidate") continue
        s = (rst[r] == "candidate" ? rtr[r] : radd[r])   # a revised candidate counts from its fresh trial
        n = items(s, ""); ft = hits(rf[r], s, ""); fi = fireditems(rf[r], s)
        if (rt[r] == "-" || rt[r] == "") { bt = "-"; at = "-"; tb = 0; ta = 0 }
        else { nb = items("", radd[r]); tb = hits(rt[r], "", radd[r]); ta = hits(rt[r], s, ""); bt = rate(tb, nb); at = rate(ta, n) }
        if (n < 2) v = "TOO EARLY (fewer than 2 work items since it was added)"
        else if (bt != "-" && ta > 0 && at + 0 >= bt + 0) v = "NOT WORKING (its targets did not drop: sharpen the message, widen the scope or move to a stronger layer)"
        else if (fi * 2 >= n) v = "COSTLY (it trips in " fi " of " n " work items: agents keep hitting it; make its message name the fix)"
        else if (ft == 0 && (bt == "-" || ta == 0)) v = "QUIET (no hits since added: it may be preventing the mistake, or not running; --replay shows which)"
        else v = "WORKING"
        if (rst[r] == "candidate") { fa = hits("review:false-alarm-" rid[r], s, ""); rv = (rrv[r] > 0 ? " (revision " rrv[r] ")" : "")
          if (fa > 0) v = "CANDIDATE" rv ", " fa " FALSE ALARMS in its trial (review:false-alarm-" rid[r] "): revise it (--rule-show, then --rule-revise) before promoting"
          else if (n < trial) v = "CANDIDATE" rv ", trial " n " of " trial " work items (new code only or a warning)"
          else if (v ~ /^(NOT WORKING|COSTLY)/) v = "CANDIDATE" rv ", trial done but " v ": revise it or keep it on trial"
          else v = "CANDIDATE" rv ", READY TO PROMOTE (trial done, no false alarms; " v "): ask promote / keep on trial / revise / drop, then --rule-promote " rid[r] }
        printf "%s | %s | %d | %d / %d | %s -> %s | %s\n", rid[r], substr(radd[r], 1, 10), n, ft, fi, bt, at, v
      }
      if (act + cand == 0) print "None in .workflow/rules.tsv yet."
      else if (act > 15) print "Many rules (" act "): propose merges and rewording to keep the set small."
      print ""
      print "## MEASURE (decisions: key | decision | date | before: hits / work items | after: hits / work items | per work item before -> after)"
      q = 0
      for (k in dk) { b = hits(k, "", dd[k]); bn = items("", dd[k]); a = hits(k, dd[k], ""); an = items(dd[k], "")
        printf "%s | %s | %s | %d / %d | %d / %d | %s -> %s%s\n", k, dk[k], dd[k], b, bn, a, an, rate(b, bn), rate(a, an), (an < 2 ? " (too early)" : ""); q++ }
      if (q == 0) print "No decisions yet."
      # Trend: the last 5 work items against the 5 before them.
      s1 = 0; c1 = 0; s0 = 0; c0 = 0; t1 = 0; u1 = 0; t0 = 0; u0 = 0
      for (i = ni; i >= 1 && i > ni - 10; i--) { it = itn[i]; if (i > ni - 5) { s1 += fl[it]; c1++; if (it in tok) { t1 += tok[it]; u1++ } } else { s0 += fl[it]; c0++; if (it in tok) { t0 += tok[it]; u0++ } } }
      printf "Failure lines per work item: last %d %s, the %d before %s\n", c1, rate(s1, c1), c0, rate(s0, c0)
      if (u1 + u0 > 0) printf "Tokens per work item (where recorded): last %d %s, earlier %d %s\n", u1, (u1 ? int(t1 / u1) : "-"), u0, (u0 ? int(t0 / u0) : "-")
      else print "Tokens per work item: none recorded (wf.sh usage <tokens> at the PR stage)."
      print ""
      w = items(lastaudit, "")
      print "## GATE CHECK (independent review of the gate itself, every " every " work items; 0 = off)"
      if (every == 0) print "Off (GATE_AUDIT_EVERY=0)."
      else if (lastaudit == "" && w >= every) print "DUE: never done (" w " work items so far). Run retro.sh --gate and hand it to the verifier."
      else if (lastaudit == "") print "Not due: never done, " w " of " every " work items so far."
      else if (w >= every) print "DUE: last " lastaudit ", " w " work items since."
      else print "Not due: last " lastaudit ", " w " work items since."
    }' "$DEC" "$RF" "$IT" "$H"
fi

LX="$(kv LESSONS_EXPORT_DIR)"
if [ -n "$LX" ] && [ -d "$LX" ]; then
  out="$(cat "$LX"/*.md 2>/dev/null | grep '^- ' | sed 's/ (from [^)]*)$//' | while IFS= read -r l; do grep -qF -- "${l#- }" .workflow/lessons.md 2>/dev/null || printf '%s\n' "$l"; done | head -n 10)"
  if [ -n "$out" ]; then echo; echo "## SHARED LESSONS (in LESSONS_EXPORT_DIR, not in this repo's lessons.md; adopt only on a yes)"; printf '%s\n' "$out"; fi
fi
BB="$(find . -path ./.git -prune -o -name BUGBOT.md -print 2>/dev/null | sed 's|^\./||' | head -n 10)"
if [ -n "$BB" ]; then echo; echo "## BUGBOT (Bugbot rule files; check them and its learned rules against .workflow/lessons.md and rules.tsv)"; printf '%s\n' "$BB"; fi

echo
echo "## LEDGER (checkable review findings at RULE_THRESHOLD=$RULE_T with no rule yet: pattern | seen)"
if [ -f "$LEDGER" ]; then
  out="$(awk -F'|' -v t="$RULE_T" 'NF >= 7 && $2 !~ /Pattern|^-+$|---/ { s = $4; gsub(/ /, "", s); r = $7; gsub(/ /, "", r); if (s + 0 >= t && r == "") { p = $2; gsub(/^ +| +$/, "", p); printf "%s | %d\n", p, s } }' "$LEDGER")"
  [ -n "$out" ] && printf '%s\n' "$out" || echo "None."
else echo "None ($LEDGER does not exist)."; fi
