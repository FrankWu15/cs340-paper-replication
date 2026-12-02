// grpc#1667 probe -- ccBalancerWrapper.subConns has no synchronisation between reads (the watcher's close branch
// for-range) and writes (NewSubConn / RemoveSubConn).
//
// Trigger: a custom balancer starts several goroutines adding and removing SubConns on the same map at once, then the
// main goroutine calls cc.Close() so the watcher's close branch iterates the map while it is still being written.
//
// Verdict (-race): WARNING: DATA RACE, or fatal error: concurrent map writes / iteration and map write.
// The fixed side adds ccb.mu, and the same sequence should pass cleanly.

package grpc_test

import (
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/balancer"
	"google.golang.org/grpc/connectivity"
	"google.golang.org/grpc/resolver"
)

type churnBalancer struct {
	cc      balancer.ClientConn
	stop    chan struct{}
	started int32
}

type churnBuilder struct {
	mu sync.Mutex
	lb *churnBalancer
}

func (b *churnBuilder) balancer() *churnBalancer {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.lb
}

func (b *churnBuilder) Build(cc balancer.ClientConn, opts balancer.BuildOptions) balancer.Balancer {
	lb := &churnBalancer{cc: cc, stop: make(chan struct{})}
	b.mu.Lock()
	b.lb = lb
	b.mu.Unlock()
	return lb
}

func (b *churnBuilder) Name() string { return "probe_churn" }

func (lb *churnBalancer) HandleSubConnStateChange(sc balancer.SubConn, s connectivity.State) {}

func (lb *churnBalancer) HandleResolvedAddrs(addrs []resolver.Address, err error) {
	if err != nil || len(addrs) == 0 {
		return
	}
	if !atomic.CompareAndSwapInt32(&lb.started, 0, 1) {
		return
	}
	// seed a few entries so the close branch's for-range has something to iterate
	for i := 0; i < 8; i++ {
		if _, err := lb.cc.NewSubConn(addrs, balancer.NewSubConnOptions{}); err != nil {
			return
		}
	}
	// four goroutines add and remove on the same map concurrently: write-write alone is a data race
	for i := 0; i < 4; i++ {
		go lb.churn(addrs)
	}
}

func (lb *churnBalancer) churn(addrs []resolver.Address) {
	for {
		select {
		case <-lb.stop:
			return
		default:
		}
		sc, err := lb.cc.NewSubConn(addrs, balancer.NewSubConnOptions{})
		if err != nil {
			continue
		}
		lb.cc.RemoveSubConn(sc)
	}
}

func (lb *churnBalancer) Close() {
	// deliberately do not close stop: let churn keep writing while the ClientConn closes and the watcher iterates the map
}

func TestBalancerSubConnsMapRaceProbe(t *testing.T) {
	b := &churnBuilder{}
	cc, err := grpc.Dial("127.0.0.1:65000", grpc.WithInsecure(), grpc.WithBalancerBuilder(b))
	if err != nil {
		t.Fatalf("dial: %v", err)
	}

	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		if lb := b.balancer(); lb != nil && atomic.LoadInt32(&lb.started) == 1 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	lb := b.balancer()
	if lb == nil || atomic.LoadInt32(&lb.started) != 1 {
		t.Fatalf("the balancer received no addresses; the probe is invalid")
	}

	time.Sleep(500 * time.Millisecond) // let churn get going
	cc.Close()                         // the watcher ranges over subConns in its close branch
	time.Sleep(1500 * time.Millisecond)
}
