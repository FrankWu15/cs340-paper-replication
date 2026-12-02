# docker#8909 — Calling a Getter That Locks Again While Already Holding the Lock

| Item | Value |
|---|---|
| Type | blocking / shared_memory |
| Fix commit | `03ea2166b66632ee7cdd824d7acd87b15c9bccb2` (Fix deadlock in ps exited filter) |
| Form | minimal (reimplemented along the original call sequence) |
| Verdict | buggy 3/3 DEADLOCK, fixed 0/3 |

## 1 Symptom

`docker ps -a --filter exited=0` never returns; the daemon side produces no output and CPU does not rise, and a SIGQUIT
stack stops at `sync.(*Mutex).Lock`.

## 2 Mechanism

`Containers()` in `daemon/list.go` already holds the container's lock while iterating over containers, and the filter
wants the exit code again:

```go
for _, code := range filt_exited {
    if code == container.GetExitCode() {   // GetExitCode locks container.Lock() internally
```

And `GetExitCode()` locks first, then reads the field. `sync.Mutex` is not reentrant, so the same goroutine's second Lock
blocks forever. This directory's `buggy/main.go` keeps that call sequence: `Daemon.List` holds the lock → calls
`Container.GetExitCode()` → locks again.

## 3 Fix

The upstream patch changes a single line: since the caller already holds the lock, read the field directly.

```diff
-  if code == container.GetExitCode() {
+  if code == container.ExitCode {
```

The only difference between `fixed/main.go` and buggy is this one line.

## 4 Verdict Criteria

`List()` runs in a goroutine and the main goroutine waits 3 seconds:

- returns within 3s → `VERDICT: OK`
- timeout → `VERDICT: DEADLOCK`, exit code 2

## 5 Measurement

3 rounds each: buggy 3/3 hangs (each spending the full 3s), fixed 3/3 returns normally with `[zero1 zero2]`. Raw output
in `logs/`, summary in `results/verdict.txt`.

## 6 How to Re-run

```bash
bash run.sh
```

Single file, no external dependencies, a plain `go build` suffices. Go 1.27 / windows-amd64.

## 7 Real-Source Reproduction (VMware VM)

The above is the minimal form. On an Ubuntu 18.04 VM this one has been switched to **directly executing upstream's
`Daemon.Containers()`**:

```bash
bash run_real.sh          # 3 rounds per side, requires the VM environment
```

- buggy = `4d4a7b81` (the parent of fix commit `03ea2166`), fixed = `03ea2166`
- the driver `zz_repro_exited_test.go` lives in `package daemon` and assembles a `Daemon` from a real `contStore`, a real sqlite `graphdb` and the real `filters.FromParam`, then calls `d.Containers(job)`
- toolchain: Go 1.5.4; `GOPATH=<repo>/vendor:<repo parent>`; `-tags "exclude_graphdriver_btrfs exclude_graphdriver_devicemapper"`

Result: buggy 3/3 times out, fixed 3/3 returns. The stack at timeout (`logs/real/buggy_run1.log`):

```
sync.(*Mutex).Lock
  daemon.(*State).GetExitCode        daemon/state.go:128
  daemon.(*Daemon).Containers.func2  daemon/list.go:102
  daemon.(*Daemon).Containers        daemon/list.go:152
```

So the lock taken at `list.go:71` is taken again by `GetExitCode()` at `list.go:102`. Logs in `logs/real/`; environment
and pitfalls in [`real-repo-notes.md`](../../real-repo-notes.md).
