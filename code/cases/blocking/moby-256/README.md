# docker#256 — Read stdout to Completion Before stderr, Two Pipes Wait on Each Other

| Item | Value |
|---|---|
| Type | blocking / message_passing |
| Fix commit | `58befe3081726ef74ea09198cd9488fb42c51f51` |
| Form | minimal (spawns a child process in-process to replicate CmdStream) |
| Verdict | buggy 3/3 DEADLOCK, fixed 0/3 |

## 1 Symptom

`docker cp` / `docker export` hangs entirely when the container command writes a lot to stderr, neither erroring nor
finishing.

## 2 Mechanism

`CmdStream` in `archive.go` does two things in order in the same goroutine:

```go
_, err := io.Copy(pipeW, stdout)   // wait for stdout EOF first
errText, _ := ioutil.ReadAll(stderr)  // read stderr only afterwards
```

If the child writes more than the pipe buffer (64KB on Linux) to stderr first, its write blocks and the process does not
exit; stdout therefore never reaches EOF either, and the parent is stuck in `io.Copy`. Each side waits on the other.

This directory's reproduction does not depend on the shell's `/dev/stderr`: the program starts itself as a child via the
`-child` argument, and the child writes 1MB to stderr before writing to stdout. The parent reads in the original order
and necessarily hangs.

## 3 Fix

The patch moves the stderr read into its own goroutine, handing the result over to the stdout-reading side through
`errChan`:

```go
go func() { errText, _ := ioutil.ReadAll(stderr); errChan <- errText }()
go func() {
    io.Copy(pipeW, stdout)
    errText := <-errChan
    cmd.Wait()
    ...
}()
```

Both pipes are consumed concurrently, so the child can never block on a full stderr buffer.

## 4 Verdict Criteria

The main goroutine waits 5 seconds for `io.Copy(io.Discard, out)` to finish:

- finished → `VERDICT: OK`
- timeout → `VERDICT: DEADLOCK` (exit code 2)

## 5 Measurement

buggy 3/3 spends the full 5s timeout; fixed 3/3 finishes reading within 1s (all 1MB of stderr discarded).

## 6 How to Re-run

```bash
bash run.sh
```

Note the child uses `os.Executable()`, so a `go build` is mandatory — `go run` alone will not do. `run.sh` already builds
before running.

## 7 Real-Source Reproduction (VMware VM)

The above is the minimal form. The real version is simpler here, because the 2013 `archive.go` depends on only four
standard-library packages and can be **compiled as a standalone file**:

```bash
bash run_real.sh          # 3 rounds per side, requires the VM environment
```

- export the original file from `git show <sha>:archive.go` (byte-identical, not one line changed) and run `go test archive.go zz_repro_cmdstream_test.go` together with the driver
- buggy = `1d6929c8`, fixed = `58befe30`; Go 1.5.4
- child process: `sh -c 'head -c 1048576 /dev/zero 1>&2; echo done'`, filling 64 KiB of stderr before writing to stdout

Result: buggy 3/3 spends the full 5s timeout, fixed 3/3 returns `5 bytes, err=<nil>` (i.e. `done\n`). The buggy source
itself carries upstream's note
`// FIXME: can this block if stderr outputs more than the size of StderrPipe()'s buffer?`, showing the doubt was recorded
back then. Logs are in `logs/real/`.
