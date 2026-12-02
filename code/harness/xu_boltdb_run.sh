#!/usr/bin/env bash
# Build/run one BoltDB case against either upstream snapshot.
# Usage: bash code/harness/xu_boltdb_run.sh <02|03> <buggy|fixed> [--race] [args...]
# --race is optional; omit it when testing case 03's native deadlock detector.
# WORK: workspace root, default <harness>/_work.
# XU_GO_BOLT: exact Go 1.6.4 executable installed by scripts/xu_setup.sh.
# GOROOT: compatibility override for an explicitly selected existing toolchain.
set -euo pipefail

CASE=${1:-}; VARIANT=${2:-}
if [ -z "$CASE" ] || [ -z "$VARIANT" ]; then
  echo "Usage: bash code/harness/xu_boltdb_run.sh <02|03> <buggy|fixed> [--race] [args...]"; exit 1
fi
shift 2

RACE=0
if [ "${1:-}" = "--race" ]; then RACE=1; shift; fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
source "$ROOT/scripts/xu_env.sh"
if [ -n "${GOROOT:-}" ]; then XU_GO_BOLT="$GOROOT/bin/go"; fi
unset GOROOT
xu_require_go "$XU_GO_BOLT" "$XU_GO_BOLT_VERSION"

case "$CASE" in
  02|02-close-race)
    DIR=02-close-race
    SRC="$ROOT/code/cases/non-blocking/boltdb-341/code/main.go" ;;
  03|03-begin-lock-leak)
    DIR=03-begin-lock-leak
    SRC="$ROOT/code/cases/blocking/boltdb-begin-lock-leak/code/main.go" ;;
  *) echo "Unknown case: $CASE"; exit 1 ;;
esac
[ -f "$SRC" ] || { echo "Missing trigger program: $SRC"; exit 1; }

WORK="${WORK:-$HERE/_work}"
GOROOT="$(xu_go_root "$XU_GO_BOLT")"
GOEXE="$GOROOT/bin/go"
GP="$WORK/$DIR/$VARIANT"
export GOROOT
export GOPATH="$GP"
export PATH="$GOROOT/bin:$PATH"

if [ ! -d "$GP/src/github.com/boltdb/bolt" ]; then
  echo "Missing source; first run: bash code/harness/xu_boltdb_setup.sh"; exit 1
fi

echo "=== $DIR / $VARIANT (commit $(cat "$GP/SHA" 2>/dev/null | cut -c1-12)) ==="
echo "GOROOT=$GOROOT"
"$GOEXE" version

mkdir -p "$GP/src/repro"
cp "$SRC" "$GP/src/repro/main.go"
cd "$GP/src/repro"

if [ "$RACE" = "1" ]; then
  echo "--- Build (-race) ---"
  "$GOEXE" build -race -o repro main.go
else
  echo "--- Build ---"
  "$GOEXE" build -o repro main.go
fi

echo "--- Run ---"
set +e
"./repro" "$@"
rc=$?
set -e
echo "Exit code: $rc"
exit $rc
