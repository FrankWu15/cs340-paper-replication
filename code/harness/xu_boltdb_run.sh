#!/usr/bin/env bash
# Run the buggy / fixed version of a case
#
# Usage:
#   bash run.sh <case> <buggy|fixed> [--race] [program arguments...]
#
#   case values: 02 | 03 (or the full name, e.g. 02-close-race)
#   --race      build and run with -race (do not add it when case 03 is expected to deadlock, see its README)
#
# Environment variables:
#   WORK      working directory, default ./_work
#   GOROOT    root of Go 1.6.4, default /usr/local/go-versions/go1.6.4
set -euo pipefail

CASE=${1:-}; VARIANT=${2:-}
if [ -z "$CASE" ] || [ -z "$VARIANT" ]; then
  echo "usage: bash run.sh <02|03> <buggy|fixed> [--race] [args...]"; exit 1
fi
shift 2

RACE=0
if [ "${1:-}" = "--race" ]; then RACE=1; shift; fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"

case "$CASE" in
  02|02-close-race)
    DIR=02-close-race
    SRC="$ROOT/code/cases/non-blocking/boltdb-341/code/main.go" ;;
  03|03-begin-lock-leak)
    DIR=03-begin-lock-leak
    SRC="$ROOT/code/cases/blocking/boltdb-begin-lock-leak/code/main.go" ;;
  *) echo "unknown case: $CASE"; exit 1 ;;
esac
[ -f "$SRC" ] || { echo "missing trigger program: $SRC"; exit 1; }

WORK="${WORK:-$HERE/_work}"
GOROOT="${GOROOT:-/usr/local/go-versions/go1.6.4}"
GP="$WORK/$DIR/$VARIANT"
export GOROOT
export GOPATH="$GP"
export PATH="$GOROOT/bin:$PATH"

if [ ! -d "$GP/src/github.com/boltdb/bolt" ]; then
  echo "sources missing, run first: bash setup.sh"; exit 1
fi

echo "=== $DIR / $VARIANT (commit $(cat "$GP/SHA" 2>/dev/null | cut -c1-12)) ==="
echo "GOROOT=$GOROOT"
go version

mkdir -p "$GP/src/repro"
cp "$SRC" "$GP/src/repro/main.go"
cd "$GP/src/repro"

if [ "$RACE" = "1" ]; then
  echo "--- build (-race) ---"
  go build -race -o repro main.go
else
  echo "--- build ---"
  go build -o repro main.go
fi

echo "--- run ---"
set +e
"./repro" "$@"
rc=$?
set -e
echo "exit code: $rc"
exit $rc
