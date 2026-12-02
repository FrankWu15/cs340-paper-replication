#!/usr/bin/env bash
# moby#2d21996 (paper uid: Moby#16309) -- volumeStore's Count()/List() read a shared map without the lock
#
# Needs -race, and needs cgo/gcc:
#   Linux / WSL2 works directly;
#   a native Windows host reports 0xc0000139 (missing runtime DLL), so it must run under Linux.
#
# Usage: ./run.sh            (GO=/path/to/go ./run.sh selects the toolchain)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE" || exit 1
GO="${GO:-go}"
mkdir -p bin logs

echo "### building the -race version"
"$GO" build -race -o bin/race code/volume_race.go || { echo "BUILD_FAIL (expected when this host has no cgo/gcc)"; exit 1; }

: > logs/verdict.txt
for mode in count list; do
  for side in before after; do
    log="logs/${mode}-${side}.log"
    timeout 180 ./bin/race "$mode" "$side" > "$log" 2>&1
    rc=$?
    races=$(grep -c "WARNING: DATA RACE" "$log" 2>/dev/null || true)
    mapw=$(grep -c "concurrent map iteration and map write" "$log" 2>/dev/null || true)
    done_ok=$(grep -c "Test completed" "$log" 2>/dev/null || true)
    printf '%-6s %-7s rc=%-3s data_race=%-2s map_write=%-2s completed=%s\n' \
      "$mode" "$side" "$rc" "$races" "$mapw" "$done_ok" | tee -a logs/verdict.txt
  done
done

echo
echo "expected: before side has data_race>=1 (list also brings map_write>=1); after side has data_race=0 and completed=1"
