// docker#256, fixed version -- move the stderr read into its own goroutine so both pipes are consumed at once.
//
// Corresponds to upstream patch 58befe30: stderr is read into errChan by one goroutine,
// and the goroutine reading stdout takes errText from errChan after the copy finishes, then Waits.
// The child can never block on a full stderr pipe.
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
	errChan := make(chan []byte)
	go func() {
		errText, e := io.ReadAll(stderr) // consumed in parallel with stdout
		if e != nil {
			errText = []byte("(couldn't fetch stderr)")
		}
		errChan <- errText
	}()
	go func() {
		_, err := io.Copy(pipeW, stdout)
		if err != nil {
			pipeW.CloseWithError(err)
		}
		errText := <-errChan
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
	for i := 0; i < 16; i++ {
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
			fmt.Println("VERDICT: OK")
			fmt.Println("stream error:", err)
			return
		}
		fmt.Println("VERDICT: OK")
	case <-time.After(5 * time.Second):
		fmt.Println("VERDICT: DEADLOCK")
		os.Exit(2)
	}
}
