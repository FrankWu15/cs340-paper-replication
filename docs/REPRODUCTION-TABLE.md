# Reproduction Status Table (CS340)

> Sources: `data/repro_targets.csv` (the paper's 41 targets) × `results/data/repro_summary.csv` (35 rows over 33 case
> directories), intersected. First generated 2026-11-22 after `a4eccbd`; **content updated through 2026-11-28**
> (the 11-25 detector batch and the 11-28 `boltdb#341` re-run), so the dates in the body can be later than the
> generation date of the first draft. If a number here disagrees with the CSV, the CSV wins.
> The recomputation procedure is in "Definitions" at the end; every number here can be recomputed from it.

---

## In One Line

**24 of the 41 targets reproduced (59%)**: blocking 17/21 (81%), non-blocking 7/20 (35%).

---

## 1. By Application

| Application | Paper targets | Reproduced | Coverage | Not done |
|---|---:|---:|---:|---:|
| etcd | 13 | 6 | 46% | 7 |
| grpc-go | 10 | 7 | 70% | 3 |
| boltdb | 4 | 3 | 75% | 1 |
| docker | 8 | 5 | 63% | 3 |
| kubernetes | 4 | 2 | 50% | 2 |
| cockroachdb | 2 | 1 | 50% | 1 |
| **Total** | **41** | **24** | **59%** | **17** |

## 2. By Type

| Type | Paper targets | Reproduced | Coverage | Not done |
|---|---:|---:|---:|---:|
| blocking | 21 | 17 | 81% | 4 |
| non-blocking | 20 | 7 | 35% | 13 |
| **Total** | **41** | **24** | **59%** | **17** |

The gap is mostly in non-blocking: 9 of the 13 undone fall in that class, because race-type bugs depend on `-race`
reproducing them under a particular version combination, while on this machine any `-race` binary aborts at startup
with `0xC0000139` (missing race-runtime DLL).

---

## 3. The 24 Reproduced

| # | Directory | Bug | Type | Verdict (buggy → fixed) | Owner |
|---:|---|---|---|---|---|
| 1 | `etcd-4033` | etcd#4033 | blocking | HANG → PASS | Li Zhenwei 1240012318 |
| 2 | `etcd-4474` | etcd#4474 | blocking | CRASH → CLEAN | Li Zhenwei 1240012318 |
| 3 | `etcd-4679` | etcd#4679 | blocking | DEADLOCK → CLEAN | Li Zhenwei 1240012318 |
| 4 | `etcd-5509` | etcd#5509 | blocking | DEADLOCK → CLEAN | Li Zhenwei 1240012318 |
| 5 | `etcd-6278` | etcd#6278 | blocking | DEADLOCK → CLEAN | Li Zhenwei 1240012318 |
| 6 | `etcd-6937` | etcd#6937 | blocking | DEADLOCK → CLEAN | Li Zhenwei 1240012318 |
| 7 | `grpc-1293` | grpc#1293 | blocking | FAIL ×3 → PASS ×3 | Li Zhenwei 1240012318 |
| 8 | `grpc-1424` | grpc#1424 | blocking | FAIL ×3 → PASS ×3 | Li Zhenwei 1240012318 / Xu Ruxuan 1240011357 |
| 9 | `grpc-1459` | grpc#1459 | blocking | TIMEOUT ×3 → PASS ×3 | Li Zhenwei 1240012318 |
| 10 | `grpc-1667` | grpc#1667 | non-blocking | RACE ×3 → PASS ×3 | Li Zhenwei 1240012318 |
| 11 | `grpc-1687` | grpc#1687 | non-blocking | FAIL ×3 (panic: send on closed channel) → PASS ×3 | Li Zhenwei 1240012318 |
| 12 | `grpc-1850` | grpc#1850 | blocking | DEADLINE 8/50 → PASS 50/50 | Li Zhenwei 1240012318 |
| 13 | `grpc-793` | grpc#793 | blocking | TIMEOUT ×3 → PASS ×3 | Li Zhenwei 1240012318 |
| 14 | `boltdb-341` | boltdb#341 | non-blocking | Commit SIGSEGV/panic → Commit succeeds after Close blocks | Li Zhenwei / Xu Ruxuan |
| 15 | `boltdb-392` | boltdb#392 | blocking | deadlock 10/10 → clean exit | Wu Decheng 1240012684 |
| 16 | `boltdb-7fb06fee` | boltdb@7fb06fee | non-blocking | failure rate 80~100% → 0~10% | Li Zhenwei 1240012318 |
| 17 | `moby-17176` | moby#17176 | blocking | lock-wait timeout → lock acquired | Zhu Yiming 1240012557 |
| 18 | `moby-256` | moby#256 | blocking | DEADLOCK 3/3 → OK 3/3 | Li Zhenwei 1240012318 |
| 19 | `moby-27782` | moby#27782 | blocking | DEADLOCK 3/3 → OK 3/3 | Li Zhenwei 1240012318 |
| 20 | `moby-28682` | Moby#28682 | non-blocking | BUG 3/3 (85~105/200 missed sends) → OK 3/3 | Li Zhenwei 1240012318 |
| 21 | `moby-8909` | moby#8909 | blocking | DEADLOCK 3/3 → OK 3/3 | Li Zhenwei 1240012318 |
| 22 | `kubernetes-30872` | kubernetes#30872 | blocking | DEADLOCK 3/3 → OK 3/3 | Li Zhenwei 1240012318 |
| 23 | `kubernetes-36377` | kubernetes#36377 | non-blocking | BUG 3/3 (annotations 1→2) → OK 3/3 | Li Zhenwei 1240012318 |
| 24 | `cockroachdb-17112` | cockroachdb#17112 | non-blocking | BUG 3/3 (about 210 times/2s) → OK 3/3 | Li Zhenwei 1240012318 |

> Rows 8 and 14 are the same bug done independently by two members; both evidence sets are kept, neither is dropped.

---

## 4. The 17 Not Reproduced

| Application | Bug | Type | Status |
|---|---|---|---|
| etcd | etcd#5199 | blocking | not started |
| etcd | etcd#5349 | blocking | not started |
| etcd | etcd#4876 | non-blocking | not started (this issue has 4 patch variants; one may be picked) |
| etcd | etcd#7816 | non-blocking | not started |
| etcd | etcd#3593 | non-blocking | **attempted, not reproduced** (negative result archived) |
| etcd | etcd#8183 | non-blocking | **attempted, not reproduced** |
| etcd | etcd#3060 | non-blocking | **attempted, not reproduced** |
| grpc-go | grpc#639 | blocking | not started |
| grpc-go | grpc#1662 | non-blocking | not started |
| grpc-go | grpc#1803 | non-blocking | not started |
| boltdb | boltdb#240 | blocking | not started |
| docker | moby#22940 | non-blocking | not started |
| docker | moby#22985 | non-blocking | not started (the loop-variable capture case in the paper's Fig 8) |
| docker | moby#27037 | non-blocking | not started |
| kubernetes | kubernetes#26407 | non-blocking | not started |
| kubernetes | kubernetes#49404 | non-blocking | not started |
| cockroachdb | cockroachdb#19962 | non-blocking | not started |

`etcd#3593` / `#8183` / `#3060` are not "not done" but "done without success": the patches fix a fragile race in the
tests or initialisation themselves, and 1–100 `-race` rounds produced 0 reports; the raw logs are in
`results/attempts-11-21/logs/`. Such **negative results still count as work done**, but by definition cannot enter
the numerator.

---

## 5. Definitions

**Where 41 comes from.** `data/repro_targets.csv` has 44 rows, which deduplicate to 41 by `uid`. The 3 extra rows are
`etcd#4876` — one issue with 4 distinct fix commits (3 `shared_memory` + 1 `message_passing`) — a multi-patch variant
in the artifact's original labelling. **The rows cannot be deleted** (that would lose cause_group information); the
count treats it as 1 by uid.

**Where 24 comes from.** Intersecting the 35 rows in `repro_summary.csv` (33 directories) with the 41 targets by bug number or `uid` — one target, `boltdb@7fb06fee`, has no `BugID` in the artifact and is matched by `uid`.
`repro_summary.csv` originally held only 27 rows; the 6 etcd cases from the 11-18 and 11-21 batches sat separately in
`repro_summary_1118.csv` / `repro_summary_1121.csv` and were merged on 2026-11-22. Another 11 bug points, in 9 directories, fall outside the
41 (`defdb743c`, `1cc69980`, etcd#6873, etcd double-lock, k8s#62464, #20697, etcd#4997, grpc#1546, k8s#9926,
docker `0d9e543`, Moby#16309) and **must not be counted in the numerator**.

**The form is not uniform.** Of the 24, two reproduction forms exist and must be stated separately in the report and
presentation:

- **real-repo** (the upstream function body runs as-is): `boltdb-392`, grpc 793/1293/1424/1459/1850,
  `etcd-4033`/`4474`/`6278`, `moby-8909`, `moby-256`, `boltdb-341`, `boltdb-7fb06fee`, `grpc-1667`,
  `grpc-1687` — **15** cases.
- **minimal** (call sequence reconstructed from the patch, rewritten in the standard library): `etcd-4679`/`5509`/`6937`,
  `moby-27782`, `moby-28682`, `kubernetes-30872`, `kubernetes-36377`, `cockroachdb-17112`, `moby-17176` — **9** cases.

The five cases that used to be unlabelled are now settled from the case directories themselves, and the verdicts
match the `kind` column of [`P5-CHECKLIST.md`](P5-CHECKLIST.md):

| Case | Form | Evidence in the repository |
|---|---|---|
| `boltdb-341` | real-repo | `code/cases/non-blocking/boltdb-341/code/main.go` imports `github.com/boltdb/bolt` and drives the real `Close` / `Update` path (the patch's own test proved ineffective, hence three probes) |
| `boltdb-7fb06fee` | real-repo | the case runs the repository's own `TestParallelTransactions` in the real checkout (`cd $GOPATH/src/github.com/boltdb/bolt`, `go test -race`) |
| `grpc-1667` | real-repo | `run.sh` calls `code/harness/p4_probe.sh` with `$HOME/gopath/src/google.golang.org/grpc` at `a62701e4`; the probe is `package grpc_test` |
| `grpc-1687` | real-repo | `run.sh` calls `code/harness/p4_case.sh` on the real grpc tree at `c6b46087`, running the official `transport` test |
| `moby-17176` | minimal | the reproduction body is a hand-written `Reproduction code/moby17176.go`; the official Docker regression test was executed alongside as corroboration, not as the measurement |

For detector bookkeeping this matters: the four real-repo non-blocking cases are exactly the "upstream subset of 4"
in Table 12 (`grpc#1667` the only one that reports a race), and `moby-17176` adds to the minimal blocking side.

What minimal proves is "this call sequence deadlocks / reads dirty state", not "the upstream program, when really run,
fails in the same way". That boundary bears directly on the two tables below; do not mix the classes.

**The denominators of the two detector tables did not grow with the case count.** The 4 newly added blocking cases
have deadlocks decided by an **external timeout** on the driver side, with no `all goroutines are asleep` in the logs,
so Table 8 remains "11 measured, 6 detected". The 3 non-blocking cases were re-run under `-race` on a Linux VM on
2026-11-25 (the binaries still abort with `0xC0000139` on this machine): `kubernetes-36377` and `cockroachdb-17112`
**100/100 each, first-round hit**, and `moby-28682` **0/100** because it is not a data race. Those three are minimal,
**counted separately and outside the upstream subset**; adding the `boltdb#341` rerun of 2026-11-28 (three probes,
9 rounds, **no `DATA RACE`** — `Close`'s `munmap` versus the transaction's `Commit` is an object-lifetime conflict
outside the instrumented range of TSan), Table 12 now reads "**9 measured, 5 detected**"; only the upstream subset
of 4 is comparable on the paper's footing, with **1/4** detected. Evidence: [`BATCH-11-25.md`](BATCH-11-25.md) and
[`BATCH-11-28.md`](BATCH-11-28.md).

---

## 6. Lines You Can Use Directly in the Presentation

> We reproduced 24 of the paper's 41 targets, i.e. 59%. Blocking reaches 81%, while non-blocking reaches only 35% —
> the gap is not a lack of effort: race-type bugs are highly sensitive to the toolchain, `-race` would not start on
> Windows (the race runtime DLL is missing) and only the Linux VM let us finish the last 3 cases, of which 2 are
> detectable 100% of the time and 1 was never a data race to begin with. Of the 17 that remain, 3 were attempted
> without success, and those negative results are kept in the repository too.
