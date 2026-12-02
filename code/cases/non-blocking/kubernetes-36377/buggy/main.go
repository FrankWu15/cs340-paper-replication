// k8s#36377 -- store hands back a shared pointer, reconcile mutates it in place, and readers access the same map
// concurrently.
//
// The original code, federation/pkg/federation-controller/namespace/namespace_controller.go:
//   baseNamespaceObj, exist, err := nc.namespaceInformerStore.GetByKey(namespace)
//   baseNamespace := baseNamespaceObj.(*api_v1.Namespace)
//   ... modify baseNamespace's fields directly ...
// GetByKey returns the very object held inside the informer store; the lock only covers fetching the pointer,
// not the object's contents. reconcile writes while other readers read, and touching the same map is a data race:
// the Go runtime simply dies with fatal: concurrent map read and map write.
//
// Patch 647b826d fetches the object from the store, DeepCopies it, and only mutates the copy afterwards.
package main

import (
	"fmt"
	"os"
	"sync"
)

type Namespace struct {
	Name        string
	Annotations map[string]string
}

func (ns *Namespace) DeepCopy() *Namespace {
	cp := &Namespace{Name: ns.Name, Annotations: make(map[string]string, len(ns.Annotations))}
	for k, v := range ns.Annotations {
		cp.Annotations[k] = v
	}
	return cp
}

type Store struct {
	mu  sync.RWMutex
	obj *Namespace
}

func (s *Store) GetByKey(key string) (*Namespace, bool, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.obj, true, nil // <- returns a shared pointer
}

func (s *Store) snapshotAnnotations() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.obj.Annotations)
}

// reconcile reproduces the original implementation: mutate the object as soon as it is obtained.
func reconcile(store *Store, key string) {
	obj, exist, err := store.GetByKey(key)
	if err != nil || !exist {
		return
	}
	ns := obj
	ns.Annotations["federation.kubernetes.io/replicated"] = "true" // <- writes into the store's internal object
}

func main() {
	store := &Store{obj: &Namespace{Name: "ns1", Annotations: map[string]string{"keep": "1"}}}

	var wg sync.WaitGroup
	wg.Add(2)

	// reader: repeatedly fetch the object and read the map
	go func() {
		defer wg.Done()
		for i := 0; i < 100000; i++ {
			obj, _, _ := store.GetByKey("ns1")
			_ = len(obj.Annotations)
		}
	}()

	// writer: reconcile keeps mutating the same object
	go func() {
		defer wg.Done()
		for i := 0; i < 100000; i++ {
			reconcile(store, "ns1")
		}
	}()

	wg.Wait()

	// even without tripping the runtime detector, mutating a shared object is wrong in itself
	if n := store.snapshotAnnotations(); n != 1 {
		fmt.Println("VERDICT: BUG")
		fmt.Printf("shared_object_mutated=1 annotations_before=1 annotations_after=%d\n", n)
		os.Exit(3)
	}
	fmt.Println("VERDICT: OK")
}
