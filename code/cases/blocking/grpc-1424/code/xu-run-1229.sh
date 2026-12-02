#!/usr/bin/env bash
# grpc#1424 personal rerun entry point (Go 1.22.9 + modules)
# Independent of the sibling run.sh (Go 1.10.8 + GOPATH); either path runs on its own.
# Verdict: buggy FAIL (doneChan not closed within 100ms), fixed PASS
#
# Usage: ./xu-run-1229.sh [iters] [timeout_s]        default 3 60
#   XU1424_BUGGY / XU1424_FIXED  source directories, default $HOME/grpc1424/{buggy,fixed}
#   XU1424_LOGDIR                output directory, default <case>/logs/xu/1229
#   XU1424_REBUILD=1             force a re-download when the directory content does not match the commit
#   GO1424                       go executable
#
# Exit codes: 0 control holds  2 buggy not reproduced  3 fixed did not pass  4 source/build/environment problem
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASE="$(dirname "$HERE")"
BUGGY="${XU1424_BUGGY:-$HOME/grpc1424/buggy}"
FIXED="${XU1424_FIXED:-$HOME/grpc1424/fixed}"
GOBIN="${GO1424:-/usr/local/go-versions/go1.22.9/bin/go}"
ITERS="${1:-3}"
TMO="${2:-60}"
OUT="${XU1424_LOGDIR:-$CASE/logs/xu/1229}"
BUG_SHA=39c8c3866d926d95e11c03508bf83d00f2963f91
FIX_SHA=4e56696c6c5a8cd7b711a1eb8936463559361da5
TEST_RE='TestClientLBWatcherWithClosedBalancer$'
# hashes of clientconn.go at the two commits; the test file is added by the fixing commit and is identical on both sides
H_BUG=c4bd8a8bce34ef57a7895048e7eb31b574c8323f088a60d6bc8ca695c132f301
H_FIX=4a1f8173e9c4b25992ccb9dff1a89460c8f1f0823a590110f613e306fa98a3d1
H_TEST=9df6aea5d8d0244ab83d61884c03cc5991fc08de9772bb3adaf48bc3a05fbec4

export GO111MODULE=on
export GOFLAGS=-mod=mod
export GOSUMDB=off
export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
export GOPATH="${GOPATH:-$HOME/go}"
export GOMODCACHE="${GOMODCACHE:-$HOME/go/pkg/mod}"

fetch_src() {  # $1=directory $2=commit
  local dir="$1" sha="$2" tmp rc
  tmp=$(mktemp -d) || return 1
  echo "  downloading $sha ..."
  if ! curl -fsSL --max-time 300 \
      "https://codeload.github.com/grpc/grpc-go/tar.gz/$sha" -o "$tmp/src.tgz"; then
    rm -rf "$tmp"
    echo "  download failed: back up the sources on a machine that can reach GitHub, then point XU1424_BUGGY/FIXED at them"
    return 1
  fi
  mkdir -p "$dir" && tar xzf "$tmp/src.tgz" -C "$dir" --strip-components=1
  rc=$?
  rm -rf "$tmp"
  [ "$rc" -eq 0 ] || return 1
  echo "$sha" > "$dir/.src_sha"
}

prepare() {  # $1=directory $2=label $3=commit $4=expected clientconn.go hash
  local dir="$1" label="$2" sha="$3" want="$4" actual f

  if [ ! -f "$dir/.src_sha" ] && [ -f "$dir/clientconn.go" ]; then
    actual=$(sha256sum "$dir/clientconn.go" | cut -d' ' -f1)
    [ "$actual" = "$want" ] && echo "$sha" > "$dir/.src_sha"
  fi
  if [ ! -f "$dir/clientconn.go" ] || [ "$(cat "$dir/.src_sha" 2>/dev/null)" != "$sha" ]; then
    if [ -e "$dir" ] && [ "${XU1424_REBUILD:-0}" != "1" ]; then
      echo "[$label] $dir is not the source tree of $sha; once sure, add XU1424_REBUILD=1 to re-download"
      return 1
    fi
    rm -rf "$dir"
    fetch_src "$dir" "$sha" || return 1
  fi

  actual=$(sha256sum "$dir/clientconn.go" | cut -d' ' -f1)
  [ "$actual" = "$want" ] || { echo "[$label] clientconn.go does not match $sha: $actual"; return 1; }

  for f in go.mod go.sum; do
    if [ ! -f "$dir/$f" ]; then
      cp "$CASE/notes/01-lbwatcher-leak.$f" "$dir/$f"
    elif ! diff -q <(tr -d '\r' < "$CASE/notes/01-lbwatcher-leak.$f") <(tr -d '\r' < "$dir/$f") >/dev/null; then
      if [ "${XU1424_REBUILD:-0}" = "1" ]; then
        cp "$CASE/notes/01-lbwatcher-leak.$f" "$dir/$f"
      else
        echo "[$label] $f differs from notes/01-lbwatcher-leak.$f; add XU1424_REBUILD=1 to overwrite"
        return 1
      fi
    else
      cp "$CASE/notes/01-lbwatcher-leak.$f" "$dir/$f"
    fi
  done
  echo "  [$label] source verification passed: $(cat "$dir/.src_sha")"
}

# Patch the test into the buggy side: the fixing commit only adds one test function, so clientconn_test.go is
# identical on both sides. Overwriting it with the fixed copy is equivalent to applying only the test part of the
# diff (product code untouched).
inject_test() {
  cp "$FIXED/clientconn_test.go" "$BUGGY/clientconn_test.go" || return 1
  local actual
  actual=$(sha256sum "$BUGGY/clientconn_test.go" | cut -d' ' -f1)
  [ "$actual" = "$H_TEST" ] || { echo "[buggy] test file does not match the official version: $actual"; return 1; }
  cmp -s "$BUGGY/clientconn_test.go" "$FIXED/clientconn_test.go" || {
    echo "the test files differ between the two sides, the comparison does not hold"; return 1; }
  echo "  [buggy] test file patched in (identical to fixed)"
}

write_env() {
  {
    echo "bug=grpc1424"
    echo "path=go1.22.9-module"
    echo "sha=$FIX_SHA"
    echo "buggy_sha=$(cat "$BUGGY/.src_sha")"
    echo "fixed_sha=$(cat "$FIXED/.src_sha")"
    echo "test=$TEST_RE"
    echo "pkg=."
    echo "iters=$ITERS"
    echo "timeout=$TMO"
    echo "date=$(date -Is)"
    echo "goroot=$(dirname "$(dirname "$GOBIN")")"
    "$GOBIN" version
    echo "uname=$(uname -sr) $(uname -m)"
    sha256sum "$BUGGY/clientconn.go" "$BUGGY/clientconn_test.go" \
              "$FIXED/clientconn.go" "$FIXED/clientconn_test.go" \
              "$BUGGY/go.mod" "$BUGGY/go.sum" "$FIXED/go.mod" "$FIXED/go.sum"
  } > "$OUT/env.txt"
}

run_side() {  # $1=buggy|fixed $2=directory
  local side="$1" dir="$2" i log rc verdict
  local pass=0 fail=0 other=0
  cd "$dir" || return 1
  for i in $(seq 1 "$ITERS"); do
    log="$OUT/grpc_${side}_iter${i}.log"
    timeout $(( TMO * 3 + 60 )) "$GOBIN" test . -run "$TEST_RE" -count=1 -vet=off -timeout "${TMO}s" -v > "$log" 2>&1
    rc=$?
    if grep -q '\[build failed\]' "$log"; then verdict=BUILD_ERROR; other=$((other+1))
    elif grep -q 'test timed out' "$log"; then verdict=TIMEOUT; other=$((other+1))
    elif grep -q "didn't close doneChan" "$log"; then verdict='FAIL(assert)'; fail=$((fail+1))
    elif [ "$rc" -eq 0 ]; then verdict=PASS; pass=$((pass+1))
    else verdict='FAIL(other)'; other=$((other+1)); fi
    echo "  [$side] iter$i: $verdict  rc=$rc"
  done
  cp "$OUT/grpc_${side}_iter${ITERS}.log" "$OUT/grpc_${side}_last.log"
  echo "  [$side] SUMMARY pass=$pass fail=$fail other=$other"
  case "$side" in
    buggy) BUG_FAIL=$fail; BUG_BAD=$other ;;
    fixed) FIX_PASS=$pass; FIX_BAD=$((fail + other)) ;;
  esac
}

BUG_FAIL=0; BUG_BAD=0; FIX_PASS=0; FIX_BAD=0

main() {
  [ -x "$GOBIN" ] || { echo "go not found: $GOBIN (set it with GO1424)"; return 4; }

  echo "############ grpc1424  path=go1.22.9-module  test=$TEST_RE  iters=$ITERS  timeout=${TMO}s"
  prepare "$FIXED" fixed "$FIX_SHA" "$H_FIX" || return 4
  prepare "$BUGGY" buggy "$BUG_SHA" "$H_BUG" || return 4
  inject_test || return 4
  write_env

  run_side buggy "$BUGGY"
  run_side fixed "$FIXED"

  local result rc
  if [ "$BUG_BAD" -gt 0 ] || [ "$FIX_BAD" -gt 0 ]; then
    result="ENV_ERROR"; rc=4
  elif [ "$BUG_FAIL" -eq 0 ]; then
    result="NOT REPRODUCED"; rc=2
  elif [ "$FIX_PASS" -ne "$ITERS" ]; then
    result="FIXED_NOT_PASS"; rc=3
  else
    result="REPRODUCED"; rc=0
  fi
  echo "  [grpc1424] $result  buggy_fail=$BUG_FAIL/$ITERS  fixed_pass=$FIX_PASS/$ITERS"
  echo "############ RESULT: $result"
  echo "############ DONE grpc1424"
  return "$rc"
}

# Create the directory first: tee starts in parallel with main, and waiting for main to create it is too late
mkdir -p "$OUT" || { echo "cannot create log directory: $OUT"; exit 4; }

main 2>&1 | tee "$OUT/summary.txt"
rcs=("${PIPESTATUS[@]}")
rc=${rcs[0]}
tee_rc=${rcs[1]:-0}
if [ "$tee_rc" -ne 0 ]; then
  echo "failed to write $OUT/summary.txt, this record is incomplete (main exit code $rc)" >&2
  exit 4
fi
exit "$rc"
