#!/usr/bin/env bash
# Re-run only Semliii's cases; archived evidence and other members' outputs are untouched.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/xu_env.sh"
cd "$XU_PROJECT"
case "${1:-all}" in
  -h|--help)
    echo 'Usage: bash scripts/xu_run.sh [all|boltdb|grpc1424|leak|grpc1546|check]'
    echo "Runs only Semliii's four cases; setup: bash scripts/00_provision_linux.sh --personal"
    exit 0 ;;
  all|boltdb|grpc1424|leak|grpc1546|check) TARGET="${1:-all}" ;;
  *) echo 'Usage: bash scripts/xu_run.sh [all|boltdb|grpc1424|leak|grpc1546|check]' >&2; exit 4 ;;
esac
unset GOROOT
xu_require_go "$XU_GO_BOLT" "$XU_GO_BOLT_VERSION"
xu_require_go "$GO1424" "$XU_GO_GRPC_VERSION"
xu_require_go "$GO1546" "$XU_GO_GRPC_VERSION"
kernel=$(uname -r)
if [ "$kernel" != "$XU_REFERENCE_KERNEL" ] && [ "${XU_ALLOW_KERNEL_DRIFT:-0}" != 1 ]; then
  echo "Kernel mismatch: expected $XU_REFERENCE_KERNEL, got $kernel" >&2
  echo 'Use the reference VM/WSL kernel, or explicitly set XU_ALLOW_KERNEL_DRIFT=1 for a documented environment deviation.' >&2
  exit 4
fi
export GOMAXPROCS="${GOMAXPROCS:-$XU_REFERENCE_GOMAXPROCS}"
ROOT_WORK="${XU_WORK:-$XU_PROJECT/.xu-work}"
mkdir -p "$ROOT_WORK"
ROOT_WORK="$(cd "$ROOT_WORK" && pwd)"
RUN="$ROOT_WORK/runs/$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$RUN" "$ROOT_WORK/tmp" "$ROOT_WORK/gocache" "$ROOT_WORK/gopath"
export TMPDIR="$ROOT_WORK/tmp" GOCACHE="$ROOT_WORK/gocache" GOPATH="$ROOT_WORK/gopath"
export GOMODCACHE="$ROOT_WORK/gopath/pkg/mod" GOTOOLCHAIN=local
export GOPROXY="${GOPROXY:-https://proxy.golang.org,direct}"
{
  printf 'owner=Semliii (1240011357)\nreference_kernel=%s\nactual_kernel=%s\nallow_kernel_drift=%s\n' "$XU_REFERENCE_KERNEL" "$kernel" "${XU_ALLOW_KERNEL_DRIFT:-0}"
  printf 'container=%s\ncontainer_base=%s\nGOMAXPROCS=%s\nGOPROXY=%s\n' "${XU_CONTAINER:-0}" "$XU_CONTAINER_BASE" "$GOMAXPROCS" "$GOPROXY"
  cat /etc/os-release
  GOROOT="$(xu_go_root "$XU_GO_BOLT")" "$XU_GO_BOLT" version
  "$GO1424" version
  gcc --version | head -1
  python3 --version
  uname -a
  command -v dpkg-query >/dev/null && dpkg-query -W gcc libc6 python3 bash coreutils make curl unzip patch git
  sha256sum scripts/xu_environment.lock "$XU_GO_BOLT" "$GO1424"
} > "$RUN/environment.txt"
echo "Results: $RUN"
if [ "$TARGET" = check ]; then cat "$RUN/environment.txt"; exit 0; fi

run_boltdb() {
  WORK="$ROOT_WORK/bolt" GOPROXY= bash code/harness/xu_boltdb_setup.sh > "$RUN/boltdb-setup.log" 2>&1
  local c side rc log
  for c in 02 03; do
    for side in buggy fixed; do
      log="$RUN/boltdb-$c-$side.log"
      set +e
      WORK="$ROOT_WORK/bolt" timeout 60 bash code/harness/xu_boltdb_run.sh "$c" "$side" -path "$RUN/boltdb-$c-$side.db" > "$log" 2>&1
      rc=$?
      set -e
      if [ "$side" = buggy ]; then
        [ "$rc" = 2 ] || { echo "Unexpected $c/$side exit=$rc" >&2; return 4; }
        if [ "$c" = 02 ]; then grep -q 'panic:' "$log"; else grep -q 'all goroutines are asleep - deadlock!' "$log"; fi
      else
        [ "$rc" = 0 ] || { echo "Unexpected $c/$side exit=$rc" >&2; return 4; }
        # Accept both the original messages and the later English translation.
        if [ "$c" = 02 ]; then
          grep -Eq $'Commit (\u6210\u529f|succeeded)' "$log"
        else
          grep -Eq $'(\u7b2c 2 \u6b21 Begin\\(false\\) \u8fd4\u56de:|second Begin\\(false\\) returned:) database not open' "$log"
        fi
      fi
      rm -f -- "$RUN/boltdb-$c-$side.db"
      echo "boltdb $c/$side: expected exit $rc"
    done
  done
}
run_grpc1424() {
  XU1424_BUGGY="$ROOT_WORK/grpc1424/buggy" XU1424_FIXED="$ROOT_WORK/grpc1424/fixed" \
    XU1424_LOGDIR="$RUN/grpc1424" bash code/cases/blocking/grpc-1424/code/xu-run-1229.sh 3 60
}
run_leak() {
  XU1424_BUGGY="$ROOT_WORK/grpc1424/buggy" XU1424_FIXED="$ROOT_WORK/grpc1424/fixed" \
    XU_OBS_LOG="$RUN/leak/logs" XU_OBS_RES="$RUN/leak/results" \
    bash code/cases/blocking/grpc-1424/code/xu-observe-leak.sh
}
run_grpc1546() {
  GRPC1546_BUGGY="$ROOT_WORK/grpc1546/buggy" GRPC1546_FIXED="$ROOT_WORK/grpc1546/fixed" \
    GRPC1546_LOGDIR="$RUN/grpc1546" bash code/cases/non-blocking/grpc-1546/run.sh 200 3 120
}
if [ "$TARGET" = all ] || [ "$TARGET" = boltdb ]; then run_boltdb; fi
if [ "$TARGET" = all ] || [ "$TARGET" = grpc1424 ]; then run_grpc1424; fi
if [ "$TARGET" = all ] || [ "$TARGET" = leak ]; then run_leak; fi
if [ "$TARGET" = all ] || [ "$TARGET" = grpc1546 ]; then run_grpc1546; fi
echo "PASS: $TARGET; results in $RUN"
