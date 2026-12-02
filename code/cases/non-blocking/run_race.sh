#!/usr/bin/env bash
# Rerun script for the three minimal non-blocking cases: invariants plus the data-race detector
#
#   2026-11-25 it was used on the Ubuntu 18.04 virtual machine (ubuntu1804-p4) to complete the -race
#   evidence for moby-28682 / kubernetes-36377 / cockroachdb-17112.
#   On a native Windows host a -race binary exits immediately with 0xC0000139 (missing race runtime DLL), so Linux is required.
#
# Usage (from code/cases/non-blocking/):
#   bash run_race.sh                                   # all three, 10 invariant rounds + 100 -race rounds
#   CASES=moby-28682 RUNS=10 RACE_RUNS=100 bash run_race.sh
#   SUBDIR=vm-1125 bash run_race.sh                    # choose the output subdirectory (default vm-1125)
#
# Section A: no -race, checking the program's own invariants, exit code 3 on failure
# Section B: go build -race with GORACE=halt_on_error=1 (stop at the first report to avoid flooding;
#            this only changes how many reports one round prints, not whether it reports), any hit counts as detected
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GO="${GO:-go}"
RUNS="${RUNS:-10}"
RACE_RUNS="${RACE_RUNS:-100}"
SUBDIR="${SUBDIR:-vm-1125}"
CASES="${CASES:-moby-28682 kubernetes-36377 cockroachdb-17112}"

echo "# $(date -Is)  go=$("$GO" version)  runs=$RUNS  race_runs=$RACE_RUNS" | tee "$ROOT/${SUBDIR}-summary.txt"

for c in $CASES; do
  d="$ROOT/$c"
  [ -d "$d" ] || { echo "missing directory $d"; continue; }
  out="$d/logs/$SUBDIR"
  mkdir -p "$out/invariant" "$out/race" "$d/bin"
  echo "================ $c"

  for side in buggy fixed; do
    if ! "$GO" build -o "$d/bin/$side.inv" "$d/$side/main.go" 2> "$out/invariant/build_$side.err"; then
      echo "$c invariant $side BUILD_FAIL"; tail -3 "$out/invariant/build_$side.err"; continue
    fi
    fails=0
    for i in $(seq 1 "$RUNS"); do
      timeout -k 5 120 "$d/bin/$side.inv" > "$out/invariant/${side}_run${i}.log" 2>&1
      [ $? -ne 0 ] && fails=$((fails + 1))
    done
    head="$(grep -m1 -E 'VERDICT|fatal error' "$out/invariant/${side}_run1.log" | tr -d '\r')"
    printf '%-18s invariant %-5s fail=%d/%d  %s\n' "$c" "$side" "$fails" "$RUNS" "$head" | tee -a "$ROOT/${SUBDIR}-summary.txt"
  done

  for side in buggy fixed; do
    if ! "$GO" build -race -o "$d/bin/$side.race" "$d/$side/main.go" 2> "$out/race/build_$side.err"; then
      echo "$c race $side BUILD_FAIL"; tail -3 "$out/race/build_$side.err"; continue
    fi
    hits=0; first="-"
    pat='WARNING: DATA RACE|fatal error: concurrent map'
    : > "$out/race/hits_$side.txt"
    for i in $(seq 1 "$RACE_RUNS"); do
      GORACE="halt_on_error=1" timeout -k 5 180 "$d/bin/$side.race" > "$out/race/${side}_run${i}.log" 2>&1
      rc=$?
      if grep -qE "$pat" "$out/race/${side}_run${i}.log"; then
        hits=$((hits + 1)); [ "$first" = "-" ] && first="$i"
        printf 'run%-4d HIT   exit=%d\n' "$i" "$rc" >> "$out/race/hits_$side.txt"
        [ -f "$out/race/sample_$side.log" ] || cp "$out/race/${side}_run${i}.log" "$out/race/sample_$side.log"
      else
        printf 'run%-4d clean exit=%d  %s\n' "$i" "$rc" "$(grep -m1 -E 'VERDICT|fatal error' "$out/race/${side}_run${i}.log" | tr -d '\r')" >> "$out/race/hits_$side.txt"
      fi
    done
    printf '%-18s race      %-5s hit=%d/%d first=%s\n' "$c" "$side" "$hits" "$RACE_RUNS" "$first" | tee -a "$ROOT/${SUBDIR}-summary.txt"
  done
done
