# Experiment Completion Status (experiments only; report format and repository management excluded)

- Snapshot anchor: `origin/main` = `941159b` (2026-11-21) — the layout and the case set are frozen at that commit. The
  **measured results in this file run through 2026-11-28** (the 11-25 `-race` batch and the 11-28 `boltdb#341` re-run),
  so the commit date below is an anchor, not the last content date; treat `results/data/repro_summary.csv` as the single
  authoritative source for per-case verdicts.
  On 11-21 three etcd cases went into `code/cases/blocking/`, the statistics scripts into `code/analysis/`, and the
  tables into `data/`; on the same day 7 supplementary cases were filed into `code/cases/` under blocking/non-blocking.
- Scope: the experimental activities the paper *Understanding Real-World Concurrency Bugs in Go* (ASPLOS'19) reports for itself
- Note: this document answers only "which experiments the paper ran and how far we got"; it does not cover non-experimental items such as v1.0, LICENSE, commit attribution or report writing

---

## 1. Replication Coverage of the Paper's 41 Targets

| Application | Paper targets (deduplicated) | Reproduced | Coverage | Not done |
| ----------- | -------: | -----: | ------: | -----: |
| etcd        |       13 |      6 |     46% |      7 |
| grpc-go     |       10 |      7 |     70% |      3 |
| boltdb      |        4 |      3 |     75% |      1 |
| docker      |        8 |      5 |     63% |      3 |
| kubernetes  |        4 |      2 |     50% |      2 |
| cockroachdb |        2 |      1 |     50% |      1 |
| **Total**   |   **41** | **24** | **59%** | **17** |

By type: blocking **17/21** (81%), non-blocking **7/20** (35%).

The repository holds **35 bug points** in total: 24 fall within the paper's 41, and 11 are outside the set
(`defdb743c`, `1cc69980`, etcd#6873, etcd double-lock, k8s#62464, #20697, etcd#4997, grpc#1546, k8s#9926,
docker `0d9e543`, Moby#16309). Work outside the set cannot be counted in the numerator.

**The 7 cases added on 11-21** (docker 4, kubernetes 2, cockroachdb 1) all fall within the 41 and are all in place
under `code/cases/`. **The form must be read separately** — mixing the two would count as an overclaim:

| Form | Count | Which |
|---|---:|---|
| `real-repo` (the upstream function body runs as-is) | 2 | `moby-8909` (`Daemon.Containers()`), `moby-256` (upstream `archive.go`) |
| `minimal` (call sequence reconstructed from the patch, standard library rewritten) | 5 | `moby-27782`, `moby-28682`, `kubernetes-30872`, `kubernetes-36377`, `cockroachdb-17112` |

`moby-27782` was attempted as real-repo but the conclusion does not hold (it hangs in fsnotify rather than the
target line), so it is **not counted as real-repo** and remains minimal. The evidence and commands are in
`code/cases/real-repo-notes.md`.

**The item-by-item list** (24 reproduced + 17 gaps, ready to paste into the presentation) is in
[`REPRODUCTION-TABLE.md`](REPRODUCTION-TABLE.md); this document keeps only the aggregate figures. Both sets of
numbers are computed from the same CSVs, and if they disagree the recomputation script behind that file is
authoritative.

**The 6 etcd cases**: #6937/#5509/#4679 from 11-18 (DEADLOCK/CLEAN, minimal reproduction bodies); #4033
(HANG/PASS), #4474 (CRASH/CLEAN) and #6278 (DEADLOCK/CLEAN) from 11-21, all three run against the real etcd
source. Details in `docs/BATCH-11-21.md`.

Another 3 etcd cases (#3593/#8183/#3060) were attempted and **not reproduced**: the patches fix a fragile race in
the tests or initialisation themselves, and 1–100 `-race` rounds produced 0 reports. Raw logs are in
`results/attempts-11-21/logs/`, and the list is in `results/attempts-11-21/attempts_1121.csv`.

---

## 2. Item-by-Item Comparison with the Paper's Experiments (19 items)

| #  | Paper experiment | Paper output | Repository state | Status |
| -- | ------------------------ | -------------- | ----------------------- | ---------------- |
| 1  | Metadata of the six applications | Table 1 | `data/bug_table_application.csv` + `report/appendix/p0_repo_pin.md`, commit counts aligned | ✅ |
| 2  | 11-keyword filtering | → 3,211 candidates | `p1_limitation.md`: 4,544 recomputed over the full corpus, 3,105 back-derived from patches | 🟡 numerically close, funnel not replicated |
| 3  | Manual adjudication of candidates | → 171 real bugs | Not done; artifact labels used throughout (declared) | ⬜ deliberately skipped |
| 4  | Two-dimensional classification | Table 5 | Recomputed from artifact labels, identical to the original table | ✅ |
| 5  | Bug lifetime | Fig 4 | `report/appendix/p6_lifecycle.md` + `report/figures/fig4_bug_lifetime.svg`, 63 bugs (3/6 applications) | ✅ reduced scale |
| 6  | Reproducing the bugs | §4, 41 targets | **35 bug points** in the repository, **24 within the paper's 41**, 11 outside the set | 🟡 24/41, 35 in repo |
| 7  | Goroutine creation sites | Table 2 | `p2_static.md`, mean deviation 4.5% in the Total column | ✅ |
| 8  | gRPC-C thread creation sites | §3.1 comparison | Measured on v1.10.0 source: **5** creation sites on the core path, 147.1K lines, 0.034/KLOC, matching the paper's 5 / 0.03 | ✅ |
| 9  | Dynamic creation-site measurement | Table 3 | Go side measured at three concurrency levels: 1000 concurrency → **1019 goroutines / 7 threads = 145.57**, against the paper's client ratio **201.46** (**−27.7%**). The C side never built, so the ratio's denominator is the paper's, not ours; the lifetime column cannot be aligned either | 🟡 **not** replicated — numerator measured, denominator borrowed |
| 10 | Concurrency primitive usage | Table 4 | `p2_static.md` §4, Mutex total deviation +1.8% | ✅ |
| 11 | gRPC-C primitive comparison | 746 vs 786 | `report/appendix/grpc_c_vs_go.md`: C side v1.11/v1.12 **exactly 746**, 5.51/KLOC; Go side 771 (−1.9%), 8 primitive classes | ✅ |
| 12 | Primitive ratio evolution (Fig 2/3) | Fig 2 / Fig 3 | `report/appendix/fig23_evolution.md` + two SVGs: 6 applications × 14 quarters (CockroachDB 13 points, 83 in total); **per-application mean** deviation 0.5–3.3 pp on the shared-memory side (0.7–3.2 pp on message-passing), worst single point 8.2 pp; etcd drift −12.9 pp | ✅ |
| 13 | Blocking cause distribution | Table 6 | `05_stats_figures.py` → `data/tables/table6_blocking_cause_app.csv`, 6×6 identical to the paper | ✅ |
| 14 | Blocking fix strategies + lift | Table 7 | Same script, Table 7 identical cell by cell; lift Mutex×Moves **1.52**, Chan×Adds **1.42**, same as the paper | ✅ |
| 15 | Built-in deadlock detector | Table 8, 2/21 | `docs/P5-CHECKLIST.md` + `results/data/p5_checklist.csv` | 🟡 **1/6** on the comparable (in-set, real-repo) row; the 5/5 outside the set is not counted (see §3) |
| 16 | Non-blocking cause distribution | Table 9 | Same script, 6×6 identical cell by cell | ✅ |
| 17 | Non-blocking fix strategies + lift | Table 10 / 11 | Table 10 and 11 identical cell by cell; lift anon.×Data Private **2.23**, chan×Moves **2.21**, same as the paper | ✅ |
| 18 | `-race` detection rate | Table 12, 10/20 | 9 measured, 5 detected (upstream 4 measured, 1 detected) | 🟡 5/9 (upstream 1/4, see §3) |
| 19 | Self-built anonymous-function detector | §7, no numbers | None | ❌ out of scope |



---

## 3. P5 Detector Measurement Detail

### Table 8 (built-in deadlock detector)

The denominator this section is usually quoted with — "17 blocking points" — is the number of **in-set** blocking bugs
we reproduced, not the number of cases that went through the detector. Those are two different sets, and mixing them
inflates both the numerator and the denominator. The table below keeps them apart.

**Inside the paper's 41** (the 17 in-set blocking reproductions):

| Class | Measured | Detected | Note |
| ------------------------ | -: | ----: | ----------------------------------------------- |
| `real-repo` (linked to real source / official tests) |  6 | **1** | Only boltdb-392; grpc 793/1293/1424/1459/1850 all silent |
| `minimal` in-set | 0 | 0 | none of the in-set blocking cases is minimal |
| **Subtotal (comparable with the paper's 21)** | **6** | **1** | **1/6** |
| Not measured, in-set | 11 | — | etcd#4033/#4474/#4679/#5509/#6278/#6937 (absent from `p5_checklist.csv`), moby#17176 (`todo`), moby#8909/#256/#27782 and k8s#30872 (added 11-21, never run) |

**Outside the paper's 41** (supplementary blocking cases — never comparable, never counted):

| Class | Measured | Detected | Note |
| ------------------------ | -: | ----: | ----------------------------------------------- |
| `minimal` out-of-set | 5 | **5** | `cockroachdb-1cc69980`, `etcd#6873` ×2, `k8s#62464`/`#20697` ×2 |
| Not measured, out-of-set | 2 | — | `boltdb-begin-lock-leak`, `moby-0d9e543` |
| **Subtotal** | **5** | **5** | **not a replication of 2/21 — different programs** |

Repository totals: 24 blocking bug points, 11 measured, 6 detected. The headline for cross-study comparison remains
**1/6** on the real-repo row; the 5 out-of-set detections only prove that our own reproduction bodies really do
deadlock, which is a statement about our code, not about Go's detector on real programs.

The 4 blocking cases added on 11-21 have **no detector evidence and enter neither the numerator nor the
denominator**. Their `VERDICT: DEADLOCK` was decided by an **external timeout** on the driver side (no return
within 3–5 s), and the logs contain no `all goroutines are asleep - deadlock!` — the label is the same, the
criterion is not. If `moby-8909` and `moby-256` report once re-measured, only then may they join the `real-repo` row.

The five grpc deadlocks **do hold** (provable from SIGQUIT stacks), and the reason none is reported has been
confirmed empirically: `checkdead()` requires every goroutine to be asleep with no timers pending and no netpoll
events, while a real server always keeps IO/select goroutines alive. Evidence in `results/logs/p5-1118/`.

### Table 12 (`-race`, 9 measured = 4 upstream + 5 minimal)

| bug | Form | Runs | Detected | First hit |
| ----------------- | --------------------------------------- | ---: | --: | ---: |
| etcd#4997         | index consistency |  100 | 100 |    1 |
| kubernetes#9926   | capabilities field |  100 | 100 |    1 |
| grpc#1667         | concurrent map read/write |   10 |  10 |    1 |
| boltdb `7fb06fee` | read transaction shares `db.meta` |   20 |   0 |    — |
| grpc#1687         | send on closed channel (order violation) |    3 |   0 |    — |
| boltdb#341        | Close does not wait for write transactions (lifetime) |  9 |   0 |    — |

Measured **5 / 9** (upstream scope **1 / 4**), same direction as the paper: pure data races are reported, while
order/atomicity classes are inherently undetectable (the paper's lib 0/2, chan 0/1 likewise).

`boltdb#341` was measured later, on 2026-11-28 (evidence in `code/cases/non-blocking/boltdb-341/logs/vm-1128/`):
three probes — A as-is / B concurrent Put / C Commit after Close — each over 3 rounds, **0 `DATA RACE`**; probe C's
buggy side SIGSEGVs 3/3 (`bucket.go:692` reading an already munmapped page), and the fixed side is normal 3/3. It is
an object-lifetime problem, `munmap` lies outside TSan's instrumentation, and the crash precedes the report —
**outside the detector's domain**, hence recorded as "measured, not detected".

The 3 non-blocking cases added on 11-21 (`moby-28682`, `kubernetes-36377`, `cockroachdb-17112`) originally **were
not run under `-race`**: on this machine `go build -race` succeeds, but the binary aborts at startup with
`0xC0000139` (missing race-runtime DLL), so only observable invariants (missed-send counts, whether the store object
was rewritten, snapshot length vs decision length) could prove the bug.

They were re-run on an Ubuntu 18.04 VM on 2026-11-25, which closed the detector loop (details in
`docs/BATCH-11-25.md`):

| bug | Form | Invariant (10 rounds/side) | `-race` 100 rounds | First hit |
| --- | --- | --- | ---: | ---: |
| kubernetes#36377 | minimal | BUG 10/10 | **100/100** | 1 |
| cockroachdb#17112 | minimal | BUG 10/10 | **100/100** | 1 |
| moby#28682 | minimal | BUG 10/10 | 0/100 | — |

Three definitional notes:

1. The 6 rows above plus the 3 re-run on 11-25 = **9 measured**; of these 4 are upstream source (`grpc#1667`,
   `grpc#1687`, `boltdb 7fb06fee`, `boltdb#341`) and 5 are minimal. **The headline figure `5/9` describes our own
   case set only**; for cross-study comparability use the upstream subset **1/4** — the paper's `10/20` are all
   upstream programs, with minimal not folded in.
2. Do not read `5/9 ≈ 56%` against the paper's `10/20 = 50%` as "we replicated the paper's detection rate": the
   compositions differ (5 of our 9 are minimal), and the numerical closeness is coincidence.
3. `moby#28682`'s 0/100 **is not a detection failure**: it is `select` picking between two simultaneously ready cases
   with equal probability, which drops the close-stdin send; everything is mutex-protected throughout, with no
   unsynchronised access — precisely an instance of the paper's point that "not all non-blocking defects are data
   races". No number of runs should report it.

---

## 4. Table 6/7/9/10/11 and Lift Detail

Script `code/analysis/05_stats_figures.py`, report `report/appendix/tables_6_11.md`.

The five tables are cross-tabulated directly from the artifact's two one-hot label tables (blocking 85 rows,
non-blocking 86 rows), **identical to the paper cell by cell, 0 differences**; the script embeds a `PAPER`
reference dictionary and exits non-zero on any mismatched cell.

Two classification exceptions (back-derived from the paper's table values, noted in the script comments):
`moby#25384` has all six root-cause columns empty but `WaitGroup=1`, so it is counted as Wait; `kubernetes#11298` is
double-labelled `wait related` + `mixing lock/wait & channel`, so it is counted as Chan w/. Only the classification
is changed, never the original labels.

Lift comparison:

| Combination | Paper | This work | Verdict |
| ----------------------- | -------: | ---: | ------- |
| Mutex × Moves           | 1.52 (strongest) | 1.52 | ✅ |
| Chan × Adds             | 1.42 (second) | 1.42 | ✅ |
| anon. × Data Private    |     2.23 | 2.23 | ✅ |
| misusing chan × Moves   |     2.21 | 2.21 | ✅ |
| misusing chan × Channel |  2.7 (strongest) | 3.11 | ⚠ 15% off |

Two points recorded as found:

1. **One sentence of the paper contradicts its own Table 7.** The text says "all remaining combinations are below
   1.16", but under the same formula Chan×Changes = 1.63, above both 1.42 and 1.52 that it reports. Only when the
   "sample count > 10" filter is also applied to the fix side (Chan×Changes has 9 fix samples) does the ordering
   return to 1.52 / 1.42. The paper does not say which dimension the filter applies to, so both conventions are
   given in the report.
2. **`chan × Channel`'s 2.7 cannot be recomputed from Table 11's 19.** It would require `n(Channel)=22` or `N≈75`,
   suggesting the paper's `P(B)` counts "occurrences of channel in patches" rather than "bugs that use channel".
   We do not bend the numbers to match.

---

## 5. One-Sentence Conclusion

On the experimental side the work completed is "**static measurement + partial reproduction + two detector
experiments + two time-series figures + five statistical tables + two cross-language comparisons**": nine tables
(Table 1/2/4/5/6/7/9/10/11) are deliverable, six of them match the paper — five by cell-by-cell assertion in the
script (Table 6/7/9/10/11) and Table 5 by recomputation from the artifact's own labels; 24/41 targets
reproduced (35 bug points in the repository, of which the 7 added on 11-21 split into 2 real-repo and 5 minimal);
Table 8 and Table 12 have measurements on smaller denominators (Table 8's comparable row is 1/6, not 6/11); Fig 4 is
produced (63/171 bugs); Fig 2/3 are produced (6 applications × 14 quarters, CockroachDB 13 points); the gRPC-C vs
gRPC-Go primitive comparison is in place (746 exact hit).

Table 3 is the one item that must be stated as a **non**-replication: the Go-side numerator was measured (145.57) but
the C side never built, so the ratio cannot be compared and no equality with 201.46 should be claimed.

What is genuinely missing reduces to three **definitional** issues, not work left undone:

1. Table 3 cannot be aligned at all: the lifetime column differs in definition, and the ratio column lacks a measured
   denominator because the C side does not build (see `report/appendix/table3_dynamic.md`);
2. Table 8's real-repo denominator is only 6 (the 5 minimal cases cannot be mixed in, and the 4 added on 11-21 are
   unmeasured);
3. CockroachDB's shape does not match in Fig 2/3 (MAE 3.3 pp, r≈0), the same phenomenon as its Total −18% in Table 4.

Separately, **17 of the 41 remain** unreproduced, concentrated in etcd (7), docker (3), grpc (3), kubernetes (2),
cockroachdb (1), boltdb (1).
