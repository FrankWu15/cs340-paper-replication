// docker#28682 -- when ready and ctx.Done are both ready, select picks one at random;
// picking ctx.Done drops close stdin, and the container's stdin is never closed.
//
// The original code, start() in libcontainerd/container_unix.go:
//   go func() {
//       select {
//       case <-ready:
//           ctr.sendCloseStdin()
//       case <-ctx.Done():
//       }
//   }()
// When the container becomes ready and is stopped immediately after, both cases are executable at once, so Go's select
// picks with equal probability -- roughly half the time it takes the empty branch and close stdin is lost.
//
// Patch 4e262f63 makes it two-stage: first wait for ready or ctx.Done, then check separately whether ready is
// already closed (a closed channel is always readable) and send again if so.
package main

import (
	"context"
	"fmt"
	"os"
	"sync"
	"sync/atomic"
)

type container struct {
	mu         sync.Mutex
	stdinClose int
}

func (c *container) sendCloseStdin() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.stdinClose++
}

func (c *container) closed() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.stdinClose
}

// start reproduces the original implementation.
func start(ctx context.Context, ready <-chan struct{}, ctr *container, wg *sync.WaitGroup) {
	go func() {
		defer wg.Done()
		select {
		case <-ready:
			ctr.sendCloseStdin()
		case <-ctx.Done():
			// the container is already stopped, do nothing -- close stdin is skipped
		}
	}()
}

func main() {
	const trials = 200
	var missed int64

	for i := 0; i < trials; i++ {
		ctr := &container{}
		ready := make(chan struct{})
		ctx, cancel := context.WithCancel(context.Background())

		var wg sync.WaitGroup
		wg.Add(1)

		// both events "at the same time": close ready, then cancel immediately
		close(ready)
		cancel()
		start(ctx, ready, ctr, &wg)
		wg.Wait()

		if ctr.closed() == 0 {
			atomic.AddInt64(&missed, 1)
		}
	}

	fmt.Printf("trials=%d missed_close_stdin=%d\n", trials, missed)

	if missed > 0 {
		fmt.Println("VERDICT: BUG")
		fmt.Printf("missed_close_stdin=%d/%d (select chose ctx.Done, the ready branch was discarded)\n", missed, trials)
		os.Exit(3)
	}
	fmt.Println("VERDICT: OK")
}
