package main

// BoltDB Bug #2 -- Close does not wait for an unfinished write transaction
// Fix commit:  c69cb102 (merge of PR #377 "close-race", the actual change in e929eba)
// buggy commit: 55af28c19cd84431e1f3c5b132a07c1deecff10b
//
// Mechanism: DB.Close() takes only metalock and runs db.close() -- setting opened=false, freelist=nil,
//            unmapping the data area, closing the file descriptor -- with no regard for a write transaction that
//            has not committed. That transaction then commits against already-cleared/unmapped internals, producing
//            a race or a crash.
// Fix: Close() additionally takes rwlock.Lock(), mutually exclusive with write transactions, so it waits for them.
//
// Run: go build && ./repro

import (
	"flag"
	"fmt"
	"os"
	"time"

	"github.com/boltdb/bolt"
)

var (
	path = flag.String("path", "/tmp/bolt-b2.db", "db file path")
	wait = flag.Int("wait", 50, "delay between Close and the transaction commit (ms)")
)

func main() {
	flag.Parse()
	os.Remove(*path)

	db, err := bolt.Open(*path, 0600, nil)
	if err != nil {
		panic(err)
	}
	fmt.Println("[1] Open succeeded:", *path)

	if err := db.Update(func(tx *bolt.Tx) error {
		_, e := tx.CreateBucketIfNotExists([]byte("b"))
		return e
	}); err != nil {
		panic(err)
	}
	fmt.Println("[2] bucket created")

	// open a write transaction and do not commit it yet
	tx, err := db.Begin(true)
	if err != nil {
		panic(err)
	}
	b := tx.Bucket([]byte("b"))
	if err := b.Put([]byte("k1"), []byte("v1")); err != nil {
		panic(err)
	}
	fmt.Println("[3] write transaction open with k1 written (not committed yet)")

	closeDone := make(chan time.Duration, 1)
	go func() {
		start := time.Now()
		_ = db.Close() // buggy: returns immediately; fixed: blocks until the write transaction ends
		closeDone <- time.Since(start)
	}()

	time.Sleep(time.Duration(*wait) * time.Millisecond)

	select {
	case d := <-closeDone:
		fmt.Printf("[4] Close returned before the write transaction committed, after %v  <-- buggy behaviour\n", d)
	default:
		fmt.Println("[4] Close is waiting for the write transaction to finish  <-- fixed behaviour")
	}

	// keep using the write transaction: in the buggy version db internals are already cleared and it crashes
	fmt.Println("[5] the write transaction keeps writing and commits ...")
	if err := b.Put([]byte("k2"), []byte("v2")); err != nil {
		fmt.Println("    Put returned an error:", err)
	}
	if err := tx.Commit(); err != nil {
		fmt.Println("    Commit returned an error:", err)
	} else {
		fmt.Println("    Commit succeeded")
	}

	select {
	case d := <-closeDone:
		fmt.Printf("[6] Close finally took %v\n", d)
	case <-time.After(3 * time.Second):
		fmt.Println("[6] Close still has not returned after 3 seconds")
	}
	fmt.Println("verdict: no crash")
}
