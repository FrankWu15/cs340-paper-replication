// Probe: observe grpc#1424's leftover goroutines along the real DialContext path (personal experiment, 2026-11-19)
//
// The official regression test TestClientLBWatcherWithClosedBalancer calls cc.lbWatcher(doneChan) directly and only
// verifies the notification contract "is doneChan closed when Notify closes first". This probe does not touch internal
// functions: it only uses public APIs to make a real DialContext call, cancel the context after the balancer branch is
// entered, and then use runtime.Stack inside the process to locate the anonymous goroutine still parked on
// clientconn.go:409 `<-doneChan`.
//
// The same file is copied verbatim into the buggy (39c8c386) and fixed (4e56696c) source trees; product code is untouched.
//
// Environment variables:
//   XU_SIDE       buggy | fixed (for labelling only)
//   XU_MODE       cancel | deadline | noblock
//   XU_N           number of sequential DialContext calls in this process
//   XU_ROUND       round number (for labelling only)
//   XU_OUT         output directory; writes metrics.json and goroutine dumps
//   XU_WINDOW_MS   observation window after each call returns, default 200
//   XU_HARD_MS     hard timeout for a single call, default 5000
//   XU_DEADLINE_MS context timeout in deadline mode, default 1500
package grpc_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/net/context"
	"google.golang.org/grpc"
)

// targetLine is the line holding <-doneChan in both source trees; buggy and fixed are identical up to it,
// since the fix only changed lbWatcher (after line 613), so both are clientconn.go:409.
const targetLine = "clientconn.go:409"

// ---------------------------------------------------------------- balancer

// xuBal is a balancer that publishes no addresses: Notify returns a non-nil channel and Close closes it idempotently.
// Closing is driven entirely by the connection lifecycle (DialContext's defer -> cc.Close -> balancer.Close),
// so the probe never edits library internals directly.
type xuBal struct {
	ch       chan []grpc.Address
	notifyN  int32
	ready    chan struct{}
	readyOne sync.Once
	closeOne sync.Once
	mu       sync.Mutex
	events   []string
	t0       time.Time
}

func newXuBal(t0 time.Time) *xuBal {
	return &xuBal{ch: make(chan []grpc.Address), ready: make(chan struct{}), t0: t0}
}

func (b *xuBal) ev(format string, a ...interface{}) {
	b.mu.Lock()
	b.events = append(b.events, fmt.Sprintf("%9.3fms  %s",
		float64(time.Since(b.t0).Microseconds())/1000.0, fmt.Sprintf(format, a...)))
	b.mu.Unlock()
}

func (b *xuBal) Start(target string, cfg grpc.BalancerConfig) error {
	b.ev("balancer.Start(%q)", target)
	return nil
}

func (b *xuBal) Up(addr grpc.Address) func(error) {
	b.ev("balancer.Up(%q)", addr.Addr)
	return func(err error) { b.ev("balancer.down(%v)", err) }
}

func (b *xuBal) Get(ctx context.Context, opts grpc.BalancerGetOptions) (grpc.Address, func(), error) {
	b.ev("balancer.Get(blockingWait=%v)", opts.BlockingWait)
	return grpc.Address{}, nil, errors.New("xu: no address published")
}

func (b *xuBal) Notify() <-chan []grpc.Address {
	n := atomic.AddInt32(&b.notifyN, 1)
	b.ev("balancer.Notify #%d", n)
	// call 1 comes from DialContext itself, call 2 from lbWatcher's for range:
	// a second call means lbWatcher has entered its loop.
	if n == 2 {
		b.readyOne.Do(func() { close(b.ready) })
	}
	return b.ch
}

func (b *xuBal) Close() error {
	b.closeOne.Do(func() {
		b.ev("balancer.Close -> close(Notify)")
		close(b.ch)
	})
	return nil
}

func (b *xuBal) eventsSnapshot() []string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return append([]string(nil), b.events...)
}

// ---------------------------------------------------------------- stack analysis

type counts struct {
	total     int
	target    int
	lbWatcher int
}

// analyze splits the dump into goroutine blocks on blank lines and counts only blocks starting with "goroutine ",
// so "created by ..." lines are never mistaken for a goroutine.
func analyze(s string) counts {
	var c counts
	for _, blk := range strings.Split(s, "\n\n") {
		b := strings.TrimSpace(blk)
		if !strings.HasPrefix(b, "goroutine ") || !strings.Contains(b, "[") {
			continue
		}
		c.total++
		// no assumption about the compiler's closure numbering: only require an anonymous function inside
		// DialContext whose frame sits at clientconn.go:409 (that line is <-doneChan in both trees).
		if strings.Contains(b, "google.golang.org/grpc.DialContext.func") && strings.Contains(b, targetLine) {
			c.target++
		}
		if strings.Contains(b, "(*ClientConn).lbWatcher") {
			c.lbWatcher++
		}
	}
	return c
}

func stackAll() string {
	for size := 1 << 20; ; size *= 2 {
		buf := make([]byte, size)
		n := runtime.Stack(buf, true)
		if n < size || size >= 1<<26 {
			return string(buf[:n])
		}
	}
}

func snapshot() counts { return analyze(stackAll()) }

func writeDump(t *testing.T, path string) {
	if err := os.WriteFile(path, []byte(stackAll()), 0o644); err != nil {
		t.Logf("failed to write dump %s: %v", path, err)
	}
}

// waitTarget polls until the target stack count reaches want or the timeout expires, returning the last observed count.
// It only reads state and never changes the behaviour of the program under test.
func waitTarget(want int, timeout time.Duration) int {
	deadline := time.Now().Add(timeout)
	last := -1
	for {
		c := snapshot()
		last = c.target
		if last == want || time.Now().After(deadline) {
			return last
		}
		time.Sleep(2 * time.Millisecond)
	}
}

// ---------------------------------------------------------------- result structures

type xuCall struct {
	Iter          int      `json:"iter"`
	Trigger       string   `json:"trigger"`
	TargetSeenMS  float64  `json:"target_seen_ms"`
	CancelMS      float64  `json:"cancel_ms"`
	ReturnMS      float64  `json:"return_ms"`
	ElapsedMS     float64  `json:"return_elapsed_ms"`
	Returned      bool     `json:"dial_returned"`
	ReturnedNilCC bool     `json:"returned_nil_conn"`
	Err           string   `json:"dial_error"`
	TargetBefore  int      `json:"target_stacks_before"`
	TargetSamples []int    `json:"target_stacks_samples"`
	TargetAfter   int      `json:"target_stacks_after"`
	LbWatcherAfter int     `json:"lbwatcher_stacks_after"`
	GoroutinesAfter int    `json:"goroutines_after"`
	Notes         []string `json:"notes,omitempty"`
}

type xuMetrics struct {
	Version         string   `json:"version"`
	Mode            string   `json:"context_mode"`
	N               int      `json:"n"`
	Round           int      `json:"round"`
	WindowMS        int      `json:"observation_window_ms"`
	HardMS          int      `json:"hard_timeout_ms"`
	DeadlineMS      int      `json:"deadline_ms"`
	ReturnedCalls   int      `json:"returned_calls"`
	ContextErrors   int      `json:"context_errors"`
	DialErrors      []string `json:"dial_errors"`
	TargetBefore    int      `json:"target_stacks_before"`
	TargetAfter     int      `json:"target_stacks_after"`
	LbWatcherBefore int      `json:"lbwatcher_stacks_before"`
	LbWatcherAfter  int      `json:"lbwatcher_stacks_after"`
	GoroutinesBefore int     `json:"goroutines_before"`
	GoroutinesAfter int      `json:"goroutines_after"`
	PerCall         []xuCall `json:"per_call"`
	Events          []string `json:"events"`
	Notes           []string `json:"notes,omitempty"`
	StartedAt       string   `json:"started_at"`
	FinishedAt      string   `json:"finished_at"`
}

// ---------------------------------------------------------------- main flow

func TestXuDialContextLeak(t *testing.T) {
	side := envStr("XU_SIDE", "unknown")
	mode := envStr("XU_MODE", "cancel")
	n := envInt("XU_N", 1)
	round := envInt("XU_ROUND", 1)
	winMS := envInt("XU_WINDOW_MS", 200)
	hardMS := envInt("XU_HARD_MS", 5000)
	ddlMS := envInt("XU_DEADLINE_MS", 1500)

	out := os.Getenv("XU_OUT")
	if out == "" {
		out = t.TempDir()
	}
	if err := os.MkdirAll(out, 0o755); err != nil {
		t.Fatalf("failed to create output directory: %v", err)
	}
	win := time.Duration(winMS) * time.Millisecond
	hard := time.Duration(hardMS) * time.Millisecond
	ddl := time.Duration(ddlMS) * time.Millisecond

	m := &xuMetrics{
		Version: side, Mode: mode, N: n, Round: round,
		WindowMS: winMS, HardMS: hardMS, DeadlineMS: ddlMS,
		StartedAt: time.Now().Format(time.RFC3339),
		DialErrors: []string{},
	}
	t0 := time.Now()

	c0 := snapshot()
	m.GoroutinesBefore, m.TargetBefore, m.LbWatcherBefore = c0.total, c0.target, c0.lbWatcher
	writeDump(t, filepath.Join(out, "dump_before.dump.txt"))

	// dump policy: counts are recorded for every call; full stacks are kept only for the first two and the last,
	// so 30 processes x N=10 do not produce tens of MB of duplicate stacks.
	dumpCall := func(i int) bool { return n <= 2 || i == 1 || i == n }

	for i := 1; i <= n; i++ {
		rec := xuCall{Iter: i}
		b := newXuBal(t0)

		var ctx context.Context
		var cancel context.CancelFunc
		var dlAt time.Time
		if mode == "deadline" {
			ctx, cancel = context.WithTimeout(context.Background(), ddl)
			dlAt = time.Now().Add(ddl)
		} else {
			ctx, cancel = context.WithCancel(context.Background())
		}

		opts := []grpc.DialOption{grpc.WithInsecure(), grpc.WithBalancer(b)}
		if mode != "noblock" {
			opts = append(opts, grpc.WithBlock())
		}

		type dialRes struct {
			conn *grpc.ClientConn
			err  error
			d    time.Duration
		}
		start := time.Now()
		done := make(chan dialRes, 1)
		go func() {
			c, e := grpc.DialContext(ctx, "xu.invalid:443", opts...)
			done <- dialRes{c, e, time.Since(start)}
		}()

		recv := func() (dialRes, bool) {
			select {
			case r := <-done:
				return r, true
			case <-time.After(hard):
				return dialRes{}, false
			}
		}

		if mode == "noblock" {
			// non-blocking: DialContext returns first, then wait for lbWatcher to enter its loop and Close explicitly.
			r, ok := recv()
			rec.ReturnMS = msSince(t0)
			if !ok {
				rec.Notes = append(rec.Notes, "DialContext did not return within the hard timeout")
			} else {
				rec.Returned = true
				rec.ElapsedMS = float64(r.d.Microseconds()) / 1000.0
				rec.ReturnedNilCC = r.conn == nil
				if r.err != nil {
					rec.Err = r.err.Error()
				}
			}
			if !waitReady(b.ready, hard) {
				rec.Notes = append(rec.Notes, "lbWatcher did not enter the Notify loop")
			}
			rec.Trigger = "close-conn"
			rec.TargetSeenMS = msSince(t0)
			rec.TargetBefore = waitTarget(0, 500*time.Millisecond)
			if dumpCall(i) {
				writeDump(t, filepath.Join(out, fmt.Sprintf("dump_call%02d_before.dump.txt", i)))
			}
			rec.CancelMS = msSince(t0)
			if ok && r.conn != nil {
				r.conn.Close()
			}
		} else {
			// blocking mode: confirm the balancer branch was entered and the anonymous goroutine is parked on
			// <-doneChan, then trigger.
			if !waitReady(b.ready, hard) {
				rec.Notes = append(rec.Notes, "lbWatcher did not enter the Notify loop; this call is not counted on the target path")
			}
			rec.TargetBefore = waitTarget(i, 500*time.Millisecond)
			rec.TargetSeenMS = msSince(t0)
			if dumpCall(i) {
				writeDump(t, filepath.Join(out, fmt.Sprintf("dump_call%02d_before.dump.txt", i)))
			}
			if mode == "deadline" {
				rec.Trigger = "context-deadline"
				rec.CancelMS = float64(dlAt.Sub(t0).Microseconds()) / 1000.0
			} else {
				rec.Trigger = "context-cancel"
				cancel()
				rec.CancelMS = msSince(t0)
			}
			r, ok := recv()
			rec.ReturnMS = msSince(t0)
			if ok {
				rec.Returned = true
				rec.ElapsedMS = float64(r.d.Microseconds()) / 1000.0
				rec.ReturnedNilCC = r.conn == nil
				if r.err != nil {
					rec.Err = r.err.Error()
				}
				// blocking mode should not return a usable connection; close it if it does, to avoid contaminating the next round
				if r.conn != nil {
					r.conn.Close()
				}
			} else {
				rec.Notes = append(rec.Notes, "DialContext did not return within the hard timeout")
			}
		}

		// bounded observation window: record the target stack count at 0 / 1/4 / 1/2 / 1 of the window.
		prev := time.Duration(0)
		for _, p := range []time.Duration{0, win / 4, win / 2, win} {
			time.Sleep(p - prev)
			prev = p
			rec.TargetSamples = append(rec.TargetSamples, snapshot().target)
		}
		final := snapshot()
		rec.TargetAfter = final.target
		rec.LbWatcherAfter = final.lbWatcher
		rec.GoroutinesAfter = final.total
		if dumpCall(i) {
			writeDump(t, filepath.Join(out, fmt.Sprintf("dump_call%02d_after.dump.txt", i)))
		}

		if rec.Returned {
			m.ReturnedCalls++
		}
		if rec.Err != "" {
			m.DialErrors = append(m.DialErrors, rec.Err)
			if strings.Contains(rec.Err, "context canceled") || strings.Contains(rec.Err, "context deadline exceeded") {
				m.ContextErrors++
			}
		}
		m.PerCall = append(m.PerCall, rec)
		m.Events = append(m.Events, fmt.Sprintf("--- call %d ---", i))
		m.Events = append(m.Events, b.eventsSnapshot()...)
		cancel()
	}

	writeDump(t, filepath.Join(out, "dump_after.dump.txt"))
	cEnd := snapshot()
	m.TargetAfter = cEnd.target
	m.LbWatcherAfter = cEnd.lbWatcher
	m.GoroutinesAfter = cEnd.total
	m.FinishedAt = time.Now().Format(time.RFC3339)

	t.Logf("[xu] side=%s mode=%s N=%d round=%d returned=%d ctxErr=%d target before=%d after=%d lbWatcher after=%d goroutines after=%d",
		side, mode, n, round, m.ReturnedCalls, m.ContextErrors,
		m.TargetBefore, m.TargetAfter, m.LbWatcherAfter, m.GoroutinesAfter)

	blob, err := json.MarshalIndent(m, "", "  ")
	if err != nil {
		t.Fatalf("failed to serialise metrics: %v", err)
	}
	if err := os.WriteFile(filepath.Join(out, "metrics.json"), append(blob, '\n'), 0o644); err != nil {
		t.Fatalf("failed to write metrics.json: %v", err)
	}
}

func waitReady(ch <-chan struct{}, timeout time.Duration) bool {
	select {
	case <-ch:
		return true
	case <-time.After(timeout):
		return false
	}
}

func msSince(t0 time.Time) float64 {
	return float64(time.Since(t0).Microseconds()) / 1000.0
}

func envStr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func envInt(k string, def int) int {
	if v := os.Getenv(k); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}
