// docker#8909 -- an accessor that locks again is called while the lock is already held, causing a self-deadlock.
//
// The original code: Containers() in daemon/list.go already holds the container's lock while iterating and then calls
// container.GetExitCode(), which internally Lock()s the same sync.Mutex again. Go's sync.Mutex is not reentrant, so the
// goroutine blocks on itself forever.
//
// This file rewrites the original structure as a minimal runnable body: Container exposes Lock/GetExitCode, and
// Daemon.List reproduces the "iterate under the lock, call the accessor" call sequence.
package main

import (
	"fmt"
	"os"
	"sync"
	"time"
)

// Container corresponds to moby's container.Container, with the lock and the exit code on the same struct.
type Container struct {
	mu       sync.Mutex
	Name     string
	Running  bool
	ExitCode int
}

func (c *Container) Lock()   { c.mu.Lock() }
func (c *Container) Unlock() { c.mu.Unlock() }

// GetExitCode is the method from the original code: it locks before reading the field.
func (c *Container) GetExitCode() int {
	c.Lock()
	defer c.Unlock()
	return c.ExitCode
}

type Daemon struct {
	containers []*Container
}

// List reproduces the critical path of Containers(job): take the lock, apply the exited filter,
// and call GetExitCode() inside the lock.
func (d *Daemon) List(exited []int) []string {
	var out []string
	for _, c := range d.containers {
		c.Lock()
		if !c.Running && len(exited) > 0 {
			skip := true
			for _, code := range exited {
				if code == c.GetExitCode() { // <- the same lock is acquired again
					skip = false
					break
				}
			}
			if skip {
				c.Unlock()
				continue
			}
		}
		if !c.Running {
			out = append(out, c.Name)
		}
		c.Unlock()
	}
	return out
}

func main() {
	d := &Daemon{containers: []*Container{
		{Name: "zero1", ExitCode: 0},
		{Name: "zero2", ExitCode: 0},
		{Name: "nonzero1", ExitCode: 1},
	}}

	done := make(chan []string, 1)
	go func() { done <- d.List([]int{0}) }()

	select {
	case names := <-done:
		fmt.Printf("VERDICT: OK\ncompleted: %v\n", names)
	case <-time.After(3 * time.Second):
		fmt.Println("VERDICT: DEADLOCK")
		fmt.Println("Containers() did not return within 3s, stuck in the nested locking of lock and GetExitCode")
		os.Exit(2)
	}
}
