#!/usr/bin/env bash
# boltdb#341 supplementary run: adding the -race evidence for it
# Two probes, to avoid "a probe written without concurrency -> -race wrongly appears unable to catch it"
#   A the original probe (the same one used for the archived verdict: the buggy branch returns early and never
#     touches db again)
#   B a concurrent probe (a write transaction loops on Put while another path Close()s -- genuinely concurrent)
# Criterion: "WARNING: DATA RACE" appears in the process output; side effects are recorded as VERDICT / SIGSEGV
set -u
GOPATH="${REPRO_GOPATH:-$HOME/gopath}"
GO110="${GO110:-/usr/local/go1.10.8/bin/go}"
export GOPATH GO111MODULE=off
export GOROOT="$(dirname "$(dirname "$GO110")")"
export PATH="$GOROOT/bin:$PATH"
export GORACE="halt_on_error=1"
BOLT="$GOPATH/src/github.com/boltdb/bolt"
OUT="$HOME/repro1128/11-28/boltdb341-race"
RUNS="${RUNS:-3}"
mkdir -p "$OUT/logs"
CSV="$OUT/boltdb341.csv"
echo "side,probe,run,race,sigsegv,verdict" > "$CSV"

checkout() {
  git -C "$BOLT" clean -qfd -- functional_test.go 2>/dev/null || true
  git -C "$BOLT" checkout -q -f --detach "$1" || { echo "checkout $1 FAILED"; exit 1; }
  rm -rf "$GOPATH/pkg"
}

PA="$GOPATH/src/bprobeA"; PB="$GOPATH/src/bprobeB"
mkdir -p "$PA" "$PB"

cat > "$PA/main.go" <<'GO'
package main

import (
	"fmt"
	"os"
	"sync/atomic"
	"time"

	"github.com/boltdb/bolt"
)

func main() {
	tag := os.Args[1]
	path := "/tmp/b341A_" + tag + ".db"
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
	select {
	case <-done:
		fmt.Printf("VERDICT=BUG close_returned_early closeMs=%d\n", atomic.LoadInt64(&closeMs))
		return
	default:
	}
	tx.Commit()
	<-done
	fmt.Printf("VERDICT=OK close_waited closeMs=%d\n", atomic.LoadInt64(&closeMs))
}
GO

cat > "$PB/main.go" <<'GO'
package main

import (
	"fmt"
	"os"
	"time"

	"github.com/boltdb/bolt"
)

func main() {
	tag := os.Args[1]
	path := "/tmp/b341B_" + tag + ".db"
	os.Remove(path)
	db, err := bolt.Open(path, 0666, nil)
	if err != nil {
		fmt.Println("VERDICT=ERROR open:", err)
		return
	}
	if err := db.Update(func(tx *bolt.Tx) error {
		_, e := tx.CreateBucketIfNotExists([]byte("b"))
		return e
	}); err != nil {
		fmt.Println("VERDICT=ERROR setup:", err)
		return
	}
	tx, err := db.Begin(true)
	if err != nil {
		fmt.Println("VERDICT=ERROR begin:", err)
		return
	}
	b := tx.Bucket([]byte("b"))

	// other path: Close after 100ms (the buggy version does not wait for the write transaction)
	go func() {
		time.Sleep(100 * time.Millisecond)
		db.Close()
	}()

	// main path: keep using this write transaction, overlapping Close in time
	deadline := time.Now().Add(3 * time.Second)
	n := 0
	for time.Now().Before(deadline) {
		if err := b.Put([]byte("k"), []byte("v")); err != nil {
			fmt.Println("VERDICT=PUT_ERR:", err)
			break
		}
		n++
	}
	fmt.Printf("VERDICT=RAN puts=%d\n", n)
}
GO

run_side() {
  side="$1"; rev="$2"
  checkout "$rev"
  for p in A B; do
    dir="$GOPATH/src/bprobe$p"
    bin="$OUT/bin_${p}_${side}"
    if ! ( cd "$dir" && "$GO110" build -race -o "$bin" main.go ) > "$OUT/logs/build_${p}_${side}.log" 2>&1; then
      echo "  BUILD FAILED ($p/$side) - see logs/build_${p}_${side}.log"
      echo "$side,$p,build_failed,0,0,-" >> "$CSV"
      continue
    fi
    i=0
    while [ $i -lt "$RUNS" ]; do
      i=$((i+1))
      log="$OUT/logs/${p}_${side}_run$i.log"
      timeout 30 "$bin" "${side}${i}" > "$log" 2>&1
      rc=$?
      grep -q "WARNING: DATA RACE" "$log" && race=1 || race=0
      grep -q -e "SIGSEGV" -e "segmentation fault" -e "unexpected fault address" "$log" && seg=1 || seg=0
      verdict=$(grep -E "^VERDICT=" "$log" | tail -1 | cut -c1-60)
      [ -z "$verdict" ] && verdict="(none,rc=$rc)"
      echo "$side,$p,$i,$race,$seg,\"$verdict\"" >> "$CSV"
      printf '  %-5s probe%s run%s  race=%s sigsegv=%s  %s\n' "$side" "$p" "$i" "$race" "$seg" "$verdict"
      sleep 1
    done
  done
}

echo "== env =="
"$GO110" version
git -C "$BOLT" log --oneline -1 2>/dev/null
echo

run_side buggy 55af28c
run_side fixed c69cb102

echo
echo "== summary (rounds with race=1) =="
awk -F, 'NR>1 && $4==1 {c[$1"_"$2]++} END{for(k in c) printf "  %s: %d rounds reported DATA RACE\n", k, c[k]}' "$CSV"
[ "$(awk -F, 'NR>1 && $4==1' "$CSV" | wc -l)" -eq 0 ] && echo "  (none)"
echo "CSV: $CSV"
