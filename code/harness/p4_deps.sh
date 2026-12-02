#!/usr/bin/env bash
# p4_deps.sh -- build repeatedly and fill in missing dependency packages automatically
# Usage: p4_deps.sh <repo_dir> <pkg_subdir>
set -u
REPO=${1:?repo}
PKG=${2:-.}
export GOPATH=$HOME/gopath
export GO111MODULE=off
export GOROOT=/usr/local/go1.10.8
export PATH=$GOROOT/bin:$PATH

cd "$REPO/$PKG" || exit 1
for i in $(seq 1 15); do
  # go test -c compiles the test binary without running it, which is what exposes the dependencies in _test.go
  out=$(go test -vet=off -c -o /tmp/_probe.test . 2>&1)
  missing=$(printf '%s\n' "$out" | grep -oE 'cannot find package "[^"]+"' | sed 's/cannot find package "//; s/"$//' | sort -u)
  if [ -z "$missing" ]; then
    echo "DEPS_OK after $((i-1)) rounds"
    printf '%s\n' "$out" | head -5
    exit 0
  fi
  echo "--- round $i: $(printf '%s' "$missing" | wc -w) missing"
  for p in $missing; do
    printf '  get %-55s' "$p"
    if timeout 120 go get -d "$p" >/tmp/depget.log 2>&1; then echo OK; else echo "FAIL($(tail -1 /tmp/depget.log | cut -c1-60))"; fi
  done
done
echo "DEPS_GIVEUP"
