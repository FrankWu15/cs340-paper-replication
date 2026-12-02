#!/usr/bin/env bash
# 08_repro_boltdb.sh -- reproduce the two boltdb bugs the artifact marks as "reproduced"
#
# Must run on Linux (Ubuntu 18.04 + Go 1.10.8 + GOPATH layout).
# The paper used GOPATH mode (no go.mod), and Go 1.10.8 is the closest match to the paper's environment.
#
# Usage:
#   GOPATH=$HOME/gopath ./08_repro_boltdb.sh
#   OUT=$HOME/repro-out ./08_repro_boltdb.sh
#
# Criteria (matching the paper's §4 "leveraged the symptom mentioned in the bug report"):
#   boltdb#341   symptom: Close returns early while a transaction is still open   -> VERDICT=BUG
#   boltdb@7fb06 symptom: concurrent read/write panics / tears the metadata        -> VERDICT=BUG
#
# Critical prerequisites (hard-won, do not delete):
#   1. After every checkout you must rm -rf $GOPATH/pkg, or external test packages link against stale objects
#   2. boltdb#341's own test is invalid: it calls TestDB.Close(), whose internal MustCheck()
#      opens a write transaction and blocks on rwlock, so bolt.DB.Close() never executes. A standalone probe is required.

set -u

# Do not inherit an outside GOPATH: the system profile may point at /opt/gopath while the repo lives in ~/gopath.
# To use another path, set REPRO_GOPATH=... explicitly.
GOPATH=${REPRO_GOPATH:-$HOME/gopath}
export GOPATH          # must be exported, otherwise go subprocesses fall back to the default $HOME/go
GO=${GO:-/usr/local/go1.10.8/bin/go}
GO110=${GO110:-/usr/local/go1.10.8/bin/go}
BOLT=$GOPATH/src/github.com/boltdb/bolt
OUT=${OUT:-$HOME/repro-out}
PROBE_DIR=$GOPATH/src/boltprobe

export GO111MODULE=off
# GOROOT must be pinned explicitly: an interactive shell may already have GOROOT=/usr/local/go (1.27),
# in which case the go1.10.8 binary reads the newer standard library and fails with odd errors such as internal/goarch.
export GOROOT=$(dirname "$(dirname "$GO110")")
export PATH=$GOROOT/bin:$PATH
mkdir -p "$OUT" "$PROBE_DIR"

log() { printf '%s\n' "$*"; }

fail() { log "[!] $*"; exit 1; }

require_env() {
  [ -d "$BOLT/.git" ] || fail "$BOLT not found; sync the boltdb repository into GOPATH first"
  [ -x "$GO110" ] || fail "$GO110 not found"
  "$GO110" version | grep -q go1.10 || fail "this experiment needs Go 1.10.x"
  # the second case compiles testdata and needs testify (message explains how to prepare it)
  if [ ! -d "$GOPATH/src/github.com/stretchr/testify/assert" ]; then
    fail "testify missing: git clone -b v1.2.2 https://github.com/stretchr/testify $GOPATH/src/github.com/stretchr/testify"
  fi
}

clean_cache() {
  # in GOPATH mode the .a files under pkg/ are not invalidated by git checkout,
  # so external test packages end up linked against the previous version of the code.
  rm -rf "$GOPATH/pkg"
}

checkout() {
  local rev=$1
  # in older versions functional_test.go is a "new untracked file", which must be removed before switching,
  # otherwise git refuses to overwrite it (untracked working tree file would be overwritten).
  git -C "$BOLT" clean -qfd -- functional_test.go 2>/dev/null || true
  git -C "$BOLT" checkout -q -f --detach "$rev" || fail "checkout $rev failed"
  clean_cache
}

# ---------------------------------------------------------------- boltdb#341
# Symptom: DB.Close() does not synchronise with unfinished transactions; after close() munmaps the file,
#          a transaction's Commit touches DB.page() and gets nil -> SIGSEGV.
# Fix c69cb102: Close() adds db.rwlock.Lock() + db.mmaplock.RLock()
repro_341() {
  local buggy=55af28c fixed=c69cb102
  cat > "$PROBE_DIR/main.go" <<'GO'
package main

import (
	"fmt"
	"os"
	"sync/atomic"
	"time"

	"github.com/boltdb/bolt"
)

func run(tag string) {
	path := "/tmp/bolt341_" + tag + ".db"
	os.Remove(path)
	db, err := bolt.Open(path, 0666, nil)
	if err != nil {
		fmt.Println("VERDICT=ERROR open:", err)
		return
	}
	tx, err := db.Begin(true)
	if err != nil {
		fmt.Println("VERDICT=ERROR begin:", err)
		return
	}

	var closeMs int64 = -1
	done := make(chan struct{})
	go func() {
		t0 := time.Now()
		db.Close()
		atomic.StoreInt64(&closeMs, int64(time.Since(t0)/time.Millisecond))
		close(done)
	}()

	time.Sleep(150 * time.Millisecond)
	early := false
	select {
	case <-done:
		early = true
	default:
	}
	if early {
		fmt.Printf("VERDICT=BUG close_returned_early closeMs=%d\n", atomic.LoadInt64(&closeMs))
		// no Commit: it is known to SIGSEGV, which is corroborating evidence rather than a criterion
		return
	}
	tx.Commit()
	<-done
	fmt.Printf("VERDICT=OK close_waited closeMs=%d\n", atomic.LoadInt64(&closeMs))
}

func main() {
	run(os.Args[1])
}
GO

  local rc=0
  local buggy_full fixed_full
  checkout "$buggy"
  local buggy_out
  buggy_full=$("$GO110" run "$PROBE_DIR/main.go" buggy 2>&1)
  printf '%s\n' "$buggy_full" > "$OUT/boltdb_341_buggy.log"
  buggy_out=$(printf '%s\n' "$buggy_full" | grep -E '^VERDICT=' | tail -1)
  log "  buggy  $buggy -> ${buggy_out:-<no output>}"
  case "$buggy_out" in
    VERDICT=BUG*) : ;;
    *) rc=1 ;;
  esac

  checkout "$fixed"
  local fixed_out
  fixed_full=$("$GO110" run "$PROBE_DIR/main.go" fixed 2>&1)
  printf '%s\n' "$fixed_full" > "$OUT/boltdb_341_fixed.log"
  fixed_out=$(printf '%s\n' "$fixed_full" | grep -E '^VERDICT=' | tail -1)
  log "  fixed  $fixed   -> ${fixed_out:-<no output>}"
  case "$fixed_out" in
    VERDICT=OK*) : ;;
    *) rc=1 ;;
  esac

  if [ $rc -eq 0 ]; then
    log "[REPRODUCED] boltdb#341  symptom: Close returns early, transaction commit touches unmapped memory"
  else
    log "[INCONCLUSIVE] boltdb#341  control case failed, check the environment"
  fi
  return $rc
}

# ------------------------------------------------------------ boltdb@7fb06fee
# Symptom: read transactions reference db.meta directly (shared), so a write transaction changing meta.txnid races
#          with them; concurrent read/write then reads a torn page -> panic: invalid page type: meta / assertion failure
# Fix 7fb06fee: Transaction.init copies meta instead (each transaction holds its own copy)
#
# The test itself is flaky (many goroutines calling t.FailNow() concurrently, and `local := current`
# is only a shallow copy of the slice header), so the fixed version occasionally fails too. Following the paper's §4
# "run a buggy program a lot of times", we therefore record the failure mix over N iterations
# instead of a single PASS/FAIL.
REPRO_ITERS=${REPRO_ITERS:-10}
repro_7fb06() {
  local buggy=7fb06fee^ fixed=7fb06fee
  local iters=$REPRO_ITERS

  run_batch() {
    local tag=$1 rev=$2
    checkout "$rev"
    if [ "$rev" = "$buggy" ]; then
      git -C "$BOLT" show "$fixed:functional_test.go" > "$BOLT/functional_test.go" \
        || fail "failed to extract functional_test.go"
      git -C "$BOLT" show "$fixed:db_test.go" > "$BOLT/db_test.go" \
        || fail "failed to extract db_test.go"
    fi
    local pass=0 panic=0 other=0 i out
    for i in $(seq 1 "$iters"); do
      out=$( cd "$BOLT" && timeout 180 "$GO110" test -race -count=1 -run Parallel 2>&1 )
      if printf '%s' "$out" | grep -q "invalid page type"; then
        panic=$((panic+1))
      elif printf '%s' "$out" | grep -q '^FAIL'; then
        other=$((other+1))
      else
        pass=$((pass+1))
      fi
    done
    printf '%s' "$out" > "$OUT/boltdb_7fb06_${tag}_last.log"
    printf '%s|%s|%s' "$pass" "$panic" "$other"
  }

  local buggy_res fixed_res
  buggy_res=$(run_batch buggy "$buggy")
  fixed_res=$(run_batch fixed "$fixed")

  IFS='|' read -r b_pass b_panic b_other <<< "$buggy_res"
  IFS='|' read -r f_pass f_panic f_other <<< "$fixed_res"

  log "  buggy  7fb06fee^ -> PASS=$b_pass/$iters panic(invalid_page)=$b_panic other_FAIL=$b_other"
  log "  fixed  7fb06fee  -> PASS=$f_pass/$iters panic(invalid_page)=$f_panic other_FAIL=$f_other"

  # Criteria: buggy tears the metadata and fixed never does; and buggy's failure rate is clearly higher
  local rc=0
  if [ "$b_panic" -eq 0 ]; then
    log "  [!] buggy never showed invalid page type, may need more iterations"
    rc=1
  fi
  if [ "$f_panic" -ne 0 ]; then
    log "  [!] fixed also tears the metadata: the fix is ineffective or the environment is abnormal"
    rc=1
  fi
  if [ "$b_pass" -gt "$f_pass" ]; then
    log "  [!] buggy passed more often than fixed, verdict is anomalous"
    rc=1
  fi

  if [ $rc -eq 0 ]; then
    log "[REPRODUCED] boltdb@7fb06fee  symptom: concurrent read/write tears the metadata (invalid page type: meta)"
    log "   buggy failure rate $(( (b_panic + b_other) * 100 / iters ))% vs fixed $(( (f_panic + f_other) * 100 / iters ))%, over $iters runs"
  else
    log "[INCONCLUSIVE] boltdb@7fb06fee  statistics do not hold, check the environment or raise REPRO_ITERS"
  fi
  return $rc
}

main() {
  require_env
  log "== reproducing the two target boltdb bugs =="
  log "GOPATH=$GOPATH  GO=$($GO110 version)  OUT=$OUT"
  log ""
  local bad=0
  log "-- boltdb#341 (close-race) --"
  repro_341 || bad=$((bad+1))
  log ""
  log "-- boltdb@7fb06fee (parallel-tx) --"
  repro_7fb06 || bad=$((bad+1))
  log ""
  if [ $bad -eq 0 ]; then
    log "RESULT: 2/2 reproduced (buggy triggers, fixed passes)"
  else
    log "RESULT: $bad/2 did not pass, needs manual review"
  fi
  return $bad
}

main "$@"
