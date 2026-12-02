#!/usr/bin/env bash
# Build the buggy and fixed sides in this directory, run each N times, save the logs and report a verdict.
#
#   bash run.sh
#   RUNS=10 bash run.sh
#
# Verdict convention: the program writes its conclusion on the first line --
#   VERDICT: DEADLOCK   stuck beyond the threshold      exit code 2
#   VERDICT: BUG        logical assertion failed        exit code 3
#   VERDICT: OK         completed normally              exit code 0
set -u

RUNS="${RUNS:-3}"
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASE="$(basename "$D")"

mkdir -p "$D/bin" "$D/logs" "$D/results"
cd "$D" || exit 9

echo "=== $CASE (runs=$RUNS) ==="

for side in buggy fixed; do
  if ! go build -o "bin/$side.exe" "$side/main.go" 2> "logs/build_$side.err"; then
    echo "build failed: $side"; tail -5 "logs/build_$side.err"; exit 9
  fi
  rm -f "logs/build_$side.err"
done

declare -A fails

for side in buggy fixed; do
  fails[$side]=0
  for i in $(seq 1 "$RUNS"); do
    out="logs/${side}_run${i}.log"
    ./"bin/$side.exe" > "$out" 2>&1
    rc=$?
    line="$(grep -m1 -E 'VERDICT|fatal error|missed_close_stdin|trials=' "$out" || head -1 "$out")"
    printf '%s\n' "$line" > "logs/${side}_run${i}.verdict"
    printf 'exit=%d\n' "$rc" >> "logs/${side}_run${i}.verdict"
    if [ "$rc" -ne 0 ]; then fails[$side]=$((fails[$side] + 1)); fi
    printf '  %-5s run%d  exit=%d  %s\n' "$side" "$i" "$rc" "$line"
  done
done

cat > results/verdict.txt <<VERDICT
case: $CASE
runs per side: $RUNS
buggy failures: ${fails[buggy]}/$RUNS
fixed failures: ${fails[fixed]}/$RUNS

VERDICT

if [ "${fails[buggy]}" -ge 1 ] && [ "${fails[fixed]}" -eq 0 ]; then
  echo "REPRODUCED" >> results/verdict.txt
  echo "REPRODUCED  (buggy ${fails[buggy]}/$RUNS failed, fixed 0/$RUNS)"
elif [ "${fails[buggy]}" -eq 0 ]; then
  echo "NOT REPRODUCED — the buggy side never failed" >> results/verdict.txt
  echo "NOT REPRODUCED (buggy 0/$RUNS)"
else
  echo "INCONCLUSIVE — the fixed side failed as well" >> results/verdict.txt
  echo "INCONCLUSIVE (fixed ${fails[fixed]}/$RUNS)"
fi
