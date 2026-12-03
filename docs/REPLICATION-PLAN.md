# Replication Plan for *Understanding Real-World Concurrency Bugs in Go* (ASPLOS'19)

> Paper: Tengfei Tu, Xiaoyu Liu, Linhai Song, Yiying Zhang. *Understanding Real-World Concurrency Bugs in Go*. ASPLOS'19.
> Data and fix patches: https://github.com/system-pclub/go-concurrency-bugs
> Executable steps are in `code/harness/README.md`; this document explains "why it is done this way".
>
> ---
>
> **Progress annotations (checked 2026-11-17)**
>
> The paper's method and argument are unchanged; a【Status】note is appended to each section, and the flow diagram,
> step numbers and acceptance checklist are marked.
>
> ⚠️ **Historical snapshot — do not quote as current state.** The 【Status】 marks are frozen at 2026-11-17, before the
> 11-18 / 11-21 / 11-25 / 11-28 batches. Sentences further down such as "3 fully completed", "Table 12 0/20" or
> "Fig 4 not done" were true then and are false now. For current status use `docs/COMPLETION-STATUS.md`; for the
> per-case truth use `results/data/repro_summary.csv`. What is still current here is the *method* — how each
> experiment is defined and why it is done that way.
>
> `✅ done and re-checkable` · `🟡 partly done` · `⬜ not started` · `❌ out of scope`
>
> What was checked is the unified delivery directory `output/ALL/11-14/` (identical to the GitHub remote `main`,
> 810 files). Every number in parentheses can be verified in that directory; the provenance is the first sentence of
> each 【Status】note.

---

## 0. First, What "Replication" Means Here

This is not an experimental paper you can run with `python main.py` and get plots; it is an **empirical study plus a
tool evaluation**. Its "experiments" consist of five kinds of activity, and replication must treat them separately:

| # | Paper activity | Output | Reproducibility |
|---|---|---|---|
| 1 | Mining and manually adjudicating 171 concurrency bugs out of 6 Go projects | Table 5 | data reproducible, **manual adjudication not reproducible** (this round adopts the artifact labels directly, see §0.6) |
| 2 | Static statistics of goroutine creation sites and concurrency primitive usage | Table 2, Table 4, Fig 2, Fig 3 | the tool is not open source, so **re-implementation** is required |
| 3 | Runtime goroutine/thread measurement, gRPC-Go vs gRPC-C | Table 3 | needs benchmarks plus instrumentation, **re-implementable** |
| 4 | Actually reproducing 41 bugs (21 blocking + 20 non-blocking) | input to Table 8 and Table 12 | **reproducible**, but the old build environment must be rebuilt |
| 5 | Evaluating Go's built-in deadlock detector and the `-race` detector | Table 8, Table 12 | **reproducible**, with the work concentrated in step 4 |
| 6 | Statistical correlation (lift) and bug lifetime CDF | Table 6/7/9/10/11, Fig 4 | needs only the labels, **pure scripting** |

**The target numbers to hit (acceptance baseline)**

- 171 bugs = 85 blocking + 86 non-blocking = 105 shared-memory causes + 66 message-passing causes
- keyword filtering hits **3211** candidate commits
- **58%** (49/85) of blocking bugs are caused by message passing ← the core counter-intuitive conclusion
- the built-in deadlock detector detects only **2/21** (BoltDB#392, BoltDB#240)
- `-race` detects **10/20** within 100 runs
- blocking bug patches average **6.8** lines; about 90% are fixed by adjusting a synchronisation primitive
- strongest lifts: Mutex→Moves 1.52; Chan→Adds 1.42; chan cause→chan fix 2.7; anon→data private 2.23

**Replication tiers (recommended order A→B→C)**

- **Tier A (mandatory, closable within 2 weeks)**: fetch the artifact repository → rebuild the build/trigger environment for the 41 bugs → re-run the two detectors → reproduce Table 8 / Table 12.
- **Tier B (the paper's selling point, needs tools)** AST static statistics reproducing Table 2 / Table 4 / Fig 2 / Fig 3; gRPC benchmarks reproducing Table 3.
- **Tier C (review only, no re-creation)** ❌ cancelled per §0.6: the manual classification of 171 bugs. The original plan could only have done a "label consistency check" (double annotation + Cohen's kappa), but since all labels come from the artifact and there is no second independent judgement, kappa is meaningless. Instead the report declares this a **deliberately abandoned stage**, and qualifies the resulting 6 tables as "re-tabulation".

---

## 0.5 Status Overview

Derived from the paper's self-reported activities (the six kinds above) into 19 executable operations, coverage is
as follows. **The plan itself covers 18/19; the only thing not in the plan is the paper's §7 self-built detector**;
below is execution-level completeness.

| Stage | Planned output | State | Measured numbers / note |
|---|---|---|---|
| P0 environment and data | 6 repositories pinned, artifact parsed | ✅ | 6/6 commit counts with zero deviation (816 / 14101 / 2528 / 35149 / 29485 / 65684); `bugs_master.csv` 171 rows, `artifact_manifest.csv` 169 patches, `repro_targets.csv` 44 rows / 41 bugs, `feasibility_44.csv` 44 rows |
| P1 collection and classification | 3211 candidates, 171 manual adjudications, Table 5, kappa | 🟡 | four matching conventions for the keywords were all measured; the title convention gives 3,105 (−3.3%), inside ±10%, but the candidate list was never committed; **manual adjudication and kappa deliberately not done**, classification labels all taken from the artifact (see §0.6); Table 5 recomputed 85/86, 105/66 identical cell by cell |
| P2 static measurement | Table 2, Table 4, Fig 2/3, gRPC-C comparison | 🟡 | Table 2 mean deviation 4.5% (grpc-go 0.909, exceeding the paper's upper bound 0.83 by 9.5%); both Table 4 conclusions hold (Mutex on top, chan at 18%~43%); Once/atomic judged not comparable; **Fig 2/3 not done**; **gRPC-C comparison not done** |
| P3 dynamic measurement | Table 3 | ⬜ | no script, no `dynamic.csv`, no `ping_pong` or `qps_unconstrained` anywhere in the repository |
| P4 bug reproduction | 41 (21 + 20) | 🟡 | **19/41**: blocking 13, non-blocking 6; every case has a buggy/fixed two-sided comparison and raw logs |
| P5 detector evaluation | Table 8, Table 12 | 🟡 | Table 8 has only the boltdb-392 cell (10/10 detected, the stable half of the two the paper names); Table 12 **0/20**, no non-blocking bug has ever run under `-race` |
| P6 statistics and figures | lift, Fig 4, Table 6/7/9/10/11 | 🟡 | the labels the five tables need are in `data/bug_table_blocking.csv` (85 rows) and `bug_table_non_blocking.csv` (86 rows); recomputation matches the paper cell by cell, **but the summary tables were not produced**; `bugs_master.fix_strategy` is empty on all 171 rows; **lift and Fig 4 not done** |
| Paper §7 self-built detector | — | ❌ | the paper says only "several new bugs were found", with no reproducible numbers; the plan never listed it either |

**In one line**: **P0 done, P1 half done, P2 / P4 / P5 / P6 partly done, P3 not started.** Counted against the
paper's 19 operations: fully completed **3** (Table 5, Table 2, Table 4), partly completed **8** (Table 1, keyword
filtering, 19/41 reproductions, one cell of Table 8, and the four "data ready, tables not produced" items
Table 6/7/9/10/11 with lift), untouched **6** (Fig 4, the two gRPC-C items, Table 3, Fig 2/3, Table 12), and
**deliberately not done 2** (manual adjudication, the §7 self-built detector). The item-by-item view is in §7.

**The three cheapest things to close** (by cost/benefit): ① P6's five tables + two lift sets, pure statistics with
the data in hand; ② P5's Table 8 completed to 13 items, `p4_case.sh` already exists; ③ P5's Table 12, the six
non-blocking cases each run under `-race` ×100.

---

## 0.6 Definitional Decision: No Manual Classification; All Labels Taken from the Artifact

**Decision**: P1's manual adjudication stage (including double annotation and Cohen's kappa) is **not done**. For all
171 bugs, the behaviour (blocking / non-blocking), the cause (shared memory / message passing), the cause sub-class,
the fix strategy and the primitives in the patch **are all taken directly from the paper artifact's per-bug label
tables**.

**Why this is acceptable**: the artifact's `bug_table_blocking.csv` (85 rows) and `bug_table_non_blocking.csv`
(86 rows) carry complete per-bug labels, and recomputing from them matches the paper cell by cell —

| Paper table | Paper value | Recomputed from artifact labels |
|---|---|---|
| Table 5 classification totals | 85 / 86, 105 / 66 | identical |
| Table 6 blocking causes | 28 / 5 / 3 / 29 / 16 / 4 | identical |
| Table 7 blocking fixes | 31 / 14 / 9 / 21 / 10 | identical |
| Table 9 non-blocking causes | 46 / 11 / 6 / 6 / 16 / 1 | identical |
| Table 10 non-blocking fixes | 42 / 17 / 10 / 14 / 3 | identical |
| Table 11 primitives in patches | 32 / 19 / 10 / 7 / 4 / 3 / 19 | identical |

In other words, annotating again by hand **brings no new information, only disagreement** — and the paper reports no
agreement rate of its own, so there is no baseline to compare against.

**The cost (must go into the report, cannot be omitted)**:

1. **These 6 tables drop from "replication" to "recount / re-tabulation".** What we verify is that the step
   "labels → statistics" is computed correctly, not that "171 were judged out of 3,211 candidates". The report must
   say the former.
2. **Only three blocks remain as independent contributions**: P2's recomputation of static metrics with our own
   `goast`, P4's 19 reproductions done by hand, and P5's two detectors run by hand. Those are the parts where we can
   claim "we did this".
3. **P1's acceptance criterion changes from "process auditable" to "labels traceable"**: no longer a requirement that
   `commits.csv` supports a sampling chain, but that every table can point to which column and row of the artifact it
   comes from.
4. **Risk item 3 changes from "not done" to "a declared limitation"**: not "we ran out of time", but "this stage
   depends on researcher judgement and the paper does not publish its decision rules, so we adopt its published
   labels and do not re-judge".

**A side benefit**: Table 6/7/9/10/11 and the two lift sets become pure statistics, and the 171 empty rows of
`bugs_master.fix_strategy` stop being a gap — they can be computed straight from the artifact's two tables, with no
need to backfill the master table.

---

## 1. Overall Flow (six-stage pipeline)

```
✅ P0 environment and data preparation                          ← 6/6 zero deviation
   ├─ 6 upstream repositories (pinned to the 2018-05 snapshot) + the artifact repository   ✅
   └─ Go 1.10/1.11 old toolchains + GOPATH/vendor mode + modern Go for comparison   🟡 1.10.8 used, modern Go comparison not done
        │
🟡 P1 bug collection and classification ──────────────► Table 5     ← Table 5 aligned, manual adjudication not done
   ├─ keyword `git log` filtering → commits.csv (target 3211)              🟡 3,105 (−3.3%), commits.csv not committed
   ├─ stratified random sampling → manual adjudication (blocking? / cause? / fix strategy?)   ⬜ not done
   └─ alignment with the artifact's bug table.xlsx (label quality check)   ✅ 85/86, 105/66 identical cell by cell
        │
🟡 P2 static measurement ────────────────────────────► Table 2 / Table 4 / Fig 2 / Fig 3
   ├─ goast: go/ast traversal, counting goroutine creation sites and 7 primitive classes   ✅ Table 2 deviation 4.5%, both Table 4 conclusions hold
   ├─ monthly snapshot checkout → time-evolution curves                            ⬜ Fig 2/3 not done
   └─ gRPC-C control group: clang AST / pthread_* counting                   ⬜ not done
        │
⬜ P3 dynamic measurement ───────────────────────────► Table 3     ← the whole stage not started
   ├─ the three official gRPC benchmark workloads                          ⬜
   ├─ Go side: goroutine lifetime from runtime/trace                       ⬜
   └─ C side: thread count sampled from /proc/<pid>/task                   ⬜
        │
🟡 P4 bug reproduction (the core workload)────────────► repro.csv (41 rows)  ← 19/41 (13 blocking + 6 non-blocking)
   ├─ locate the buggy commit (parent of the fix commit / `git log -S` for the introduction point)  ✅ all 19 located
   ├─ checkout → build → trigger as the bug report describes → symptom verdict     ✅ two-sided comparisons complete
   └─ non-determinism handling: N re-runs + sleep injection + GOMAXPROCS adjustment     ✅ grpc-1850 reaches 16~20% hit rate over 50 loops
        │
🟡 P5 detector evaluation ───────────────────────────► Table 8 / Table 12
   ├─ built-in deadlock detector: look for "all goroutines are asleep - deadlock!"  🟡 only the boltdb-392 cell (10/10)
   └─ go build -race: 100 re-runs, detection rate and index of first detection       ⬜ Table 12 is 0/20
        │
🟡 P6 statistics and figures ────────────────────────► Fig 4 / Table 6,7,9,10,11
   ├─ lift = P(AB) / P(A)·P(B) + chi-square/Fisher significance                    ⬜ not computed
   └─ bug lifetime CDF (introduction commit time → fix commit time)                ⬜ Fig 4 not done
      (the per-bug labels for Table 6/7/9/10/11 are already in data/; only the statistics script is missing  🟡 data ready, tables not produced)
```

---

## 2. Tools and Dependencies

| Category | Tool | Version / note | Purpose |
|---|---|---|---|
| Version control | git | ≥2.30 | cloning, `git log --grep` filtering, snapshotting by date |
| Go (old) | Go **1.10 / 1.11** | critical. The paper's data window is 2015-02 ~ 2018-05; old Docker/K8s/etcd commits use GOPATH + vendor / dep, and modern Go fails to compile them | P4 building the buggy versions; P5 running the built-in detector |
| Go (new) | Go 1.21+ | control experiment: detection-rate differences between new and old `-race` | P5 supplementary experiment |
| Static analysis | `tools/goast` (built here) | go/ast + go/parser, no cgo needed | P2 counting creation sites and primitive usage |
| Static analysis (C) | clang `-Xclang -ast-dump` or `cloc` + grep | gRPC-C uses only locks; count `pthread_create` / `pthread_mutex_*` | P2 control group |
| Code size | `cloc --json` or `gocloc` | per-KLOC normalisation | Table 2, Table 4 |
| Runtime measurement | `runtime/trace`, `pprof`, `runtime.NumGoroutine` | built into Go | P3 goroutine count/lifetime |
| Runtime measurement (C) | `/proc/<pid>/task`, `perf sched` | Linux | P3 thread count/lifetime |
| Benchmark | the official gRPC `benchmarks` suite (qps driver) | three workloads: `g_sync_ping_pong`, `sync_ping_pong`, `qps_unconstrained` | P3 |
| Reproduction sandbox | Docker + one Dockerfile per project | Docker/K8s/CRDB need root, network namespaces, multiple processes | P4 isolation and repeatability |
| Statistics and plotting | Python 3.10+, pandas, numpy, scipy, matplotlib | see `scripts/04_stats_figures.py` | P6 |
| Annotation | ~~double independent annotation + Cohen's kappa~~ | **cancelled per §0.6**: labels all come from the artifact, so there is no second independent judgement to compare | P1 |
| Auxiliary | `timeout`, `gdb`, `SIGQUIT` (Go dumps every goroutine stack) | the key means of judging blocking | P4/P5 |

> **Platform advice**: do P3/P4/P5 on Linux (or WSL2 / an Ubuntu container). On Windows `-race` needs cgo + gcc, and
> old Docker/K8s versions behave very differently; the scripts here can be edited on Windows, but should be executed
> on Linux.

**【Status】only half of this list was actually used**

| Used | Not used | Note |
|---|---|---|
| git, Go 1.10.8 (GOPATH), our own `goast`, `cloc`/line counting, `timeout` + SIGQUIT for hangs, pandas | clang AST, `runtime/trace`, `/proc/<pid>/task`, the official gRPC benchmarks, scipy, `sklearn`'s kappa, perf | the six unused items correspond to P3 (two and a half), the gRPC-C comparison in P2, and the significance tests in P6; `sklearn`/kappa is **cancelled per §0.6**, the other five fall in unfinished stages |

Also, the Go versions actually used were more scattered than the "1.10/1.11" in the list: **five major versions in
total** — 1.6.4 (boltdb-begin-lock-leak, boltdb-341), 1.10.8 (all grpc, boltdb-7fb06fee), 1.8.7 + 1.26.8 run in
parallel (part of etcd and kubernetes), 1.26.8 (boltdb-392, cockroachdb, k8s-62464), 1.18.1 (moby-17176). That is not
disorder but the inevitable consequence of "old code needs old toolchains" — yet **that variation was documented
nowhere**, so a reviewer cannot see where the pins are.

---

## 3. Detailed Steps per Stage

### P0 Environment and Data Preparation ✅ (done; measurements in `report/appendix/p0_repo_pin.md`)

**Key action: pin the upstream repositories to the paper's data-collection day.** This step decides whether every
later number can align.

The cut-off **2018-05-21** is not a guess: in the artifact's `bug table.xlsx / application` sheet, the Date column's
Excel serial is 43241 on all six rows. Taking `--before=2018-05-22` is what includes the whole of that day.

**Path strategy** (nothing hard-coded, so no code changes when the machine changes):

| Item | Default location | Override |
|---|---|---|
| Upstream repositories | `6app/` under the project root (also accepts `repos/`) | `REPO_ROOT` |
| Pin tables / logs | `results/out/logs/` | `LOG_DIR` |
| Reports / intermediate results | `results/out/` | `OUT_DIR` |
| Binaries (goast) | the system temp directory | `BIN_DIR` |
| Go toolchains | `go` on `PATH` | `GO_MODERN` / `GO_LEGACY` |

The resolution logic lives in `scripts/_paths.sh` (bash) and in the same-named function at the top of
`00_env_report.py` (python), with identical precedence: environment variable > `code/harness/local.env` > auto-detection
inside the project.

Machine-specific items go into `*.local.env` (not in version control; the tracked template is `code/harness/local.env`).
Why pull that file out separately: on this Windows machine, a self-compiled exe placed under Desktop is denied file
access by system policy (`winapi error #5`), so `BIN_DIR` points at `C:/gs/bin`; Linux has no such restriction.

**Measured cut-off results** (`scripts/00_setup_repos.sh` takes the upper bound → `scripts/00_pin_exact.sh` aligns
exactly):

| Project | Final commit | Date | Commit count | Paper | Error | Clone mode | Checked out |
|---|---|---|---|---|---|---|---|
| BoltDB | `fd01fc79c553` | 2018-03-02 | 816 | 816 | **0** | full | yes |
| etcd | `346589edd1dc` | 2018-05-21 | 14101 | 14101 | **0** | full | yes |
| gRPC-Go | `f66923519395` | 2018-05-21 | 2528 | 2528 | **0** | full | yes |
| Docker | `9bd5d9912f0c` | 2018-05-22 | 35149 | 35149 | **0** | treeless | yes |
| CockroachDB | `cc4511e1be86` | 2018-05-22 | 29485 | 29485 | **0** | treeless | no (on demand) |
| Kubernetes | `1f0d9505790c` | 2018-05-22 | 65684 | 65684 | **0** | treeless | no (on demand) |

**6/6 with zero deviation.** That result did not come from a single clone; it took two steps:

The first step, `--before=2018-05-22`, pins to the upper bound "including all of 5-21", which is necessarily too
large: BoltDB +0, gRPC-Go +3, etcd +6, Docker +11, CRDB +41, K8s +41.

The source of the deviation is that `--before=DATE` is **half-open**: `--before=2018-05-21` means "up to the end of
5-20", whereas `--before=2018-05-22` means "including all of 5-21". Measuring both bounds shows the paper's value
strictly in between, which means the authors sampled at some moment during 5-21:

| Project | Up to end of 5-20 | Up to end of 5-21 | Paper reports | Paper's position within that day |
|---|---|---|---|---|
| etcd | 14088 | 14107 | **14101** | 13th of 19 |
| gRPC-Go | 2527 | 2531 | **2528** | 1st of 4 |
| Docker | 35143 | 35160 | **35149** | 6th of 17 |
| CockroachDB | 29474 | 29526 | **29485** | 11th of 52 |
| Kubernetes | 65680 | 65725 | **65684** | 4th of 45 |

The second step, `00_pin_exact.sh`, walks back from the 5-21 upper bound along first-parent, computing
`rev-list --count` as it goes, until it finds the commit whose count **exactly equals the paper's**. On the
first-parent chain the count is monotonically non-decreasing (a normal commit +1, a merge commit +1 plus the side
branch's commits), so walking back decreases monotonically and converges linearly; at most 19 steps were needed:

| Project | 5-21 upper bound | Count | Steps back | Exact commit | Count |
|---|---|---|---|---|---|
| BoltDB | `fd01fc79c553` | 816 | 0 | `fd01fc79c553` | 816 |
| etcd | `7940113906db` | 14107 | 7 | `346589edd1dc` | 14101 |
| gRPC-Go | `c16e07b13065` | 2531 | 4 | `f66923519395` | 2528 |
| Docker | `da99009bbb11` | 35160 | 5 | `9bd5d9912f0c` | 35149 |
| CockroachDB | `7c7818fd6d8e` | 29526 | 17 | `cc4511e1be86` | 29485 |
| Kubernetes | `e85b81bbee09` | 65725 | 19 | `1f0d9505790c` | 65684 |

Why this step is worth doing: P2's LOC statistics and P4's source snapshots are anchored to code from the same moment
as the paper, so if a later number fails to match there is no "maybe the snapshot is a few commits newer" noise left.
The original derivation record is `C:/gs/logs/pin_exact.tsv`.

**Two key techniques (both learned the hard way)**:

1. **The cut-off must use `--first-parent`.** Without it, `rev-list -1 --before=DATE` can pick a side-branch commit merged in on the same day, whose ancestry may be very short — on moby it measured 2560 commits where the correct value is 35160.
2. **Use `--filter=tree:0 --no-checkout` for large repositories.** moby's full pack exceeds 1GB, repeatedly breaks under the proxy and restarts from scratch on every retry; tree:0 fetches only commit objects (34MB), and `git log --grep` and `rev-list --count` both still work. When P2/P4 actually need the code, run `git checkout <sha>` for the individual commit on demand.

```bash
# full pipeline (already working)
bash scripts/00_setup_repos.sh          # clone + freeze, skip if present; can take a single app
python scripts/00_parse_artifact.py     # artifact → bugs_master.csv
python scripts/00_env_report.py --static
```

**Verifying the old toolchain**: old BoltDB compiled successfully under Go 1.10.8 in GOPATH mode
(`go build ./cmd/bolt`), which shows P4's build path is viable. Note that BoltDB's main package is in `cmd/bolt`,
not at the repository root: the root is the library package, and `go build .` only produces a `.a` archive.

**【Status】✅ done, and the most solid part of the whole document**

- 6 repositories pinned to the paper's data-collection day, commit counts **6/6 with zero deviation**; both the `--first-parent` and `--filter=tree:0` techniques are written into the scripts, so it can be re-run on another machine.
- Table 1's commit counts are aligned; **LOC was computed along the way in P2** (mean absolute deviation 0.7% across the six repositories), but Table 1 itself was never made a standalone table — Stars / Contributors / Description are copied straight from the artifact.
- The one leftover: the path `out/p0_env_report.md` does not exist in the delivery directory; the actual content is in `report/appendix/p0_repo_pin.md` (the path in its title was corrected in place).

---

### P1 Bug Collection and Classification 🟡

1. **Keyword filtering** ✅ (script `scripts/01_mine_commits.py`). The paper's keywords:
   `race, deadlock, synchronization, concurrency, lock, mutex, atomic, compete, context, once, goroutine leak`
   Of these, `context` / `once` / `goroutine leak` are Go-specific primitives and problems; the rest come from the traditional concurrency-bug literature's keyword list.
2. **Deduplication and sampling** ❌ not done (decision in §0.6): sample randomly from the 3211 candidate commits and judge each one "does it fix a concurrency bug". The paper ends with 171.
3. **Two-dimensional classification** 🟡 (the core of the paper's methodology, to be followed strictly by definition):
   - **Behaviour dimension**: blocking (one or more goroutines cannot make progress) vs non-blocking (all can finish but the result is wrong). Note that blocking is defined **more broadly than deadlock**, including acyclic waiting (e.g. waiting on a channel nobody will ever send to).
   - **Cause dimension**: shared memory (Mutex/RWMutex/WaitGroup/Cond) vs message passing (chan / chan mixed with other primitives / context, Pipe, time and other libraries).
4. **Fix-strategy classification** 🟡: Adds / Moves / Changes / Removes / Misc (the enumerations of Table 7 and Table 10).
5. **Consistency check** ❌ not done (decision in §0.6): two people annotate 30% of the sample independently and compute Cohen's kappa (the paper does not report one, but this is the only quantifiable way to replicate the "manual stage"); then compare against the artifact's `bug table.xlsx`, using the agreement rate as your replication-quality metric.

**Output**: `data/bugs.csv`
```
bug_id, app, behavior, cause, cause_sub, fix_strategy, fix_primitive,
fix_commit, introduced_commit, introduced_date, fixed_date, report_url, notes
```

**【Status】🟡 step 1 was done carefully; steps 2 and 5 are deliberately not done per §0.6**

| Step | State | Measured |
|---|---|---|
| 1 keyword filtering | ✅ | four matching conventions measured: title 3,105 (**−3.3%**, inside ±10%), full text 8,500 (+164.7%), two in between 4,347 / 5,155. **But the candidate list was never committed** — `find` turns up no `commits.csv` anywhere, only the summary numbers in the report |
| 2 manual adjudication of 171 | ❌ not done | the 171 and all labels are taken directly from the artifact. `p1_limitation.md` already states "the manual adjudication stage was not replicated"; this line is now upgraded from "unfinished" to "a declared definitional choice" |
| 3 two-dimensional classification | 🟡 | `bugs_master.csv` 171 rows: 85 blocking / 86 non-blocking, 105 shared-memory / 66 message-passing, **identical to paper Table 5 cell by cell**; the convention is recount, not re-annotate (§0.6) |
| 4 fix-strategy classification | 🟡 | the artifact's two per-bug tables carry the labels, and recomputation is identical to Table 7 / 10 / 11; `bugs_master.fix_strategy` is still empty on all 171 rows, but **no longer needs backfilling** — statistics come straight from the artifact tables |
| 5 consistency check | ❌ not done | kappa cancelled. The earlier 34/44 cross-validation is kept as circumstantial evidence, but it validates the keyword-matching convention, not manual-adjudication quality |

**The output format does not match**: the plan calls for `data/bugs.csv` (13 columns), whereas what was delivered is
`data/bugs_master.csv` (14 columns, different field names, and `fix_strategy` empty). Since §0.6 has settled that
"statistics read the artifact's two tables directly", `bugs_master.csv` is demoted to an index table, and downstream
scripts **must no longer depend on its `fix_strategy` column**.

⚠️ One paraphrase to correct: acceptance item P4 says "the paper self-reports 41/41 but admits some were abandoned",
**the paper contains no such sentence**. §4 says only "we reproduced 21 blocking bugs and 20 non-blocking bugs", with
no mention of how many were considered or how many abandoned.

---

### P2 Static Measurement 🟡

**Why grep alone will not do**: `go func(){}()` and `go f()` must be distinguished (Table 2's normal vs anonymous),
`sync.WaitGroup` must be distinguished from a variable of the same name, and a channel's `make/send/recv` are three
different "uses". AST traversal is mandatory.

`tools/goast`'s counting definitions (these must be written down, or the numbers cannot be aligned):

| Paper category | AST rule |
|---|---|
| GoStmt (normal) | `*ast.GoStmt` where `Call.Fun` is not a `*ast.FuncLit` |
| GoStmt (anonymous) | `*ast.GoStmt` where `Call.Fun` is a `*ast.FuncLit` |
| Mutex | number of `Lock/Unlock/RLock/RUnlock` calls on variables of type `sync.Mutex` / `sync.RWMutex` |
| atomic | `atomic.*` selector calls |
| Once | `Once.Do(...)` |
| WaitGroup | `WaitGroup.Add/Done/Wait` |
| Cond | `Cond.Wait/Signal/Broadcast` |
| chan | `make(chan ...)` + `ch <- x` (SendStmt) + `<-ch` (UnaryExpr/ARROW) |
| Misc | Go-specific message-passing libraries such as `context.*`, `io.Pipe` |

Execution:

```bash
python scripts/02_static_metrics.py --repo ../moby --app docker --out out/static_docker.json
```

Time evolution (Fig 2 / Fig 3) ⬜: step by month, `git rev-list -1 --before=<end of month> master` to snapshot, run
goast over each snapshot, and obtain the series of "shared memory share / message passing share" →
`scripts/03_history_usage.py`.

gRPC-C control group ⬜: `grep -c pthread_create` + `clang -Xclang -ast-dump` to count lock usage (the paper's
conclusions: gRPC-C has only 5 thread creation sites, 0.03/KLOC, uses locks only, in 746 places).

**【Status】🟡 Table 2 / Table 4 done; the two "comparison" items (Fig 2/3 and gRPC-C) not done**

- **Table 2 ✅**: our own `goast` recomputation, mean deviation 4.5% across six projects. Per item: Docker 0.186 / 0.18 (+3.3%), etcd −9.1% (largest deviation), gRPC-Go 0.909 / 0.83 (**+9.5%, beyond the paper's upper bound 0.83**), BoltDB 0.22 / 0.22.
- **Table 4 ✅ with reservations**: Mutex has the highest share in all six projects and chan falls in the 18.48%~42.99% band, so both pillar conclusions hold. Once and atomic are not comparable — the paper's classification rule differs from the conventional reading, and without the authors' script it cannot be settled; this is recorded honestly as not comparable in `p2_static.md §4.3`.
- **Fig 2 / Fig 3 ⬜**: `scripts/03_history_usage.py` was never created, and `report/figures/` holds a single `.gitkeep`. This is pure time cost (monthly checkout of six repositories then goast), estimated at 2–3 days.
- **gRPC-C comparison ⬜**: gRPC-C is mentioned zero times anywhere in the repository. It is the paper's only cross-language comparison; without it, Observation 1 (goroutines shorter and more frequent) has Go-side data only and cannot stand.
- Definitional gap: the plan never states Fig 2/3's step size, y-axis definition or how the 2015-02 start point is chosen; these must be settled before execution, or the curves cannot be aligned with the paper's.

---

### P3 Dynamic Measurement ⬜ (not started)

1. Build the gRPC-Go and gRPC-C benchmark client/server (same qps scenario configuration).
2. Three workloads: `g_sync_ping_pong`, `sync_ping_pong`, `qps_unconstrained`. **Note**: because gRPC-C is faster, both must run "the same number of requests", not "the same duration".
3. Metrics collected:
   - Go: `runtime/trace` (most precise, gives each goroutine's start and end) + `NumGoroutine` sampling as cross-validation;
   - C: sample the entry count of `/proc/<pid>/task` every 100 ms.
4. Normalisation: `normalised lifetime = average lifetime of all goroutines / total program runtime` (the paper stresses that absolute values cannot be compared, since the two sides' total runtimes differ).
5. Output: `out/dynamic.csv`, columns = workload, side (client/server), goroutine/thread ratio, normalised average lifetime.

**【Status】⬜ zero progress, and the most expensive item in the document**

Searching the repository for `ping_pong` / `qps_unconstrained` / `runtime/trace` / `/proc/<pid>/task` yields zero
hits — not "done but unrecorded" but genuinely never started. The reason is that it requires building gRPC-C first
(a C++ toolchain plus 2018-era submodules), then matching the same qps scenario, then instrumenting both sides at
once. Estimated at 3–5 days; better to state clearly in the report that "Table 3 is not covered" than to force it on
the last day.

---

### P4 Reproduction Flow for a Single Bug (the core) 🟡

Five steps per bug:

```bash
# 1) locate the buggy version
fix=$(grep -o '^commit [0-9a-f]*' blocking-bugs/boltdb/defdb74*.txt | cut -d' ' -f2)
buggy=$(git rev-parse ${fix}^)      # the parent of the fix = the version with the bug

# 2) checkout and build (old projects need GOPATH + vendor)
git checkout $buggy && GO111MODULE=off go build ./...

# 3) run it the way the bug report describes, under a timeout
timeout 60 ./buggy_binary < trigger_args > run.log 2>&1

# 4) symptom verdict (blocking)
#    method A: no exit before the timeout → judge as hang
#    method B: send SIGQUIT; the Go runtime dumps every goroutine stack,
#              check whether any goroutine is stuck in chan send/recv, sync.Mutex.Lock, Cond.Wait
kill -QUIT $pid

# 5) repeat N times for a success rate; if needed inject sleeps to widen the window
for i in $(seq 1 $N); do ... ; done
```

**Handling non-determinism** (the paper's own words: sometimes many runs are needed, or sleeps added by hand):
- `GOMAXPROCS=1` to amplify particular interleavings;
- insert `time.Sleep` before and after the key critical sections;
- `-race` changes timing, so **detector evaluation must run separately from pure reproduction**, otherwise "the detector changed scheduling so the bug did not reproduce" gets misread as "the detector did not detect".

**The verdict criteria must be fixed in advance**, or the 41 bugs' results are not comparable. Suggested record per
bug in `data/repro.csv`:
```
bug_id, app, behavior, buggy_commit, go_version, build_cmd, trigger_cmd,
runs, successes, symptom_type(hang/panic/wrong_output), evidence_log, reproduced(0/1)
```

**Expected difficulties**:
- Docker / Kubernetes / CockroachDB usually need a full cluster to trigger (etcd dependencies, `--privileged`, multiple nodes), so compose or minikube scenarios must be written;
- some commits depend on retired private repositories or old `dep` lock files → use a `vendor/` directory with `GOFLAGS=-mod=vendor`; if that fails, patch with Go module `replace`;
- the paper itself admits abandoning some bugs because a dependency could not be found or the described symptom could not be observed; replication may abandon the same ones, but must record why.

**【Status】🟡 19/41, the acceptance line (≥25/41) not met, 6 short**

The 19 reproduced (`code/cases/`, one self-contained directory per bug: README + runnable code + raw logs + screenshots):

| Class | Count | Directories |
|---|---|---|
| blocking | **13** | `boltdb-392`, `boltdb-begin-lock-leak`, `cockroachdb-1cc69980`, `etcd-6873-double-lock` (2 bugs), `grpc-793`, `grpc-1293`, `grpc-1424`, `grpc-1459`, `grpc-1850`, `kubernetes-62464-20697` (2 bugs), `moby-17176` |
| non-blocking | **6** | `boltdb-341`, `boltdb-7fb06fee`, `etcd-4997`, `grpc-1667`, `grpc-1687`, `kubernetes-9926` |

- **The quality is adequate**: every one has a buggy / fixed two-sided comparison and raw output; there is no case of "an assertion with no log".
- **Non-determinism handling has landed**: grpc-1850 reaches a 16~20% hit rate over 50 loops (fixed side 50/50 PASS), and the verdict vocabulary was corrected for it — it previously knew only `test timed out` and missed `DeadlineExceeded` when the RPC's own deadline came first; grpc-1459 deadlocks from the third RPC onwards; grpc-1667 always reports `mapassign_fast64` under `-race`.
- **The 22 excluded**: most need a full service stack (Docker daemon, a K8s cluster, multi-node etcd) to trigger, beyond single-machine scope. The report should present this as a deliberate sampling decision, not as "we ran out of time".

⚠️ **A hard problem that will block P5 / P6**: the plan's `data/repro.csv` has 12 fields, of which `go_version` /
`build_cmd` / `trigger_cmd` / `runs` / `successes` / `symptom_type` / `evidence_log` / `reproduced` are
**machine-readable columns**; the delivered `results/data/repro_summary.csv` has only 11 columns
(`case, category, repo, bug_id, fix_commit, buggy_basis, trigger, buggy_verdict, fixed_verdict, owner, evidence`),
with the verdicts written as prose such as "deadlock 10/10". P5 needs to group by behaviour to compute detection
rates, and P6 needs to compute cross-tabulations — both must read numeric columns. **Without those fields, the P5 / P6
scripts cannot be written.** Filling them in takes about half an hour (19 rows at the time of writing; 35 as of 2026-12-02, fields copied from each case README).

---

### P5 Detector Evaluation 🟡

**Built-in deadlock detector** 🟡: built into the Go runtime scheduler, always on; its condition is "no goroutine in
the whole process can make progress". Simply run the successfully reproduced blocking bugs and look for
`fatal error: all goroutines are asleep - deadlock!`. The paper runs each bug once (because these bugs block
deterministically). Expectation: only 2 of 21 hit (both BoltDB). The reasons for misses must be explained: ① another
goroutine still running means it is not a deadlock; ② it only inspects blocking on Go primitives, not goroutines
waiting on external system resources.

**`-race` detector** ⬜: `go build -race`, 100 runs per non-blocking bug, counting "does it report within those 100".
Expectation 10/20 (traditional 7/13, anonymous 3/4, library 0/2, channel 0/1), of which 6 report on the first run and
4 need close to 100 runs. Note that `-race` covers data races only; atomicity and order violations are inherently
undetectable.

**【Status】🟡 Table 8 has one cell, Table 12 never ran**

| Sub-item | State | Measured |
|---|---|---|
| deadlock detector | 🟡 1/13 | only `boltdb-392` was done, **10/10 all hit** — it happens to be one of the two the paper names as detectable (the other, BoltDB#240, is not in this set). The other 12 were not run |
| `-race` ×100 | ⬜ 0/6 | no non-blocking bug has ever had a detection-rate evaluation under `-race`; `-race` appears only in boltdb-392's environment notes and in grpc-1667's reproduction, never as a detection-rate statistic |

- **The acceptance line must be rewritten**: the paper's are 2/21 and 10/20 while our denominators are only 13 and 6, so the plan's "≤3/21 and 8~12/20" can never be met. The correct phrasing is "x of 13 detected (y%), direction consistent with the paper", with no claim of replicating the ratio.
- **Do not put the two numbers side by side**: boltdb-392's 10/10 is "this one bug's own detection rate", the paper's 2/21 is "coverage over the whole set"; sitting them next to each other invites a fatal question.
- **The `-race` environment trap**: `TestDB_Open_InitialMmapSize` always fails under `-race` (`unexpected that the reader blocks writer`), which is a timing assertion slowed down rather than a data race; letting it into the numerator inflates the detection rate — this was already hit once on 10-26.

---

### P6 Statistics and Figures 🟡

- **lift** 🟡: `lift(A,B) = P(AB) / (P(A)·P(B))`. >1 means positive correlation, =1 independence. The paper computes it only for classes with more than 10 samples (small samples have no statistical meaning). For replication, add a Fisher exact test p-value to show significance — that is a bonus point beyond the original.
- **Fig 4 (bug lifetime CDF)** ⬜: needs `introduced_date`. The artifact gives only the fixing commit; the introduction time must be found with `git log -S"<key line changed by the fix>" --reverse` or `git blame <fix>^`, a by-product of P4.
- The mapping from every table/figure to its script goes into the `README`, guaranteeing "figures come from data" 🟡.

**【Status】🟡 the data for all five tables is in hand, not one table produced; lift and Fig 4 not done**

`code/analysis/04_stats_figures.py` was never created; `lift`, `kappa` and `cdf` cannot be found anywhere in the
repository. Yet **the per-bug labels are complete** — in `data/bug_table_blocking.csv` (85 rows) and
`data/bug_table_non_blocking.csv` (86 rows), counted column by column, recomputation matches the paper cell by cell:

| Paper table | Paper value | Recomputed from the existing CSVs |
|---|---|---|
| Table 6 blocking causes | 28 / 5 / 3 / 29 / 16 / 4 | **28 / 5 / 3 / 29 / 16 / 4** ✅ |
| Table 7 blocking fixes | 31 / 14 / 9 / 21 / 10 | **31 / 14 / 9 / 21 / 10** ✅ |
| Table 9 non-blocking causes | 46 / 11 / 6 / 6 / 16 / 1 | **46 / 11 / 6 / 6 / 16 / 1** ✅ |
| Table 10 non-blocking fixes | 42 / 17 / 10 / 14 / 3 | **42 / 17 / 10 / 14 / 3** ✅ |
| Table 11 primitives in patches | 32 / 19 / 10 / 7 / 4 / 3 / 19 | **32 / 19 / 10 / 7 / 4 / 3 / 19** ✅ |

In other words **these 5 tables plus the 2 lift sets need one statistics script** — half a day's work. But the report
must state clearly "recomputed from the artifact's per-bug labels (recount), not independently re-judged
(re-annotate)", otherwise it amounts to claiming the manual classification was redone. The 171 empty rows of
`bugs_master.fix_strategy` are precisely the evidence that nobody has touched that layer.

- **lift not computed**: the paper reports 6 key values (Mutex→Moves 1.52, Chan→Adds 1.42, chan→chan 2.7, anon→data private 2.23, misuse chan→Moves 2.21), all computable from the existing labels, yet not one was computed.
- **Fig 4 not done**: `introduced_date` is missing, requiring `git blame` to trace the introduction commits of the 41, about a day. `feasibility_44.csv` already has `fix_date`; what is missing is the earlier half.
- **Script mapping missing**: `report/figures/` holds only a `.gitkeep`, so "figures come from data" currently has no figures to map.

---

## 4. Engineering Structure

```
repro/                                    ← the actual delivery became code/ data/ docs/ report/ results/
├── replication-plan.md      # this document            ✅ docs/archive/original-group-README.md keeps the old README
├── README.md                # the operating manual (command level)  ✅ but three gaps: clean-machine steps, expected output, runtime
├── go.mod                   # tools/goast module (standard library only)  ✅
├── config/apps.yaml         # project list / keywords / primitive definitions / snapshot time  🟡 folded into code/analysis/local.env and script constants
├── tools/goast/main.go      # AST static statistics (P2)  ✅ code/tools/goast
├── scripts/
│   ├── 00_parse_artifact.py # P0 artifact → bugs_master.csv + validation report  ✅
│   ├── 00_setup_repos.sh    # P0 clone the 6 repositories and freeze the snapshot      ✅ (00_pin_exact.sh aligns exactly)
│   ├── 00_env_report.py     # P0 environment and snapshot summary                    ✅
│   ├── 01_mine_commits.py   # P1 keyword mining → commits.csv          ✅ script exists, output never committed
│   ├── 02_static_metrics.py # P2 calls goast + KLOC normalisation          ✅
│   ├── 03_history_usage.py  # P2 monthly snapshots → Fig 2/3 series            ⬜ not created
│   ├── 04_stats_figures.py  # P6 lift / CDF / cross-tabulations               ⬜ not created
│   └── 05_repro.sh          # P4 single-bug reproduction driver template                🟡 became code/harness/p4_case.sh + one run.sh per case
├── data/                    # bugs_master.csv (171-row master), artifact_manifest.csv (169 patches)  ✅ actually 8 files
└── out/                     # reports and figures                          🟡 out/ became report/appendix + results/
```

**【Status】the structure has already changed once; the tree above is design reference only**

The actual delivery is `code/{analysis,harness,tools,cases}` + `data` + `docs` + `report` + `results`, with one
self-contained directory per bug (`code/cases/{blocking,non-blocking}/<bug>/`), holding the description, runnable
code, raw logs and screenshots together. The file-by-file cross-reference is `docs/MIGRATION.md`.

- **Four scripts exist and are in use but were not in the plan**: `03_compare_paper.py` (comparison against the paper's numbers), `06_feasibility.py` (grading the 44 feasibility rows), `07_audit_bug_table.py` (health check of the label tables), `check_pins.py` (verifying the 6 repository pins).
- **`data/` actually holds 8 files**, not the 2 above: also `bug_table_application.csv` (Table 1), `bug_table_blocking.csv` (85 rows), `bug_table_non_blocking.csv` (86 rows), `repo.lock.tsv` (the 6 exact commits), `repro_targets.csv` (44 rows / 41 bugs), `feasibility_44.csv`.
- **P4's driver changed shape**: the plan imagined one all-purpose `05_repro.sh`; in practice it split into a generic `code/harness/p4_case.sh` plus one `run.sh` per case (because every bug's verdict signal differs, and the all-purpose template became more convoluted, not less).

---

## 5. Risks and Known Deviations (the report's "threats to validity")

1. **Numbers cannot align digit by digit** ✅ resolved: repositories keep evolving unless snapshots are frozen strictly. Response: freeze to 2018-05-31 and state "snapshot + cut-off date" in the report. — in fact frozen to **2018-05-21** (the paper's data-collection day), with 6/6 commit counts and zero deviation.
2. **The original authors' tools are not open source** 🟡 addressed but not closed: Table 2/3/4 can only be "re-implemented by the same method", not "exactly restored". Response: write the counting definitions down explicitly and report our own numbers plus the direction of deviation from the paper (e.g. if your chan count includes send/recv, the ratio will be systematically high). — Table 2 re-implemented with deviations recorded; Table 3 not done.
3. **Manual classification is not reproducible** ❌ turned into a declared definitional choice (see §0.6): the number 171 itself rests on the researchers' judgement. Response: **do not re-judge**, adopt the artifact's published labels, and qualify Table 5 / 6 / 7 / 9 / 10 / 11 as "recount" rather than "replication". — the planned kappa test is cancelled too: with no second independent label set, no meaningful agreement can be computed.
4. **Toolchain rot** 🟡 has happened: Go 1.10's `dep`, retired private dependencies, API changes in `golang.org/x/...`. Response: containerise + record the Go version per bug. — each case's Go version is in its own README, but **there is no summary table**, and five major versions were actually used (1.6.4 / 1.8.7 / 1.10.8 / 1.18.1 / 1.26.8), so a reviewer cannot see where the pins are.
5. **`-race` perturbs timing** ✅ separated: it lowers the reproduction rate, which gets misread as "the detector is useless". Response: run "reproduction" and "detection" as two separate sets of runs and report both success rates. — grpc-1850 / grpc-1459 / grpc-1667 were all reproduced first, then examined under `-race` separately.
6. **Differences in modern Go** ⬜ not done: Go 1.14+ introduced asynchronous preemption and 1.20+ changed the `-race` implementation, so re-runs may do better than the paper (which is a publishable finding, not a bug). — the old-vs-new comparison experiment was never started.

---

## 6. Acceptance Checklist

- [x] **P1: candidate commit count in the same order of magnitude as 3211 (±10%)** — 3,105 (−3.3%), met; per §0.6, "an auditable sampling process" **becomes "labels traceable"**: every table must point to which column and row of the artifact it comes from
- [ ] ~~**P1: 100% alignment with the artifact's reproduced-bug list**~~ — void per §0.6: since all labels come from the artifact, aligning with itself is not a test. The measured 34/44 cross-validation is demoted to circumstantial evidence for the keyword convention (the denominators 41 and 44 were never the same set)
- [x] **P2: per-KLOC creation sites for the six projects fall in 0.18~0.83; the qualitative conclusion gRPC-Go ≫ gRPC-C holds** — the first half is met (five inside the range, **gRPC-Go 0.909 exceeding the upper bound by 9.5%**); the second half **not done** (the gRPC-C comparison is missing)
- [x] **P2: Mutex has the highest share in all six projects; chan's share lies in the 18%~43% band** — both hold (18.48%~42.99%)
- [ ] **P3: under all three workloads the goroutine count exceeds the thread count and the normalised lifetime is shorter** — the whole stage not started
- [ ] **P4: ≥ 25/41 successfully reproduced** — actually **19/41 (46%)**, 6 short. ⚠️ The original sentence "the paper self-reports 41/41 but admits some were abandoned" **is not in the paper**; §4 says only reproduced 21 + 20, so that half-sentence should be deleted
- [ ] **P5: deadlock detector detects ≤ 3/21; `-race` detects 8~12/20** — with denominators of only 13 / 6, this acceptance line itself must be rewritten as "x of 13 detected, direction consistent"
- [ ] **P6: the strongest lift combinations agree in direction (Mutex→Moves, chan→chan)** — data complete, not one lift computed
- [ ] **Report: explicitly list everything "re-implemented" and "not reproducible"** — partly done: the P1 / P2 deviations are in `report/appendix/`, P3 / P5 / P6 still have no corresponding report

**Total: of 9 items, 3 met, 1 void (§0.6), 5 unmet.**

---

## 7. What the Paper Did and How Far the Plan Covers It (supplementary comparison)

The paper's self-reported activities break down into 19 executable operations. **The plan covers 18; the only omission
is the paper's §7 self-built anonymous-function detector** (the original text has one sentence, "several new bugs
were found, one confirmed by a developer", with no numbers and no reproducibility). Positions and states, item by
item:

| # | Paper operation | Location in the paper | Where in the plan | State |
|---|---|---|---|---|
| 1 | metadata of the 6 applications | §2.4 Table 1 | P0 | 🟡 commit counts aligned; LOC computed along the way in P2, never made a standalone table |
| 2 | 11-keyword filtering → 3,211 | §4 | P1 step 1 | 🟡 3,105, list never committed |
| 3 | manual adjudication → 171 | §4 | P1 steps 2, 5 | ❌ not done; all labels from the artifact (§0.6) |
| 4 | two-dimensional classification, Table 5 | §4 | P1 step 3 | ✅ 85/86, 105/66 identical (recomputed) |
| 5 | bug lifetime, Fig 4 | §4 | P6 | ⬜ |
| 6 | reproduce the 41 | §4 | P4 | 🟡 19/41 |
| 7 | Table 2 creation sites | §3.1 | P2 | ✅ mean deviation 4.5% |
| 8 | gRPC-C thread creation sites | §3.1 | end of P2 | ⬜ |
| 9 | Table 3 dynamic measurement | §3.1 | P3 | ⬜ |
| 10 | Table 4 primitive usage | §3.2 | P2 | ✅ both conclusions hold |
| 11 | gRPC-C primitive comparison (746 vs 786) | §3.2 | end of P2 | ⬜ |
| 12 | Fig 2 / Fig 3 series | §3.2 | P2 time evolution | ⬜ |
| 13 | Table 6 blocking causes | §5.1 | P1 step 3 + P6 | 🟡 recomputed from artifact labels, table not produced |
| 14 | Table 7 + lift | §5.2 | P1 step 4 + P6 | 🟡 same, lift not computed |
| 15 | Table 8 deadlock detection | §5.3 | P5 | 🟡 1/13 |
| 16 | Table 9 non-blocking causes | §6.1 | P1 + P6 | 🟡 recomputed from artifact labels, table not produced |
| 17 | Table 10 / 11 + lift | §6.2 | P1 step 4 + P6 | 🟡 same, lift not computed |
| 18 | Table 12 `-race` | §6.3 | P5 | ⬜ 0/6 |
| 19 | self-built anonymous-function detector | §7 | **none** | ❌ out of scope |

**Five things the plan added that the paper did not do** (list separately in the report, do not mix them into
"replication"): P1's Cohen's kappa (**cancelled per §0.6**), P6's Fisher significance tests, P5's Go 1.21+
comparison, P2's counting of gRPC-C with clang AST (the paper does not state its method), and P0's pinning of
snapshots to specific commits (the paper gives only the data-collection day). The latter four are still being done.
