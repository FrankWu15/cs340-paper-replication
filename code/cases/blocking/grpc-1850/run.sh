#!/usr/bin/env bash
# grpc#1850 -- the client's send quota leaks, so writing a large message stalls until the deadline (the patch ships its own official test)
#
# A single attempt hits only 16%~20% of the time, so this script's default 3 rounds mostly all PASS and never show the bug.
# To reproduce, use run_loop.sh (50 iterations).
#
# Note: the tcp-tls / handler environments are unusable on this host (the TLS handshake stalls in Dial), so only tcp-clear runs.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
REPO="${P4_REPO:-$HOME/gopath/src/google.golang.org/grpc}"
# the official test accepts -only_env; on this machine only tcp-clear is clean (tcp-tls / no-balancer stall in Dial)
P4_EXTRA_ARGS="-args -only_env=tcp-clear" bash "$ROOT/code/harness/p4_case.sh" "$REPO" \
  484b3ebb4ab56d3decc8240d599718bdbefcf7eb \
  "TestClientDoesntDeadlockWhileWritingErrornousLargeMessages$" test \
  "${1:-3}" "${2:-60}"
