// docker#27782 -- after the consumer exits, followLogs still insists on "delivering" the last message and blocks forever.
//
// The original code, daemon/logger/jsonfilelog/read.go: followLogs watches logWatcher.WatchClose() in several selects.
// When the close happens it takes the `case <-logWatcher.WatchClose():` branch, but that branch still executes
// `logWatcher.Msg <- msg` (the last message must be delivered) while the consumer has already stopped receiving --
// a permanent block on an unbuffered channel.
// At the same time fsnotify's fileWatcher.Remove(name) is only called on some paths, so the watcher leaks.
//
// Patch 03ea2166... introduces a ctx: WatchClose collapses into ctx.Done(), Remove + cancel move to a separate
// goroutine, and the sending side becomes interruptible by ctx.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"sync"
	"time"
)

var errDone = errors.New("done")

type Message struct{ Line string }

// LogWatcher corresponds to logger.LogWatcher: a message channel plus a close signal.
type LogWatcher struct {
	Msg     chan Message
	closeCh chan struct{}
}

func NewLogWatcher() *LogWatcher {
	return &LogWatcher{Msg: make(chan Message), closeCh: make(chan struct{})}
}

func (w *LogWatcher) WatchClose() <-chan struct{} { return w.closeCh }
func (w *LogWatcher) Close()                      { close(w.closeCh) }

// FileWatcher corresponds to the fsnotify watcher, tracking which files are still watched.
type FileWatcher struct {
	mu      sync.Mutex
	watched map[string]bool
}

func NewFileWatcher() *FileWatcher {
	return &FileWatcher{watched: map[string]bool{}}
}

func (fw *FileWatcher) Add(name string) {
	fw.mu.Lock()
	defer fw.mu.Unlock()
	fw.watched[name] = true
}

func (fw *FileWatcher) Remove(name string) {
	fw.mu.Lock()
	defer fw.mu.Unlock()
	delete(fw.watched, name)
}

func (fw *FileWatcher) Watched(name string) bool {
	fw.mu.Lock()
	defer fw.mu.Unlock()
	return fw.watched[name]
}

// followLogs reproduces the original function: send messages to the consumer as they are read, but still force the
// last message through once the close signal arrives.
func followLogs(src io.Reader, lw *LogWatcher, fw *FileWatcher, name string) error {
	dec := bufio.NewReader(src)
	for {
		line, err := dec.ReadString('\n')
		if line != "" {
			msg := Message{Line: strings.TrimRight(line, "\n")}
			select {
			case lw.Msg <- msg:
			case <-lw.WatchClose():
				lw.Msg <- msg // <- here: the consumer is gone, permanent block
				return errDone
			}
		}
		if err != nil {
			if err == io.EOF {
				return errDone
			}
			return err
		}
	}
}

func main() {
	fw := NewFileWatcher()
	fw.Add("container-json.log")
	lw := NewLogWatcher()

	src := strings.NewReader("line1\nline2\nline3\nline4\n")
	done := make(chan error, 1)
	go func() { done <- followLogs(src, lw, fw, "container-json.log") }()

	// the consumer reads two messages and disconnects, receiving nothing further
	for i := 0; i < 2; i++ {
		<-lw.Msg
	}
	lw.Close()

	select {
	case <-done:
		if fw.Watched("container-json.log") {
			fmt.Println("VERDICT: BUG")
			fmt.Println("followLogs exited but fileWatcher was never Remove'd: the watcher leaks")
			os.Exit(3)
		}
		fmt.Println("VERDICT: OK")
	case <-time.After(3 * time.Second):
		fmt.Println("VERDICT: DEADLOCK")
		fmt.Println("followLogs is stuck on Msg <- msg: the consumer disconnected and nobody receives on the unbuffered channel")
		os.Exit(2)
	}
}
