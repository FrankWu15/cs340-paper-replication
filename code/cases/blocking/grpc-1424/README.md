# grpc#1424 · lbWatcher Leaks inside DialContext, doneChan Never Closes

| Item | Value |
|---|---|
| Class | **blocking** (a blocking Dial without a deadline never returns; with a deadline it returns on timeout but leaves an internal goroutine behind) |
| Repository | `google.golang.org/grpc` |
| buggy commit | `39c8c3866d926d95e11c03508bf83d00f2963f91` |
| Fix commit | `4e56696c6c5a8cd7b711a1eb8936463559361da5` ("Fix a goroutine leak in DialContext (#1424)") |
| Trigger test | `TestClientLBWatcherWithClosedBalancer` (root package, from the patch) |
| Verdict | buggy **FAIL ×3** / fixed **PASS ×3** |
| Owner | Li Zhenwei 1240012318, Xu Ruxuan 1240011357 (each reproduced independently; merged in this directory) |

## Symptom

In blocking mode `DialContext` starts an `lbWatcher` and waits on `<-doneChan`; the responsibility for closing `doneChan`
lies inside `lbWatcher`, but the close appears on only one path. When the balancer is already closed that path is not
taken and `doneChan` never closes.

Three layers have to be kept apart: `lbWatcher` itself exits normally and is not the leak; what actually lingers is the
anonymous goroutine started inside `DialContext`, parked on `<-doneChan`; and the outer `DialContext` has its own
`select { case <-ctx.Done(): ... }`, so a caller that sets a deadline returns on timeout, and only a blocking call
without a deadline waits forever. The official test calls `lbWatcher` directly and verifies the `doneChan` closing
contract; the goroutine residue on the real `DialContext` path is observed separately by the probe under `probe/` (see
below).

```
--- FAIL: TestClientLBWatcherWithClosedBalancer (0.10s)
	clientconn_test.go:390: lbWatcher with closed balancer didn't close doneChan after 100ms
```

The fix commit adds `close(doneChan)` in the watcher's close branch.

## Verdict Criteria

| Side | iter1 | iter2 | iter3 |
|---|---|---|---|
| buggy | FAIL | FAIL | FAIL |
| fixed | PASS | PASS | PASS |

## Evidence

Both members ran it once, so two independent evidence sets are present:

| Source | Path | Note |
|---|---|---|
| Li Zhenwei (`p4_case.sh`, Go 1.10.8) | `logs/` | `summary.txt`, `env.txt`, 3 raw outputs per side |
| Xu Ruxuan (Go 1.22.9, module mode) | `logs/xu/1229/` | official regression test, 3 rounds: buggy `FAIL(assert)`, fixed `PASS` |
| Xu Ruxuan (real DialContext observation) | `logs/xu/leak-observation/` | goroutine dumps of 30 independent processes, per-call counts, timing |
| Xu Ruxuan (observation summary) | `results/xu/leak-observation/summary.csv` | one row per process: residue stack count, return value, exit code |
| Observation probe | `probe/xu_dialcontext_leak_test.go` | identical on both sides, public API only, product code untouched |
| Xu Ruxuan's write-up | `code/xu-case.md` | mechanism, trigger conditions, reliability notes, observation experiment |
| Fix patch | `patches/01-lbwatcher-leak.patch` | upstream commit verbatim |
| Dependency pinning | `notes/` | `go.mod`, `go.sum`, source diff between the two versions, build environment |
| Screenshot | `shots/grpc1424_repro.png` | terminal screenshot |

## Observation Experiment (the Real DialContext Path)

The official test only verifies "is `doneChan` closed when `Notify` closes early". The probe under `probe/` takes the
real `DialContext`: a balancer that never publishes an address enters `for range`, the context is cancelled, and after
the call returns a goroutine dump is taken within a 200 ms window, directly counting the anonymous goroutines parked at
`clientconn.go:409` `<-doneChan`.

| Configuration | buggy residue | fixed residue |
|---|---|---|
| `context-cancel`, N=1, 3 rounds | 1 / 1 / 1 | 0 / 0 / 0 |
| `context-cancel`, N=10, 3 rounds | 10 / 10 / 10 (per call 1→10) | 0 / 0 / 0 |
| `context-deadline`, N=1, 3 rounds | 1 / 1 / 1 | 0 / 0 / 0 |
| non-blocking control, N=1 and 10, 3 rounds each | 0 | 0 |

The call returning, `balancer.Close` and `lbWatcher` exiting all happen before the observation window; only the
anonymous goroutine remains on `<-doneChan`, and `lbWatcher`'s stack count inside the window is 0, verifiable straight
from the dump.

The verdict requires five things at once: the archive record and the matrix definition line up exactly (30 rows by
default — none missing, none extra, none duplicated), the defective build's residue = N, the fixed build's = 0, the
non-blocking control's = 0, and all N calls of every process returned. Any failure gives a non-zero exit (`2` nothing
observed / `3` residue in the fixed build or the control / `4` environment problem, a call that did not return, or an
incomplete archive); an empty directory or a missing round is never judged as success.

## Re-run

```bash
bash run.sh                        # 3 iterations × 60s; Go 1.10.8 + GOPATH mode
bash code/xu-run-1229.sh 3 60      # Go 1.22.9 + module mode (official regression test)
bash code/xu-observe-leak.sh       # Go 1.22.9 + module mode (goroutine residue observation, about 3 minutes)
```

Xu Ruxuan's setup (Go 1.22.9 + module) is documented in `code/xu-case.md` and `notes/env.md`; it is an independent
path from `run.sh` above.

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh grpc1424
bash scripts/xu_run.sh leak
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.
