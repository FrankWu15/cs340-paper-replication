// cockroachdb#17112 -- the checkpoint decides "it is time to save" while holding the lock, but reads the file list
// only after releasing it; a concurrent append slips in between, so the saved snapshot disagrees with the state at
// decision time.
//
// The original code, pkg/ccl/sqlccl/backup.go:
//   doCheckpoint := timeutil.Since(mu.lastCheckpoint) > backupCheckpointInterval
//   if doCheckpoint { mu.lastCheckpoint = timeutil.Now() }
//   mu.Unlock()
//   ... jobLogger.JobID() ...
//   if doCheckpoint {
//       desc.Lock()
//       desc.Files = append(backupFileDescriptors(nil), mu.files...)  // <- read outside the lock
//   }
// This is the classic check-then-use: the decision uses mu.files as of the locked moment, but by the time the copy
// happens other export goroutines have appended to mu.files, so this checkpoint includes files that should only be
// picked up next time and the snapshot is divorced from the decision point.
//
// Patch d5a604c9 copies mu.files into checkpointFiles while still holding the lock and uses only that snapshot outside it.
//
// Detection: compare "the length that was copied" against "the length seen inside the lock at decision time".
// buggy shows len(snapshot) > lenAtDecision; fixed is always equal.
package main

import (
	"fmt"
	"os"
	"sync"
	"sync/atomic"
	"time"
)

const checkpointInterval = time.Microsecond

type backupState struct {
	mu             sync.Mutex
	files          []string
	lastCheckpoint time.Time
}

func (s *backupState) exportFile(name string) {
	s.mu.Lock()
	s.files = append(s.files, name)
	s.mu.Unlock()
}

// checkpoint reproduces the original implementation: only decide and update the timestamp under the lock, read files outside it.
func (s *backupState) checkpoint(violations *int64) {
	s.mu.Lock()
	doCheckpoint := time.Since(s.lastCheckpoint) > checkpointInterval
	lenAtDecision := len(s.files)
	if doCheckpoint {
		s.lastCheckpoint = time.Now()
	}
	s.mu.Unlock()

	if !doCheckpoint {
		return
	}

	// the original code calls jobLogger.JobID() here, which itself leaves a time gap; the same overhead is kept
	_ = fmt.Sprintf("job-%d", 1)

	snap := append([]string(nil), s.files...) // <- read outside the lock

	if len(snap) != lenAtDecision {
		atomic.AddInt64(violations, 1)
	}
}

func main() {
	s := &backupState{lastCheckpoint: time.Now()}
	var violations int64

	for w := 0; w < 8; w++ {
		go func(id int) {
			for i := 0; ; i++ {
				s.exportFile(fmt.Sprintf("file-%d-%d", id, i))
			}
		}(w)
	}

	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		s.checkpoint(&violations)
	}

	s.mu.Lock()
	n := len(s.files)
	s.mu.Unlock()

	if violations > 0 {
		fmt.Println("VERDICT: BUG")
		fmt.Printf("inconsistent_snapshots=%d (decided on %d files, copied more)\n", violations, n)
		os.Exit(3)
	}
	fmt.Printf("VERDICT: OK\nfiles=%d\n", n)
}
