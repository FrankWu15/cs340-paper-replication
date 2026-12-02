// docker#8909, fixed version -- the only difference from buggy is reading the field directly instead of calling GetExitCode().
//
// Corresponds to upstream patch 03ea2166:
//   -  if code == container.GetExitCode() {
//   +  if code == container.ExitCode {
package main

import (
	"fmt"
	"os"
	"sync"
	"time"
)

type Container struct {
	mu       sync.Mutex
	Name     string
	Running  bool
	ExitCode int
}

func (c *Container) Lock()   { c.mu.Lock() }
func (c *Container) Unlock() { c.mu.Unlock() }

func (c *Container) GetExitCode() int {
	c.Lock()
	defer c.Unlock()
	return c.ExitCode
}

type Daemon struct {
	containers []*Container
}

func (d *Daemon) List(exited []int) []string {
	var out []string
	for _, c := range d.containers {
		c.Lock()
		if !c.Running && len(exited) > 0 {
			skip := true
			for _, code := range exited {
				if code == c.ExitCode { // the fix: the caller already holds the lock, so read the field directly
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
		fmt.Println("DEADLOCK: Containers() did not return within 3s")
		os.Exit(2)
	}
}
