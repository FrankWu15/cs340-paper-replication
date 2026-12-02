#!/usr/bin/env bash
# Observe residual goroutines through real DialContext calls, grpc#1424.
# Prepare independent source trees with xu-run-1229.sh (one baseline round),
# copy the identical public-API probe to both sides, then run independent processes.
# Product code and the archived logs/xu/1229 evidence remain unchanged.
# Matrix: cancel N=1,10; nonblocking N=1,10; deadline N=1; both sides, 3 rounds.
# Usage: bash xu-observe-leak.sh
# XU_OBS_FORCE=1: explicitly replace this experiment's output directories.
# XU_OBS_JUDGE_ONLY=1: validate an existing archive without rerunning processes.
# XU_OBS_ROUNDS: expected rounds, default 3 (also applies to judge-only mode).
# XU1424_BUGGY/FIXED: source trees, default $HOME/grpc1424-leak/{buggy,fixed}.
# XU_OBS_LOG: raw archive, default <case>/logs/xu/leak-observation.
# XU_OBS_RES: summary output, default <case>/results/xu/leak-observation.
# XU_WINDOW_MS: post-return observation window, default 200 ms.
# GO1424: exact Go executable; otherwise use the personal installation.
# Exit: 0 observed with complete clean records, 2 buggy residue below N,
# 3 fixed/control residue, 4 environment/metadata/archive/completion error.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASE="$(dirname "$HERE")"
BUGGY="${XU1424_BUGGY:-$HOME/grpc1424-leak/buggy}"
FIXED="${XU1424_FIXED:-$HOME/grpc1424-leak/fixed}"
source "$CASE/../../../../scripts/xu_env.sh"
unset GOROOT
GOBIN="$GO1424"
OUT="${XU_OBS_LOG:-$CASE/logs/xu/leak-observation}"
RES="${XU_OBS_RES:-$CASE/results/xu/leak-observation}"
PROBE="$CASE/probe/xu_dialcontext_leak_test.go"
WINDOW_MS="${XU_WINDOW_MS:-200}"
ROUNDS="${XU_OBS_ROUNDS:-3}"
JUDGE_ONLY="${XU_OBS_JUDGE_ONLY:-0}"

# Both execution and archive validation use this single matrix definition.
# cancel/nonblocking use two N levels; deadline uses N=1; run both sides.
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

# ---------------------------------------------------------------- Preparation

check_probe() {
  [ -f "$PROBE" ] || { log "Missing probe: $PROBE"; return 1; }
  PROBE_SHA=$(sha256sum "$PROBE" | cut -d' ' -f1)
  log "  Probe sha256=$PROBE_SHA"
}

prepare_sources() {
  log "== 1/4 Prepare sources with xu-run-1229.sh (one baseline round)"
  XU1424_BUGGY="$BUGGY" XU1424_FIXED="$FIXED" XU1424_LOGDIR="$OUT/prep-baseline" \
    bash "$HERE/xu-run-1229.sh" 1 60 > /dev/null 2>&1
  local rc=$?
  if [ "$rc" -eq 4 ]; then
    log "  [env] Source preparation failed (rc=4); see $OUT/prep-baseline/summary.txt"
    return 4
  fi
  [ "$rc" -ne 0 ] && log "  [warn] Baseline rc=$rc (not an environment error; continuing)"
  local a b
  a=$(sha256sum "$BUGGY/clientconn.go" | cut -d' ' -f1)
  b=$(sha256sum "$FIXED/clientconn.go" | cut -d' ' -f1)
  [ "$a" = "$H_BUG" ] || { log "  buggy/clientconn.go does not match $BUG_SHA: $a"; return 4; }
  [ "$b" = "$H_FIX" ] || { log "  fixed/clientconn.go does not match $FIX_SHA: $b"; return 4; }
  log "  Source verified: buggy=$(cat "$BUGGY/.src_sha")  fixed=$(cat "$FIXED/.src_sha")"
}

install_probe() {
  log "== 2/4 Copy the probe into both source trees"
  local d
  for d in "$BUGGY" "$FIXED"; do
    cp "$PROBE" "$d/xu_dialcontext_leak_test.go" || return 1
    [ "$(sha256sum "$d/xu_dialcontext_leak_test.go" | cut -d' ' -f1)" = "$PROBE_SHA" ] \
      || { log "  $d Probe copy hash mismatch"; return 1; }
  done
  log "  Both probe copies match"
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

# ---------------------------------------------------------------- One process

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

# ---------------------------------------------------------------- Summary

build_summary() {
  log "== 4/4 Generate summary.csv"
  mkdir -p "$RES"
  python3 - "$OUT" "$RES/summary.csv" "$ROUNDS" "$NS" "$MODES_DUAL" "$MODES_SINGLE" "$BUG_SHA" "$FIX_SHA" "$PROBE" "$XU_ARCHIVE_PROBE_SHA256" <<'PY'
import csv, glob, hashlib, json, os, sys

root, out_csv = sys.argv[1], sys.argv[2]
rounds = int(sys.argv[3])
ns = [int(x) for x in sys.argv[4].split()]
dual = sys.argv[5].split()
single = sys.argv[6].split()
rows = []
archive_errors = []
source_shas = {'buggy': sys.argv[7], 'fixed': sys.argv[8]}
with open(sys.argv[9], 'rb') as f:
    probe_sha = hashlib.sha256(f.read()).hexdigest()
# Preserve published evidence from the original probe after its English-only
# translation, using the historical hash explicitly pinned in the environment lock.
accepted_probe_shas = {probe_sha, sys.argv[10]}
for mp in sorted(glob.glob(os.path.join(root, '*', '*', 'N*', 'round*', 'metrics.json'))):
    d = os.path.dirname(mp)
    ep = os.path.join(d, 'env.json')
    try:
        with open(mp, encoding='utf-8') as f:
            m = json.load(f)
        with open(ep, encoding='utf-8') as f:
            e = json.load(f)
        if not isinstance(m, dict) or not isinstance(e, dict):
            raise ValueError('metrics/env must be JSON objects')
        for field in ('n', 'round', 'returned_calls', 'target_stacks_before',
                      'target_stacks_after', 'goroutines_before', 'goroutines_after'):
            if type(m.get(field)) is not int or m[field] < 0:
                raise ValueError('invalid numeric field: ' + field)
        if not isinstance(m.get('per_call'), list) or any(not isinstance(c, dict) for c in m['per_call']):
            raise ValueError('invalid per_call')
        side, mode, n_dir, round_dir = os.path.relpath(d, root).split(os.sep)
        if (m.get('version'), m.get('context_mode'), m['n'], m['round']) != (side, mode, int(n_dir[1:]), int(round_dir[5:])):
            raise ValueError('record identity differs from archive directory')
    except (OSError, ValueError, TypeError) as exc:
        archive_errors.append((os.path.relpath(d, root), str(exc)))
        continue
    # Judge-only must apply the same process-success rule as a fresh run.
    # Metadata is checked against the pinned sources and known probes.
    if type(e.get('exit_code')) is not int or e['exit_code'] != 0 or e.get('verdict') != 'OK':
        archive_errors.append((os.path.relpath(d, root), 'process did not complete successfully'))
    if e.get('version') != side or e.get('source_sha') != source_shas.get(side) or e.get('probe_sha256') not in accepted_probe_shas:
        archive_errors.append((os.path.relpath(d, root), 'source/probe provenance mismatch'))
    for filename in ('stdout.log', 'dump_before.dump.txt', 'dump_after.dump.txt'):
        if not os.path.isfile(os.path.join(d, filename)):
            archive_errors.append((os.path.relpath(d, root), 'missing ' + filename))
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
        # Archives can be moved to another machine; do not reuse the old absolute path.
        'raw_log': os.path.relpath(os.path.join(d, 'stdout.log'), os.path.dirname(root)),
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

# cancel/deadline require buggy=N and fixed=0; nonblocking requires zero on both sides.
# Every call must return; N blocked calls alone do not prove post-return residue.
bad_fix = [r for r in rows if r['context_mode'] != 'noblock' and r['version'] == 'fixed' and r['target_stacks_after']]
weak = [r for r in rows if r['context_mode'] != 'noblock' and r['version'] == 'buggy' and r['target_stacks_after'] != r['n']]
ctrl = [r for r in rows if r['context_mode'] == 'noblock' and r['target_stacks_after']]
not_ret = [r for r in rows if str(r['returned_calls']) != str(r['n'])]

# Compare actual (side, mode, N, round) records with the complete expected matrix.
# Independently reject empty archives, missing rounds and duplicate records.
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

print(f"  Archive: expected {len(expected)}, actual {len(actual)} (unique {len(seen)}), "
      f"missing {len(missing)}, extra {len(extra)}, duplicate {dup}")
for k in missing[:5]:
    print(f"    Missing: {k[0]} {k[1]} N={k[2]} round{k[3]}")
for k in extra[:5]:
    print(f"    Extra: {k[0]} {k[1]} N={k[2]} round{k[3]}")
print(f"  Contrast: fixed residue {len(bad_fix)}, buggy below N {len(weak)}, "
      f"nonblocking residue {len(ctrl)}, incomplete calls {len(not_ret)}")
print(f"  Archive process/provenance/file errors: {len(archive_errors)}")
for path, reason in archive_errors[:5]:
    print(f"    {path}: {reason}")
with open(os.path.join(os.path.dirname(out_csv), 'verdict.txt'), 'w') as f:
    f.write(f"bad_fix={len(bad_fix)}\nweak={len(weak)}\nctrl={len(ctrl)}\n"
            f"not_returned={len(not_ret)}\nrows={len(actual)}\n"
            f"expected={len(expected)}\nmissing={len(missing)}\n"
            f"extra={len(extra)}\ndup={dup}\narchive_errors={len(archive_errors)}\n")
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

# ---------------------------------------------------------------- Acceptance

# Acceptance requires an exact matrix match without missing/extra/duplicate records,
# buggy residue=N, fixed/control residue=0, and all N calls returned per process.
# Completion and archive integrity are independent prerequisites.
finish() {
  local vf="$RES/verdict.txt"
  if [ -f "$vf" ]; then
    # shellcheck disable=SC1090
    . "$vf"
    FIX_RESIDUAL="${bad_fix:-0}"
    BUG_FAILS="${weak:-0}"
    CTRL_RESIDUAL="${ctrl:-0}"
    NOT_RETURNED="${not_returned:-0}"
    RECORD_BAD="${archive_errors:-1}"
    ARCHIVE_BAD=$(( ${missing:-1} + ${extra:-0} + ${dup:-0} ))
    [ "${expected:-0}" -gt 0 ] || ARCHIVE_BAD=$((ARCHIVE_BAD + 1))
    [ "${rows:-0}" -eq "${expected:-0}" ] || ARCHIVE_BAD=$((ARCHIVE_BAD + 1))
  else
    # Missing verdict metadata cannot establish a successful observation.
    FIX_RESIDUAL=0; BUG_FAILS=0; CTRL_RESIDUAL=0; NOT_RETURNED=0
    ARCHIVE_BAD=1
    RECORD_BAD=1
  fi
  echo "  ---"
  print_table

  local rc result
  if [ "$BAD" -gt 0 ] || [ "$RECORD_BAD" -gt 0 ]; then
    result="ENV_ERROR"; rc=4
  elif [ "$ARCHIVE_BAD" -gt 0 ]; then
    # Incomplete/duplicate records invalidate all outcome counts.
    result="ARCHIVE_INCOMPLETE"; rc=4
  elif [ "$NOT_RETURNED" -gt 0 ]; then
    # Incomplete calls cannot establish post-return residue.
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

# ---------------------------------------------------------------- Main flow

main() {
  echo "############ grpc1424 real DialContext residual-goroutine observation  window=${WINDOW_MS}ms  rounds=$ROUNDS"

  if [ "$JUDGE_ONLY" = "1" ]; then
    log "== Judge only: recompute the existing archive at $OUT"
    build_summary || return 4
    finish
    return $?
  fi

  xu_require_go "$GOBIN" "$XU_GO_GRPC_VERSION" || return 4
  mkdir -p "$OUT" "$RES" || return 4

  check_probe || return 4
  prepare_sources || return $?
  install_probe || return 4
  write_env

  log "== 3/4 Run the matrix"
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

# Check for an existing archive before tee creates summary.txt.
# Otherwise tee itself would make a fresh output directory appear nonempty.
mkdir -p "$OUT" "$RES" || { echo "Cannot create output directory: $OUT"; exit 4; }

# Judge-only recomputes acceptance without rerunning or replacing summary.txt.
if [ "$JUDGE_ONLY" = "1" ]; then
  main
  exit $?
fi

if [ -n "$(ls -A "$OUT" 2>/dev/null)$(ls -A "$RES" 2>/dev/null)" ] && [ "${XU_OBS_FORCE:-0}" != "1" ]; then
  echo "Output directory is not empty: $OUT"
  echo "To rerun, set XU_OBS_FORCE=1 (clears only this experiment, not logs/xu/1229)"
  exit 4
fi
if [ "${XU_OBS_FORCE:-0}" = "1" ]; then
  rm -rf "${OUT:?}"/* "${RES:?}"/*
  echo "Cleared this experiment output (XU_OBS_FORCE=1)"
fi

main 2>&1 | tee "$OUT/summary.txt"
rcs=("${PIPESTATUS[@]}")
rc=${rcs[0]}
tee_rc=${rcs[1]:-0}
if [ "$tee_rc" -ne 0 ]; then
  echo "Cannot write $OUT/summary.txt; incomplete record (main exit $rc)" >&2
  exit 4
fi
exit "$rc"
