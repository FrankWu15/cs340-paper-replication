#!/usr/bin/env bash
# grpc#1546 -- concurrent WriteStatus sending on an already-closed writes channel
# Verdict: buggy FAIL(panic) x N, fixed PASS x N
#
# Two differences from p4_case.sh:
#   1) the race window is narrow, so each round repeats the same test with -count=200; p4_case.sh hard-codes -count=1
#   2) sources are downloaded by commit and verified by sha256, with no reliance on leftovers on this machine
#
# Usage: ./run.sh [count] [iters] [timeout_s]       default 200 3 120
#   GRPC1546_BUGGY / GRPC1546_FIXED  source directories, default $HOME/grpc1546/{buggy,fixed}
#   GRPC1546_LOGDIR                  output directory, default logs/ in this directory
#   GRPC1546_REBUILD=1               force a re-download when the directory content does not match the commit
#   GO1546                           go executable
#
# Exit codes: 0 control holds  2 buggy not reproduced  3 fixed did not fully pass  4 source/build/environment problem
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUGGY="${GRPC1546_BUGGY:-$HOME/grpc1546/buggy}"
FIXED="${GRPC1546_FIXED:-$HOME/grpc1546/fixed}"
GOBIN="${GO1546:-/usr/local/go-versions/go1.22.9/bin/go}"
COUNT="${1:-200}"
ITERS="${2:-3}"
TMO="${3:-120}"
OUT="${GRPC1546_LOGDIR:-$HERE/logs}"
BUG_SHA=cf79c849790fd644fab2ef0996e07c177f7b689c
FIX_SHA=22c3f92f5faea8db492fb0f5ae4daf0d2752b19e
TEST_RE='TestHandlerTransport_HandleStreams_MultiWriteStatus$'
# hashes of the product and test files in the official tree, to prove the working directories hold these two commits
H_BUG=221095b5340a5a222b135d6dd7b6d1829b495f7ac344b3859f765e47671a94ee
H_FIX=e31892c63815574b668597cbbea2f623bc3f9a70256dff0b600e6a55ed2b663e
H_TEST=efa63412682bbdda47677d07faaed9a1a13aea4d18f9bb63904ede8adf6ec6f8

export GO111MODULE=on
export GOFLAGS=-mod=mod
export GOSUMDB=off
export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
# Pin the module cache explicitly: this machine's go env once had a leftover GOPATH=/root/go, unwritable for
# an ordinary user
export GOPATH="${GOPATH:-$HOME/go}"
export GOMODCACHE="${GOMODCACHE:-$HOME/go/pkg/mod}"

fetch_src() {  # $1=target directory $2=commit
  local dir="$1" sha="$2" tmp rc
  tmp=$(mktemp -d) || return 1
  echo "  downloading $sha ..."
  if ! curl -fsSL --max-time 300 \
      "https://codeload.github.com/grpc/grpc-go/tar.gz/$sha" -o "$tmp/src.tgz"; then
    rm -rf "$tmp"
    echo "  download failed: an environment that can reach GitHub is needed, or prepare the sources by hand and point GRPC1546_BUGGY/FIXED at them"
    return 1
  fi
  mkdir -p "$dir" && tar xzf "$tmp/src.tgz" -C "$dir" --strip-components=1
  rc=$?
  rm -rf "$tmp"
  [ "$rc" -eq 0 ] || return 1
  echo "$sha" > "$dir/.src_sha"
}

prepare() {  # $1=directory $2=label $3=commit $4=expected product-file hash
  local dir="$1" label="$2" sha="$3" want="$4" actual f

  # record the origin when the directory content matches the commit but has no marker, rather than re-downloading
  # tens of MB for a single marker
  if [ ! -f "$dir/.src_sha" ] && [ -f "$dir/transport/handler_server.go" ]; then
    actual=$(sha256sum "$dir/transport/handler_server.go" | cut -d' ' -f1)
    [ "$actual" = "$want" ] && echo "$sha" > "$dir/.src_sha"
  fi

  if [ ! -f "$dir/transport/handler_server.go" ] || \
     [ "$(cat "$dir/.src_sha" 2>/dev/null)" != "$sha" ]; then
    if [ -e "$dir" ] && [ "${GRPC1546_REBUILD:-0}" != "1" ]; then
      echo "[$label] $dir is not the source tree of $sha; once sure, add GRPC1546_REBUILD=1 to re-download"
      return 1
    fi
    rm -rf "$dir"
    fetch_src "$dir" "$sha" || return 1
  fi

  actual=$(sha256sum "$dir/transport/handler_server.go" | cut -d' ' -f1)
  [ "$actual" = "$want" ] || {
    echo "[$label] handler_server.go does not match $sha: $actual"; return 1; }

  # dependency files: create when missing; refuse when they differ; when identical, normalise to the version under
  # notes/ (which also canonicalises line endings)
  for f in go.mod go.sum; do
    if [ ! -f "$dir/$f" ]; then
      cp "$HERE/notes/$f" "$dir/$f"
    elif ! diff -q <(tr -d '\r' < "$HERE/notes/$f") <(tr -d '\r' < "$dir/$f") >/dev/null; then
      if [ "${GRPC1546_REBUILD:-0}" = "1" ]; then
        cp "$HERE/notes/$f" "$dir/$f"
      else
        echo "[$label] $f differs from notes/$f; add GRPC1546_REBUILD=1 to overwrite"; return 1
      fi
    else
      cp "$HERE/notes/$f" "$dir/$f"
    fi
  done

  # the buggy version has no regression test, so patch in the test file only and leave the product code buggy
  if ! grep -q 'MultiWriteStatus' "$dir/transport/handler_server_test.go"; then
    ( cd "$dir" && patch -p1 -s < "$HERE/patches/1546-test.patch" ) || {
      echo "[$label] failed to apply the test patch"; return 1; }
    echo "  [$label] test patch applied"
  fi

  actual=$(sha256sum "$dir/transport/handler_server_test.go" | cut -d' ' -f1)
  [ "$actual" = "$H_TEST" ] || {
    echo "[$label] test file does not match the official version: $actual"; return 1; }
  echo "  [$label] source verification passed: $(cat "$dir/.src_sha")"
}

write_env() {
  {
    echo "bug=grpc1546"
    echo "sha=$FIX_SHA"
    echo "buggy_sha=$(cat "$BUGGY/.src_sha")"
    echo "fixed_sha=$(cat "$FIXED/.src_sha")"
    echo "test=$TEST_RE"
    echo "pkg=transport"
    echo "count=$COUNT"
    echo "iters=$ITERS"
    echo "timeout=$TMO"
    echo "date=$(date -Is)"
    echo "goroot=$(dirname "$(dirname "$GOBIN")")"
    "$GOBIN" version
    echo "uname=$(uname -sr) $(uname -m)"
    sha256sum "$BUGGY/transport/handler_server.go" "$BUGGY/transport/handler_server_test.go" \
              "$FIXED/transport/handler_server.go" "$FIXED/transport/handler_server_test.go" \
              "$BUGGY/go.mod" "$BUGGY/go.sum" "$FIXED/go.mod" "$FIXED/go.sum"
  } > "$OUT/env.txt"
}

run_side() {  # $1=buggy|fixed  $2=source directory
  local side="$1" dir="$2" i log rc runs verdict
  local pass=0 fail=0 tmo=0 norun=0 build=0 other=0
  cd "$dir" || return 1
  for i in $(seq 1 "$ITERS"); do
    log="$OUT/grpc_${side}_iter${i}.log"
    timeout $(( TMO * 3 + 90 )) "$GOBIN" test ./transport \
      -run "$TEST_RE" -count="$COUNT" -vet=off -timeout "${TMO}s" -v > "$log" 2>&1
    rc=$?
    runs=$(grep -c '^=== RUN' "$log")
    if grep -q '\[build failed\]' "$log"; then verdict=BUILD_ERROR; build=$((build+1))
    elif grep -q 'no tests to run' "$log"; then verdict=NOTRUN; norun=$((norun+1))
    elif grep -q 'test timed out' "$log"; then verdict=TIMEOUT; tmo=$((tmo+1))
    elif grep -q 'panic: send on closed channel' "$log" && \
         grep -q 'serverHandlerTransport)\.do' "$log"; then
      verdict='FAIL(panic)'; fail=$((fail+1))
    elif [ "$rc" -eq 0 ]; then verdict=PASS; pass=$((pass+1))
    else verdict='FAIL(other)'; other=$((other+1)); fi
    echo "  [$side] iter$i: $verdict  rc=$rc runs=$runs"
  done
  cp "$OUT/grpc_${side}_iter${ITERS}.log" "$OUT/grpc_${side}_last.log"
  echo "  [$side] SUMMARY pass=$pass fail=$fail timeout=$tmo notrun=$norun build=$build other=$other"
  case "$side" in
    buggy) BUG_FAIL=$fail; BUG_BAD=$((tmo + norun + build + other)) ;;
    fixed) FIX_PASS=$pass; FIX_BAD=$((fail + tmo + norun + build + other)) ;;
  esac
}

BUG_FAIL=0; BUG_BAD=0; FIX_PASS=0; FIX_BAD=0

main() {
  [ -x "$GOBIN" ] || { echo "go not found: $GOBIN (set it with GO1546)"; return 4; }

  echo "############ grpc  fix=$FIX_SHA  pkg=transport  test=$TEST_RE  count=$COUNT  iters=$ITERS  timeout=${TMO}s"
  prepare "$BUGGY" buggy "$BUG_SHA" "$H_BUG" || return 4
  prepare "$FIXED" fixed "$FIX_SHA" "$H_FIX" || return 4
  if ! cmp -s "$BUGGY/transport/handler_server_test.go" "$FIXED/transport/handler_server_test.go"; then
    echo "the test files differ between the two sides, the comparison does not hold"; return 4
  fi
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
  echo "  [grpc] $result  buggy_panic=$BUG_FAIL/$ITERS  fixed_pass=$FIX_PASS/$ITERS"
  echo "############ RESULT: $result"
  echo "############ DONE grpc"
  return "$rc"
}

# The directory must exist before the pipe starts: tee starts in parallel with main, and waiting for main to
# create it is already too late
mkdir -p "$OUT" || { echo "cannot create log directory: $OUT"; exit 4; }

main 2>&1 | tee "$OUT/summary.txt"
# PIPESTATUS is overwritten by the next command as soon as it is read, so copy it wholesale first
rcs=("${PIPESTATUS[@]}")
rc=${rcs[0]}
tee_rc=${rcs[1]:-0}
if [ "$tee_rc" -ne 0 ]; then
  echo "failed to write $OUT/summary.txt, this record is incomplete (main exit code $rc)" >&2
  exit 4
fi
exit "$rc"
