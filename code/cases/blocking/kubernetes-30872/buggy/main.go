// k8s#30872 -- HasSynced() is called while holding the lock, and its callback takes the same lock again, self-deadlocking.
//
// The original code, federation/pkg/federation-controller/util/federated_informer.go:
// ClustersSynced() takes fs.federatedInformer.Lock() first, then walks targetInformers
// under the lock calling targetInformer.HasSynced() on each. HasSynced triggers the
// informer's sync callback, which ends up taking the same lock again -- sync.Mutex is
// not reentrant, so it hangs.
//
// Patch 681d1530 copies the list of informers to check while holding the lock and
// calls HasSynced() on each only after unlocking.
package main

import (
	"fmt"
	"os"
	"sync"
	"time"
)

// informer corresponds to k8s's cache.SharedIndexInformer.
type informer struct {
	synced bool
	onSync func() // callback on sync, which returns to the parent struct's update path
}

func (i *informer) HasSynced() bool {
	if i.onSync != nil {
		i.onSync()
	}
	return i.synced
}

type federatedInformer struct {
	mu              sync.Mutex
	targetInformers map[string]*informer
	updates         int
}

// NotifyClusterUpdate is where the callback lands: it needs the same lock.
func (f *federatedInformer) NotifyClusterUpdate() {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.updates++
}

// ClustersSynced reproduces the original implementation: the whole check happens under the lock.
func (f *federatedInformer) ClustersSynced(clusters []string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()

	if len(f.targetInformers) != len(clusters) {
		return false
	}
	for _, name := range clusters {
		in, found := f.targetInformers[name]
		if !found {
			return false
		}
		if !in.HasSynced() { // <- callback -> NotifyClusterUpdate -> Lock again
			return false
		}
	}
	return true
}

func main() {
	f := &federatedInformer{targetInformers: map[string]*informer{}}
	for _, name := range []string{"cluster-a", "cluster-b"} {
		in := &informer{synced: true}
		in.onSync = f.NotifyClusterUpdate
		f.targetInformers[name] = in
	}

	done := make(chan bool, 1)
	go func() { done <- f.ClustersSynced([]string{"cluster-a", "cluster-b"}) }()

	select {
	case ok := <-done:
		fmt.Printf("VERDICT: OK\nsynced=%v updates=%d\n", ok, f.updates)
	case <-time.After(3 * time.Second):
		fmt.Println("VERDICT: DEADLOCK")
		fmt.Println("ClustersSynced is stuck inside the HasSynced callback: the outer frame holds the lock and the callback locks again")
		os.Exit(2)
	}
}
