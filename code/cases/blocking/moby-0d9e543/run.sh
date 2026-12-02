#!/usr/bin/env bash
# moby#0d9e543 (paper uid: docker@0d9e5436) -- Stop() holds the lock and then calls Kill(), re-entering the same sync.Mutex
#
# Two programs, two pieces of evidence; do not mix them up:
#   code/moby_0d9e543.go         has a 2s watchdog -> buggy shows up as TIMEOUT (the watchdog suppresses the built-in detector)
#   detector/runtime_deadlock.go main goroutine double-Locks -> can trigger the runtime's DEADLOCK
#
# Usage: ./run.sh            (GO=/path/to/go ./run.sh selects the toolchain)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE" || exit 1
GO="${GO:-go}"
mkdir -p bin logs

echo "### 1. minimal reproduction code/moby_0d9e543.go (with a 2s watchdog)"
"$GO" build -o bin/repro code/moby_0d9e543.go || { echo "BUILD_FAIL"; exit 1; }
timeout 30 ./bin/repro > logs/repro.log 2>&1
repro_rc=$?
cat logs/repro.log

echo
echo "### 2. built-in detector control detector/runtime_deadlock.go (main goroutine double-Lock)"
"$GO" build -o bin/detector detector/runtime_deadlock.go || { echo "BUILD_FAIL"; exit 1; }
timeout 30 ./bin/detector > logs/detector.log 2>&1
det_rc=$?
cat logs/detector.log

# verdict
if grep -q "Operation timed out after 2 seconds" logs/repro.log; then repro_v=TIMEOUT; else repro_v=NO_TIMEOUT; fi
if grep -q "Completed successfully" logs/repro.log; then repro_f=CLEAN; else repro_f=UNEXPECTED; fi
if grep -q "all goroutines are asleep - deadlock" logs/detector.log; then det_v=DEADLOCK; else det_v=NO_DEADLOCK; fi

{
  echo "case=moby-0d9e543"
  echo "go=$("$GO" version 2>&1 | tr -d '\n')"
  echo "repro_rc=$repro_rc repro_buggy=$repro_v repro_fixed=$repro_f"
  echo "detector_rc=$det_rc detector=$det_v"
} | tee logs/verdict.txt

# expected: repro_buggy=TIMEOUT, repro_fixed=CLEAN, detector=DEADLOCK
[ "$repro_v" = TIMEOUT ] && [ "$repro_f" = CLEAN ] && [ "$det_v" = DEADLOCK ]
