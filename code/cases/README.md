# cases — the reproduced bugs, split into blocking and non-blocking

One directory per bug, named `<repository>-<number>`. Every directory is **self-contained**: description, runnable
code, raw logs and screenshots are all inside it, with no dependency on other directories.

The classification follows the paper's division:

- **blocking** (paper §5) — the process stalls and makes no progress; the observable signal is deadlock/timeout.
- **non-blocking** (paper §6) — the process always finishes; the problem shows only as a data race or a crash partway through, invisible without `-race` or without looking at the crash site.

Counts in the two headings below are **directory counts / bug-point counts**. Two directories hold two bugs each
(`etcd-6873-double-lock/`, `kubernetes-62464-20697/`), which is why the second number is larger. Nine directories are
outside the paper's 41 — five blocking (`boltdb-begin-lock-leak`, `cockroachdb-1cc69980`, `etcd-6873-double-lock`,
`kubernetes-62464-20697`, `moby-0d9e543`) and four non-blocking (`etcd-4997`, `grpc-1546`, `kubernetes-9926`,
`moby-2d21996`). Each of them says so in its own README and none is counted in the 24/41.

## blocking (22 directories / 24 bugs)

| Directory | Bug | Symptom | Verdict (buggy → fixed) | Owner |
|---|---|---|---|---|
| `boltdb-392/` | boltdb#392 | channel wait inside a critical section + RWMutex circular wait | deadlock 10/10 → clean exit | Wu Decheng |
| `boltdb-begin-lock-leak/` | boltdb `defdb743c` (outside the 41) | missing unlock in `beginTx`'s error branch | deadlock → returns `ErrDatabaseNotOpen` | Xu Ruxuan |
| `cockroachdb-1cc69980/` | cockroachdb `1cc69980` (outside the 41) | missing `Unlock` before `break` on the gossip shutdown path | deadlock → clean exit | Wu Decheng |
| `etcd-4033/` | etcd#4033 | `serveChannels()` handles client proposals and `node.Ready()` in one `select`, and `Propose` blocks synchronously | HANG → PASS | Li Zhenwei |
| `etcd-4474/` | etcd#4474 | `replayWAL()` applies a `ConfChange` before the node exists, so restarting on the same waldir dereferences nil | CRASH → CLEAN | Li Zhenwei |
| `etcd-4679/` | etcd#4679 | `Close()` holds `c.mu` while the watcher's exit path needs the same lock | DEADLOCK → CLEAN | Li Zhenwei |
| `etcd-5509/` | etcd#5509 | `acquire()` takes `client.mu.RLock` then `r.mu.Lock`; `reconnect()` takes them in the opposite order | DEADLOCK → CLEAN | Li Zhenwei |
| `etcd-6278/` | etcd#6278 | the election prefix `test` overlaps an existing key `testa`, and `waitDeletes()` waits for a key that never exists | DEADLOCK → CLEAN | Li Zhenwei |
| `etcd-6873-double-lock/` | etcd#6873 + etcd double lock (outside the 41) | `<-donec` inside a critical section; `Sync()` re-enters its own read lock | both deadlock → clean exit | Wu Decheng |
| `etcd-6937/` | etcd#6937 | `bcast()` holds the write lock, then calls `size()`, which takes the read lock | DEADLOCK → CLEAN | Li Zhenwei |
| `grpc-793/` | grpc#793 | second `GracefulStop` self-deadlocks | TIMEOUT ×3 → PASS ×3 | Li Zhenwei |
| `grpc-1293/` | grpc#1293 | deleting an in-flight stream without notification; the caller never gets `StreamError` | FAIL ×3 → PASS ×3 | Li Zhenwei |
| `grpc-1424/` | grpc#1424 | `lbWatcher` leaked, `doneChan` never closed | FAIL ×3 → PASS ×3 | Li Zhenwei, Xu Ruxuan |
| `grpc-1459/` | grpc#1459 | keepalive wake-up token not reset, blocking while holding `t.mu` | TIMEOUT ×3 → PASS ×3 | Li Zhenwei |
| `grpc-1850/` | grpc#1850 | send-quota leak; writing a large message stalls until the deadline | DEADLINE 8/50 → PASS 50/50 | Li Zhenwei |
| `kubernetes-30872/`† | k8s#30872 | calls `HasSynced()` while holding the lock, whose callback takes the same lock | 3/3 timeout → 3/3 return | Li Zhenwei |
| `kubernetes-62464-20697/` | k8s#62464 + k8s#20697 (outside the 41) | double `RLock()`; `defer RUnlock` registered too late | both deadlock → clean exit | Wu Decheng |
| `moby-0d9e543/` | docker@0d9e5436 (outside the 41) | `Stop()` holds the container lock and calls the exported `Kill()`, which locks the same mutex again | TIMEOUT → CLEAN | Zhu Yiming |
| `moby-17176/` | moby#17176 | `cleanupDeletedDevices()` returns early and misses `Unlock` | minimal program times out → acquires the lock | Zhu Yiming |
| `moby-256/`† | moby#256 | reads all of stdout before stderr; the child fills the stderr buffer and both wait | 3/3 timeout → 3/3 complete | Li Zhenwei |
| `moby-27782/`† | moby#27782 | after shutdown, sends one last message to a `Msg` with no consumer | 3/3 timeout → 3/3 return | Li Zhenwei |
| `moby-8909/`† | moby#8909 | calls `GetExitCode()` while holding the lock, which locks the same non-reentrant mutex again | 3/3 timeout → 3/3 return | Li Zhenwei |

† added on 2026-11-21. The forms differ — do not treat them as one thing: `moby-8909` and `moby-256` are
**real-repo** (the upstream function body is executed directly), while `moby-27782` and `kubernetes-30872` are
**minimal**. A real-repo attempt on `moby-27782` did not hold up, so it is not counted in the real-repo column.
Basis and commands are in [`real-repo-notes.md`](real-repo-notes.md).

`etcd-6873-double-lock/` and `kubernetes-62464-20697/` each cover **two** bugs: in the original submission they shared
one Go module and one script set (two files under `internal/bugs/`, one entry point in `cmd/repro`), and splitting them
would break the build and the results directory together, so they are kept as one unit and the directory name spells
out both bugs.

`moby-0d9e543/` and `moby-2d21996/` carry no author line inside the directory, but their attribution is in the commit
trail: both were added by the 2026-11-21 commit "add two cases by Zhu Yiming 1240012557" (committed from the
`Dream1ng318` account), so `results/data/repro_summary.csv` records them as Zhu Yiming's. Neither is counted in the
24/41 (both are outside the paper's set).

## non-blocking (11 directories / 11 items)

| Directory | Bug | Symptom | Verdict (buggy → fixed) | Owner |
|---|---|---|---|---|
| `boltdb-341/` | boltdb#341 | `Close()` does not wait for unfinished write transactions | `Commit` SIGSEGV/panic → commit succeeds after `Close` blocks | Li Zhenwei, Xu Ruxuan |
| `boltdb-7fb06fee/` | boltdb `7fb06fee` | read transactions share the meta page pointer | failure rate 80~100% → 0~10% (10 runs × 3 rounds) | Li Zhenwei |
| `cockroachdb-17112/`† | crdb#17112 | decides inside the lock, reads `mu.files` outside it, so the snapshot and the decision instant disagree | about 210 per 2s → 0 | Li Zhenwei |
| `etcd-4997/` | etcd#4997 (outside the 41) | `consistentIndex` read and written without synchronisation | RACE 20/20 → 0/20 | Wu Decheng |
| `grpc-1546/` | grpc#1111 / PR #1546 (outside the 41) | concurrent `WriteStatus` passes the state check → send on closed channel | FAIL(panic) ×3 → PASS ×3 | Xu Ruxuan |
| `grpc-1667/` | grpc#1667 | `ccBalancerWrapper.subConns` is an unsynchronised map | RACE ×3 → PASS ×3 | Li Zhenwei |
| `grpc-1687/` | grpc#1687 | repeated `WriteStatus` → send on closed channel | FAIL(panic) ×3 → PASS ×3 | Li Zhenwei |
| `kubernetes-36377/`† | k8s#36377 | the store returns a shared pointer, reconcile mutates it directly, readers concurrently access the same map | annotations 1→2 (polluted) → always 1 | Li Zhenwei |
| `kubernetes-9926/` | k8s#9926 (outside the 41) | the global `capabilities` pointer read and written without synchronisation | RACE 20/20 → 0/20 | Wu Decheng |
| `moby-28682/`† | moby#28682 | `select` picks at random when ready and `ctx.Done` are both ready, missing the close-stdin send | misses 85~105/200 → 0/200 | Li Zhenwei |
| `moby-2d21996/` | Moby#16309 (outside the 41) | `volumeStore.Count()` / `List()` read the mutex-guarded map without taking the lock | RACE 4/4 → clean 4/4 — **original package's result, not re-run here** | Zhu Yiming |

† all 3 of these are in **minimal** form with no real-repo evidence: `moby-28682` needs a running containerd, and the
two k8s / crdb ones need a live control plane and cgo + RocksDB respectively. `-race` is unusable on this machine
(`go build -race` passes but the binary fails at startup with `0xC0000139`), so the first 11-21 version judged with
observable invariants. On 2026-11-25 the detector was re-run on an Ubuntu 18.04 VM (`run_race.sh`, 100 rounds each):
`kubernetes-36377` and `cockroachdb-17112` **hit on the first round, 100/100**, and `moby-28682` was **0/100**
(it is not a data race). Reasons and alternatives are in §5 of [`real-repo-notes.md`](real-repo-notes.md); the batch
record is in [`docs/BATCH-11-25.md`](../../docs/BATCH-11-25.md).

`moby-2d21996/` is the **out-of-set** member of this directory, and its README says so explicitly: it is in the 171
master table with `reproduced` blank, and its verdict is Zhu Yiming's own run on Ubuntu 22.04 / Go 1.18.1, not a
re-run by this repository's harness. It is listed for completeness, not counted in the 7/20.

## The Two Done Independently by Two People

`boltdb#341` and `grpc#1424` were each done independently by Li Zhenwei and Xu Ruxuan. The merge rule is **keep both
sets of evidence, choose neither**: each person's logs sit in the same directory with their provenance marked
(`logs/` and `logs/xu/`, or `boltdb_341_*` and `b2_*`), and the README states each side's toolchain and verdict. The
two agree in both phenomenon and conclusion, which makes them a mutual cross-validation.

## Conventions Inside a Directory

| Path | Content |
|---|---|
| `README.md` | symptom, mechanism, fix, verdict criteria, measurements, how to re-run |
| `code/` | trigger program / probe / patch (some cases keep the full project: `cmd/`, `internal/`, `scripts/`) |
| `buggy/`, `fixed/` | the 7 supplementary cases use this two-side layout: one `main.go` per side, built and run separately by the same driver, replacing `code/` |
| `logs/` | raw output from the buggy and fixed sides |
| `results/verdict.txt` | failure counts on both sides + `REPRODUCED` / `NOT REPRODUCED` / `INCONCLUSIVE` |
| `shots/` | terminal screenshots (where available) |
| `run.sh` | runs both sides in one command (`RUNS=10 bash run.sh` changes the round count) |

**Not every case has a `run.sh`** — 23 of the 33 do. The other ten fall into three groups, and each README gives its
own commands:

- **driven by a family script under `scripts/`**: `boltdb-392`, `cockroachdb-1cc69980`, `etcd-6873-double-lock`,
  `kubernetes-62464-20697`, `etcd-4997`, `kubernetes-9926` (`bash scripts/run_experiments.sh`), and `boltdb-341`
  (`bash scripts/run_341_race.sh`);
- **driven in two sides by hand**: `boltdb-begin-lock-leak` and `moby-17176`, where the README lists the exact
  `go run` / `go test` commands for each side;
- **historically recorded only**: `boltdb-7fb06fee`, whose README reports the three-round measurement and the upstream
  test name rather than shipping a driver.

The claims above are checked against the directories themselves, not remembered: `ls code/cases/*/*/run.sh` returns 23
hits.
