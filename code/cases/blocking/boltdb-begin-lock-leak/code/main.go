package main

// BoltDB Bug #3 -- the beginTx error branch never releases metalock
// Fix commit:  defdb743cdca840890fea24c3111a7bffe5cc0a3 ("Fix deadlock on remmap")
// buggy commit: 01bc9be72f46f0f1978b1f1581440c399b3a7684
//
// Mechanism: in the buggy version beginTx() takes mmaplock.RLock() first and metalock.Lock() second;
//            when db.opened == false (after Close) it only RUnlocks and returns, missing metalock.Unlock(),
//            so metalock stays held forever and every later transaction hangs.
// Fix: beginTx takes metalock before mmaplock and adds the missing Unlock on the error branch.
//
// Run:
//   ./repro -mode closed    # main experiment: Begin after Close, triggers the deadlock
//   ./repro -mode remap     # side experiment: read transactions under concurrent mmap remapping

import (
	"flag"
	"fmt"
	"os"
	"sync"
	"sync/atomic"
	"time"

	"github.com/boltdb/bolt"
)

var (
	mode = flag.String("mode", "closed", "trigger mode: closed | remap")
	path = flag.String("path", "/tmp/bolt-b3.db", "db file path")
	secs = flag.Int("secs", 20, "remap-mode stress duration in seconds")
)

func must(err error) {
	if err != nil {
		panic(err)
	}
}

func main() {
	flag.Parse()
	os.Remove(*path)

	db, err := bolt.Open(*path, 0600)
	must(err)
	fmt.Println("[1] Open succeeded:", *path)

	must(db.Update(func(tx *bolt.Tx) error {
		_, e := tx.CreateBucketIfNotExists([]byte("b"))
		return e
	}))
	fmt.Println("[2] bucket created")

	switch *mode {
	case "closed":
		runClosed(db)
	case "remap":
		runRemap(db)
	default:
		fmt.Println("unknown mode:", *mode)
		os.Exit(2)
	}
}

// --- mode 1: Begin after Close ---
func runClosed(db *bolt.DB) {
	must(db.Close())
	fmt.Println("[3] Close done")

	_, err := db.Begin(false)
	fmt.Printf("[4] first Begin(false) returned: %v  <-- expect ErrDatabaseNotOpen\n", err)

	fmt.Println("[5] second Begin(false); the buggy version hangs here ...")
	start := time.Now()
	_, err = db.Begin(false)
	fmt.Printf("[6] second Begin(false) returned: %v (took %v)\n", err, time.Since(start))
	fmt.Println("verdict: no hang")
}

// --- mode 2: read transactions vs mmap remapping ---
func runRemap(db *bolt.DB) {
	var (
		stop    int32
		rounds  int32
		readers = 4
		wg      sync.WaitGroup
	)

	for i := 0; i < readers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for atomic.LoadInt32(&stop) == 0 {
				tx, err := db.Begin(false)
				if err != nil {
					continue
				}
				time.Sleep(2 * time.Millisecond) // widen the RLock holding window
				tx.Rollback()
			}
		}()
	}

	val := make([]byte, 256*1024)
	wg.Add(1)
	go func() {
		defer wg.Done()
		i := 0
		for atomic.LoadInt32(&stop) == 0 {
			i++
			err := db.Update(func(tx *bolt.Tx) error {
				b := tx.Bucket([]byte("b"))
				return b.Put([]byte(fmt.Sprintf("key-%08d", i)), val)
			})
			if err != nil {
				fmt.Println("Update failed:", err)
			}
			atomic.AddInt32(&rounds, 1)
			time.Sleep(1 * time.Millisecond)
		}
	}()

	start := time.Now()
	deadline := start.Add(time.Duration(*secs) * time.Second)
	for time.Now().Before(deadline) {
		time.Sleep(2 * time.Second)
		fmt.Printf("  running %2.0fs, %d writes\n", time.Since(start).Seconds(), atomic.LoadInt32(&rounds))
	}

	atomic.StoreInt32(&stop, 1)
	done := make(chan struct{})
	go func() { wg.Wait(); close(done) }()
	select {
	case <-done:
		fmt.Println("verdict: no hang")
	case <-time.After(10 * time.Second):
		fmt.Println("verdict: stuck during teardown (suspected deadlock)")
		os.Exit(3)
	}
}
