#!/usr/bin/env bash
# tools/fast-gate.sh — the FAST tier: the static check plus the suites that cover what a change can affect,
# failing LOUDLY on a changed file that maps to none.
#
# Why it exists — all of it is ~/fleet/docs/speed.md, and all of it is measured on this fleet:
#   * R2: the fast gate is the implementer's gate and must be a STRICT SUBSET of the full gate. Here that is
#     exactly true: fast = STATIC_CMD + the affected suites; full = STATIC_CMD + every suite (+ the eval
#     tier). Nothing runs in the fast tier that the full tier does not run.
#   * R5: selection is affected-only and "the map fails loudly on an unmapped file"; the affected suites run in
#     ONE runner invocation, because a test file is still the unit of parallelism (vitest parallelises files
#     inside the process) while process START-UP is per invocation. Starting one process per suite paid that
#     start-up 37 times for a hub-module change (agent-do-00f, measured: 54 s to run 37 of 50 suites, slower
#     than the full gate, which starts one process for all of them).
#   * R8: no step runs twice, and the static check is the same command in both tiers.
#   * R14: a repo whose fast gate has unmapped changed files is guessing.
#   * fleet-1n0z / roles/lessons.md: an affected-only gate is a false-green generator with two failure modes.
#     (a) a changed module that maps to ZERO suites IS detectable from the mapping, and this script detects
#     it and exits non-zero. (b) a changed module that maps to SOME but not all of its covering suites is
#     NOT detectable by enumerating what ran — only an independent oracle (the full gate on the merged
#     union) can see that. Do not read this script's green as proof of (b); it is proof of (a) only.
#
# Output contract — these exact lines are parsed by ~/fleet/remote/check-coverage.py, which is what puts
# `suites`/`unmapped`/`omitted` into the cached ~/.fleet/checks/<tree>.fast.json record a reviewer reads:
#   fast-gate: running: <suite>
#   fast-gate: passed: <suite>            (positive marker: this suite really executed - the runner's report
#                                          named this file and its status was passed)
#   fast-gate: failed: <suite>            (the suite failed or was ABSENT from the runner's report. A suite
#                                          the report does not mention was not demonstrated to run, so it
#                                          is not reported passed.)
#   fast-gate: unmapped: <path>           (the fail-loud case, and the process exits 1)
#   fast-gate: unknown: <reason>          (a step before the suites failed, the outer bound killed this script,
#                                          or the SUITE_BOUND batch bound killed the run before any suite
#                                          reported: nothing was measured either way — agent-do-c45)
# Do not reformat those lines. They are anchored at line start with the `fast-gate:` prefix by design
# (docs/speed.md R15): an unanchored token is harvested out of ordinary test output as if it were a marker.
#
# Usage:
#   bash tools/fast-gate.sh                     # changed paths vs the merge-base with origin/main (or main)
#   bash tools/fast-gate.sh --changed src/a.ts  # repeatable; bypasses git entirely
#   bash tools/fast-gate.sh --list              # print the suites it WOULD run, run nothing
#   bash tools/fast-gate.sh --base <ref>        # compare against another base
#   FAST_GATE_JOBS=2 bash tools/fast-gate.sh    # parallel suites (default: one per vCPU — 2 on the 2-vCPU VM;
#                                               # 4 oversubscribes the cores and turns vitest's 5 s default into a
#                                               # lottery. Empty = pass no flag, for a non-vitest runner)
#
# Exit codes: 0 = every selected suite passed (or nothing was affected); 1 = a suite failed, a step failed,
# a mapped suite is missing, or a changed file is unmapped; 124/137/143 = the SUITE_BOUND batch bound killed
# a run that produced no report — NOT a verdict (fleet-check records KILLED; a re-run measures the tree).
# ANY non-zero is "unknown", never "green".
set -uo pipefail

# --- verdict bookkeeping, installed before any work: the outer window can TERM this script at any stage,
# including during argument parsing and the base lookup below, and a run that dies without a
# marker is recorded as *no result at all* (agent-do-wot). rev-48 caught the first attempt
# installing these after STATIC_CMD, which left the static step able to die silently.
# SIGTERM/SIGINT must run the cleanup too: without these traps bash dies straight away on the bound kill and
# the EXIT trap never fires, which is how the orphans happened.
#
# AND IT MUST LEAVE A VERDICT (agent-do-wot, found by rev-45). The outer window (CHECK_FAST_TIMEOUT) TERMs this
# script; the coverage extractor needs `fast-gate: unknown: <reason>` starting at the beginning of a line, or
# the run reads as "no result at all" - which is the very class of bug this bead exists to fix. Printed before
# the cleanup so it survives however long reaping takes, and only while no verdict has been emitted yet, so a
# late TERM cannot contradict a PASS/FAIL that already went out.
VERDICT_EMITTED=0
emit_bound_unknown() {
  [ "$VERDICT_EMITTED" = 1 ] && return 0
  VERDICT_EMITTED=1
  # The leading newline is deliberate: the last suite may have been killed mid-line, and a marker appended to
  # that partial line would not match the extractor's line-anchored pattern (remote/check-coverage.py).
  printf '\nfast-gate: unknown: killed by the outer bound (%s) before a verdict - no suite result\n' "$1"
}
bound_kill() {
  emit_bound_unknown "$1"
  # cleanup() exists only once the scratch dir does. Before that there is nothing to reap, and a missing cleanup
  # must not turn the marker itself into an error - the marker is the part that has to survive.
  if declare -F cleanup >/dev/null 2>&1; then cleanup; fi
  exit 130
}
trap 'bound_kill SIGTERM' TERM
trap 'bound_kill SIGINT' INT

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
MAP="$HERE/suite-map.tsv"
CONF="$HERE/gate.conf"

[ -f "$MAP" ] || { echo "fast-gate: no $MAP — the map IS the gate; refusing to guess" >&2; exit 1; }
# An explicitly exported value wins over the repo's: capture it before sourcing gate.conf. (A plain
# assignment in gate.conf plus this capture, rather than a shell `${VAR:-default}` form there, because a
# value containing a placeholder inside a default form is parsed wrong — see tools/gate.conf.)
_ENV_RUNNER=${FAST_GATE_RUNNER-}
_ENV_STATIC=${STATIC_CMD-}
_ENV_OUTER=${FAST_OUTER_WINDOW-}
_ENV_MARGIN=${FAST_GATE_STATIC_MARGIN-}
_ENV_FLOOR=${FAST_GATE_BOUND_FLOOR-}
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
[ -n "$_ENV_RUNNER" ] && FAST_GATE_RUNNER=$_ENV_RUNNER
[ -n "$_ENV_STATIC" ] && STATIC_CMD=$_ENV_STATIC
[ -n "$_ENV_OUTER" ] && FAST_OUTER_WINDOW=$_ENV_OUTER
[ -n "$_ENV_MARGIN" ] && FAST_GATE_STATIC_MARGIN=$_ENV_MARGIN
[ -n "$_ENV_FLOOR" ] && FAST_GATE_BOUND_FLOOR=$_ENV_FLOOR
FAST_GATE_RUNNER=${FAST_GATE_RUNNER:-npx vitest run}
STATIC_CMD=${STATIC_CMD:-true}
FAST_OUTER_WINDOW=${FAST_OUTER_WINDOW-}
JOBS=${FAST_GATE_JOBS-2}
# Parallelism, passed to the runner and actually used (agent-do-664). Before this, JOBS was declared and
# documented here and never reached the runner, so vitest fell back to its own default — ONE fork on this
# 2-vCPU VM, which made the widest suite row (43 suites) cost 450.8 s.
#
# The default is ONE WORKER PER vCPU, not vitest's 4-ish habit: measured 2026-10-22 on the widest row, 2
# workers took 247.4 s and passed 43/43, while 4 workers oversubscribed the two cores and turned
# vitest's 5 s default timeout into a lottery (tests/loop.test.ts and tests/build-script.test.ts failed
# at 4 workers and pass serially). Raising FAST_GATE_JOBS is a per-run decision for a bigger VM.
# docs/speed.md §4 carries the full table.
#
# `-` rather than `:-` on purpose: an explicitly EMPTY FAST_GATE_JOBS means "pass no flag and let the
# runner decide" (the escape hatch for a non-vitest FAST_GATE_RUNNER), which is a different intent from
# an unset variable. A non-numeric value is a typo, and says so instead of silently running serially.
WORKERS_ARG=""
case "$JOBS" in
  '') ;;
  *[!0-9]*) echo "fast-gate: FAST_GATE_JOBS='$JOBS' is not a worker count; leaving the runner at its own default" >&2 ;;
  *) WORKERS_ARG="--maxWorkers=$JOBS" ;;
esac
# Kill window for the whole batch. MUST stay below the outer window (CHECK_FAST_TIMEOUT in tools/check.conf,
# 960 s since agent-do-94b): the batch bound has to be the one that fires, so a wedged run keeps its log tail — the evidence for
# WHICH suite wedged. If the outer window fires first the tail is lost and the record says only `unknown`.
#
# What a batch-bound kill REPORTS (agent-do-c45, split from cj6/rev-94b): a batch that died before writing its
# report proves nothing about any suite — zero assertions may have run — so it is reported
# `fast-gate: unknown: the <N>s batch bound killed the run before any suite reported` and the script exits with
# the kill code (124/137/143), which fleet-check records as KILLED: NOT a verdict, re-run. The old mapping
# (`failed: <suite>` for every selected suite) was a false red that sent reviewers after test failures that
# never happened and blocked a landing a re-run would pass. When a report DOES exist — vitest finished writing
# it before the kill — the per-suite statuses in it are real evidence and still print.
#
# Re-derived 2026-10-22 (agent-do-664). The old 120 s (+ 15 s SIGKILL grace + ~14 s static inside a 180 s
# outer window) was sized for the 55 s widest-row measurement of 2026-10-12. That measurement is stale: the
# widest row is now 43 suites and, with the worker count actually reaching the runner, it measured 247.4 s
# at the default 2 workers (168 s at 4, 450.8 s at one — which is what the gate was really doing), and
# 327 s for the 4-worker run made straight after another gate on this VM. 400 s covers the contended worst
# case, because the variance here is CPU contention, not suite behaviour. docs/speed.md §4 carries the full
# table and the budget deviation.
# tests/gates.test.ts pins the relationship against tools/check.conf rather than trusting this comment.
# How the EFFECTIVE bound is chosen (agent-do-gmr, superseding agent-do-cj6's env-prefix reserve):
#   1. an explicitly exported SUITE_BOUND wins (tests/gates.test.ts fixtures, manual probes);
#   2. else, when gate.conf declares FAST_OUTER_WINDOW (the mirror of CHECK_FAST_TIMEOUT that
#      tests/gates.test.ts pins), the bound is DERIVED after the static step has been measured:
#        SUITE_BOUND = FAST_OUTER_WINDOW - static_secs - FAST_GATE_STATIC_MARGIN (default 60)
#      clamped at FAST_GATE_BOUND_FLOOR (default 60). A guessed constant reserve was wrong by 1-3x on
#      the real machine: the warm static step measured 58.7 s (no-op) and 220.4 s (partial rebuild — the
#      state every lane is in after a pull) against cj6's 80 s reserve, so the OUTER window fired first
#      and healthy loaded runs recorded `unknown` instead of a verdict. Deriving measures instead of
#      guessing, so the suite phase gets the window that is actually left. The margin covers the batch's
#      own `timeout -k 15` SIGKILL grace plus report/marker/teardown;
#   3. else the 400 s fallback below (agent-do-664's contended-worst-case sizing) applies.
SUITE_BOUND=${SUITE_BOUND-}

LIST=0; BASE="${FAST_GATE_BASE:-}"; EXPLICIT=()
while [ $# -gt 0 ]; do
  case $1 in
    --list)    LIST=1; shift ;;
    --changed) EXPLICIT+=("${2:?--changed needs a path}"); shift 2 ;;
    --base)    BASE="${2:?--base needs a ref}"; shift 2 ;;
    *)         echo "fast-gate: unknown argument '$1'" >&2; exit 2 ;;
  esac
done

# --- the base: origin/main, then main, then HEAD~1. Never silently "everything". ------------------------
if [ "${#EXPLICIT[@]}" -eq 0 ]; then
  if [ -z "$BASE" ]; then
    for b in origin/main main origin/master master; do
      git -C "$ROOT" rev-parse --verify --quiet "$b" >/dev/null 2>&1 && { BASE=$b; break; }
    done
  fi
  [ -n "$BASE" ] || { echo "fast-gate: no base ref (no origin/main, no main) and no --changed given" >&2; exit 1; }
  MB=$(git -C "$ROOT" merge-base "$BASE" HEAD) || { echo "fast-gate: cannot merge-base $BASE..HEAD" >&2; exit 1; }
  # Committed, uncommitted and untracked all count. A selector that MISSES a file you just wrote is the
  # defect this script exists to prevent, so over-inclusion is deliberate.
  CHANGED=()
  while IFS= read -r _line; do
    [ -n "$_line" ] && CHANGED+=("$_line")
  done < <( { git -C "$ROOT" diff --name-only "$MB"..HEAD
              git -C "$ROOT" diff --name-only
              git -C "$ROOT" ls-files --others --exclude-standard; } 2>/dev/null \
            | sed '/^$/d' | sort -u )
else
  CHANGED=("${EXPLICIT[@]}")
fi

is_exempt() { # $1 = path ; true iff a `!` row matches it
  local pat
  while IFS=$'\t' read -r pat _; do
    # NOTE: the pattern side of `[[ ]]` must stay UNQUOTED or it is compared as a literal string. (Measured
    # on the fleet template: `[[ "$f" == "${pat#!}" ]]` matched nothing, so every exemption was silently
    # inert and every doc-only change was reported as an unmapped changed file.)
    case $pat in \!*) [ -n "${pat#!}" ] || continue; [[ $1 == ${pat#!} ]] && return 0 ;; esac
  done < "$MAP"
  return 1
}

suites_for() { # $1 = path -> newline-separated suites (empty = unmapped)
  local pat rest
  # A changed suite maps to itself. R14 names this exact case.
  case $1 in tests/*.test.ts|tests/*.test.tsx|tests/*.test.js) echo "$1"; return ;; esac
  # ACCUMULATE every matching row, do not stop at the first (fleet-w7so). A `return` after the first hit
  # means a row APPENDED for a module that already had one is silently ignored — a lane adds coverage to
  # tools/suite-map.tsv, sees the gate stay green, and believes its new suite ran. Rows are additive; the
  # caller de-duplicates, so naming a suite twice is harmless.
  while IFS=$'\t' read -r pat rest; do
    case $pat in ''|\#*|\!*) continue ;; esac
    if [[ $1 == $pat ]]; then
      printf '%s\n' $rest          # word-split on purpose: one row names several suites
    fi
  done < "$MAP"
  return
}

UNMAPPED=(); EXEMPT_COUNT=0; SELECTED=()
for f in ${CHANGED[@]+"${CHANGED[@]}"}; do
  got=$(suites_for "$f")
  if [ -n "$got" ]; then
    while IFS= read -r s; do [ -n "$s" ] && SELECTED+=("$s"); done <<<"$got"
  elif is_exempt "$f"; then
    EXEMPT_COUNT=$((EXEMPT_COUNT + 1))
  else
    UNMAPPED+=("$f")
  fi
done

# --- fail loudly on anything unmapped, BEFORE running a subset that would look green -------------------
if [ "${#UNMAPPED[@]}" -gt 0 ]; then
  # while IFS= read -r, NOT `for f in $(...)`: an unquoted substitution word-SPLITS a changed path containing a space
  # and pathname-EXPANDS one containing * ? or [, so a single changed file could be reported as several
  # unmapped paths, or as paths that never changed (e.g. `--changed 'src/*.ts'` against a real checkout).
  # Portable across bash 3.2 (macOS) and bash 4+/5+ (Linux).
  # ~/fleet/remote/check-coverage.py harvests these lines into the cached fast record.
  UNMAPPED_UNIQ=()
  while IFS= read -r _line; do
    UNMAPPED_UNIQ+=("$_line")
  done < <(printf '%s\n' "${UNMAPPED[@]}" | sort -u)
  for f in "${UNMAPPED_UNIQ[@]}"; do echo "fast-gate: unmapped: $f"; done
  echo "fast-gate: FAIL - ${#UNMAPPED[@]} changed file(s) map to no suite in tools/suite-map.tsv." >&2
  echo "fast-gate: a changed module that maps to zero suites is exactly the false-green case fleet-1n0z" >&2
  echo "fast-gate: describes. Either the module has a suite that the map does not name (run" >&2
  echo "fast-gate: \`node tools/gen-suite-map.mjs\` — the map is generated from the import graph), or it has" >&2
  echo "fast-gate: none and the fix is a test. An exemption is a claim that no suite can EVER cover it, and" >&2
  echo "fast-gate: for package.json / package-lock.json / vitest.config.ts it is deliberately absent: those" >&2
  echo "fast-gate: reach every suite, so they are gated by the full tier (see docs/speed.md)." >&2
  exit 1
fi

_SELECTED_UNIQ=()
while IFS= read -r _line; do
  [ -n "$_line" ] && _SELECTED_UNIQ+=("$_line")
done < <(printf '%s\n' ${SELECTED[@]+"${SELECTED[@]}"} | sed '/^$/d' | sort -u)
SELECTED=(${_SELECTED_UNIQ[@]+"${_SELECTED_UNIQ[@]}"})

if [ "${#SELECTED[@]}" -eq 0 ]; then
  echo "fast-gate: no suites affected by ${#CHANGED[@]} changed file(s) (${EXEMPT_COUNT} exempt)"
  exit 0
fi

if [ "$LIST" -eq 1 ]; then
  printf '%s\n' "${SELECTED[@]}"
  exit 0
fi

TMP=$(mktemp -d)
CHILD_PIDS=()
CLEANED=0
HAVE_SETSID=0
SETSID_MODE=""
HAVE_PROC=0
HAVE_PROC_TABLE=0
if command -v setsid >/dev/null 2>&1; then
  HAVE_SETSID=1
  SETSID_MODE=setsid
elif command -v perl >/dev/null 2>&1; then
  HAVE_SETSID=1
  SETSID_MODE=perl
elif command -v python3 >/dev/null 2>&1; then
  HAVE_SETSID=1
  SETSID_MODE=python3
fi
run_setsid() {
  case "$SETSID_MODE" in
    setsid)  setsid "$@" ;;
    perl)    perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or exit 127' -- "$@" ;;
    python3) python3 -c 'import os, sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])' "$@" ;;
    *)       return 127 ;;
  esac
}
if [ -r /proc/self/stat ]; then
  HAVE_PROC=1
  HAVE_PROC_TABLE=1
elif [ -x /bin/ps ] && command -v python3 >/dev/null 2>&1; then
  HAVE_PROC_TABLE=1
fi

# The reaper reads /proc and signals with the `kill` BUILTIN. That is deliberate, and it is the second fix in
# this bead: the first version shelled out to `pgrep -P` and `pkill -s`, every failure swallowed by
# `2>/dev/null || true`. Under contention those forks can fail, and the reaper then silently degraded to killing
# nothing exactly when the VM was busy — measured: two cases in tests/gates.test.ts failed in a gate run that
# shared the VM with the merger's full gate, while the same suite passed on an idle VM, and the gate still left
# descendants behind. A reaper whose failure mode is "quietly do nothing" is worse than none, so this one spawns
# no process at all on Linux: it reads /proc with the shell's own builtins (falling back to /bin/ps + python3
# os.getsid on /proc-less platforms like macOS).
SELF_SID=0
if [ "$HAVE_PROC" = 1 ]; then
  IFS= read -r _fg_stat < /proc/self/stat 2>/dev/null || _fg_stat=""
  _fg_rest=${_fg_stat##*) }
  IFS=' ' read -r _fg_state _fg_ppid _fg_pgrp _fg_sid _fg_junk <<<"$_fg_rest"
  SELF_SID=${_fg_sid:-0}
elif [ "$HAVE_PROC_TABLE" = 1 ]; then
  SELF_SID=$(python3 -c 'import os; print(os.getsid(0))' 2>/dev/null || echo 0)
fi
[ -n "$SELF_SID" ] || SELF_SID=0

# Process table snapshot, one "<pid> <ppid> <pgrp> <session>" line per process. The comm field may contain
# spaces and parentheses, so only what follows the LAST ')' is split.
PROC_TABLE=""
build_proc_table() {
  local stat line pid rest out=""
  if [ "$HAVE_PROC" = 1 ]; then
    for stat in /proc/[0-9]*/stat; do
      [ -r "$stat" ] || continue
      # 2>/dev/null BEFORE the input redirection: redirections are applied left to right, so a process that
      # dies between the `-r` check above and this read would otherwise print its own warning to our stderr.
      IFS= read -r line 2>/dev/null <"$stat" || continue
      pid=${line%% *}
      rest=${line##*) }
      set -- $rest
      out="$out$pid $2 $3 $4"$'\n'
    done
    PROC_TABLE=$out
  elif [ "$HAVE_PROC_TABLE" = 1 ]; then
    PROC_TABLE=$(python3 -c '
import os, subprocess
try:
    raw = subprocess.check_output(["/bin/ps", "-eo", "pid=,ppid=,pgid="], text=True)
except Exception:
    raw = ""
for ln in raw.splitlines():
    parts = ln.split()
    if len(parts) != 3:
        continue
    pid = int(parts[0])
    try:
        sid = os.getsid(pid)
    except OSError:
        sid = 0
    print(f"{parts[0]} {parts[1]} {parts[2]} {sid}")
' 2>/dev/null || true)
  fi
}

# Signal every process in session $3 (skipping $4 and the caller) plus the group each belongs to. The session is
# the sweep that matters: it covers a suite that has ALREADY reported and left a descendant behind (measured: a
# passing run left vitest processes holding the heavy slot), which no pid or parent walk can find, because the
# recorded child has been reaped and its orphans reparented. The group signal is what reaches a runner's own
# children, which `timeout` has moved into a new group.
kill_session() { # $1 = signal, $2 = caller pid, $3 = session id, $4 = pid to spare
  # Capture the parameters BEFORE the table is parsed: `set --` below rebinds $1.. and would otherwise make the
  # signal name and the session id read as fields of the row under inspection (that bug cost a local gate run).
  local sig=$1 caller=$2 want_sid=$3 spare=$4
  local line pid ppid pgrp sid
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    set -- $line
    pid=$1 pgrp=$3 sid=$4
    [ "$sid" = "$want_sid" ] || continue
    [ -n "$caller" ] && [ "$pid" = "$caller" ] && continue
    [ -n "$spare" ] && [ "$pid" = "$spare" ] && continue
    [ "$pgrp" = "$sid" ] && kill "-$sig" "-$pgrp" 2>/dev/null
    kill "-$sig" "$pid" 2>/dev/null
  done <<<"$PROC_TABLE"
}

# Fallback for a suite that never got its own session (no setsid here): walk the recorded child's tree, children
# first, from the same snapshot. Without /proc only the child itself can be signalled, which is said out loud by
# the caller rather than left to be assumed.
kill_tree() { # $1 = signal, $2 = pid
  local sig=$1 root=$2 kids="" line pid ppid ppid_row
  if [ "$HAVE_PROC_TABLE" != 1 ]; then
    kill "-$sig" "$root" 2>/dev/null || true
    return 0
  fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    set -- $line
    pid=$1 ppid_row=$2
    [ "$ppid_row" = "$root" ] && kids="$kids $pid"
  done <<<"$PROC_TABLE"
  for pid in $kids; do
    kill_tree "$sig" "$pid"
  done
  kill "-$sig" "$root" 2>/dev/null || true
}

# Signal everything the suites left behind, in one /proc snapshot per pass.
reap() { # $1 = signal name
  local pid sid
  [ "$HAVE_PROC_TABLE" = 1 ] && build_proc_table
  for pid in ${CHILD_PIDS[@]+"${CHILD_PIDS[@]}"}; do
    [ -n "$pid" ] || continue
    kill_tree "$1" "$pid"
  done
  [ "$HAVE_PROC_TABLE" = 1 ] || return 0
  local f
  for f in "$TMP"/*.sid; do
    [ -f "$f" ] || continue
    IFS= read -r sid 2>/dev/null <"$f" || continue
    case "$sid" in
      '' | *[!0-9]*) continue ;;
    esac
    # Never signal our own session: that would take the caller down with the gate.
    [ "$sid" -gt 1 ] 2>/dev/null || continue
    [ "$SELF_SID" != "$sid" ] || continue
    kill_session "$1" "" "$sid" ""
  done
}

# Are any processes still alive in the sessions we started? Used by the teardown wait below.
session_members_exist() {
  local line pid sid f
  [ "$HAVE_PROC_TABLE" = 1 ] || return 1
  build_proc_table
  for f in "$TMP"/*.sid; do
    [ -f "$f" ] || continue
    IFS= read -r sid 2>/dev/null <"$f" || continue
    case "$sid" in
      '' | *[!0-9]*) continue ;;
    esac
    [ "$sid" -gt 1 ] 2>/dev/null || continue
    [ "$SELF_SID" != "$sid" ] || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      set -- $line
      pid=$1
      [ "$4" = "$sid" ] && [ "$pid" != "$$" ] && return 0
    done <<<"$PROC_TABLE"
  done
  return 1
}

# Reap the suite processes BEFORE removing the scratch directory (agent-do-qmx). The old EXIT-only trap did
# neither part: when the outer window (CHECK_FAST_TIMEOUT in tools/check.conf) killed this script, the
# in-flight runners and their descendants kept holding the heavy slot until fleet-heavy killed ~15 leftover
# processes, and `rm -rf "$TMP"` landed while the subshells were still writing their `.rc` files, so the run
# ended with one `No such file or directory` shell error per suite instead of a verdict.
cleanup() {
  [ "$CLEANED" = 1 ] && return 0
  CLEANED=1
  trap - EXIT INT TERM
  # Unconditional, and not gated on a recorded child still being alive: a successful suite can leave a worker
  # behind after its own subshell has been reaped, and that case has to be swept too.
  reap TERM
  sleep 0.3
  reap KILL
  wait 2>/dev/null || true
  # Let the kernel finish tearing the killed processes down before this script returns. fleet-heavy checks the
  # slot holders the instant the job ends, and a descendant that is still mid-exit shows up there as a leak:
  # measured, one pid on a run whose own scan found nothing even 1 s later (agent-do-qmx, P2 finding from the
  # pre-landing review). Bounded: at most ~1 s, and if `sleep` cannot spawn the loop simply stops waiting
  # rather than hanging, which is the old behaviour and not a new failure mode.
  if [ "$HAVE_PROC_TABLE" = 1 ]; then
    local waited=0
    while [ "$waited" -lt 10 ] && session_members_exist; do
      sleep 0.1
      waited=$((waited + 1))
    done
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

# --- the STATIC step: the same command the full gate runs (R2/R8), once ---------------------------------
# It exists in the fast tier because this is a TypeScript repo and the suite runner TRANSPILES without
# type-checking: without this step a changed file with a type error is green on the fast gate and red on
# the merger's build, i.e. the fast gate would be certifying something it never looked at.
printf '\n[gate] static: %s\n' "$STATIC_CMD"
static_start=$(date +%s)
# Run it in its own session with that session recorded, exactly as the suites below are run. The traps above are
# installed before this point (rev-48, review round 3: they used to be installed after STATIC_CMD, so a bound kill
# during this step emitted no marker at all), and recording the session is what lets that same trap reap a killed
# `npm run build`/tsc instead of leaving it holding the heavy slot. Baseline command substitution is not used:
# every `$( )` would be a new child of a shell mid-teardown.
STATIC_RC=0
if [ "$HAVE_SETSID" = 1 ]; then
  run_setsid bash -c '
    cd "$1" || exit 1
    echo $$ >"$3"
    eval "$2"
  ' fast-gate-static "$ROOT" "$STATIC_CMD" "$TMP/static.sid" &
  static_pid=$!
  CHILD_PIDS+=("$static_pid")
  wait "$static_pid" || STATIC_RC=$?
else
  ( cd "$ROOT" && eval "$STATIC_CMD" ) || STATIC_RC=$?
fi
if [ "$STATIC_RC" -ne 0 ]; then
  echo 'fast-gate: unknown: STATIC_CMD failed, so no suite was reached (this is NOT a test result)'
  exit 1
fi

# agent-do-gmr: with no explicit SUITE_BOUND, derive the batch bound from the outer window that is ACTUALLY
# left now that the static step has been measured (see the SUITE_BOUND comment for the sizing history).
if [ -z "$SUITE_BOUND" ] && [ -n "$FAST_OUTER_WINDOW" ]; then
  static_secs=$(( $(date +%s) - static_start ))
  _margin=${FAST_GATE_STATIC_MARGIN:-60}
  _floor=${FAST_GATE_BOUND_FLOOR:-60}
  SUITE_BOUND=$(( FAST_OUTER_WINDOW - static_secs - _margin ))
  [ "$SUITE_BOUND" -lt "$_floor" ] && SUITE_BOUND=$_floor
  printf 'fast-gate: note: batch bound %ss = %ss outer - %ss static - %ss margin (agent-do-gmr)\n' \
    "$SUITE_BOUND" "$FAST_OUTER_WINDOW" "$static_secs" "$_margin"
fi
SUITE_BOUND=${SUITE_BOUND:-400}

# --- run the suites: ONE invocation, its per-file report mapped back onto the suites we asked for ---------

MISSING=()
for s in "${SELECTED[@]}"; do [ -f "$ROOT/$s" ] || MISSING+=("$s"); done
if [ "${#MISSING[@]}" -gt 0 ]; then
  printf 'fast-gate: missing: %s\n' "${MISSING[@]}"
  echo "fast-gate: FAIL - ${#MISSING[@]} suite(s) named in tools/suite-map.tsv do not exist; the map is" >&2
  echo "fast-gate: stale (a renamed or deleted suite reads as green forever otherwise). Fix the map." >&2
  exit 1
fi

printf 'fast-gate: running: %s\n' "${SELECTED[@]}"

# The report the runner writes, the log it writes alongside it, and the file its exit code lands in. The log
# matters as much as the report: it is the tail printed on failure, and --reporter=default is what keeps it
# human-readable rather than a wall of JSON.
REPORT="$TMP/results.json"
RUN_LOG_FILE="$TMP/batch.log"
BATCH_RC_FILE="$TMP/batch.rc"

if [ "$HAVE_SETSID" = 1 ]; then
  # Own session for the batch (see reap): `setsid` execs in place, so `$!` and the pid the inner shell records
  # are the session id. RUNNER goes through the environment because it may carry arguments (`npx vitest run`),
  # which must keep splitting. Suites are passed last so the fixed paths above can be named positionally.
  # WORKERS_ARG travels the same way for the same reason.
  RUNNER=$FAST_GATE_RUNNER WORKERS_ARG=$WORKERS_ARG run_setsid bash -c '
    cd "$1" || exit 1
    echo $$ >"$2"
    # shellcheck disable=SC2086
    timeout -k 15 "$3" $RUNNER $WORKERS_ARG "${@:7}" --reporter=json --outputFile="$5" --reporter=default >"$4" 2>&1
    echo $? >"$6"
  ' fast-gate-batch "$ROOT" "$TMP/batch.sid" "$SUITE_BOUND" "$RUN_LOG_FILE" "$REPORT" "$BATCH_RC_FILE" "${SELECTED[@]}" &
else
  # No setsid: the tree walk in reap() is all that protects this run, so say so rather than pretend.
  echo "fast-gate: note: no setsid on this platform; the runner is killed by tree, which can miss a" >&2
  echo "fast-gate: note: reparented orphan after the batch has reported." >&2
  # shellcheck disable=SC2086
  ( cd "$ROOT" && timeout -k 15 "$SUITE_BOUND" $FAST_GATE_RUNNER $WORKERS_ARG "${SELECTED[@]}" \
      --reporter=json --outputFile="$REPORT" --reporter=default >"$RUN_LOG_FILE" 2>&1; echo $? >"$BATCH_RC_FILE" ) &
fi
CHILD_PIDS+=("$!")
wait

BATCH_RC=$(cat "$BATCH_RC_FILE" 2>/dev/null)
[ -n "$BATCH_RC" ] || BATCH_RC=124   # no exit code recorded at all: killed, or never started. Never a pass.

# Map the per-file report back onto the suites we asked for, printing "<status> <suite>" per suite. node is used
# rather than jq because this is a node repo and jq is not guaranteed to exist; if this produces nothing - no
# node, no report, a report that will not parse - then NOTHING is mapped. A batch-bound kill with nothing
# mapped is reported `unknown` below (it proves nothing, so it is not a verdict — agent-do-c45); every other
# empty-mapping cause reports every selected suite failed. That direction is the whole point (fleet-1n0z): a
# suite that did not demonstrably run must never be reported as passed, whatever went wrong.
GATE_ROOT="$ROOT" node -e '
  const fs = require("fs");
  const [reportPath, ...suites] = process.argv.slice(1);
  const root = process.env.GATE_ROOT || "";
  const byName = new Map();
  let report = null;
  try {
    report = JSON.parse(fs.readFileSync(reportPath, "utf8"));
    for (const t of report.testResults ?? []) byName.set(String(t.name ?? "").replace(/\\/g, "/"), t.status);
  } catch {
    report = null; // Deliberately empty: an unreadable report maps nothing, so nothing below can pass.
  }
  // Per-suite lines exist ONLY when a report was parsed to evidence them (agent-do-c45): a run that died
  // before writing one — a batch-bound kill — proves nothing about any suite, so it must not be able to
  // print `failed <suite>` per suite, which reads as a verdict. The shell below speaks for that case, and it
  // alone knows whether the cause was the kill (unknown, not a verdict) or something else (failed).
  if (report !== null) {
    for (const s of suites) {
      // vitest reports absolute paths; match exactly first, then by suffix, because the runner root may be a
      // resolved symlink of ours and a path that merely ENDS in the suite name is still that suite in this repo.
      const status =
        byName.get(root + "/" + s) ?? byName.get(s) ??
        [...byName.entries()].find(([n]) => n.endsWith("/" + s))?.[1] ?? "";
      console.log((status === "passed" ? "passed" : "failed") + " " + s);
    }
  }
  // The per-suite lines above are the file-level verdict; this exit code carries the RUN-level one. vitest sets
  // success:false for a failure that belongs to no single file - a global setup or teardown, an unhandled error -
  // and in that case every file it lists can still read passed. A report that is absent or unreadable is the same
  // kind of doubt, so it exits non-zero too. Only an explicit false counts: a report with no success field, and a
  // zero exit code, leaves the decision to the per-suite statuses.
  if (report === null || report.success === false) process.exitCode = 1;
' "$REPORT" "${SELECTED[@]}" >"$TMP/mapped" 2>/dev/null
PARSE_RC=$?

rc=0
GLOBAL_FAIL=""
# agent-do-c45: a batch-bound kill that left NO report proves nothing about any suite — no assertion is known
# to have run — so it is neither a FAIL nor a pass: reported unknown, exited with the kill code, and
# fleet-check records KILLED (not a verdict; a re-run measures the tree). Every other cause keeps the
# fail-loud mapping. A kill that left a real report is NOT this arm: per-suite statuses are evidence.
KILLED_BATCH=0
case "$BATCH_RC" in 124|137|143) KILLED_BATCH=1 ;; esac
KILL_UNKNOWN=0
if [ "$KILLED_BATCH" = 1 ] && [ ! -s "$TMP/mapped" ]; then KILL_UNKNOWN=1; fi

# Two run-level channels, combined with the file-level statuses below (agent-do-kbi: reading the report alone
# turned a failing global setup into `fast-gate: PASS`, which is the false green this gate exists to prevent).
if [ "$KILL_UNKNOWN" = 1 ]; then
  rc=$BATCH_RC
else
  if [ "$BATCH_RC" -ne 0 ]; then
    rc=1
    GLOBAL_FAIL="the runner exited $BATCH_RC"
  fi
  if [ "$PARSE_RC" -ne 0 ]; then
    rc=1
    GLOBAL_FAIL="${GLOBAL_FAIL:+$GLOBAL_FAIL; }the run report was missing, unreadable, or reported success:false"
  fi
fi
if [ "$KILL_UNKNOWN" = 1 ]; then
  # Line-anchored marker: ~/fleet/remote/check-coverage.py reads this as coverage UNKNOWN, so the record says
  # "nothing demonstrated" instead of listing never-run suites as executed-and-failed.
  printf 'fast-gate: unknown: the %ss batch bound killed the run before any suite reported\n' "$SUITE_BOUND"
elif [ -s "$TMP/mapped" ]; then
  while IFS= read -r line; do
    status=${line%% *}; suite=${line#* }
    [ -n "$suite" ] || continue
    if [ "$status" = passed ]; then
      echo "fast-gate: passed: $suite"
    else
      echo "fast-gate: failed: $suite"
      rc=1
    fi
  done <"$TMP/mapped"
else
  # No mapping was produced at all, and the batch was NOT the kill (that arm is above): the reader itself is
  # broken - no node, or a node that cannot run. Nothing is proven, so every selected suite is reported failed
  # and the gate fails loudly rather than guessing green (fleet-1n0z).
  printf 'fast-gate: failed: %s\n' "${SELECTED[@]}"
  rc=1
fi

if [ "$rc" -ne 0 ]; then
  if [ -n "$GLOBAL_FAIL" ]; then
    echo "fast-gate: the run is not trustworthy: $GLOBAL_FAIL. A run-level failure leaves every file's result in" >&2
    echo "fast-gate: doubt even where the report reads passed, so this is a FAIL (agent-do-kbi)." >&2
  fi
  echo "fast-gate: runner exit $BATCH_RC (0 = a suite reported failed; 124/137/143 = the ${SUITE_BOUND}s batch bound killed it)" >&2
  sed 's/^/    /' "$RUN_LOG_FILE" 2>/dev/null | tail -40
  if [ "$KILL_UNKNOWN" = 1 ]; then
    echo "fast-gate: UNKNOWN - NOT a verdict (the run log above is the evidence; a re-run measures the tree)" >&2
  else
    echo "fast-gate: FAIL (see the run log above)" >&2
  fi
else
  echo "fast-gate: PASS (${#SELECTED[@]} suite(s), ${#CHANGED[@]} changed file(s))"
fi
# A verdict is out: a TERM arriving now must not add a second, contradictory one (agent-do-wot).
VERDICT_EMITTED=1
exit $rc
