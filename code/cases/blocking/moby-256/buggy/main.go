// docker#256 -- stdout is read before stderr, so once the child fills the stderr pipe buffer the two wait on each other.
//
// The original code, CmdStream in archive.go: in one goroutine it first does io.Copy(pipeW, stdout),
// waits for stdout to reach EOF, and only then io.ReadAll(stderr). As soon as the child writes more to stderr than
// the pipe buffer (64KB on Linux) it blocks and never exits, so stdout never reaches EOF either. The classic
// two-way pipe deadlock.
//
// How this reproduces it: the program re-executes itself with -child as the child process; the child writes 1MB to
// stderr first and then a line to stdout. The parent reads in the original order and must hang.
package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"time"
)

// CmdStream has the same structure as upstream: copy stdout first, then read stderr, then Wait.
func CmdStream(cmd *exec.Cmd) (io.Reader, error) {
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	stderr, err := cmd.StderrPipe()
	if err != nil {
		return nil, err
	}
	if err := cmd.Start(); err != nil {
		return nil, err
	}

	pipeR, pipeW := io.Pipe()
	go func() {
		_, err := io.Copy(pipeW, stdout) // <- waits for stdout EOF
		if err != nil {
			pipeW.CloseWithError(err)
		}
		errText, e := io.ReadAll(stderr) // <- stderr is read only after that
		if e != nil {
			errText = []byte("(couldn't fetch stderr)")
		}
		if err := cmd.Wait(); err != nil {
			pipeW.CloseWithError(errors.New(err.Error() + ": " + string(errText)))
		} else {
			pipeW.Close()
		}
	}()
	return pipeR, nil
}

func child() {
	buf := bytes.Repeat([]byte("e"), 64*1024)
	for i := 0; i < 16; i++ { // 1MB, far beyond the pipe buffer
		os.Stderr.Write(buf)
	}
	fmt.Fprintln(os.Stdout, "hello")
	os.Exit(0)
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "-child" {
		child()
		return
	}

	self, _ := os.Executable()
	cmd := exec.Command(self, "-child")
	out, err := CmdStream(cmd)
	if err != nil {
		fmt.Println("start failed:", err)
		os.Exit(1)
	}

	done := make(chan error, 1)
	go func() {
		_, err := io.Copy(io.Discard, out)
		done <- err
	}()

	select {
	case err := <-done:
		if err != nil {
			fmt.Println("VERDICT: OK") // an error but the stream completed: not a deadlock
			fmt.Println("stream error:", err)
			return
		}
		fmt.Println("VERDICT: OK")
	case <-time.After(5 * time.Second):
		fmt.Println("VERDICT: DEADLOCK")
		fmt.Println("CmdStream did not finish within 5s: the child is stuck writing stderr and the parent is stuck waiting for stdout EOF")
		os.Exit(2)
	}
}
