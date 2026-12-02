#!/usr/bin/env bash
# grpc#1687 -- a repeated WriteStatus on the handler server causes send on closed channel
# Verdict: buggy FAIL x N (panic), fixed PASS x N
# Note: the package directory must be transport, not test
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
REPO="${P4_REPO:-$HOME/gopath/src/google.golang.org/grpc}"
bash "$ROOT/code/harness/p4_case.sh" "$REPO" \
  c6b46087ab923e9f453ec433f99174cdd45b9b89 \
  "TestHandlerTransport_HandleStreams_WriteStatusWrite$" transport \
  "${1:-3}" "${2:-60}"
