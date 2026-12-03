# The 11-21 Batch

Seven items in this batch: **① Figure 4 of the paper (bug lifetime CDF)**; **② 3 more etcd reproductions inside the 41**; **③ gRPC-C thread creation sites (row 7 of Table 2)**; **④ the Table 3 dynamic goroutine measurement**; **⑤ Table 6/7/9/10/11 and both lift sets**; **⑥ the gRPC-C vs gRPC-Go primitive comparison (746 vs 786)**; **⑦ Figure 2 / Figure 3 (primitive ratios over time)**.

---

# I. Three etcd Reproductions (new)

## Results

| Item | Type | Mechanism | buggy | fixed | Evidence |
|---|---|---|---|---|---|
| `etcd#4033` | blocking | raftexample receives proposals and consumes `Ready()` in the same `select`, so `Propose()` self-locks | **HANG** (45s timeout, all three `serveChannels` stuck) | PASS 1.4s | [`case`](../code/cases/blocking/etcd-4033/) |
| `etcd#4474` | blocking | on restart, WAL replay calls `ApplyConfChange` on an `rc.node` not yet created | **CRASH** (SIGSEGV @ `raft.go:107`) | CLEAN (elects and commits normally after restart) | [`case`](../code/cases/blocking/etcd-4474/) |
| `etcd#6278` | blocking | `NewElection("test")`'s range counts the existing key `testa` into the queue and waits for a key that never appears | **DEADLOCK** (Campaign times out at 5.00s) | CLEAN (elected in 0.00s) | [`case`](../code/cases/blocking/etcd-6278/) |

All three are inside the 41 in `repro_targets.csv` and count directly in the denominator.

## Change in the Figures

| Metric | Before | Now |
|---|---:|---:|
| Reproduced within the 41 | 14/41 (34%) | **17/41 (41%)** |
| blocking | 10/21 (48%) | **13/21 (62%)** |
| etcd | 3/13 | **6/13** |

`results/data/repro_summary_1121.csv` holds this batch's 3 rows, with the same fields as `repro_summary_1118.csv`.
On 2026-11-22 both batches' 6 rows were merged into `results/data/repro_summary.csv`, 33 rows in the master table at
that time (35 as of 2026-12-02, after the two rows for `moby-0d9e543` and `moby-2d21996` were added);
the item-by-item list is in [`REPRODUCTION-TABLE.md`](REPRODUCTION-TABLE.md).

> The "7 supplementary cases" batch later the same day (docker 4 + kubernetes 2 + cockroachdb 1, marked † under
> `code/cases/`) pushed the totals to **24/41, blocking 17/21, non-blocking 7/20, 35 bug points in the repository**.
> The 17/41 in this section is the figure at the end of the etcd batch, excluding the supplementary batch.

## Method Differences Between the Three (Not to Be Merged)

| Item | kind | Criterion | Note |
|---|---|---|---|
| #4033 | real-repo + the patch's own test, ported | 45s with no progress + stack in `serveChannels` | the test file does not exist in the buggy version; taken from fix |
| #4474 | real-repo + run the original program twice | whether the process survives the restart + whether a new proposal can be GET-ed | PUT returns optimistically, so **do not judge by the PUT status code alone** |
| #6278 | real-repo + a 20-line driver | whether `Campaign` returns within 5s | the integration framework is unusable here; a real server binary is used instead |

## Three Attempted Without Success (negative results, archived together)

`results/attempts-11-21/attempts_1121.csv`, raw logs in `results/logs/`.

| Item | How it ran | Result | Reason |
|---|---|---|---|
| `etcd#3593` | `-race TestWriteReadTimeoutListener` | PASS on both sides, 0 races | the race calls `t.Fatal` from a `time.AfterFunc(50ms)` callback, while the test itself finishes in 30ms, so the timer never fires |
| `etcd#8183` | `-race TestRevision ./compactor` | PASS on both sides, 0 races | `fakeRevGetter.rev` is only read and written on the compactor's single-goroutine path, so no concurrency is produced |
| `etcd#3060` | `-race -count=100 TestStopRaftWhenWaitingForApplyDone` | PASS ×100 on both sides, 0 races | the window where `r.stopped` is created after `go r.run()` is extremely narrow; 100 rounds missed it |

What these three share: **the patches fix a fragile race in the tests or initialisation code itself**, and `-race`
only reports under a specific timing. The paper marks them Reproduced, but reproducing them depends on that era's
machines and scheduling, and this environment cannot surface them. This conclusion has direct bearing on Table 12 —
the detection rate depends heavily on repetition count and load; it is not "report on the first run".

One further methodological failure: with `etcd#6278`'s own `integration` test from the fix, **both buggy and fixed
sides stalled in `member.Launch` for 300s**, showing that the 2016-era test-cluster framework is incompatible with
Ubuntu 18.04 + go1.10.8 rather than that the bug criterion failed. With a real server binary the result appears in
8 seconds.

## Environment and Dependency Traps (do this directly next time)

1. **2015-era etcd** (#4033/#4474/#3060/#3593): dependencies are committed in the repository, so
   `GOPATH=<repo>/Godeps/_workspace:<original GOPATH>` compiles without network access.
2. **2016/2017-era etcd** (#6278/#8183): `clone + checkout` each entry of `glide.lock`. `golang.org/x/*` can no longer
   be reached directly — use `https://github.com/golang/<sub>`; `google.golang.org/grpc` becomes
   `github.com/grpc/grpc-go`.
3. `bitbucket.org/ww/goautoneg` is offline (clone demands authentication); take the same 162-line file from a later
   etcd vendor snapshot (the BSD license header fully preserved).
4. The `integration` package will not start here; to use a real server, `go build -o etcd .` and start it single-node
   with `--listen-client-urls` (ready within 1s).
5. **`-race` cannot be used to judge blocking**: #4033's test itself has a variable race at
   `raftexample_test.go:86/101`, reported on both sides, so only timeout + stack can decide.
6. `git checkout` is blocked by untracked test files left by the previous side; `rm -f` them before switching versions.

---

# II. gRPC-C Thread Creation Sites (Row 7 of Table 2)

Paper §3.1: gRPC-C has 140K lines and only **5 thread creation sites, 0.03/KLOC**.

| Definition | Count | Note |
|---|---:|---|
| Physical thread-creation APIs | 4 | pthread_create, CreateThread, 2 uses of std::thread |
| **Linux core path** | **5** | the above minus Windows, plus timer_manager and executor |
| All `gpr_thd_new` call sites | 6 files | plus poller, profiling, executor growth |

| Item | Paper | This work |
|---|---:|---:|
| Creation sites | 5 | **5** (definition B) |
| Lines of code | 140K | 147.1K (`src/` + `include/`) |
| Per KLOC | 0.03 | **0.034** |

Source: gRPC v1.10.0 (2018-03-01, `474c595`), obtained through a gitee mirror (direct GitHub access was blocked by
the proxy). Details in [`case`](../code/analysis/grpc-c-creation/).

---

# III. Table 3 Dynamic Goroutine Measurement

gRPC-Go `f6692351` (2018-05-21) official benchmark, cross-compiled for linux/amd64, run on the VM.

| Workload | Concurrency | Side | goroutines | Paper ratio | Back-derived C threads |
|---|---|---:|---:|---:|---:|
| sync_ping_pong | 1 | client | 18 | 7.33 | 2.46 |
| sync_ping_pong | 1 | server | 10 | 4.00 | 2.50 |
| qps_unconstrained | 200 | client | 216 | 201.46 | 1.07 |
| **qps_unconstrained** | **1000** | **client** | **1019** | **201.46** | **5.06** |
| qps_unconstrained | 1000 | server | 14 | 6.36 | 2.20 |

**The ratio column appeared replicated** (corrected below): 1000 concurrency → 1019 goroutines, ÷201.46 = 5.06 ≈
gRPC-C's thread pool of 5 threads, self-consistent.

> **Correction (2026-12-02).** The sentence above overclaims. 5.06 is a *back-derivation* from the paper's ratio,
> not a measurement: the C side never built, so the 5-thread denominator is assumed. The measured Go-to-Go ratio is
> 1019/7 = 145.57, 27.7% below 201.46, and the ratio column is now booked as **not replicated**. See
> `report/appendix/table3_dynamic.md` §3 and `docs/COMPLETION-STATUS.md` item 9.

**The lifetime column is not replicable**: measured averages 9.17% (client) / 6.12% (server), against the paper's
63.65% / 76.97%. The reason is that the local loopback sustains 3,940 RPS with short-lived goroutines forming the vast
majority, so a 309 ms sample sees only about 1%. Details in [`case`](../code/analysis/table3-dynamic/) and
[`report`](../report/appendix/table3_dynamic.md).

gRPC-C was not run: the mirror's `third_party` submodules are all empty and will not install, so the C-side figures
are cited from the paper.

---

# IV. Figure 4 (Bug Lifetime CDF)

| Metric | Paper | This work |
|---|---:|---:|
| shared memory median | ≈74 days | **59.9 days** |
| message passing median | ≈96 days | **106.5 days** |
| share fixed by day 300 (SM / MP) | 0.898 / 0.861 | 0.758 / 0.800 |

Verdict **partially supported**: the long-tail conclusion holds and the crossing point of the two classes agrees, but
the CDF runs systematically 4–15 percentage points low beyond 100 days.

Coverage **63 / 171 bugs, 3 / 6 applications**. docker (44), kubernetes (34) and cockroachdb (28) were cloned on demand
with `filter=tree:0`, so no file content exists locally; blame would need network blob fetches and the current proxy
returns 502. To complete them, re-clone those three repositories on a machine with direct GitHub access (without
`--filter`); the scripts need no changes.

---

# V. Table 6/7/9/10/11 and Both Lift Sets

The paper's five cross-tabulations plus two sets of correlation coefficients had been marked 🟡 ("data ready, tables
not produced"). This batch adds the statistics script.

- Script: [`code/analysis/05_stats_figures.py`](../code/analysis/05_stats_figures.py)
- Report: [`report/tables_6_11.md`](../report/appendix/tables_6_11.md)
- Data: `results/tables/*.csv` (five tables plus three lift matrices)

## Result: All Five Tables Match Cell by Cell

The data source is the artifact's two one-hot label tables (blocking 85 rows, non-blocking 86 rows); the script maps
column names to the paper's vocabulary and cross-tabulates directly, **not one cell off**:

| Table | Content | Scale | Comparison |
|---|---|---|---|
| Table 6 | blocking root cause × application | 6 × 6 + totals | 0 differences |
| Table 7 | blocking fix strategy × root cause | 6 × 5 + totals | 0 differences |
| Table 9 | non-blocking root cause × application | 6 × 6 + totals | 0 differences |
| Table 10 | non-blocking fix strategy × root cause | 6 × 5 + totals | 0 differences |
| Table 11 | non-blocking patch primitive × root cause | 6 × 7 + totals | 0 differences |

The script self-checks: any cell that disagrees with the `PAPER` dictionary exits non-zero, so this can be re-verified
as often as you like.

## Two Classification Exceptions (noted in the code comments)

Table 6 requires each bug to fall into exactly one root cause, but two rows of the label table do not; the treatment
was back-derived from the paper's table values:

1. `moby#25384` has all six root-cause columns empty and only `WaitGroup`/`waitgroup` set to 1 → the paper's Docker
   row has `Wait=3`, so it is classified as Wait;
2. `kubernetes#11298` is labelled both `wait related` and `mixing lock/wait & channel` → the paper's Kubernetes row
   has `Wait=0` and `Chan w/=6`, so mixing takes precedence.

Both only change the classification, never the original labels.

## Three Points on Lift

| Item | Paper | This work | Verdict |
|---|---|---|---|
| Mutex × Moves | 1.52 (strongest) | **1.52** | ✅ |
| Chan × Adds | 1.42 (second) | **1.42** | ✅ |
| anon. × Data Private | 2.23 | **2.23** | ✅ |
| misusing chan × Moves | 2.21 | **2.21** | ✅ |
| misusing chan × Channel | 2.7 (strongest) | **3.11** | ⚠ 15% off |

A further finding is that one sentence of the paper contradicts its own Table 7: the text says "all remaining
combinations are below 1.16", but Chan×Changes under the same formula is **1.63**, above both the second-highest 1.42
and the highest 1.52 that it reports. Only when the "sample count > 10" filter is also applied to the fix side (which
excludes Chan×Changes' 9 fix samples) does the ordering return to 1.52 / 1.42. The paper does not say which dimension
the filter applies to, so this report lists both conventions rather than choosing for it.

To turn `misusing chan × Channel`'s 3.11 into 2.7 would require `n(Channel)=22` (not Table 11's 19) or `N≈75`,
suggesting the paper counts "occurrences of channel in patches" rather than "bugs that use channel" in `P(B)`. This
was not bent to match.

---

# VI. gRPC-C Primitive Comparison (746 vs 786)

Report `report/appendix/grpc_c_vs_go.md`, script `code/analysis/grpc-c-primitives/` (as `code/cases/grpc-c-primitives` in the staging tree below).

The paper's sentence "gRPC-C only uses lock, and it is used in 746 places (5.3 per KLOC)" states no definition. Counting
by "`src/core/` + `include/`, `gpr_mu_lock/unlock/trylock` call sites":

| Version | Lock usage sites | Per KLOC (raw lines) |
|---|---:|---:|
| v1.10.0 | 726 | 6.15 |
| v1.11.0 / v1.12.0 | **746** | 5.55 / 5.51 |
| v1.20.0 | 663 | 3.86 |

**746 is an exact hit, and v1.11 and v1.12 agree site by site** (329 + 411 + 6). The Go side is 771 (paper 786, −1.9%),
across 8 primitive classes. Three disagreements with the paper: the two density denominators differ (Go counts
test-inclusive lines, C counts raw lines); "only uses lock" ignores 80 condition variables; and the paper gives no
version (v1.20 has only 663).

---

# VII. Figure 2 / Figure 3 (Primitive Ratios over Time)

Report `report/fig23_evolution.md`, figures `report/figures/fig2_shared_memory.svg` and
`fig3_message_passing.svg`.

6 applications × 14 quarters (2015-02 … 2018-05, exactly the paper's axis ticks); each point takes the last commit
before that date and counts primitive ratios with the same goast. The paper's curves were recovered from the PDF's
vector data with `extract_fig23.py`, at a calibration residual of 0.00 px.

| Application | Shared-memory mean | Drift first→last | Mean per-point deviation from the paper |
|---|---:|---:|---:|
| Docker | 71.3% | −3.4 pp | 0.5 pp |
| Kubernetes | 75.1% | +4.7 pp | 1.4 pp |
| etcd | 62.2% | **−12.9 pp** | 1.5 pp |
| CockroachDB | 74.8% (13 points) | −5.7 pp | 3.3 pp |
| gRPC-Go | 75.7% | +1.3 pp | 1.5 pp |
| BoltDB | 73.6% | −4.8 pp | paper curve occluded |

**The levels agree (0.5–3.3 pp), but "stable over time" holds for only four applications**: etcd shed 12.9 percentage
points over three years (channel usage growing), and CockroachDB's shape does not match (r≈0), the same root cause as
its Total −18% in Table 4.

---

## Files and Landing Points

`code/`, `data/`, `results/` and `report/` can be copied straight over the repository root. The tree below is the batch's staging layout; the `code/cases/grpc-c-*` and `code/cases/table3-dynamic` folders later moved to `code/analysis/`, and the batch reports moved to `report/appendix/`.

```
11-21/
├── code/cases/{etcd-4033,etcd-4474,etcd-6278}/   # three cases, each with README + run.sh + logs
├── code/cases/grpc-c-creation/                    # Table 2 row 7, statistics script + raw output
├── code/cases/table3-dynamic/                     # Table 3, sampling script + 200 goroutine stacks
├── code/cases/grpc-c-primitives/                  # 746 vs 786, C-side counts + the two-side comparison
├── code/analysis/06_evolution.py                  # Fig 2/3 sampling (with Godeps exclusion and a cat-file fallback)
├── code/analysis/{extract_fig23,07_fig23}.py      # paper-curve recovery + plotting
├── code/_attempts/                                # scripts from failed attempts, archived not deleted
├── code/analysis/04_lifecycle.py                  # Fig 4, filling the numbering gap between 03 and 06
├── code/analysis/05_stats_figures.py              # Table 6/7/9/10/11 + lift, with per-cell self-check
├── code/{build_bench,run_table3_life,parse_life}.*# benchmark build and lifetime parsing
├── data/repro_summary_1121.csv                    # this batch's 3 rows
├── data/{bug_lifetime,lifecycle_cdf}.csv          # Fig 4 data
├── data/{table3_dynamic,grpc_c_creation_sites}.csv# Table 3 / gRPC-C data
├── data/evolution_primitive_usage.csv             # Fig 2/3, 6 applications × 14 quarters
├── data/{fig2,fig3}_paper_raw.csv                 # raw points recovered from the paper's curves
├── data/fig23_compare.csv                         # per-point comparison + deviations
├── results/data/attempts_1121.csv                 # the 3 negative results
├── results/tables/                                # CSVs of the five tables + three lift matrices
├── results/logs/                                  # raw logs of the negative results and integration runs
├── report/table3_dynamic.md                       # Table 3 replication report
├── report/tables_6_11.md                          # Table 6/7/9/10/11 replication report
├── report/grpc_c_vs_go.md                         # primitive comparison report
├── report/fig23_evolution.md                      # Fig 2/3 replication report
└── report/{appendix/p6_lifecycle.md, figures/…}   # Fig 4 appendix and figures
```
