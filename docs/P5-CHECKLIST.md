# P5 Detector Evaluation — Checklist of Cases to Test

> Covers Table 8 (paper §5.3, the built-in deadlock detector) and Table 12 (paper §6.3, the `-race` detection rate).
> This document answers exactly two questions: **which bugs to test**, and **what each test measures**.
> The skeleton CSV is `results/data/p5_checklist.csv` (**22 rows** as of 2026-12-02: 13 blocking bug points + 9
> non-blocking; 20 of them carry measurements (19 `done`, 1 `partial`), 2 are `todo`, and the six in-set etcd
> blocking cases are not yet listed at all).
> All paths in this document (`code/cases/...`, `code/harness/...`) are **relative to the repository root**. The older
> `ALL/11-14` layout this file was written in no longer exists; see `docs/MIGRATION.md` for the mapping.

---

## 0. Two Detectors, Each Testing One Thing Only

| Detector | Paper location | What it tests | Criterion | Paper's expectation |
|---|---|---|---|---|
| built-in deadlock detector | Table 8 | Whether the process reaches "all goroutines asleep, with no timer / netpoll able to wake it" | stderr contains `fatal error: all goroutines are asleep - deadlock!` | 2/21 |
| `-race` (TSan) | Table 12 | Whether a data race exists (a happens-before violation) | stderr contains `WARNING: DATA RACE`, with the stack near the bug | 10/20 |

Both are capabilities built into the Go toolchain rather than something we added: the first is `runtime.checkdead()`,
which needs no build flags; the second is `go build -race`.

---

## 1. Verdicts Must Be Split into Four Classes, Not Just "detected / not detected"

This is where P5 is easiest to get wrong. Measured output has three kinds of "no deadlock reported", and they mean
completely different things:

| Observation | Class | Counted | Note |
|---|---|---|---|
| `fatal error: all goroutines are asleep - deadlock!`, exit 2 | **DETECTED** | numerator | the only shape that counts as detection |
| Stalls to an external timeout, process never exits, and no such line | **SILENT_HANG** | denominator | something is still runnable (timer / netpoll / background worker), so `checkdead()` is not satisfied |
| Exits after a normal error / assertion failure / panic / SIGSEGV | **OTHER_FAIL** | denominator | the bug fired, but not in deadlock form; for the detector it is not a detection |
| Exits normally, bug never fired | **INVALID** | not counted | the trial is invalid and must be re-run |

The `-race` side works the same way: only `WARNING: DATA RACE` counts as detection; `FAIL` (an assertion failure),
`panic: send on closed channel`, and failures caused by a timing assertion merely being slowed down are all
OTHER_FAIL and **must not enter the numerator**. The earlier case of `TestDB_Open_InitialMmapSize` always failing
under `-race` was exactly this kind of contamination.

---

## 2. Why real-repo Cases Almost Never Trigger: Timers Are Only the First Layer; "Everything Asleep" Is the Harder One

### 2.1 Timer suppression is a real mechanism

`runtime.checkdead()`'s condition is "**no runnable goroutine, the timers queue empty, and no ready events on the
netpoller**". And `go test -timeout Ns` works precisely via a pending timer — while that timer is outstanding,
`checkdead()` considers the process still wakeable and **will not report a deadlock**; the process hangs until the
timer expires, then the testing framework prints `panic: test timed out after Ns`.

This is not an inference: whoever wrote these cases sidestepped it at the time and said so in source comments:

- `code/cases/blocking/etcd-6873-double-lock/cmd/repro/main.go`:
  > *"we deliberately do NOT use a `time.After()` watchdog here. A pending timer keeps a goroutine runnable, which would suppress Go's 'all goroutines are asleep' deadlock detector."*
- `code/cases/blocking/cockroachdb-1cc69980/cmd/buggy/main.go`:
  > *"By default no watchdog is used, so the exit-2 comes straight from the Go runtime's deadlock detector … Pass `-watchdog` to add an 8s fallback that force-exits 2 if the native detector were somehow suppressed (e.g. by a pending timer)."*

### 2.2 But measurement shows: remove the timers and grpc still triggers nothing

A controlled comparison was run on the VM on 2026-11-18: `grpc-793` ran the test binary bare with `-test.timeout 0`
(outer `timeout` as a safety net); `grpc-1459` additionally replaced the probe's `context.WithTimeout(10s)` with
`context.Background()`, clearing every Go-level timer.

| case | Does the deadlock hold | Goroutines | Detector |
|---|---|---|---|
| grpc-793 | **holds**: `GracefulStop`(server.go:801) and `Serve`(server.go:318) block on the same `Mutex` | 4 | nothing in 25s (SILENT_HANG) |
| grpc-1459 | **holds**: `grpc.invoke` blocks in `Mutex.Lock` | 12 | nothing in 20s (SILENT_HANG) |

793 has only 4 goroutines left and still reports nothing, because the remaining ones sit in `chan receive` / `IO wait`
/ `select` — the runtime considers them still wakeable — and with the listening socket's netpoll waiter the condition
is never satisfied.

### 2.3 So the real explanation is structural

`minimal` reproduction bodies get a stable `exit=2` in 20/20 runs because they **deliberately keep only the two
goroutines fighting over the lock** and cut everything else; a real server program (grpc/etcd/k8s) brings its own
listening socket, transport management goroutines and keepalive tickers, so "every goroutine asleep" is nearly
impossible to reach.

That is the mechanism-level explanation for Table 8's 2/21 — **it is not that the detector is weak, it is that the
criterion requires the whole process to be reduced to the deadlocked goroutines**. The report should say exactly
that, and not frame it as "the tool has a low detection rate".

**Operational conclusion**: Table 8 must be reported as two rows by `kind` (`minimal` 5/5, `real-repo` 1/6), never
merged into 6/13 to be compared against the paper's 2/21.

---

## 3. Which to Test: 13 Blocking Points

Based on the 13 rows actually present in `repro_summary.csv` (11 directories, of which `etcd-6873-double-lock` and
`kubernetes-62464-20697` each hold two bug points).

**The `kind` column is the key distinction introduced here** (by "whether the build links the real repository's
source", not by "how many times it was run"):
- `real-repo` = the build really contains that repository's source (official tests, a `third_party/` snapshot, or a
  self-written main linking the real library). Its detection rate is comparable with the paper.
- `minimal` = the bug's logic reimplemented by hand in stdlib, importing nothing from the original repository. Its
  detection only proves "our reproduction body really deadlocks" and **cannot** support "Go can catch that real
  bug". The two classes must be reported separately, or the argument falls apart under questioning.

Check result: of the 13 blocking points, `real-repo` accounts for 7 (`boltdb-392` using the real v1.3.1 in
`third_party/bolt`, `boltdb-begin-lock-leak`, and the five grpc ones) and `minimal` for 6 (cockroachdb, etcd-6873 ×2,
k8s ×2, moby).

| # | case | Bug point | kind | Go | Trigger command | Status (measured 2026-11-18) |
|---|---|---|---|---|---|---|
| 1 | `boltdb-392` | boltdb#392 | real-repo | 1.26.8 | `./bin/repro -mode=buggy` | ✅ DETECTED 10/10 |
| 2 | `boltdb-begin-lock-leak` | `defdb743c` | real-repo | 1.6.4 | `GOPATH=<gp> go run code/main.go` | ⬜ not yet measured on the detector's terms |
| 3 | `cockroachdb-1cc69980` | `1cc69980` | minimal | 1.26.8 | `./bin/buggy` | ✅ DETECTED 20/20 (rc=2) |
| 4 | `etcd-6873-double-lock` | etcd#6873 (`7618fdd`) | minimal | 1.26.8 | `./bin/repro -bug=etcd6873` | ✅ DETECTED 20/20 |
| 5 | `etcd-6873-double-lock` | double-lock (`ae062a0`) | minimal | 1.26.8 | `./bin/repro -bug=doublelock` | ✅ DETECTED 20/20 |
| 6 | `grpc-793` | grpc#793 | real-repo | 1.10.8 | `./t.bin -test.timeout 0` | ❌ **SILENT_HANG**: deadlock holds (`GracefulStop` server.go:801 ↔ `Serve` server.go:318 contending on the same lock), nothing in 25s |
| 7 | `grpc-1293` | grpc#1293 | real-repo | 1.10.8 | same as above | ❌ **OTHER_FAIL**: the test's own 5s timeout assertion FAILs |
| 8 | `grpc-1424` | grpc#1424 | real-repo | 1.10.8 | same as above | ❌ **OTHER_FAIL**: assertion failure at 0.10s |
| 9 | `grpc-1459` | grpc#1459 | real-repo | 1.10.8 | `./probe.test -test.timeout 0` | ❌ **SILENT_HANG**: deadlock holds (`grpc.invoke` stuck in `Mutex.Lock`), 12 goroutines alive, nothing in 20s |
| 10 | `grpc-1850` | grpc#1850 | real-repo | 1.10.8 | same as above + `-args -only_env=tcp-clear` | ❌ **OTHER_FAIL**: DEADLINE 8/50 |
| 11 | `kubernetes-62464-20697` | k8s#62464 (`double-rlock`) | minimal | 1.26.8 | `./bin/repro -bug=double-rlock` | ✅ DETECTED 20/20 |
| 12 | `kubernetes-62464-20697` | k8s#20697 (`miss-unlock`) | minimal | 1.26.8 | `./bin/repro -bug=miss-unlock` | ✅ DETECTED 20/20 |
| 13 | `moby-17176` | moby#17176 | minimal | to be verified | `go run moby17176.go` | ⬜ not run; the program carries its own lock-wait timeout, expected OTHER_FAIL |

**Measured results split by kind** (these are the numbers that can go into the report):

| kind | Points | DETECTED | SILENT_HANG | OTHER_FAIL | Not run |
|---|---|---|---|---|---|
| `real-repo` | 7 | **1** (boltdb-392) | 2 (grpc-793, 1459) | 3 (grpc-1293, 1424, 1850) | 1 (boltdb-begin) |
| `minimal` | 6 | **5** (cockroachdb, etcd×2, k8s×2) | 0 | 0 | 1 (moby) |

Of the 6 completed `real-repo` points only 1 hits; all 5 measured `minimal` points hit. That gap is no coincidence;
see §2.

---

## 4. Which to Test: the Non-blocking Points, 100 Runs Each

The paper's convention is "100 runs per bug, counting whether it reports within those 100". Most existing records are
3 or 20 runs, so they need topping up, or an explicit declaration that statistics are over N runs with the position
of the first hit recorded.

| # | case | Race shape | kind | Go | Trigger command | Measured (2026-11-18) |
|---|---|---|---|---|---|---|
| 14 | `boltdb-341` | Close does not wait for write transactions → use-after-unmap | real-repo | 1.10.8 | three probes (A as-is / B concurrent Put / C Commit after Close), `go build -race` | ❌ **0/9 detected** (re-run 2026-11-28, `logs/vm-1128/`): three probes × 3 rounds, no `DATA RACE`; probe C SIGSEGVs 3/3 on the buggy side, fixed side 3/3 normal; lifetime issue outside TSan's domain |
| 15 | `boltdb-7fb06fee` | Read transaction shares the `db.meta` pointer | real-repo | 1.10.8 | `go test -race -run=TestParallelTransactions$ -count=20` | ❌ **0/20 detected**: the target race (`db.meta`) never reported; occasional false positive in `testing.(*common).FailNow` |
| 16 | `etcd-4997` | index consistency | minimal | 1.27.3 | `GORACE=halt_on_error=1 ./bin_buggy` | ✅ **100/100**, first_hit=1; race site `ConsistentIndex` ↔ `setConsistentIndex`; fixed 0/20 |
| 17 | `grpc-1667` | concurrent map read/write (`mapassign_fast64`) | real-repo | 1.10.8 | `p4_probe.sh ... 10 30 race` | ✅ **10/10**, first_hit=1; fixed 10/10 PASS |
| 18 | `grpc-1687` | `send on closed channel` | real-repo | 1.10.8 | `go test -race -run=...WriteStatusWrite$` | ❌ **0/3**: all 3 runs panic, 0 DATA RACE reports (order violation outside the domain) |
| 19 | `kubernetes-9926` | capabilities field | minimal | 1.27.3 | `GORACE=halt_on_error=1 ./bin_buggy` | ✅ **100/100**, first_hit=1; race site `Get` ↔ `SetForTests` |
| 20 | `kubernetes-36377` | invariant holds 10/10; `-race` 100/100 | minimal | 1.27.3 | re-run on the VM 2026-11-25 | ✅ **100/100**, first_hit=1 |
| 21 | `cockroachdb-17112` | invariant holds 10/10; `-race` 100/100 | minimal | 1.27.3 | re-run on the VM 2026-11-25 | ✅ **100/100**, first_hit=1 |
| 22 | `moby-28682` | invariant holds 10/10; `-race` 0/100 | minimal | 1.27.3 | re-run on the VM 2026-11-25 | ❌ **0/100**: `select` picks between two ready cases at equal probability and drops the close-stdin send, fully mutex-protected, so no unsynchronised access exists |

**Measured 5/9** (upstream subset 4 measured, 1 detected: `grpc#1667`). Each miss has a concrete mechanism, so this
is not "the tool is broken": `7fb06fee`'s target race was never observed by TSan across 20 rounds (while test-framework
false positives appeared, which shows instrumentation was live); `grpc-1687` is a send after the channel closes, an
order violation, and TSan only looks at happens-before data accesses; `boltdb#341` is a lifetime problem whose crash
precedes any report; `moby-28682` has no unsynchronised access at all.

This direction agrees exactly with the paper's `lib 0/2`, `chan 0/1`.

---

## 5. Existing Infrastructure Can Be Reused; No New Scripts Needed

| Need | What already exists | How to use it |
|---|---|---|
| `-race` + many iterations + RACE verdict | the 8th argument of `code/harness/p4_probe.sh` | pass `race` and 100 for the iteration count: `p4_probe.sh <repo> <fix> . "TestXxx$" <probe_dir> 100 30 race` |
| Three-way recording of deadlock + race + silent hang | `code/cases/blocking/boltdb-392/scripts/race_check.sh` | already produces `results/race_check.txt` (`exit_code / deadlock_reported / data_race_warnings / silent_hang_until_timeout`); use that line as the standard per-case P5 record |
| Batch runs of minimal reproduction programs + detector verdict | `scripts/run_experiments.sh` in `etcd-6873`, `cockroachdb`, `kubernetes-62464` | all already build in `grep "all goroutines are asleep"` and the `rc==2` verdict, and emit CSV |
| Race comparison across dual toolchains | `scripts/run_experiments.sh` in `etcd-4997`, `kubernetes-9926` | already implements go1.26.8 (main) + go1.8.7 (period comparison); just change `N` |

### 5.1 Running grpc blocking entries with timer suppression removed

Do not modify `p4_case.sh` (that would disturb conclusions already committed under P4); use a temporary wrapper:

```bash
# copy the harness with -timeout stripped
sed 's/-timeout "${TMO}s"/-timeout 0/' code/harness/p4_case.sh > /tmp/p4_case_notimer.sh
# outer timeout as a safety net so it cannot really hang
timeout 90 bash /tmp/p4_case_notimer.sh "$REPO" <fix_sha> "TestKeepaliveAwakenDeadlockProbe$" . 1 60
```

Criterion: if the output contains `all goroutines are asleep - deadlock!` it is DETECTED; if it still exits via an
external timeout, record SILENT_HANG (a genuine detector miss).

**This has been run (2026-11-18)**: both 793 and 1459 were SILENT_HANG and did not graduate. The script is kept here
for re-use, not as an unverified hypothesis — the conclusion is in §2.2.

⚠️ Two accompanying caveats:

1. **The harness does not recognise this signal.** `p4_case.sh`'s verdict chain only knows `test timed out` / `ok` /
   `FAIL`, so a deadlock panic falls into `else` and is recorded as `ERROR`. Do not be misled by `SUMMARY error=3` —
   run a separate grep for the real conclusion:

   ```bash
   for f in /tmp/grpc_buggy_iter*.log; do
     grep -q "all goroutines are asleep - deadlock!" "$f" && echo "$f DETECTED" || echo "$f not-detected"
   done
   ```
2. **After `-timeout 0`, a hang relies on the outer net** (the script's inner bound is `timeout $((TMO*3+90))`, and
   when an outer `timeout 90` wraps it the outer one wins). Before running, confirm 90s is enough for the case to
   finish normally, otherwise "slow" will be misjudged as "hung".

### 5.2 Running grpc-1667 for 100 iterations

```bash
bash code/harness/p4_probe.sh "$P4_REPO" a62701e4aa1d276bec70311251d62a478404d63f . \
  "TestBalancerSubConnsMapRaceProbe$" code/cases/non-blocking/grpc-1667/probe 100 30 race
```

Note that `-race` costs 5–20×; 100 runs of a single case may take tens of minutes. On this machine `go run -race`
reports `0xc0000139` (missing runtime DLL), so **it must run on a Linux VM**.

---

## 6. Progress (updated 2026-11-18, with the 11-25 and 11-28 re-runs folded in)

Done:

- ✅ 4 new measurements on the blocking side: 793 / 1293 / 1424 / 1459, all via a bare process with `-test.timeout 0`
- ✅ 5 new measurements on the non-blocking side: grpc-1667 (10/10), etcd-4997 (100/100), kubernetes-9926 (100/100), boltdb-7fb06fee (0/20), grpc-1687 (0/3)
- ✅ the VM's `-race` path verified: both `go1.10.8 -race` and `go1.27.3 -race` work (not on this Windows host)
- ✅ 3 non-blocking cases re-run on the VM on 11-25 (kubernetes-36377, cockroachdb-17112, moby-28682), and boltdb-341 re-run on 11-28 (0/9)

Remaining (by cost/benefit):

1. **Fill in the 8 machine-readable fields of `repro_summary.csv`** (`go_version / build_cmd / trigger_cmd / runs /
   successes / symptom_type / evidence_log / reproduced`) — the P5 data is complete, but without these columns the
   scripts still cannot read it; about half an hour.
2. Complete `boltdb-begin-lock-leak` and `moby-17176` (blocking), and P5 reaches 19/19 on the blocking side.
3. Produce the tables: Table 8 as two rows by kind, Table 12 as one row of 9 with a directional comparison against
   the paper's 10/20.

---

## 7. Four Things the Report Must Declare

1. **Different denominators**: ours are 13 / 9, the paper's 21 / 20. State the acceptance line as "x detected out of
   13, direction consistent", and make no claim of replicating the ratio.
2. **Kinds must not be merged**: a minimal reimplementation being recognised by the detector proves the reproduction
   body is valid, not that the real bug can be detected. The measured gap (minimal 5/5 vs real-repo 1/6) is the
   quantitative evidence for this.
3. **Two numbers cannot sit side by side**: `boltdb-392`'s 10/10 is "the detection rate of one bug itself", while the
   paper's 2/21 is "coverage over the whole set".
4. **`-race` false positives must be excluded**: under Go 1.10.8, `boltdb-7fb06fee` occasionally reports a race
   between `testing.(*common).FailNow` calls — caused by test code calling `t.Fatalf` from several child goroutines,
   with no bolt code in the stack. A verdict must check whether the stack lands in the target function; counting only
   `WARNING: DATA RACE` would let that contamination into the numerator.
