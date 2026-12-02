#!/usr/bin/env bash
# p4_probe.sh -- buggy / fixed differential reproduction with a hand-written probe
#
# Difference from p4_case.sh: the class-B bugs ship no test in the patch, so the decision program has to be written.
# The probe is injected into the tested package directory as *_test.go, on both sides (only the code under test changes).
#
# Usage: p4_probe.sh <repo_dir> <fix_sha> <pkg_subdir> <test_regex> <probe_dir> [iters] [timeout_s] [norace|race]
#   repo_dir   : absolute repository path (must live under $GOPATH/src)
#   fix_sha    : the fixing commit; the buggy side is ^1
#   pkg_subdir : the package's path relative to the repository root; use . for the root
#   test_regex : the regex for go test -run; use ^Name$ for an exact match
#   probe_dir  : probe directory whose *.go files are copied into $repo/$pkg_subdir
#   iters      : repeat count (default 3)
#   timeout_s  : -timeout for a single go test run (default 30)
#   race       : pass race to add -race (data-race bugs)
#
# Verdict rules:
#   output contains "WARNING: DATA RACE"  -> RACE    (a race bug triggered)
#   output contains "test timed out"      -> TIMEOUT (a blocking bug triggered)
#   starts with ok and === RUN appeared   -> PASS
#   starts with FAIL                      -> FAIL
#   contains "no tests to run"            -> NOTRUN (the probe was not compiled into the package, result invalid)
#   anything else                         -> ERROR  (compile failure, process crash, etc.)

set -u

REPO=${1:?repo}
FIX=${2:?fix_sha}
PKG=${3:-.}
REGEX=${4:?test_regex}
PROBE=${5:?probe_dir}
ITERS=${6:-3}
TMO=${7:-30}
RACEFLAG=${8:-norace}

export GOPATH=$HOME/gopath
export GO111MODULE=off
export GOROOT=/usr/local/go1.10.8
export PATH=$GOROOT/bin:$PATH
export GOCACHE=/tmp/gocache_p4

TAG=grpc
RACEFLAG_GO=""
[ "$RACEFLAG" = "race" ] && RACEFLAG_GO="-race"

run_label() {
  local label=$1 side
  if [ "$label" = "buggy" ]; then side="$FIX^1"; else side="$FIX"; fi

  cd "$REPO" || return 1
  git checkout -q -f --detach "$side" || { echo "  [$label] CHECKOUT_FAIL $side"; return 1; }
  git clean -qfd

  # the probe must be identical on both sides, so copy *_test.go only
  cp "$PROBE"/*_test.go "$REPO/$PKG"/ || { echo "  [$label] PROBE_COPY_FAIL"; return 1; }
  echo "  [$label] probe injected: $(cd "$PROBE" && ls *_test.go | tr '\n' ' ')"

  local i out verdict pass=0 fail=0 tmo=0 err=0 norun=0 race=0
  for i in $(seq 1 "$ITERS"); do
    out=$( cd "$REPO/$PKG" && timeout $((TMO * 3 + 120)) go test $RACEFLAG_GO -vet=off -v -run "$REGEX" -count=1 -timeout "${TMO}s" 2>&1 )
    printf '%s\n' "$out" > "/tmp/${TAG}_${label}_iter${i}.log"
    if printf '%s' "$out" | grep -q "no tests to run"; then verdict=NOTRUN; norun=$((norun+1))
    elif printf '%s' "$out" | grep -qE "WARNING: DATA RACE|fatal error: concurrent map"; then verdict=RACE; race=$((race+1))
    elif printf '%s' "$out" | grep -q "test timed out"; then verdict=TIMEOUT; tmo=$((tmo+1))
    elif printf '%s' "$out" | grep -qE '^ok[[:space:]]' && printf '%s' "$out" | grep -q "^=== RUN"; then verdict=PASS; pass=$((pass+1))
    elif printf '%s' "$out" | grep -qE '^(FAIL|---[[:space:]]FAIL)'; then verdict=FAIL; fail=$((fail+1))
    else verdict=ERROR; err=$((err+1)); fi
    echo "  [$label] iter$i: $verdict"
  done

  echo "  [$label] SUMMARY pass=$pass fail=$fail timeout=$tmo race=$race notrun=$norun error=$err"
  cp "/tmp/${TAG}_${label}_iter${ITERS}.log" "/tmp/${TAG}_${label}_last.log"
}

echo "############ $TAG  fix=$FIX  pkg=$PKG  test=$REGEX  probe=$(basename "$PROBE")  race=$RACEFLAG  iters=$ITERS  timeout=${TMO}s"
run_label buggy
run_label fixed
echo "############ DONE $TAG"
