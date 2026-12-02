#!/usr/bin/env bash
# grpc#1424 personal experiment entry point: observing goroutine leaks on the real DialContext path
#
# Relationship to xu-run-1229.sh:
#   this script first uses xu-run-1229.sh to download / verify / patch tests in the dedicated source directories
#   (1 round, as the baseline), then copies probe/xu_dialcontext_leak_test.go verbatim into both source trees
#   and runs the matrix process by process with go test.
#   It changes no product code and does not overwrite the evidence already archived under logs/xu/1229.
#
# Experiment matrix (main experiment 12 separate processes + control 12 + deadline 6):
#   cancel    N=1,10  3 rounds each  both sides  -- main experiment
#   noblock   N=1,10  3 rounds each  both sides  -- control: rules out residue caused by the probe itself / cleanup logic
#   deadline  N=1     3 rounds each  both sides  -- supplement: the real path where an outer deadline expires
#
# Usage:
#   ./xu-observe-leak.sh               run the full matrix
#   XU_OBS_FORCE=1 ./xu-observe-leak.sh   overwrite the existing output directory and rerun
#   XU_OBS_JUDGE_ONLY=1 ./xu-observe-leak.sh  do not rerun, only recompute the summary and verdict for existing archives
#                                          (use XU_OBS_ROUNDS when the archived round count is not the default 3)
#
# Overridable variables:
#   XU1424_BUGGY / XU1424_FIXED  dedicated source directories, default $HOME/grpc1424-leak/{buggy,fixed}
#   XU_OBS_LOG                   log root, default <case>/logs/xu/leak-observation
#   XU_OBS_RES                   results root, default <case>/results/xu/leak-observation
#   XU_WINDOW_MS                 observation window after each call returns, default 200
#   GO1424                       go executable
#
# Exit codes: 0 observation holds (archive matches the matrix, buggy residue = N, fixed and the non-blocking
#               control are both 0, every call returned)
#            2 buggy did not reach N (not observed)  3 fixed or the non-blocking control still shows residue
#              (the control is broken)
#            4 source/build/environment problem, some call did not return, or the archive does not match the
#              matrix (missing entry / duplicate / empty directory)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASE="$(dirname "$HERE")"
BUGGY="${XU1424_BUGGY:-$HOME/grpc1424-leak/buggy}"
FIXED="${XU1424_FIXED:-$HOME/grpc1424-leak/fixed}"
GOBIN="${GO1424:-/usr/local/go-versions/go1.22.9/bin/go}"
OUT="${XU_OBS_LOG:-$CASE/logs/xu/leak-observation}"
RES="${XU_OBS_RES:-$CASE/results/xu/leak-observation}"
PROBE="$CASE/probe/xu_dialcontext_leak_test.go"
WINDOW_MS="${XU_WINDOW_MS:-200}"
ROUNDS="${XU_OBS_ROUNDS:-3}"
JUDGE_ONLY="${XU_OBS_JUDGE_ONLY:-0}"

# The single definition of the experiment matrix: both the run and the archive-completeness check read it here,
# so changing the matrix means changing these three lines only.
#   cancel / noblock each have two N levels, deadline is fixed at N=1; both sides (buggy/fixed) are run.
MODES_DUAL="cancel noblock"
MODES_SINGLE="deadline"
NS="1 10"

BUG_SHA=39c8c3866d926d95e11c03508bf83d00f2963f91
FIX_SHA=4e56696c6c5a8cd7b711a1eb8936463559361da5
H_BUG=c4bd8a8bce34ef57a7895048e7eb31b574c8323f088a60d6bc8ca695c132f301
H_FIX=4a1f8173e9c4b25992ccb9dff1a89460c8f1f0823a590110f613e306fa98a3d1

export GO111MODULE=on
export GOFLAGS=-mod=mod
export GOSUMDB=off
export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
export GOPATH="${GOPATH:-$HOME/go}"
export GOMODCACHE="${GOMODCACHE:-$HOME/go/pkg/mod}"

PROBE_SHA=""
BUG_FAILS=0
FIX_RESIDUAL=0
BAD=0

log() { echo "$*"; }

# ---------------------------------------------------------------- preparation

check_probe() {
  [ -f "$PROBE" ] || { log "probe not found: $PROBE"; return 1; }
  PROBE_SHA=$(sha256sum "$PROBE" | cut -d' ' -f1)
  log "  probe sha256=$PROBE_SHA"
}

prepare_sources() {
  log "== 1/4 preparing sources with xu-run-1229.sh (1 baseline round)"
  XU1424_BUGGY="$BUGGY" XU1424_FIXED="$FIXED" XU1424_LOGDIR="$OUT/prep-baseline" \
    bash "$HERE/xu-run-1229.sh" 1 60 > /dev/null 2>&1
  local rc=$?
  if [ "$rc" -eq 4 ]; then
    log "  [env] source preparation failed (rc=4), see $OUT/prep-baseline/summary.txt"
    return 4
  fi
  [ "$rc" -ne 0 ] && log "  [warn] baseline rc=$rc (not an environment problem, continuing)"
  local a b
  a=$(sha256sum "$BUGGY/clientconn.go" | cut -d' ' -f1)
  b=$(sha256sum "$FIXED/clientconn.go" | cut -d' ' -f1)
  [ "$a" = "$H_BUG" ] || { log "  buggy/clientconn.go does not match $BUG_SHA: $a"; return 4; }
  [ "$b" = "$H_FIX" ] || { log "  fixed/clientconn.go does not match $FIX_SHA: $b"; return 4; }
  log "  source verification passed: buggy=$(cat "$BUGGY/.src_sha")  fixed=$(cat "$FIXED/.src_sha")"
}

install_probe() {
  log "== 2/4 copying the probe into both source trees"
  local d
  for d in "$BUGGY" "$FIXED"; do
    cp "$PROBE" "$d/xu_dialcontext_leak_test.go" || return 1
    [ "$(sha256sum "$d/xu_dialcontext_leak_test.go" | cut -d' ' -f1)" = "$PROBE_SHA" ] \
      || { log "  probe copy hash mismatch in $d"; return 1; }
  done
  log "  both sides carry an identical probe"
}

write_env() {
  {
    echo "case=grpc1424-leak-observation"
    echo "date=$(date -Is)"
    echo "probe=$PROBE"
    echo "probe_sha256=$PROBE_SHA"
    echo "buggy_dir=$BUGGY"
    echo "fixed_dir=$FIXED"
    echo "buggy_sha=$(cat "$BUGGY/.src_sha")"
    echo "fixed_sha=$(cat "$FIXED/.src_sha")"
    echo "window_ms=$WINDOW_MS"
    echo "rounds=$ROUNDS"
    echo "goroot=$(dirname "$(dirname "$GOBIN")")"
    "$GOBIN" version
    echo "uname=$(uname -sr) $(uname -m)"
    sha256sum "$BUGGY/clientconn.go" "$BUGGY/xu_dialcontext_leak_test.go" \
              "$FIXED/clientconn.go" "$FIXED/xu_dialcontext_leak_test.go" \
              "$BUGGY/go.mod" "$BUGGY/go.sum" "$FIXED/go.mod" "$FIXED/go.sum"
  } > "$OUT/env.txt"
}

# ---------------------------------------------------------------- single process

run_one() {  # side mode n round
  local side="$1" mode="$2" n="$3" round="$4"
  local dir="$OUT/$side/$mode/N$n/round$round"
  local rc verdict

  mkdir -p "$dir"
  (
    cd "$( [ "$side" = buggy ] && echo "$BUGGY" || echo "$FIXED" )" || exit 1
    XU_SIDE="$side" XU_MODE="$mode" XU_N="$n" XU_ROUND="$round" \
    XU_OUT="$dir" XU_WINDOW_MS="$WINDOW_MS" \
      timeout $(( n * 3 + 120 )) "$GOBIN" test . -run '^TestXuDialContextLeak$' \
        -count=1 -vet=off -timeout $(( n * 3 + 90 ))s -v > "$dir/stdout.log" 2>&1
  )
  rc=$?

  if grep -q '\[build failed\]' "$dir/stdout.log" 2>/dev/null; then
    verdict=BUILD_ERROR
  elif [ ! -f "$dir/metrics.json" ]; then
    verdict=NO_METRICS
  elif [ "$rc" -ne 0 ]; then
    verdict="TEST_FAIL(rc=$rc)"
  else
    verdict=OK
  fi

  cat > "$dir/env.json" <<EOF
{"version":"$side","source_sha":"$( [ "$side" = buggy ] && cat "$BUGGY/.src_sha" || cat "$FIXED/.src_sha" )","probe_sha256":"$PROBE_SHA","exit_code":$rc,"verdict":"$verdict","raw_log":"$dir/stdout.log"}
EOF

  printf '  %-6s %-8s N=%-2s r=%s  %s\n' "$side" "$mode" "$n" "$round" "$verdict"
  [ "$verdict" = OK ] || BAD=$((BAD+1))
  return 0
}

# ---------------------------------------------------------------- summary

build_summary() {
  log "== 4/4 generating summary.csv"
  mkdir -p "$RES"
  python3 - "$OUT" "$RES/summary.csv" "$ROUNDS" "$NS" "$MODES_DUAL" "$MODES_SINGLE" <<'PY'
import csv, glob, json, os, sys

root, out_csv = sys.argv[1], sys.argv[2]
rounds = int(sys.argv[3])
ns = [int(x) for x in sys.argv[4].split()]
dual = sys.argv[5].split()
single = sys.argv[6].split()
rows = []
for mp in sorted(glob.glob(os.path.join(root, '*', '*', 'N*', 'round*', 'metrics.json'))):
    d = os.path.dirname(mp)
    m = json.load(open(mp, encoding='utf-8'))
    ep = os.path.join(d, 'env.json')
    e = json.load(open(ep, encoding='utf-8')) if os.path.exists(ep) else {}
    per = [c.get('target_stacks_after') for c in m.get('per_call', [])]
    rows.append({
        'version': m.get('version') or e.get('version', ''),
        'source_sha': e.get('source_sha', ''),
        'probe_sha256': e.get('probe_sha256', ''),
        'n': m.get('n'),
        'round': m.get('round'),
        'context_mode': m.get('context_mode', ''),
        'returned_calls': m.get('returned_calls'),
        'context_errors': m.get('context_errors'),
        'target_stacks_before': m.get('target_stacks_before'),
        'target_stacks_after': m.get('target_stacks_after'),
        'observation_window_ms': m.get('observation_window_ms'),
        'exit_code': e.get('exit_code', ''),
        'raw_log': os.path.relpath(e.get('raw_log', d), os.path.dirname(root)),
        'lbwatcher_stacks_after': m.get('lbwatcher_stacks_after'),
        'goroutines_before': m.get('goroutines_before'),
        'goroutines_after': m.get('goroutines_after'),
        'per_call_target_after': '/'.join(str(x) for x in per),
        'verdict': e.get('verdict', ''),
    })

cols = ['version', 'source_sha', 'probe_sha256', 'n', 'round', 'context_mode',
        'returned_calls', 'context_errors', 'target_stacks_before', 'target_stacks_after',
        'observation_window_ms', 'exit_code', 'raw_log',
        'lbwatcher_stacks_after', 'goroutines_before', 'goroutines_after',
        'per_call_target_after', 'verdict']
with open(out_csv, 'w', newline='', encoding='utf-8') as f:
    w = csv.DictWriter(f, fieldnames=cols)
    w.writeheader()
    for r in sorted(rows, key=lambda x: (x['context_mode'], x['version'], x['n'], x['round'])):
        w.writerow(r)
print(f"  {len(rows)} rows -> {out_csv}")

# Verdict: cancel/deadline expect buggy=n, fixed=0; noblock expects 0 on both sides;
# every one of the N calls in each process must return (if one does not, "residue = N" may just mean it is stuck,
# which cannot be counted as an observation holding).
bad_fix = [r for r in rows if r['context_mode'] != 'noblock' and r['version'] == 'fixed' and r['target_stacks_after']]
weak = [r for r in rows if r['context_mode'] != 'noblock' and r['version'] == 'buggy' and r['target_stacks_after'] != r['n']]
ctrl = [r for r in rows if r['context_mode'] == 'noblock' and r['target_stacks_after']]
not_ret = [r for r in rows if str(r['returned_calls']) != str(r['n'])]

# Archive completeness: derive the expected (side, mode, N, round) combinations from the matrix definition
# and compare them one by one with the records actually present.
# With empty directories, missing rounds or duplicate records all the counts above are 0, which would be
# misjudged as holding, so this must be checked separately.
expected = set()
for mode in dual:
    for n in ns:
        for r in range(1, rounds + 1):
            for side in ('buggy', 'fixed'):
                expected.add((side, mode, n, r))
for mode in single:
    for r in range(1, rounds + 1):
        for side in ('buggy', 'fixed'):
            expected.add((side, mode, 1, r))
actual = [(r['version'], r['context_mode'], r['n'], r['round']) for r in rows]
seen = set(actual)
missing = sorted(expected - seen)
extra = sorted(seen - expected)
dup = len(actual) - len(seen)

print(f"  archive: expected {len(expected)} entries, found {len(actual)} ({len(seen)} unique), "
      f"missing {len(missing)}, extra {len(extra)}, duplicate {dup}")
for k in missing[:5]:
    print(f"    missing: {k[0]} {k[1]} N={k[2]} round{k[3]}")
for k in extra[:5]:
    print(f"    extra: {k[0]} {k[1]} N={k[2]} round{k[3]}")
print(f"  checks: fixed residual {len(bad_fix)} rows, buggy below N {len(weak)} rows, "
      f"noblock residual {len(ctrl)} rows, calls not all returned {len(not_ret)} rows")
with open(os.path.join(os.path.dirname(out_csv), 'verdict.txt'), 'w') as f:
    f.write(f"bad_fix={len(bad_fix)}\nweak={len(weak)}\nctrl={len(ctrl)}\n"
            f"not_returned={len(not_ret)}\nrows={len(actual)}\n"
            f"expected={len(expected)}\nmissing={len(missing)}\n"
            f"extra={len(extra)}\ndup={dup}\n")
sys.exit(0)
PY
}

print_table() {
  python3 - "$RES/summary.csv" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1], encoding='utf-8')))
w = max(len(r['verdict']) for r in rows) if rows else 8
print(f"  {'version':8s} {'mode':9s} {'N':>2s} {'round':>5s} {'returned':>8s} {'target':>6s} {'g':>7s}  verdict")
for r in rows:
    print(f"  {r['version']:8s} {r['context_mode']:9s} {r['n']:>2s} {r['round']:>5s} "
          f"{r['returned_calls']:>8s} {r['target_stacks_after']:>6s} "
          f"{r['goroutines_before']+'->'+r['goroutines_after']:>7s}  {r['verdict']}")
PY
}

# ---------------------------------------------------------------- acceptance

# All four conditions must hold for the observation to count: the archive aligns entry by entry with the matrix
# definition (nothing missing, extra or duplicated), the buggy version reaches N, the fixed version is 0, the
# non-blocking control is 0, and all N calls in every process return
# (without returns the residue count is untrustworthy, and with empty directories every count is 0, so
# completeness has to be checked separately).
finish() {
  local vf="$RES/verdict.txt"
  if [ -f "$vf" ]; then
    # shellcheck disable=SC1090
    . "$vf"
    FIX_RESIDUAL="${bad_fix:-0}"
    BUG_FAILS="${weak:-0}"
    CTRL_RESIDUAL="${ctrl:-0}"
    NOT_RETURNED="${not_returned:-0}"
    ARCHIVE_BAD=$(( ${missing:-1} + ${extra:-0} + ${dup:-0} ))
    [ "${expected:-0}" -gt 0 ] || ARCHIVE_BAD=$((ARCHIVE_BAD + 1))
    [ "${rows:-0}" -eq "${expected:-0}" ] || ARCHIVE_BAD=$((ARCHIVE_BAD + 1))
  else
    # without verdict.txt there is no archive at all, and no count may be considered as holding
    FIX_RESIDUAL=0; BUG_FAILS=0; CTRL_RESIDUAL=0; NOT_RETURNED=0
    ARCHIVE_BAD=1
  fi
  echo "  ---"
  print_table

  local rc result
  if [ "$BAD" -gt 0 ]; then
    result="ENV_ERROR"; rc=4
  elif [ "$ARCHIVE_BAD" -gt 0 ]; then
    # with incomplete records (empty directories, missing rounds, duplicates) the other verdicts are meaningless
    # and holding must not be reported
    result="ARCHIVE_INCOMPLETE"; rc=4
  elif [ "$NOT_RETURNED" -gt 0 ]; then
    # some call never returned: the residue count is untrustworthy, this cannot count as holding
    result="INCOMPLETE"; rc=4
  elif [ "$FIX_RESIDUAL" -gt 0 ]; then
    result="FIXED_RESIDUAL"; rc=3
  elif [ "$CTRL_RESIDUAL" -gt 0 ]; then
    result="CONTROL_RESIDUAL"; rc=3
  elif [ "$BUG_FAILS" -gt 0 ]; then
    result="NOT_OBSERVED"; rc=2
  else
    result="OBSERVED"; rc=0
  fi
  echo "############ RESULT: $result"
  echo "############ DONE grpc1424-leak-observation"
  return "$rc"
}

# ---------------------------------------------------------------- main flow

main() {
  echo "############ grpc1424 real DialContext goroutine-leak observation  window=${WINDOW_MS}ms  rounds=$ROUNDS"

  if [ "$JUDGE_ONLY" = "1" ]; then
    log "== judge only: no rerun, recomputing the summary from the archive in $OUT"
    build_summary || return 4
    finish
    return $?
  fi

  [ -x "$GOBIN" ] || { log "go not found: $GOBIN (set it with GO1424)"; return 4; }
  mkdir -p "$OUT" "$RES" || return 4

  check_probe || return 4
  prepare_sources || return $?
  install_probe || return 4
  write_env

  log "== 3/4 running the matrix"
  local mode n r
  for mode in $MODES_DUAL; do
    for n in $NS; do
      for r in $(seq 1 "$ROUNDS"); do
        run_one buggy "$mode" "$n" "$r"
        run_one fixed "$mode" "$n" "$r"
      done
    done
  done
  for mode in $MODES_SINGLE; do
    for r in $(seq 1 "$ROUNDS"); do
      run_one buggy "$mode" 1 "$r"
      run_one fixed "$mode" 1 "$r"
    done
  done

  build_summary || return 4
  finish
}

# Create the directories first and check them for content: tee creates summary.txt before main even starts,
# so whether an archive already exists must be decided before the pipe is opened.
mkdir -p "$OUT" "$RES" || { echo "cannot create output directory: $OUT"; exit 4; }

# judge-only mode: recompute from the existing archive, neither rerun nor overwrite the archived summary.txt
if [ "$JUDGE_ONLY" = "1" ]; then
  main
  exit $?
fi

if [ -n "$(ls -A "$OUT" 2>/dev/null)$(ls -A "$RES" 2>/dev/null)" ] && [ "${XU_OBS_FORCE:-0}" != "1" ]; then
  echo "output directory already has content: $OUT"
  echo "to really rerun, add XU_OBS_FORCE=1 (only this experiment's subdirectories are cleared, logs/xu/1229 is untouched)"
  exit 4
fi
if [ "${XU_OBS_FORCE:-0}" = "1" ]; then
  rm -rf "${OUT:?}"/* "${RES:?}"/*
  echo "cleared this experiment's directories (XU_OBS_FORCE=1)"
fi

main 2>&1 | tee "$OUT/summary.txt"
rcs=("${PIPESTATUS[@]}")
rc=${rcs[0]}
tee_rc=${rcs[1]:-0}
if [ "$tee_rc" -ne 0 ]; then
  echo "failed to write $OUT/summary.txt, this record is incomplete (main exit code $rc)" >&2
  exit 4
fi
exit "$rc"
