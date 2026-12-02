#!/usr/bin/env bash
# grpc#1850 -- the client's send quota leaks (writing a large message stalls until the deadline)
#
# This bug triggers probabilistically: a single run of the official test hits about 16%~20% of the time, so
# 3 rounds rarely show it. Hence this separate entry point for N iterations.
#
# Verdict (with P4_DEADLINE_HIT=1 enabled):
#   DEADLINE -> the output contains DeadlineExceeded, meaning the RPC stalled in the write until the test's own
#               10s deadline -> a hit on the buggy side
#   PASS     -> the expected ResourceExhausted was returned
# The fixed side should be all PASS.
#
# Usage: bash run_loop.sh [iterations=50] [per-run timeout seconds=40]

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
REPO="${P4_REPO:-$HOME/gopath/src/google.golang.org/grpc}"

P4_DEADLINE_HIT=1 P4_EXTRA_ARGS="-args -only_env=tcp-clear" bash "$ROOT/code/harness/p4_case.sh" "$REPO" \
  484b3ebb4ab56d3decc8240d599718bdbefcf7eb \
  "TestClientDoesntDeadlockWhileWritingErrornousLargeMessages\$" test \
  "${1:-50}" "${2:-40}"
