# Concurrency Defect Replication Report: BoltDB and gRPC-Go

**Subject**: concurrency defects from the public dataset `system-pclub/go-concurrency-bugs` accompanying
*Understanding Real-World Concurrency Bugs in Go* (ASPLOS'19)

**Scope**: 2 defects in BoltDB and 2 in gRPC-Go, 4 cases in total.
BoltDB case 01 (a read transaction referencing a shared meta page pointer, fix commit `7fb06fee`) was
completed and submitted separately by another group member and is not included here.

---

## 1. Overview

This experiment selects four concurrency defects from the two projects, BoltDB and gRPC-Go, in the above dataset, and
replicates them with a **buggy-version vs fixed-version, same-program comparison**: the same trigger program (or the
same regression test) is built and run on the buggy commit and on the fixed commit, requiring the former to show an
observable failure and the latter to terminate normally.

The value of that method is establishing causality: observing a crash or deadlock once is not enough to show that the
phenomenon is caused by the target defect; only when the same program and the same build conditions make the version
difference the sole variable can the appearance and disappearance of the failure be attributed to that fix commit.

**Conclusion**: all four defects yielded a valid comparison. Three deviations from the commit messages (or the paper's
description) are stated honestly in section 6.

---

## 2. Results

| # | Application | Defect | Type | Buggy version | Fixed version | Conclusion |
|---|---|---|---|---|---|---|
| 1 | BoltDB | `Close()` does not wait for an in-progress write transaction | non-blocking | close returns in 35.92 µs, then the commit triggers a nil-pointer crash | close blocks 55.24 ms until the transaction ends; commit succeeds | as expected |
| 2 | BoltDB | a missing unlock in the transaction entry's error branch | blocking | `all goroutines are asleep - deadlock!` | returns `ErrDatabaseNotOpen` in 85 ns | defect reproducible; trigger path differs from the commit message |
| 3 | gRPC-Go | `DialContext` leaks an internal goroutine and `doneChan` is never closed | blocking (goroutine leak) | regression test FAIL (`doneChan` not closed within 100 ms) | regression test PASS | contract-level behaviour as expected; boundary in section 6 |
| 4 | gRPC-Go | concurrent `WriteStatus` passes the state check and sends to a closed channel | non-blocking | same test repeated 200 times, 3/3 show `panic: send on closed channel` | 3/3 pass under the same conditions | as expected; verdict depends on repetition |

What all four share: none needs a dedicated detection tool to locate. The Go runtime's deadlock detector, panic
stacks and test assertions are already enough to expose the problem, which agrees with the paper's section 7.

---

## 3. Environment

### 3.1 BoltDB Part

| Item | Configuration |
|---|---|
| OS | WSL2 / Ubuntu 22.04.5 LTS |
| Go version | go1.6.4 linux/amd64 |
| Build mode | GOPATH mode |
| Hardware | 12 cores / 11.7 GB |

Basis for choosing go1.6.4: the two defects sit in the 2014-06 and 2015-05 code snapshots, both older than the
introduction of Go modules. go1.6 (released 2016-02) is the lowest version that can compile both snapshots and still
has a stable `-race` detector on Linux.

### 3.2 gRPC-Go Part

| Item | Configuration |
|---|---|
| OS | WSL2 / Ubuntu 22.04.5 LTS |
| Go version | go1.22.9 linux/amd64 |
| Build mode | module mode (a temporary go.mod is generated) |
| Pinned dependencies | protobuf `1909bc2f`, x/net `1c05540f`, genproto `09f6ed29`, x/text `3bd178b8` (2017-08 point in time) |

The gRPC-Go snapshot likewise predates the go.mod mechanism, but GOPATH mode was not used, for three reasons: the
snapshot depends on 4 external repositories, which under GOPATH mode must be placed by hand and kept mutually
compatible, a much larger surface for error; the latest `golang.org/x/net` has raised its minimum Go requirement to
1.26, so historical versions must be pinned exactly, which module mode does more directly; and the regression test
that comes with the fix commit has no external test-framework dependency, so module mode adds no extra variable.

This difference is one of build mechanism and does not affect the validity of the comparison: the buggy and fixed
versions use exactly the same `go.mod` / `go.sum` / Go version, and the sole variable is the few lines the fix commit
touches (case 3 in `blocking/grpc-1424/notes/source-diff.txt`, case 4 in
`non-blocking/grpc-1546/patches/1546.patch`).

---

## 4. Method

Every defect goes through one uniform flow:

```
① extract the fix commit hash from the dataset
        ↓
② query parents[0].sha through the GitHub API to get the buggy commit
        ↓
③ set up an independent workspace for each of the two snapshots (GOPATH layout for BoltDB, a standalone module directory for gRPC-Go)
        ↓
④ infer the trigger condition from the patch content, then write the trigger program or take the regression test that comes with the fix commit
        ↓
⑤ run the same program on both versions and record the output
```

Step ④ is the core of the flow. The trigger condition is not found by trial and error but inferred from what the patch
changes: if the patch adds a release operation in an error branch, the defect lies in that branch's resource
management; if the patch adds a `defer` closing a channel, the defect is that channel never being closed on an
exception path; if the patch moves the state-flag write inside the critical section, there is a window between check
and write.

The criterion: the buggy version must show an observable failure (one of crash, deadlock or assertion failure) and the
fixed version must complete normally. For defects with an extremely narrow race window, both sides use the same
repetition count, and the number of hits rather than a single result is the criterion.

---

## 5. Defect Analysis and Replication Process

### Case 1 · BoltDB `Close()` does not wait for an in-progress write transaction

**Mechanism.** In the buggy version `Close()` acquires only `metalock` (which guards the meta page) and then tears
down: sets `opened` to `false`, clears the `freelist`, unmaps memory and closes the file. A still-running write
transaction then touches already-cleaned internal state at commit time. The fix has `Close()` additionally acquire
`rwlock` and `mmaplock.RLock`, mutually excluding the write transaction.

**Trigger condition.** Another goroutine calls `Close()` before the write transaction commits.

**Result.** This case uses timing data as the primary criterion; it discriminates better than the crash stack:

```
buggy version: Close returned before the write transaction committed, 35.92µs
          panic: invalid memory address or nil pointer dereference
          bolt.(*Tx).Commit(...)  tx.go:151

fixed version: Close blocks waiting for the write transaction to finish
          commit succeeded, total Close time 55.242242ms
```

Close time rising from 35 µs to 55 ms, the increase being exactly the wait for the write transaction, shows the
mutual exclusion is in effect.

**Implementation note.** The first experiment assumed `Close()` waits for all transactions, and the fixed version
crashed as well. Reading the source confirmed it waits only for write transactions, with read transactions taking no
part in the exclusion; the trigger was adjusted accordingly and the comparison then held.

### Case 2 · BoltDB missing unlock in the transaction entry's error branch

**Mechanism.** After `Close()` has run, `db.opened` is `false`. The transaction entry `beginTx()` sees that state and
enters its error branch, where it performs only `mmaplock.RUnlock()` before returning and omits `metalock.Unlock()`.
The lock is therefore held for good, and any later transaction operation blocks at `metalock.Lock()`. The fix moves the
`metalock` acquisition earlier and adds the release in the error branch.

The defect is a **resource leak on an error-handling path**: the normal path is unaffected; it appears only in an
abnormal state.

**Trigger condition.** Start a transaction again after the database has been closed.

**Result.**

```
fatal error: all goroutines are asleep - deadlock!
github.com/boltdb/bolt.(*DB).beginTx(...)  db.go:349   ← metalock.Lock()
```

The fixed version prints: `2nd Begin(false) returned: database not open`.

The archived logs record 85 ns (`b3_fixed_closed.log`) and 115 ns for the local re-run. Those are single-call readings,
affected by scheduling, and serve only to show the error branch returns immediately, not as a stable performance
metric.

### Case 3 · gRPC-Go `DialContext` leaks an internal goroutine, `doneChan` never closed

**Mechanism.** `DialContext`'s blocking-mode implementation (`clientconn.go`) is:

```go
if cc.dopts.block {
    doneChan := make(chan struct{})
    go cc.lbWatcher(doneChan)
    <-doneChan
}
```

Responsibility for closing `doneChan` falls inside `lbWatcher`. In the buggy version the close appears on only one path:
`doneChan` is closed only after the first connection is successfully established, and that close sits inside the body
of `for addrs := range cc.dopts.balancer.Notify()`. When the balancer closes the `Notify` channel before delivering any
address, the `for range` ends immediately, `lbWatcher` returns, and nobody closes `doneChan`.

Three objects must be distinguished: the `lbWatcher` goroutine itself exits normally and does not leak; what leaks is
the anonymous goroutine `DialContext` starts internally, which blocks forever on `<-doneChan`; and the outer
`DialContext`, having `select { case <-ctx.Done(): ... }`, returns on timeout when the caller set a deadline. The actual
consequence is therefore **one goroutine leaked per timed-out call**, not the caller necessarily hanging forever; only a
blocking call with no deadline waits indefinitely.

**Fix.** Add a `defer` closing `doneChan` at the entry of `lbWatcher` (the `if doneChan != nil` check avoids double
closing against the normal path).

**Trigger condition.** ① `ClientConn` in blocking mode; ② the balancer provides a non-`nil` `Notify()` channel;
③ that channel is closed before any address is delivered. All three are independent of the network environment and
depend on no server, port or timing, so this case's verdict is deterministic.

**Result.**

```
buggy 39c8c386:
--- FAIL: TestClientLBWatcherWithClosedBalancer (0.10s)
    clientconn_test.go:390: lbWatcher with closed balancer didn't close doneChan after 100ms

fixed 4e56696c:
--- PASS: TestClientLBWatcherWithClosedBalancer (0.00s)
ok  	google.golang.org/grpc	0.003s
```

The buggy version's 0.10s is exactly the test's timeout for waiting on `doneChan`; the fixed version's 0.00s shows the
channel is closed as soon as `lbWatcher` returns.

**Reliability of the comparison.** A full-tree diff of the two versions' sources shows differences only in
`clientconn.go` (the 9 `defer` lines above) and `clientconn_test.go` (the 16-line test function added); all other source
is identical, ruling out build or dependency differences as the cause.

**Direct observation (supplementary experiment, 2026-11-19).** The official test calls `cc.lbWatcher(doneChan)`
directly, so it verifies the notification contract and does not measure whether a goroutine really remains after the
caller returns. A separate probe was therefore written
(`code/cases/blocking/grpc-1424/probe/xu_dialcontext_leak_test.go`, identical on both sides, no product code changed)
that goes through the real `DialContext` path and counts directly.

The probe calls no internal function and uses only the public API: it implements a `Balancer` that publishes no
address (`Notify()` returns a non-`nil` channel, `Close()` closes idempotently) and issues a blocking call with
`WithBlock()` + `WithBalancer()`; `lbWatcher`'s second `Notify()` call (i.e. entering the `for range`) is taken as
reaching the target path, after which it polls to confirm the anonymous goroutine has settled on `<-doneChan`, then
cancels the context or waits for the deadline. After cancellation, `DialContext`'s `defer` calls `cc.Close()` and in
turn `balancer.Close()`, matching the real shutdown path. After each call returns it sets a 200 ms observation window
and samples the full goroutine dump at 0 / 50 / 100 / 200 ms.

Timeline (buggy version, `context-cancel`, N=1, in ms, relative to the in-process test start):

| Time | Event |
|---|---|
| 3.27 | `balancer.Start` |
| 3.29 | `Notify #1` (`DialContext` itself) and `Notify #2` (`lbWatcher` entering the `for range`) |
| 4.31 | the probe confirms 1 goroutine parked at `clientconn.go:409` |
| 9.15 | context cancelled |
| 9.16 | `balancer.Close` (`DialContext`'s `defer` → `cc.Close()`) |
| 9.20 | `DialContext` returns `context canceled`; the goroutine is still at 409 |
| 209.20 | observation window ends; still at 409 |

That is: the call has returned, the balancer is closed, `lbWatcher` has exited (the dump shows 0 `lbWatcher` frames),
and only the anonymous goroutine inside `DialContext` remains on `<-doneChan`.

| Trigger mode | N | Side | Target residual stacks per process (3 rounds) | Total goroutines |
|---|---|---|---|---|
| `context-cancel` | 1 | buggy | 1 / 1 / 1 | 2 → 3 |
| `context-cancel` | 1 | fixed | 0 / 0 / 0 | 2 → 2 |
| `context-cancel` | 10 | buggy | 10 / 10 / 10 | 2 → 12 |
| `context-cancel` | 10 | fixed | 0 / 0 / 0 | 2 → 2 |
| `context-deadline` | 1 | buggy | 1 / 1 / 1 | 2 → 3 |
| `context-deadline` | 1 | fixed | 0 / 0 / 0 | 2 → 2 |
| non-blocking control (both sides) | 1, 10 | both | 0 (all 12 processes) | 2 → 2 |

The buggy version's per-call residuals at N=10 are 1, 2, …, 10, in one-to-one correspondence with the number of calls;
the fixed version always shows "1 before the trigger → 0 at window end", showing the `defer` closes `doneChan` as soon
as `Notify` closes. The non-blocking control (no `WithBlock`, actively `Close` after return) is 0 on both sides,
ruling out artefacts from the probe's own goroutines or from balancer cleanup logic.

The stack located at runtime looks like this (buggy version, after the 10th call at N=10):

```
goroutine 21 [chan receive]:
google.golang.org/grpc.DialContext.func3()
	clientconn.go:409 +0x1d3
created by google.golang.org/grpc.DialContext in goroutine 13
	clientconn.go:386 +0x865
```

The function name takes the compiler-generated `DialContext.func3`; the match depends only on source line 409 and the
`DialContext.func` prefix, with no closure index assumed. There are 30 independent processes (2 versions × (2 cancel
levels + 2 noblock levels + 1 deadline level) × 3 rounds); raw dumps, per-call counts and the summary are in
`logs/xu/leak-observation/` and `results/xu/leak-observation/summary.csv`.

It can therefore be confirmed: the official test proves the contract "is `doneChan` closed when `Notify` closes
early?", while this experiment proves that once that contract is broken, **the caller genuinely leaves one blocked
goroutine behind on every return**. The two are at different levels and do not substitute for each other.

### Case 4 · gRPC-Go concurrent `WriteStatus` sending to a closed `writes` channel

**Mechanism.** The handler transport's `WriteStatus` guards the `streamDone` check with one mutex, but releases the lock
immediately after checking, and then sends, closes the channel and sets the flag in three separate steps:

```go
ht.mu.Lock()
if ht.streamDone { ht.mu.Unlock(); return nil }
ht.mu.Unlock()                 // the lock is released here
err := ht.do(func() { ... })   // send the closure to ht.writes
close(ht.writes)               // close the channel
ht.mu.Lock()
ht.streamDone = true           // the flag is set last
ht.mu.Unlock()
```

`streamDone` only becomes true after the channel is closed, so during that window other goroutines still pass the check
and then send to the closed `writes`, triggering `panic: send on closed channel`; if two calls reach the close almost
simultaneously, `close of closed channel` is also possible.

**Fix.** Move `streamDone = true` into the same critical section and delete the trailing write. Later calls see `true`
when they take the lock and never enter the send and close.

**Trigger condition.** Several goroutines end the same stream concurrently and call `WriteStatus` at once. The
official regression test `TestHandlerTransport_HandleStreams_MultiWriteStatus` constructs this condition with 5
goroutines.

**Result.** The race window is very narrow and a single run almost never triggers it: 20 × `-count=1` passed on
both sides (records in `code/cases/non-blocking/grpc-1546/logs/neg_count1.txt`). Repeating the same test 200 times
within a single process makes the comparison hold:

| Side | iter1–3 | Summary |
|---|---|---|
| buggy `cf79c849` | FAIL ×3 | 3/3 `panic: send on closed channel` |
| fixed `22c3f92f` | PASS ×3 | 3/3 PASS |

The three crashes appeared at repetitions 14, 33 and 4 respectively. `200` is a chosen repetition budget, not a
guarantee of triggering: an independent re-test (same official source, `GOPROXY=off`, 200 per round) hit in two of
three rounds (repetitions 8 and 101) and one round ran all 200 without triggering. The case's conclusion is therefore
"under the same test and the same repetition count, a round-by-round comparison across the two sides observes a
difference", neither "one run must crash" nor taking a single round's hit as the criterion.

---

## 6. Deviations from the Commit Messages

Three deviations must be stated honestly.

### Deviation 1: case 2's remap deadlock path cannot be triggered

The fix commit's message is "Fix deadlock on remmap". A stress test designed from that (4 read transactions holding
locks continuously while a write transaction writes 256 KB repeatedly to push the database past the mapping threshold,
completing over 800 writes within 8 seconds) blocked on neither the buggy nor the fixed version.

Source analysis shows that in this snapshot `db.mmap()` acquires only `mmaplock`, while the `metalock` a write
transaction holds is already released before `beginRWTx` returns — it is not held during commit or allocation. The
circular wait in either direction therefore cannot exist.

The fix commit actually corrects several problems; the one deterministically triggerable in this snapshot is the
**missing unlock in the error branch**. The report records the actual replication result and does not repeat the
commit message's wording.

### Deviation 2: case 3's official test verifies the notification contract; goroutine residue is observed directly by the supplementary probe

This case's official test calls `cc.lbWatcher(doneChan)` directly, without going through the whole `DialContext`, so
what it verifies is the notification contract (whether `doneChan` is closed), not the goroutine count. The outer
`DialContext` returns `context deadline exceeded` when the caller sets a deadline, so "goroutine leak" and "caller
blocked forever" must not be conflated.

The first version of the report inferred "the internal anonymous goroutine blocks forever on `<-doneChan`" from code
path analysis alone. The probe added on 2026-11-19 goes through the real `DialContext` and uses a goroutine dump to
locate the goroutine parked on that line directly: the buggy version leaves 1 per call, accumulating to 10 at N=10,
while the fixed version shows 0 under the same inputs and window. The conclusion now has measurement behind it; but the
official test is still a contract test, and the two conclusions sit at different levels.

### Deviation 3: case 4's official test cannot be judged from a single run

Case 4's regression test comes with the fix commit, but its race window is extremely narrow: locally, with
`-count=1` the buggy version passed all 20 times, and the panic only becomes easy to observe after repeating the same
test hundreds of times within one process (measured anywhere from repetition 4 to 128).
The case's criterion is therefore "compare the two sides under the same test and the same repetition count",
not "run once and see whether it crashes". This is also why the defect is worth recording: the test exists, but
executing it conventionally would miss it.

---

## 7. Limitations

- Covers only 4 defects (2 in BoltDB, 2 in gRPC-Go); the conclusions carry no statistical weight and only demonstrate method feasibility;
- The paper counts 171 defects (blocking 85, non-blocking 86), and the public dataset has 169 entries with a traceable fix commit; this report makes no promise that all of them run — actual reproducibility depends on code age, toolchain and external dependencies;
- The paper's tables count 5 defects in BoltDB, of which `boltdb#392` and `boltdb#240` provide no usable fix-commit comparison, so this report excludes them;
- The BoltDB part uses go1.6.4, differing from the Go versions at the time the defects occurred (1.2 / 1.4); the gRPC-Go part compiles 2017-era code with go1.22.9 — neither is the native version of the time;
- Cases 1 and 2 are single runs without repetition statistics; case 3 uses the regression test that comes with the fix commit, i.e. verifying an official fix with an official test, weaker in independence than case 1's self-written trigger program; case 4 also uses the official test but improves verdict stability with a fixed repetition count and keeps the negative result that a single run does not trigger;
- Case 3's goroutine residue has been directly observed by the supplementary probe on 30 independent processes, but the probe covers only the path "the balancer closes `Notify` before any address is delivered" and runs in one local environment (Go 1.22.9 / WSL2); it cannot be used to infer all trigger paths or leak magnitudes in production systems.

---

## 8. Reproduction Steps

The commands in this section are the current personal entry points, run from the repository root. The measurements
reported above retain their historical environment and archived logs. For the pinned container and host kernel,
prerequisites, timing estimates and file-level source inventory, use the
[personal replication guide](../../docs/SEMLIII-README.md).

### 8.1 BoltDB (needs Linux/WSL2 + Go 1.6.4)

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh check
bash scripts/xu_run.sh boltdb  # download four snapshots and verify both buggy/fixed contrasts
```

The personal installer places Go 1.6.4 in `.xu-tools/go1.6.4` by default; `XU_TOOLS_DIR` relocates the installation,
and `XU_GO_BOLT` can select an existing exact-version executable. The unified runner keeps source snapshots, caches
and fresh per-run outputs under `.xu-work/`, overridable with `XU_WORK`. It expects the buggy programs to exit 2 with
their target panic/deadlock and the fixed programs to exit 0 with successful completion. The trigger programs are
`code/cases/non-blocking/boltdb-341/code/main.go` and
`code/cases/blocking/boltdb-begin-lock-leak/code/main.go`.

The lower-level `code/harness/xu_boltdb_setup.sh` and `xu_boltdb_run.sh` remain available for individual sides.
Invoked directly, their workspace defaults to `code/harness/_work` and can be changed with `WORK`. This lower-level
default differs from the unified runner's `.xu-work/`; it is not the recommended isolated rerun entry point.

### 8.2 gRPC-Go (personal module entry / the team's shared driver)

After the personal setup above, cases 3 and 4 use Go 1.22.9 in `.xu-tools/go1.22.9` by default. `GO1424` and `GO1546`
allow an explicit executable override with exact-version checking. Sources are downloaded automatically by commit:

```bash
# case 3: DialContext goroutine leak (official regression test)
bash scripts/xu_run.sh grpc1424

# case 3: goroutine residue observation on the real DialContext path (section 5's supplementary experiment)
bash scripts/xu_run.sh leak

# case 4: concurrent WriteStatus
bash scripts/xu_run.sh grpc1546
```

The underlying drivers download official sources for both sides, check the key files' sha256 and install the test
files before running. The unified entry point assigns source/cache locations and fresh output directories under
`.xu-work/`; it preserves the committed evidence. Exit codes are `0` comparison holds / `2` buggy not reproduced /
`3` fixed or control failed / `4` source, environment, archive or completion problem.
Case 3's archived output is in `code/cases/blocking/grpc-1424/logs/xu/1229/`: buggy 3/3 `FAIL(assert)`, fixed 3/3 `PASS`.

The observation driver copies the same probe to both snapshots and runs the complete 30-process matrix (about
3 minutes excluding first-build/network overhead). The recommended `xu_run.sh leak` command overrides the
lower-level source and output defaults with isolated `.xu-work/` locations. Direct invocation of
`code/cases/blocking/grpc-1424/code/xu-observe-leak.sh` instead defaults to `$HOME/grpc1424-leak/` for sources and the
case's `logs/xu/leak-observation/` and `results/xu/leak-observation/` directories for output. That direct driver refuses
existing output unless `XU_OBS_FORCE=1` is explicitly selected; prefer the isolated entry point when retaining evidence.
The verdict requires the archive records to match the matrix
definition item by item (30 by default, none missing, none extra, none duplicated), the buggy residual = N, the fixed
side 0, the non-blocking control 0, and every call returned; failing any one of these exits non-zero
(`2` not observed / `3` residual on the fixed side or the control / `4` environment problem, call not returned, or
incomplete archive). It also checks successful process exits, OK verdicts, accepted source/probe hashes and the required
logs and dumps; judge-only mode applies the same archive checks. Anomalous or incomplete records do not count as success.

Case 3 has another intra-team cross-validation path: `code/cases/blocking/grpc-1424/run.sh` calls the shared driver
`p4_case.sh`, going through Go 1.10.8 + `GOPATH`. That driver hard-codes `GOROOT=/usr/local/go1.10.8`, and the archived
log's `env.txt` records `uname=Linux 4.15.0-213-generic`, showing that result was produced in a 1.10.8 environment;
this machine's WSL has the same version installed at `/usr/local/go-versions/go1.10.8`, so local re-runs go through the
module entry above, leaving the shared driver untouched.

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh all
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.

Personal contribution statement: Xu Ruxuan (1240011357, GitHub Semliii) implemented
the two BoltDB contrasts, the independent Go 1.22.9 #1424 runner and DialContext
probe, the #1546 reproduction, and the personal deployment/validation path.
Other members' independent results remain attributed to them. The original
measurements above retain their historical environment; fresh runs record their
own environment and do not replace those measurements.
