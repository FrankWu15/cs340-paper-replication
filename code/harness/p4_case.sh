#!/usr/bin/env bash
# p4_case.sh -- buggy / fixed differential reproduction of a single bug
#
# Usage: p4_case.sh <repo_dir> <fix_sha> <test_regex> <pkg_subdir> [iters] [timeout_s]
#   repo_dir   : absolute repository path (must live under $GOPATH/src)
#   fix_sha    : the fixing commit (buggy side is its first parent ^1)
#   test_regex : the regex for go test -run; use ^Name$ for an exact match
#   pkg_subdir : the test package's path relative to the repository root; use . for the root
#   iters      : repeat count (default 3, the course requires at least 3)
#   timeout_s  : -timeout for a single go test run (default 30)
#
# Verdict rules: output contains "test timed out" -> TIMEOUT (typical for blocking bugs);
#                starts with ok -> PASS; starts with FAIL -> FAIL; anything else -> ERROR (compile failure etc.)
#
# With P4_DEADLINE_HIT=1, "DeadlineExceeded" in the output is additionally classified as DEADLINE (hit).
# For cases where the test sets a deadline on each RPC (e.g. grpc#1850): the bug shows up as the
# RPC stuck in a write until the deadline expires, giving FAIL + DeadlineExceeded rather than an overall
# test timeout. Off by default, to avoid disturbing the existing verdicts of other cases.
#
# P4_EXTRA_ARGS passes extra arguments appended to the end of the go test command (for test-package
# flags such as -args -only_env=xxx, which must come last). Example:
#   P4_EXTRA_ARGS="-args -only_env=tcp-clear"
#
# Tests are taken from the fixing commit: only the *_test.go part of the patch is applied, non-test code stays buggy.

set -u

REPO=${1:?repo}
FIX=${2:?fix_sha}
REGEX=${3:?test_regex}
PKG=${4:-.}
ITERS=${5:-3}
TMO=${6:-30}
EXTRA=${P4_EXTRA_ARGS:-}

export GOPATH=$HOME/gopath
export GO111MODULE=off
# GOROOT must be pinned explicitly: an interactive shell may already have GOROOT=/usr/local/go (1.27),
# in which case the go1.10.8 binary uses the newer standard library and fails with odd errors such as internal/goarch.
export GOROOT=/usr/local/go1.10.8
export PATH=$GOROOT/bin:$PATH
export GOCACHE=/tmp/gocache_p4

case "$REPO" in
  *google.golang.org/grpc*) TAG=grpc ;;
  *coreos/etcd*)            TAG=etcd ;;
  *docker/docker*)          TAG=docker ;;
  *boltdb/bolt*)            TAG=boltdb ;;
  *)                        TAG=repo ;;
esac

run_label() {   # $1=buggy|fixed
  local label=$1 side
  if [ "$label" = "buggy" ]; then side="$FIX^1"; else side="$FIX"; fi

  cd "$REPO" || return 1
  git checkout -q -f --detach "$side" || { echo "  [$label] CHECKOUT_FAIL $side"; return 1; }
  git clean -qfd

  # the buggy side has no test, so take it from the fixing commit (test files only)
  if [ "$label" = "buggy" ]; then
    git diff "$FIX^1" "$FIX" -- '*_test.go' > /tmp/${TAG}_test.patch 2>/dev/null
    if [ -s /tmp/${TAG}_test.patch ]; then
      if git apply --check /tmp/${TAG}_test.patch 2>/dev/null; then
        git apply /tmp/${TAG}_test.patch && echo "  [$label] test patch applied"
      elif git apply --3way /tmp/${TAG}_test.patch 2>/dev/null; then
        echo "  [$label] test patch three-way merged"
      else
        echo "  [$label] PATCH_WARN test patch could not be applied"
      fi
    else
      echo "  [$label] NO_TEST_PATCH the patch contains no test files"
    fi
  fi

  local i out verdict pass=0 fail=0 tmo=0 err=0 norun=0 dl=0
  for i in $(seq 1 "$ITERS"); do
    out=$( cd "$REPO/$PKG" && timeout $((TMO * 3 + 90)) go test -vet=off -v -run "$REGEX" -count=1 -timeout "${TMO}s" $EXTRA 2>&1 )
    printf '%s\n' "$out" > "/tmp/${TAG}_${label}_iter${i}.log"
    # NB: go test still prints ok when -run matches no test at all, so "no tests to run" must be caught first
    if printf '%s' "$out" | grep -q "no tests to run"; then verdict=NOTRUN; norun=$((norun+1))
    elif printf '%s' "$out" | grep -q "test timed out"; then verdict=TIMEOUT; tmo=$((tmo+1))
    elif [ "${P4_DEADLINE_HIT:-0}" = "1" ] && printf '%s' "$out" | grep -q "DeadlineExceeded"; then verdict=DEADLINE; dl=$((dl+1))
    elif printf '%s' "$out" | grep -qE '^ok[[:space:]]' && printf '%s' "$out" | grep -q "^=== RUN"; then verdict=PASS; pass=$((pass+1))
    elif printf '%s' "$out" | grep -qE '^(FAIL|---[[:space:]]FAIL)'; then verdict=FAIL; fail=$((fail+1))
    else verdict=ERROR; err=$((err+1)); fi
    echo "  [$label] iter$i: $verdict"
  done

  echo "  [$label] SUMMARY pass=$pass fail=$fail timeout=$tmo deadline=$dl notrun=$norun error=$err"
  # keep the last run's output separately, to inspect the scene
  cp "/tmp/${TAG}_${label}_iter${ITERS}.log" "/tmp/${TAG}_${label}_last.log"
}

echo "############ $TAG  fix=$FIX  pkg=$PKG  test=$REGEX  iters=$ITERS  timeout=${TMO}s"
run_label buggy
run_label fixed
echo "############ DONE $TAG"
