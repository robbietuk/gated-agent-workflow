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
# Output: plain text sections (# wf-retro, ## SUMMARY, ## OFFENDERS, ## THIS WORK ITEM, ## OBSERVED,
#         ## DECIDED, ## LEDGER). OFFENDERS and SUMMARY count measured failures only; agent observations
#         (wf.sh observe) are listed in OBSERVED as weaker evidence. Exit 0, or 2 when it cannot run. Dependencies: bash, git, awk, sed, sort.
set -u
ITEM=""; SINCE=""; DIR="."
if [ "${1:-}" = --decide ]; then
  shift
  key="${1:-}"; dec="${2:-}"; shift 2 2>/dev/null || true
  case "$dec" in accepted|rejected|later) ;; *) echo "usage: retro.sh --decide <key> accepted|rejected|later <remedy or reason>" >&2; exit 2 ;; esac
  [ -n "$key" ] && [ -n "$*" ] || { echo "usage: retro.sh --decide <key> accepted|rejected|later <remedy or reason>" >&2; exit 2; }
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "retro: not inside a git repository" >&2; exit 2; }
  cd "$ROOT" && mkdir -p .workflow || exit 2
  F=.workflow/retro-decisions.tsv
  [ -f "$F" ] || printf 'date\tkey\tdecision\tseen_items\tremedy\n' > "$F"
  [ -f .workflow/.gitattributes ] || printf '*.tsv merge=union\n' > .workflow/.gitattributes
  n="$( [ -f .workflow/failure-history.tsv ] && awk -F'\t' -v k="$key" 'NR > 1 && $5 == k { s[$2] = 1 } END { c = 0; for (i in s) c++; print c }' .workflow/failure-history.tsv)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$key" "$dec" "${n:-0}" "$(printf '%s' "$*" | tr '\t\r\n' '   ')" >> "$F"
  echo "DECIDED $key: $dec (seen in ${n:-0} work items) -> $F"
  exit 0
fi
while [ $# -gt 0 ]; do
  case "$1" in
    --item) ITEM="${2:-}"; shift 2 ;;
    --since) SINCE="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "retro: unknown option $1" >&2; exit 2 ;;
    *) DIR="$1"; shift ;;
  esac
done
ROOT="$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)" || { echo "retro: $DIR is not inside a git repository" >&2; exit 2; }
cd "$ROOT" || exit 2
case "$SINCE" in ''|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) echo "retro: --since wants YYYY-MM-DD" >&2; exit 2 ;; esac

kv() { # last KEY=value in config.env, never executed
  [ -f .workflow/config.env ] || return 0
  sed -n "s/^[[:space:]]*$1=//p" .workflow/config.env | tail -n 1 \
    | sed -e 's/^"\([^"]*\)".*$/\1/' -e "s/^'\([^']*\)'.*\$/\1/" -e 's/[[:space:]]#.*$//' -e 's/[[:space:]]*$//'
}
MIN_ITEMS="$(kv RETRO_MIN_ITEMS)"; case "$MIN_ITEMS" in ''|*[!0-9]*) MIN_ITEMS=2 ;; esac
UI_PAT="$(kv RETRO_UI_PATTERN)"
[ -n "$UI_PAT" ] || UI_PAT='(^|[/_:.-])(ui|gui|view|views|widget|widgets|qml|frontend|components|screens|pages|e2e|playwright|visual)([/_:.-]|$)|\.(qml|ui|tsx|jsx|vue|svelte|css|scss|xaml)([^a-z]|$)'
RULE_T="$(kv RULE_THRESHOLD)"; case "$RULE_T" in ''|*[!0-9]*) RULE_T=2 ;; esac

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
  [ -f "$DEC" ] || DEC=/dev/null
  UIPAT="$UI_PAT" awk -F'\t' -v item="$ITEM" -v since="$SINCE" -v minitems="$MIN_ITEMS" '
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
    BEGIN { uipat = ENVIRON["UIPAT"] }
    FNR == NR { if (FNR > 1 && NF >= 3) { dk[$2] = $3; dd[$2] = $1; ds[$2] = $4 + 0 } ; next }
    FNR == 1 { next }
    NF < 5 { next }
    since != "" && $1 < since { next }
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
      print "## DECIDED (earlier retros, still quiet: key | decision | date | hits since | work items since)"
      q = 0
      for (k in dk) { if (k in times) { if ((dk[k] == "accepted" && after[k] == 0) || (dk[k] != "accepted" && afteritems[k] < minitems)) {
        w = 0; for (it in itemfirst) if (itemfirst[it] > dd[k]) w++
        printf "%s | %s | %s | %d | %d\n", k, dk[k], substr(dd[k], 1, 10), after[k] + 0, w; q++ } } }
      if (q == 0) print "None."
    }' "$DEC" "$H"
fi

echo
echo "## LEDGER (checkable review findings at RULE_THRESHOLD=$RULE_T with no rule yet: pattern | seen)"
if [ -f "$LEDGER" ]; then
  out="$(awk -F'|' -v t="$RULE_T" 'NF >= 7 && $2 !~ /Pattern|^-+$|---/ { s = $4; gsub(/ /, "", s); r = $7; gsub(/ /, "", r); if (s + 0 >= t && r == "") { p = $2; gsub(/^ +| +$/, "", p); printf "%s | %d\n", p, s } }' "$LEDGER")"
  [ -n "$out" ] && printf '%s\n' "$out" || echo "None."
else echo "None ($LEDGER does not exist)."; fi
