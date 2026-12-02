# Case 01: Goroutine Leak in DialContext Causes Permanent Blocking

## Basic Information

| Item | Value |
|---|---|
| Application | gRPC-Go |
| Dataset path | `blocking-bugs/grpc-go/4e56696c6c5a8cd7b711a1eb8936463559361da5.txt` |
| Type | blocking (goroutine leak) |
| Fix commit | `4e56696c6c5a8cd7b711a1eb8936463559361da5` (2017-08-04) |
| Commit message | Fix a goroutine leak in DialContext (#1424) |
| Defective version | `39c8c3866d926d95e11c03508bf83d00f2963f91` (the fix commit's parent) |
| Trigger test | `TestClientLBWatcherWithClosedBalancer` (added by the fix commit) |

## Defect Mechanism

`DialContext`'s blocking-mode implementation looks like this (`clientconn.go:406-410`):

```go
if cc.dopts.block {
    doneChan := make(chan struct{})
    go cc.lbWatcher(doneChan)
    <-doneChan
}
```

Responsibility for closing `doneChan` lies inside `lbWatcher`. In the defective version the close appears on only one
path:

```go
for _, a := range add {
    var err error
    if doneChan != nil {
        err = cc.resetAddrConn(a, true, nil)
        if err == nil {
            close(doneChan)
            doneChan = nil
        }
    }
}
```

That is: **`doneChan` is closed only after the first connection has been established successfully**. The close sits
inside the body of the loop `for addrs := range cc.dopts.balancer.Notify()`.

When the balancer closes the `Notify` channel before any address is delivered, `for range` ends immediately, `lbWatcher`
returns straight away, and nobody closes `doneChan`.

Two objects have to be kept apart — earlier analysis conflated them:

- the `lbWatcher` goroutine itself **exits normally** and is not leaked;
- what leaks is the anonymous goroutine inside `DialContext`. Its structure is `go func() { ...; <-doneChan; ... }()`, with the outer layer waiting on `ctx.Done()` or `waitC` via `select`. After a timeout, `DialContext` returns while that anonymous goroutine stays blocked on `<-doneChan` forever.

So every `DialContext` call that "times out with the balancer closing early" leaks one goroutine, holding its stack and
associated objects.

## How It Is Fixed

A `defer` is added at the entry of `lbWatcher`:

```go
defer func() {
    if doneChan != nil {
        close(doneChan)
    }
}()
```

The `if doneChan != nil` check is necessary: on the normal path the close already sets `doneChan` to `nil`, and this
avoids a double-close panic.

## Trigger Conditions

1. The `ClientConn` is in blocking mode (`cc.dopts.block == true`);
2. the balancer provides a non-`nil` `Notify()` channel;
3. that channel is closed before any address is returned.

None of the three depends on the network environment, a server, a port or timing, so this case's verdict is
deterministic.

## Experimental Results

| Version | Result | Duration |
|---|---|---|
| Defective `39c8c386` | `FAIL`: `lbWatcher with closed balancer didn't close doneChan after 100ms` | 0.10s |
| Fixed `4e56696c` | `PASS` | 0.00s |

Raw output is in the repository at `../logs/xu/grpc_buggy.log` and `../logs/xu/grpc_fixed.log`.

```
=== RUN   TestClientLBWatcherWithClosedBalancer
    clientconn_test.go:390: lbWatcher with closed balancer didn't close doneChan after 100ms
--- FAIL: TestClientLBWatcherWithClosedBalancer (0.10s)
```

```
=== RUN   TestClientLBWatcherWithClosedBalancer
--- PASS: TestClientLBWatcherWithClosedBalancer (0.00s)
ok  	google.golang.org/grpc	0.003s
```

The defective version takes 0.10s, exactly the test's timeout for waiting on `doneChan`; the fixed version takes 0.00s,
showing the channel is closed as soon as `lbWatcher` returns.

## Reliability of the Contrast

A whole-tree comparison of the two versions' sources shows only two differing files:

```
Files .../clientconn.go ... differ
Files .../clientconn_test.go ... differ
```

`clientconn.go`'s difference is the 9-line `defer` above; `clientconn_test.go`'s is the 16-line test function added. All
other source is identical, ruling out "the build method or a dependency difference caused the result". The full diff is
in `../notes/source-diff.txt`.

## Note on What the Verdict Establishes

The official regression test calls `cc.lbWatcher(doneChan)` directly rather than the complete `DialContext` path, so
**it verifies the notification contract (whether `doneChan` is closed), not the goroutine count directly**.

The supplementary experiment below now measures the separate consequence through real public-API `DialContext`
calls. After cancellation or a deadline returns control to the caller, goroutine dumps show the buggy helper still
blocked on `doneChan`; the fixed side and non-blocking controls have no residual target stack. The complete matrix
contains 30 independent processes. The notification assertion and the post-return residue measurement are distinct
layers of evidence; the latter is no longer based only on code-path inference.

## Re-running (Go 1.22.9 + module)

From the repository root, use the personal setup and isolated runner:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh check
bash scripts/xu_run.sh grpc1424  # official regression test, 3 rounds per side
bash scripts/xu_run.sh leak      # real DialContext observation, 30 processes
```

The installer uses `.xu-tools/go1.22.9` by default; `XU_TOOLS_DIR` can relocate the toolchains. The runner writes fresh
results and source workspaces under `.xu-work/`, overridable with `XU_WORK`. See the
[personal replication guide](../../../../../docs/SEMLIII-README.md) for the pinned container/kernel and prerequisites.

The lower-level official-test driver remains `bash code/cases/blocking/grpc-1424/code/xu-run-1229.sh 3 60`
(`iters`, `timeout`). Invoked directly, it downloads sources to `$HOME/grpc1424/{buggy,fixed}`; the isolated runner
overrides that location. It verifies `clientconn.go`, installs the identical official test and module files on both
sides, and expects buggy `FAIL(assert)` times three and fixed `PASS` times three. Set `XU1424_LOGDIR` to a fresh output
directory when using this lower-level driver directly to preserve existing evidence.

Exit codes remain 0 for a confirmed contrast, 2 for no buggy effect, 3 for a failed fixed/control side, and 4 for a
source, build, environment or archive problem.

This round's archived logs are in `../logs/xu/1229/`: buggy hit 3/3 and fixed passed 3/3, with `env.txt` recording the
sha256 of both sides' `clientconn.go`, test file and dependency files.

The sibling `run.sh` is the other path — Go 1.10.8 + GOPATH, relying on the group's shared driver `p4_case.sh`; the two
do not substitute for each other: `run.sh`'s output is the group's cross-validation, and this script is an independent
re-run in a personal module environment.

## Goroutine Residue Observation on the Real DialContext Path (2026-11-19)

### The Question to Answer

The official regression test `TestClientLBWatcherWithClosedBalancer` calls `cc.lbWatcher(doneChan)` directly and verifies
the notification contract "is `doneChan` closed when `Notify` closes early". It does not go through `DialContext` and
does not count goroutines. So whether "a goroutine waiting on `doneChan` remains inside the library after the caller
returns" had only been inferred from source; this experiment adds direct observation.

### Design Points

- The probe `probe/xu_dialcontext_leak_test.go` sits in `package grpc_test`, uses the public API only, and an identical copy is placed in each side's source tree with not one line of product code changed.
- The probe implements a balancer that publishes no address: `Notify()` returns a non-`nil` channel that sends no address, and `Close()` closes it idempotently with `sync.Once`. The close is triggered by the connection lifecycle (`DialContext`'s `defer` → `cc.Close()` → `balancer.Close()`) rather than by touching library internals.
- `lbWatcher`'s second call to `Notify()` (the first comes from `DialContext` itself) means it has entered `for range`. From then on `runtime.Stack` is polled until the anonymous goroutine is confirmed parked at `<-doneChan` on `clientconn.go:409`, and only then is the cancel fired — avoiding the false negative of "cancelled too early, goroutine not started yet".
- A 200 ms observation window follows each call, sampled at 0 / 50 / 100 / 200 ms to allow normal cleanup to finish; both the window length and all sample values are recorded in `metrics.json`.
- Counting counts only goroutine blocks (blocks starting with `goroutine `), so `created by ...` lines are not counted as a goroutine. The target stack matches on "the `DialContext.func` prefix + `clientconn.go:409`", without assuming a compiler-generated closure number (measured as `DialContext.func3`).
- Each configuration runs in its own process, so exiting the process reclaims the defective version's residue and cannot pollute the next round.

### Timeline (buggy, context-cancel, N=1, in ms)

```
 3.27  balancer.Start
 3.29  Notify #1 (DialContext) / Notify #2 (lbWatcher enters range)
 4.31  probe confirms 1 goroutine parked at clientconn.go:409
 9.15  cancel(ctx)
 9.16  balancer.Close  <- DialContext's defer calls cc.Close()
 9.20  DialContext returns context canceled   [the goroutine is still at 409]
209.20 observation window ends                 [still at 409]
```

`lbWatcher` has exited (its stack count in the dump is 0), the `balancer` is closed, the call has returned, and only the
anonymous goroutine inside `DialContext` remains on `<-doneChan`:

```
goroutine 21 [chan receive]:
google.golang.org/grpc.DialContext.func3()
	clientconn.go:409 +0x1d3
created by google.golang.org/grpc.DialContext in goroutine 13
	clientconn.go:386 +0x865
```

### Results

| Trigger | N | Side | Target residue stacks (3 rounds) | Total goroutines |
|---|---|---|---|---|
| context-cancel | 1 | buggy | 1 / 1 / 1 | 2 → 3 |
| context-cancel | 1 | fixed | 0 / 0 / 0 | 2 → 2 |
| context-cancel | 10 | buggy | 10 / 10 / 10 | 2 → 12 |
| context-cancel | 10 | fixed | 0 / 0 / 0 | 2 → 2 |
| context-deadline | 1 | buggy | 1 / 1 / 1 | 2 → 3 |
| context-deadline | 1 | fixed | 0 / 0 / 0 | 2 → 2 |
| non-blocking control | 1, 10 | both | 0 (all 12 processes) | 2 → 2 |

- buggy with N=10 shows per-call residue of 1, 2, …, 10, one-for-one with the call count, not merely "the total grew".
- fixed is always "1 before the trigger → 0 at window end": `lbWatcher`'s `defer` closes `doneChan` right after `Notify` closes, and the anonymous goroutine exits with it.
- The non-blocking control (no `WithBlock`, explicit `Close` after return) is 0 on both sides, showing the residue comes from neither the probe's own goroutines nor the balancer's cleanup logic.

### Boundaries

- Only the path "the balancer closes `Notify` before any address is delivered" is covered.
- Single machine, single process, Go 1.22.9 / WSL2 environment; N goes only up to 10 — mechanism verification, not a statistical study.
- A single `go test` with `-count=1` runs one test; the "N" here is the number of sequential `DialContext` calls within one process, not test repetitions.

### Re-running and Artifacts

```bash
bash code/xu-observe-leak.sh          # about 3 minutes, 30 independent processes
```

The verdict requires five things at once: the archive record lines up with the matrix definition (30 rows by default —
none missing, none extra, none duplicated), buggy residue = N, fixed = 0, non-blocking control = 0, and all N calls of
every process having returned. Exit code `0` holds / `2` nothing observed / `3` residue in fixed or the control / `4`
environment problem, a call that did not return, or an incomplete archive. An existing archive need not be re-run:
`XU_OBS_JUDGE_ONLY=1 bash code/xu-observe-leak.sh` recomputes only the summary and verdict (without overwriting the
archive's `summary.txt`; when the archived round count is not the default 3, specify it with `XU_OBS_ROUNDS`).

Source preparation reuses `xu-run-1229.sh` (in the dedicated directory `$HOME/grpc1424-leak/`) and does not overwrite
`logs/xu/1229/`. Artifacts:

- `../logs/xu/leak-observation/<side>/<mode>/N<n>/round<r>/`: `metrics.json`, `env.json`, `stdout.log`, the full goroutine dump (two copies each for the first two and the last call of every round)
- `../logs/xu/leak-observation/env.txt`: toolchain, both sides' commit hashes and key file sha256
- `../results/xu/leak-observation/summary.csv`: one row per independent process

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh grpc1424
bash scripts/xu_run.sh leak
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../../../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.
