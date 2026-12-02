# moby#0d9e543 — `Stop()` Holds the Lock and Calls `Kill()`, Re-entering the Same Mutex and Self-Locking

## Metadata

| Item | Value |
|---|---|
| Paper uid | `docker@0d9e5436` (note: `@`-separated, all lowercase; normalize before joining) |
| Behaviour class | blocking (paper's `cause_group = shared_memory`) |
| Fix commit | `0d9e54367f7bf7da9670de723d533eaa920868c8` |
| buggy version | `9c3d2b6a4ed46eb3549416ceffd61683ad0a8efe` (fix's parent commit) |
| Real source file | `container.go` (2013-era moby, package at repository root) |
| Paper set | **not in the 41-bug reproduction set** (inside the 171-bug master table, `reproduced` field empty) |
| Original package environment | Go version not recorded; source dated 2013-04 |
| Reproduction form | minimal reproduction (a stdlib simulation of the locking structure), not a full Docker service |

## 1 Symptom

After the container stop times out, `Stop()` takes the forced path and calls `Kill()`, while `Kill()` wants the same
container state lock — `sync.Mutex` is not reentrant, so the calling goroutine blocks forever. The observable is the
"force-kill the container" step hanging, with the process making no further progress.

## 2 Mechanism

`Stop()` holds the `container state mutex` for its whole body, and the timeout branch calls the **exported** `Kill()`:

```go
// Stop() already holds c.mu
if err := container.WaitTimeout(10 * time.Second); err != nil {
    log.Printf("Container %v failed to exit within 10 seconds of SIGTERM - using the force", container.Id)
    if err := container.Kill(); err != nil {   // ← Kill() locks c.mu again inside
        return err
    }
}
```

The first thing `Kill()` does is `c.mu.Lock()` (`code/moby_0d9e543.go:22-25` keeps that structure):

```go
func (c *Container) Kill() error {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.kill()
}
```

Second lock acquisition by the same goroutine → permanent block. The fix replaces it with the internal `kill()`, which
takes no lock.

## 3 Fix

Upstream changes a single line (`results/source_comparison/container.diff`):

```diff
-		if err := container.Kill(); err != nil {
+		if err := container.kill(); err != nil {
```

`kill()` is an internal method taking no lock, so it cannot re-enter.

## 4 Verdict Criteria (**the two sides use different evidence; they must not be conflated**)

This case has two programs, each answering a different question:

| Program | Answers | Verdict |
|---|---|---|
| `code/moby_0d9e543.go` | will this locking structure hang `Stop()` | buggy: the 2s watchdog fires and prints `Operation timed out after 2 seconds (lock blocked)`; fixed: prints `Result: Completed successfully` |
| `detector/runtime_deadlock.go` | can Go's built-in detector catch this bug's shape | prints `fatal error: all goroutines are asleep - deadlock!`, exit 2 |

⚠️ **Why two separate programs are mandatory**: `runCase()` in `code/moby_0d9e543.go` contains
`case <-time.After(2 * time.Second)`. That pending timer makes `runtime.checkdead()` believe "the process might still be
woken up", so **the built-in detector never fires**. Hence the version with a watchdog can only supply TIMEOUT evidence,
and DEADLOCK evidence can only come from `detector/runtime_deadlock.go` — where the main goroutine calls `mu.Lock()` twice
in a row with no timer and no background goroutines, the only conditions under which it holds.

This is not a defect of this case but the general phenomenon P5 already quantified: the "cleaner" a `minimal`
reproduction body, the easier the detector catches it, while real service processes are almost never caught (see
`docs/P5-CHECKLIST.md` §2). When writing the report these two pieces of evidence must be cited separately, and the
detection from `detector/runtime_deadlock.go` must not be counted as "this Docker bug was detected".

### 4.1 Measurement (rechecked on this machine, 2026-11-21)

Go 1.27.3 windows/386, `./run.sh` exit code 0:

| Item | Result |
|---|---|
| `code/moby_0d9e543.go` buggy side | `Operation timed out after 2 seconds (lock blocked)` — **TIMEOUT** |
| `code/moby_0d9e543.go` fixed side | `[kill] Executing internal kill without acquiring the lock` → `Completed successfully` — **CLEAN** |
| `detector/runtime_deadlock.go` | `fatal error: all goroutines are asleep - deadlock!`, stack top `sync.(*Mutex).Lock` ← `main.main`, **exit 2** |

Full output in `logs/repro.log`, `logs/detector.log`, `logs/verdict.txt`.

## 5 How to Re-run

```bash
cd code/cases/blocking/moby-0d9e543
./run.sh
```

Outputs: `logs/repro.log`, `logs/detector.log` (full output of both sides), `logs/verdict.txt`
(`repro=... detector=...`).

## 6 Fidelity Notes and Boundaries

- `code/moby_0d9e543.go` and `detector/runtime_deadlock.go` are the two files from the original package's `reproduction_code/`, **with filenames and contents unchanged word for word**; only their directory was adjusted.
- What it reproduces is the **locking call chain** `Stop()→Kill()→mu.Lock()`, not a full Docker container lifecycle: no containerd, no real process, no 10s timeout wait.
- **The full Docker test suite was not executed**: 2013-era moby depends on legacy system dependencies and container infrastructure, beyond a single machine's scope. The original package's `test_summary.txt` item 4 also records `NOT RUN`.
- **Upstream has no targeted regression test**: the original package checked `container_test.go` and found no case covering this deadlock scenario (`NO DEDICATED REGRESSION TEST FOUND`). So this case can only be judged by a self-built minimal program and cannot use an official test for the buggy/fixed contrast — unlike cases such as `grpc-793` where "the patch ships its own test"; the report must note this.
- The original English notes and experimental results are kept unchanged in `logs/original-README.md` and `logs/raw-test-summary.txt`.
