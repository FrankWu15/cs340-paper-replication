#!/usr/bin/env bash
# grpc#1459 -- the client keepalive awaken token is never reset, so holding t.mu blocks and later RPCs deadlock
# Verdict: buggy hangs forever from the 3rd RPC on (TIMEOUT), fixed passes all 4
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
REPO="${P4_REPO:-$HOME/gopath/src/google.golang.org/grpc}"
bash "$ROOT/code/harness/p4_probe.sh" "$REPO" \
  c29d6389e66f5da1a226df88607857aab4db9f7a \
  . "TestKeepaliveAwakenDeadlockProbe$" "$HERE/probe" \
  "${1:-3}" "${2:-30}" norace
