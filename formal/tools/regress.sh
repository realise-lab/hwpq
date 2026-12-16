#!/usr/bin/env bash
#
# Mutation sweep: each row breaks the design or the harness and requires the suite to notice.
#
#   formal/tools/regress.sh <row>|--all|--list        rows of mutations/SWEEP.tsv
#   formal/tools/regress.sh --baseline <row>|--all|--list
#                                                     rows of baseline/MANIFEST.tsv
#
# A sweep row applies mutations/<row>.patch at HEAD. A baseline row checks out the
# pre-verification commit, cherry-picks its enabling commits and overlays formal/ from HEAD.
# Each runs in its own worktree, after the unmutated HEAD of its config has proven clean.
# Logs land in formal/fv_proj/regress/{sweep,baseline}/. Needs FORMAL_BACKEND naming a real tool.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$(dirname "${SCRIPT_DIR}")")"
cd "${REPO_ROOT}"

# ---- verdict parsing ----------------------------------------------------------
# All judgement reads verdict.tcl's own output, never a tool diagnostic.

# verdict_block <log>: the verdict table, empty when the run stopped before proving.
verdict_block() { sed -n '/verdict =====/,/RESULT:/p' <<<"$1"; }

# count <verdict> <line> <word>: the number before <word> on the "<line>:" row.
# Anchored on a space or comma before the digits, so "0 cex" never matches "10 cex".
count() {
  grep -E "^[[:space:]]*$2[[:space:]]*:" <<<"$1" \
    | grep -oE "(^|[ ,])[0-9]+ $3(,|$)" | grep -oE '[0-9]+' | head -1
}

# group <verdict> <label>: the property leaves listed under "<label> (n):", one per line.
group() {
  awk -v l="$2" '
    index($0, "    " l " (") == 1 { on = 1; next }
    on && /^        [^ ]/        { n = split($1, p, "."); print p[n]; next }
                                 { on = 0 }' <<<"$1"
}

# judge <log> <expect>: prints the outcome; returns 0 when the run did what <expect> says.
#   clean                 a property table with no cex, nothing undetermined or bounded,
#                         and every cover reachable
#   cex:a,b               every named leaf is an unexpected counterexample
#   cover-unreachable[:n] at least one cover unreachable, or exactly n
#   elab-fail             stopped at the elaboration gate, with no property table
#   harness-gate          stopped at the multiple-driver gate, with no property table
judge() {
  local out="$1" expect="$2" v leaf want missing="" n fired sig
  v="$(verdict_block "$out")"
  case "$expect" in
    clean)
      if ! grep -q 'asserts:' <<<"$v"; then echo "NO PROPERTY TABLE"; return 1; fi
      for n in "asserts cex" "asserts bounded" "asserts undetermined" \
               "covers UNREACHABLE" "covers undetermined"; do
        if [ "$(count "$v" ${n% *} ${n#* })" != 0 ]; then
          echo "NOT CLEAN: $(grep -E 'asserts:|covers :' <<<"$v" | tr -s ' ' | tr '\n' ' ')"
          return 1
        fi
      done
      echo "clean" ;;
    cex:*)
      fired="$(group "$v" "unexpected counterexamples")"
      want="${expect#cex:}"
      for leaf in ${want//,/ }; do
        grep -qx "$leaf" <<<"$fired" || missing="${missing} ${leaf}"
      done
      if [ -n "$missing" ]; then echo "NOT CAUGHT: missing${missing}"; return 1; fi
      echo "CAUGHT (${want})" ;;
    cover-unreachable|cover-unreachable:*)
      n="$(count "$v" covers UNREACHABLE)"
      if [ -z "$n" ] || [ "$n" -eq 0 ]; then echo "NOT CAUGHT: no unreachable cover"; return 1; fi
      if [ "$expect" != cover-unreachable ] && [ "$n" != "${expect#cover-unreachable:}" ]; then
        echo "CHANGED: ${n} unreachable, expected ${expect#cover-unreachable:}"; return 1
      fi
      echo "CAUGHT (${n} unreachable)" ;;
    elab-fail|harness-gate)
      # Anchored at line start: a tool that echoes the Tcl it runs prints these inside puts.
      sig='^[[:space:]]*ELABORATION FAILED:'
      [ "$expect" = harness-gate ] && sig='^[[:space:]]*MULTIPLY-DRIVEN SIGNALS \('
      if ! grep -qE "$sig" <<<"$out"; then echo "NOT CAUGHT: no ${expect}"; return 1; fi
      if grep -q 'asserts:' <<<"$v"; then echo "NOT CAUGHT: a property table was produced"; return 1; fi
      echo "CAUGHT (${expect})" ;;
    *) echo "unknown expectation '${expect}'"; return 2 ;;
  esac
}

# ---- manifests ----------------------------------------------------------------
BASELINE=0
if [ "${1:-}" = "--baseline" ]; then BASELINE=1; shift; fi
MANIFEST="${SCRIPT_DIR}/mutations/SWEEP.tsv"
[ "$BASELINE" -eq 1 ] && MANIFEST="${SCRIPT_DIR}/baseline/MANIFEST.tsv"
[ -f "${MANIFEST}" ] || { echo "no manifest at ${MANIFEST}" >&2; exit 2; }

# SWEEP.tsv:    row config expect description
# MANIFEST.tsv: row config baseline enabling expect description
rows() { grep -v '^#' "${MANIFEST}" | grep -v '^[[:space:]]*$'; }
row_config() { cut -f2 <<<"$1"; }
row_expect() { if [ "$BASELINE" -eq 1 ]; then cut -f5 <<<"$1"; else cut -f3 <<<"$1"; fi; }

if [ "${1:-}" = "--list" ]; then
  rows | while IFS= read -r r; do
    printf '%-26s %-36s %s\n' "$(cut -f1 <<<"$r")" "$(row_config "$r")" "$(row_expect "$r")"
  done
  exit 0
fi

# ---- backend ------------------------------------------------------------------
case "${FORMAL_BACKEND:-}" in
  "")          echo "regress: FORMAL_BACKEND is not set: name a real tool's backend." >&2; exit 2 ;;
  stub|dryrun) echo "regress: FORMAL_BACKEND=${FORMAL_BACKEND} proves nothing; refusing." >&2; exit 2 ;;
esac
# A worktree holds no uncommitted backend, so every run reads this checkout's.
export FORMAL_BACKEND_DIR="${FORMAL_BACKEND_DIR:-${REPO_ROOT}/formal/backend}"
if [ ! -f "${FORMAL_BACKEND_DIR}/${FORMAL_BACKEND}.sh" ] \
   || ! ( . "${FORMAL_BACKEND_DIR}/${FORMAL_BACKEND}.sh" && backend_available ); then
  echo "regress: backend '${FORMAL_BACKEND}' in ${FORMAL_BACKEND_DIR} is missing or not runnable." >&2
  exit 2
fi

HEAD_SHA="$(git rev-parse --short HEAD)"
LOGS="${REPO_ROOT}/formal/fv_proj/regress/$([ "$BASELINE" -eq 1 ] && echo baseline || echo sweep)"
mkdir -p "$LOGS"

# run_in <label> <config> <prepare command...>: builds a worktree at HEAD, runs the prepare
# command inside it, proves <config> and leaves the log in $LOGS/<label>.log.
run_in() {
  local label="$1" config="$2" wt; shift 2
  wt="$(mktemp -d)"
  if ! git worktree add --detach "$wt" "$HEAD_SHA" >/dev/null 2>&1; then
    echo "worktree failed" > "$LOGS/${label}.log"; return 2
  fi
  if ! ( cd "$wt" && "$@" ) > "$LOGS/${label}.prep" 2>&1; then
    echo "PREPARE FAILED: $(tail -1 "$LOGS/${label}.prep")" > "$LOGS/${label}.log"
    git worktree remove --force "$wt" >/dev/null 2>&1; return 2
  fi
  ( cd "$wt" && formal/run.sh "$config" ) > "$LOGS/${label}.log" 2>&1
  git worktree remove --force "$wt" >/dev/null 2>&1
  return 0
}

prep_none() { :; }
prep_patch() { git apply "${SCRIPT_DIR}/mutations/$1.patch"; }
# The checkout follows the baseline commit and formal/ follows HEAD; reversing the two
# measures today's RTL while claiming the pre-verification design.
prep_baseline() {
  local base="$1" enabling="$2" c
  git checkout -q --detach "$base" && git checkout -q "$HEAD_SHA" -- formal/ || return 1
  [ "$enabling" = "-" ] && return 0
  for c in ${enabling//,/ }; do git cherry-pick --no-commit "$c" || return 1; done
}

# check <label> <expect>: judges a finished run and prints one line.
check() {
  local res rc
  res="$(judge "$(cat "$LOGS/$1.log")" "$2")"; rc=$?
  printf '  %-26s %s\n' "$1" "$res"
  return $rc
}

if [ "${1:-}" = "--all" ]; then
  selected="$(rows)"
else
  want="${1:?usage: regress.sh [--baseline] <row>|--all|--list}"
  selected="$(rows | awk -F'\t' -v w="$want" '$1 == w')"
  [ -n "$selected" ] || { echo "no row '${want}' in ${MANIFEST}" >&2; exit 2; }
fi

# A baseline/ config is sized for the old RTL, so its control is the module's own config.
control_config() { local c="${1#baseline/}"; echo "${c%_baseline}"; }

fail=0
echo "== control: each config unmutated at ${HEAD_SHA} =="
for config in $(while IFS= read -r r; do control_config "$(row_config "$r")"; done <<<"$selected" \
                | sort -u); do
  run_in "control-${config//\//_}" "$config" prep_none
  check "control-${config//\//_}" clean || fail=1
done
[ "$fail" -eq 0 ] || { echo; echo "REGRESS: a control run is not clean; no row can be judged"; exit 1; }

echo; echo "== rows =="
while IFS= read -r r; do
  row="$(cut -f1 <<<"$r")"
  if [ "$BASELINE" -eq 1 ]; then
    run_in "$row" "$(row_config "$r")" prep_baseline "$(cut -f3 <<<"$r")" "$(cut -f4 <<<"$r")"
  else
    run_in "$row" "$(row_config "$r")" prep_patch "$row"
  fi
  check "$row" "$(row_expect "$r")" || fail=1
done <<<"$selected"

echo
[ "$fail" -eq 0 ] && echo "REGRESS: every row behaved as recorded" || echo "REGRESS: a row did not"
exit "$fail"
