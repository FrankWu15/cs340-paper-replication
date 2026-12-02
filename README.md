# CS340 Research Paper Replication — Team Deliverable

Macau University of Science and Technology · CS340 Research Paper Replication (AY 2026–2027)

Paper: *Understanding Real-World Concurrency Bugs in Go* (Tu, Liu, Song, Zhang; ASPLOS'19)
Artifact: <https://github.com/system-pclub/go-concurrency-bugs>

> **Status (2026-11-22).** Of the **41** bugs the paper marks as reproduced, we completed **24 (59%)**:
> blocking **17/21 (81%)**, non-blocking **7/20 (35%)**. Of the paper's 19 experiments,
> **9 tables are deliverable, 6 of them identical to the paper cell by cell**; the two detector
> experiments (Table 8 / Table 12) have real measurements but smaller denominators than the paper.
> Per-bug detail: [docs/REPRODUCTION-TABLE.md](docs/REPRODUCTION-TABLE.md).

The repository has exactly one layout: the four members' outputs are merged, with **one self-contained
directory per bug, split into blocking / non-blocking** (33 directories, 35 bug points). Where a new
file belongs is defined in [docs/PLACEMENT.md](docs/PLACEMENT.md); where the old material went is
recorded in [docs/MIGRATION.md](docs/MIGRATION.md).

## Team Members

| GitHub | Name | Student ID |
|---|---|---|
| FrankWu15 | Wu Decheng | 1240012684 |
| DreamingZhu111 | Zhu Yiming | 1240012557 |
| icecream1293 | Li Zhenwei | 1240012318 |
| Semliii | Xu Ruxuan | 1240011357 |

## Selected Paper

- **Title**: Understanding Real-World Concurrency Bugs in Go (ASPLOS 2019)
- **Authors**: Tengfei Tu, Xiaoyu Liu, Linhai Song, Yiying Zhang
- **Paper**: <https://songlh.github.io/paper/go-study.pdf>
- **Official artifacts**: <https://github.com/system-pclub/go-concurrency-bugs>

## Milestones

- Team formation: 2026-10-25
- Paper change deadline: 2026-11-01
- Final presentation: 2026-12-01
- Weekly TA commit check: every Sunday 23:59

---

# 1. Where We Stand

## 1.1 In One Sentence

Out of the 171 bugs in the paper, 41 were selected for reproduction experiments (blocking 21 +
non-blocking 20); we reproduced **24** of them, and we record the **reproduction form** in two
separate columns — **11 run against real upstream source, 8 as minimal reproducers, and 5 early
cases with no recorded form**. The split is deliberate; the reason is in Section 3.

## 1.2 By Application

| App | Paper targets | Reproduced | Coverage | Remaining |
|---|---:|---:|---:|---:|
| etcd | 13 | 6 | 46% | 7 |
| grpc-go | 10 | 7 | 70% | 3 |
| boltdb | 4 | 3 | 75% | 1 |
| docker | 8 | 5 | 63% | 3 |
| kubernetes | 4 | 2 | 50% | 2 |
| cockroachdb | 2 | 1 | 50% | 1 |
| **Total** | **41** | **24** | **59%** | **17** |

## 1.3 By Type

| Type | Paper targets | Reproduced | Coverage | Remaining |
|---|---:|---:|---:|---:|
| blocking | 21 | 17 | 81% | 4 |
| non-blocking | 20 | 7 | 35% | 13 |
| **Total** | **41** | **24** | **59%** | **17** |

The gap is almost entirely on the non-blocking side. There are two reasons, both documented:

1. race bugs need `-race` on a matching Go version to surface, and on our machine a
   `go build -race` binary dies at startup with `0xC0000139` (missing race runtime DLL), so we had to
   use observable invariants instead;
2. non-blocking bugs have narrower trigger windows than blocking ones; three samples often miss them
   and tens to hundreds of runs are needed.

## 1.4 The Repository Holds More Bug Points Than 24

The repository accumulates **35 bug points**: 24 fall inside the paper's 41, and **11 are outside the
set** (`defdb743c`, `1cc69980`, etcd#6873, etcd double-lock, k8s#62464, #20697, etcd#4997, grpc#1546,
k8s#9926, docker `0d9e543`, Moby#16309). Out-of-set work is **not counted in the numerator** — that is
a question of definition, not modesty: the paper's 41 are a specific subset, and counting anything
else towards coverage would be overstating.

---

# 2. Experiment-by-Experiment Comparison with the Paper

The paper reports 19 experimental activities. They are split below into four groups — matches, falls
short, disagrees, and not done — and the criterion of each group is stated in its heading.

## 2.1 What Matches (11 experiments / 9 tables, deliverable)

| # | Paper experiment | Paper artifact | Our result | Deviation / verdict |
|---:|---|---|---|---|
| 1 | Metadata of the six applications | Table 1 | Walked each repository back to the cut where the commit count equals the paper's | **6/6 exactly equal, zero error** |
| 2 | Goroutine creation sites | Table 2 | `goast` walks the AST (not regex) over the six repos | Total column **mean absolute deviation 4.5%** |
| 3 | Two-dimensional classification | Table 5 | Recomputed from artifact labels | Identical to the original table |
| 4 | Concurrency primitive usage | Table 4 | Same tool, counts Mutex / chan | **Mutex total +1.8%, chan −8.1%** |
| 5 | Blocking cause distribution | Table 6 | Cross-tabulated from the artifact's two one-hot tables | **6×6 identical, 0 cells differ** |
| 6 | Blocking fix strategies + lift | Table 7 | Same | Cell-for-cell identical; lift Mutex×Moves **1.52**, Chan×Adds **1.42**, same as the paper |
| 7 | Non-blocking cause distribution | Table 9 | Same | **6×6 identical** |
| 8 | Non-blocking fix strategies + lift | Table 10 / 11 | Same | Cell-for-cell identical; anon.×Data Private **2.23**, chan×Moves **2.21**, same |
| 9 | Primitive-ratio evolution | Fig 2 / Fig 3 | 6 applications × 14 quarters | Per-point deviation **0.5–3.3 pp** |
| 10 | gRPC-C vs gRPC-Go | §3.1, Table 4 | Measured on v1.11/v1.12 source | C side **exactly 746**, matching the paper; Go side 771 (−1.9%) |

These 10 rows cover 11 of the paper's 19 items (Table 10 and 11, Fig 2 and 3 each count twice). What
they have in common is that they **depend only on source code and artifact labels, not on runtime**,
which is why they could be done cleanly. Tables 6/7/9/10/11 are the five with a 0-cell difference —
the script carries the paper's numbers as a built-in reference dictionary and exits non-zero on any
mismatch, so this is not a human "close enough" comparison.

## 2.2 What Falls Short (4 items: right direction, smaller denominator)

| Paper experiment | Paper | This work | Nature of the gap |
|---|---|---|---|
| Table 8 · built-in deadlock detector | detected **2** of 21 blocking | 11 tested, **6** detected; but only the 6 real-repo ones are comparable, **1** detected | **denominators not comparable**: 5 of the 6 detections come from minimal reproducers |
| Table 12 · `-race` detection rate | detected **10** of 20 non-blocking | 9 tested, **5** detected; the comparable upstream subset is only 4, **1** detected | denominator 9 (4 comparable) vs 20; 5 of our 9 are minimal |
| Fig 4 · bug lifetime | 171 bugs, all 6 applications | 63 bugs, 3 of 6 applications | reduced scale, same shape |
| Table 3 · dynamic creation sites | 1,000 concurrent → 201,460 threads (ratio 201.46) | 1,000 concurrent → 1,019 goroutines; ÷201.46 = **5.06** (the C thread pool has 5 threads) | **ratio column reproduced**; the lifetime column cannot be aligned |

**Why we do not report 6/11 for Table 8.** The paper's 2/21 means "the real program was run and the Go
runtime itself caught the deadlock". Five of our 11 tested cases are minimal — their deadlock only
proves that the reproducer locks itself up, not that Go caught a real bug. The only line comparable to
the paper is the real-repo one: **1/6**. The remaining 6 blocking cases were never run through the
detector (for 4 of the 11-21 additions, `VERDICT: DEADLOCK` was decided by a 3–5 s external timeout on
the driver side and the log never contains `all goroutines are asleep`), so they enter neither the
numerator nor the denominator.

**Why the five grpc cases are never detected.** The deadlocks are real (provable from SIGQUIT stacks);
the reason for the silence has been confirmed experimentally: `checkdead()` requires every goroutine to
be asleep, no timers pending and no netpoll events, whereas a real server always has IO / select
goroutines alive. That is a **design boundary of the detector**, not a failure of our reproduction.

## 2.3 Where We Disagree with the Paper (3 items, recorded honestly)

None of these three is our mistake; they are cases where **the paper's own data does not recompute**.
Putting them in the report is safer than hiding them, because a reviewer who recomputes the tables will
find them anyway.

**One: the text of Table 7 contradicts the table itself.** The paper states that "all other combinations
are below 1.16", but using the same formula Chan×Changes = **1.63**, above both 1.42 and 1.52 that it
reports. The ordering only returns to 1.52 / 1.42 if the "sample size > 10" filter is also applied to
the fix side (Chan×Changes has only 9 fix samples). The paper does not say which dimension the filter
applies to, so we give both readings.

**Two: the 2.7 for `chan × Channel` cannot be recomputed from Table 11.** We get 3.11 (15% higher).
Reaching 2.7 would require `n(Channel) = 22` or `N ≈ 75`, which suggests the paper's `P(B)` counts
"occurrences of channel in a patch" rather than "bugs that use a channel". We do not bend the numbers.

**Three: the `atomic` / `Once` columns of Table 4 are mirror images.** The paper's `atomic` column
matches our `sync.Once` count in 6/6 repositories (Docker 15↔14, K8s 48↔45, etcd 13↔11, CRDB 16↔13,
gRPC 9↔9, BoltDB 1↔1), while its `Once` column is 5–10× ours. Column misalignment has been ruled out
(the x-coordinates of the header and of the data columns line up one by one), so the only remaining
explanation is that the authors' counting script classifies differently. Without their script we label
these columns **not comparable** and do not guess the rule.

## 2.4 What We Did Not Do (2) and What Is Half-Done (1)

(The paper's item 6, "reproduce the bugs", is not on this list — it is the subject of Section 1: 24/41.)

- **§7, the custom anonymous-function detector** ❌: the paper uses a self-built detector to find
  concurrency bugs related to anonymous functions. That means implementing a static analyzer whose
  effort is independent of the reproduction, and the paper's description of the tool is not detailed
  enough to reimplement, so it is **out of scope this round**.
- **Manual triage of the 3,211 candidates** ⬜: the paper had humans read commits and patches to
  arrive at 171 real bugs. We use the artifact labels directly (and say so) instead of re-doing the
  triage, which would introduce subjective bias and would not be reproducible.
- **The 11-keyword filtering funnel** 🟡: we only reached "the number is close". Recomputing with a
  full-text criterion gives 4,544 candidates, and reconstructing from patch commits gives 3,105
  (paper 3,211, a 3.3% gap); but the paper's human screening from 3,211 to 171 is not reproduced, so
  the middle of the funnel is empty.

---

# 3. Reproduction Form: Two Columns, Never Mixed

This is the most important convention in the repository. "Reproduced" is not one thing — the strength
of the evidence differs a lot:

| Form | Meaning | Count | Which |
|---|---|---:|---|
| **real-repo** | The upstream function body runs unchanged; we only add a driver | **11** | `boltdb-392`, grpc 793/1293/1424/1459/1850, `etcd-4033`/`4474`/`6278`, `moby-8909`, `moby-256` |
| **minimal** | The call sequence is reconstructed from the patch and rewritten on the standard library in a few dozen lines | **8** | `etcd-4679`/`5509`/`6937`, `moby-27782`, `moby-28682`, `kubernetes-30872`, `kubernetes-36377`, `cockroachdb-17112` |
| unlabelled | Early cases; the existing documentation records no form | 5 | `boltdb-341`, `boltdb-7fb06fee`, `grpc-1667`, `grpc-1687`, `moby-17176` |

**What minimal does prove.** That "this call sequence self-deadlocks / reads a dirty state", and that
"applying the fix makes it stop". That is sufficient evidence for **mechanism classification** such as
Tables 6/7.

**What minimal does not prove.** That "the upstream program, when actually run, would fail the same
way" — in a real environment another goroutine may dissolve the race, the program may crash elsewhere
first, or an upper-layer timeout may mask it. That is why minimal cases never count towards Table 8's
detections.

**`moby-27782` is a special case.** We tried to make it real-repo, but the hang we reproduced lands in
`sync.Cond.Wait` inside `fsnotify`, not on the line the patch changes, and is unrelated to whether the
fix is applied — **so that conclusion does not hold**, and we fell back to minimal without counting it
as real-repo. Evidence and commands: [code/cases/real-repo-notes.md](code/cases/real-repo-notes.md).

---

# 4. Classification Rules

| | blocking (paper §5) | non-blocking (paper §6) |
|---|---|---|
| Symptom | the process stalls and stops making progress | the process always finishes |
| Typical signal | `fatal error: all goroutines are asleep - deadlock!`, `go test` timeout | silent without `-race`; with it, `WARNING: DATA RACE`, or a mid-run panic |
| Criterion | the buggy side must hang, the fixed side must exit cleanly | the buggy side must report a race / crash, the fixed side must be clean |
| Common trap | a timeout is not a bug — first rule out an environment-induced Dial hang | a single run may hit "happened not to crash"; multiple runs must be counted |

By this criterion the repository holds 24 blocking bug points (22 directories; `etcd-6873-double-lock/`
and `kubernetes-62464-20697/` contain two each) and 11 non-blocking directories. Per-bug owners and
symptoms: [code/cases/README.md](code/cases/README.md).

---

# 5. Layout

```
.
├── code/
│   ├── analysis/        P0–P2 analysis scripts (commit mining, AST static metrics, paper comparison, feasibility screening)
│   ├── harness/         reproduction drivers (p4_case.sh / p4_probe.sh / p4_deps.sh / 08_repro_boltdb.sh, ...)
│   ├── tools/           goast: Go AST statistics tool
│   ├── extension/       extension experiment: effect of parallelism (GOMAXPROCS) on trigger rate/intensity and -race detection (980 runs)
│   └── cases/
│       ├── blocking/        22 directories / 24 bugs (paper §5)
│       ├── non-blocking/    11 directories / 11 bugs (paper §6)
│       └── real-repo-notes.md   VM environment for the two real-repo cases and three toolchain traps
├── data/                cross-case data: 41 targets, 44 feasibility rows, bug tables, repo.lock.tsv, tables/
├── docs/                process and definitions
│   ├── PLACEMENT.md          placement rules
│   ├── MIGRATION.md          old-path → new-path mapping
│   ├── COMPLETION-STATUS.md  19 experiments item by item (source of §2 above)
│   ├── REPRODUCTION-TABLE.md 41 → 24 detail and the gap list
│   ├── PRESENTATION-REQUIREMENTS.md  presentation requirements broken down
│   └── BATCH-11-18.md, BATCH-11-21.md, BATCH-11-25.md, BATCH-11-28.md  the supplementary batches
├── report/
│   ├── appendix/        six appendices P0/P1/P2/P4/P6 + Table 3, Tables 6–11, gRPC-C comparison
│   └── figures/         Fig 2 / Fig 3 / Fig 4 (SVG + reference crops from the paper)
└── results/
    ├── data/            repro_summary.csv (machine-readable summary of the 33 reproduction records)
    ├── attempts-11-21/  three etcd negative results (tried, not reproduced)
    ├── logs/            (placeholder) per-bug logs travel with their case
    └── shots/           (placeholder) screenshots travel with their case
```

**One bug, one self-contained directory** is the key convention: description, runnable code, raw logs
and screenshots all live under `code/cases/<class>/<bug>/`, so a case can be re-run on its own and
there is no "code in A, evidence in B" broken link. The cost is that `results/logs/` and
`results/shots/` are no longer used as central stores and remain as placeholders.

---

## 5.5 Environment Setup

> Run the commands in order from the repository root. On Windows use Git Bash or WSL; `make` and the
> `.sh` scripts need bash.

**Step 1 — clone the repository**

```bash
git clone https://github.com/FrankWu15/cs340-paper-replication.git
cd cs340-paper-replication
```

**Step 2 — system dependencies**

```bash
sudo apt-get install -y build-essential git python3 python3-pip   # Debian/Ubuntu
python3 -m pip install openpyxl                                   # the only third-party dependency of the analysis scripts
```

**Step 3 — Go toolchains (two are required, both)**

| Purpose | Version | How to install |
|---|---|---|
| Analysis scripts, goast, minimal reproducers (standard library only) | any ≥ 1.18 (1.20+ recommended) | official tarball on `PATH`, referred to as `GO_MODERN` |
| grpc-go (around 2018) | 1.10.8 | unpack to `/usr/local/go1.10.8`, referred to as `GO_LEGACY` |
| boltdb (the Li Zhenwei set) | 1.6.4 | unpack to `/usr/local/go1.6.4` |
| moby 1.3 / k8s 1.6 real source | 1.5.4 / 1.7.6 | unpack to `/usr/local/go1.5.4`, `/usr/local/go1.7.6`; building needs a `CC=gcc-nopie` wrapper |

Always take old Go versions from the archive page at `https://go.dev/dl/`; do not use apt's `golang`,
which is too new to build 2018-era code.

**Step 4 — set local paths (optional but recommended)**

```bash
cp code/harness/local.env code/harness/local.env.bak   # back up the template first
# fill in REPO_ROOT / GO_MODERN / GO_LEGACY / BIN_DIR / OUT_DIR in code/harness/local.env as the comments say
# keep personal paths in *.local.env, which .gitignore excludes, so they cannot be committed by accident
```

**Step 5 — clone the six upstream repositories and pin them to the paper's commits (≈430 MB, 10–30 min the first time)**

```bash
bash code/harness/00_setup_repos.sh
bash code/harness/00_pin_exact.sh
```

Or through the root Makefile (equivalent): `make setup`

**Step 6 — verify the deployment (if this fails, none of the later numbers are trustworthy)**

```bash
python3 code/analysis/check_pins.py     # expected: all 6 repositories match the commit counts in the paper's Table 1
make test                               # check-pins + artifact parsing
```

**Step 7 — build the bug tables and run the first case to validate the environment**

```bash
python3 code/analysis/00_parse_artifact.py       # -> data/bug_table_*.csv, data/bugs_master.csv
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh
# expected: the buggy side prints "fatal error: all goroutines are asleep - deadlock!", 10 rounds take about 100 s
```

**Step 8 — then run what you need**

```bash
make cases                              # list the 33 cases
make case CASE=blocking/grpc-793        # run one case
make goast && make static && make compare   # P2 static metrics and the Table 2 / Table 4 comparison
```

> ✅ **The stale paths left over from the layout unification were fixed in commit `318947c`**; a fresh
> clone needs no patching. `code/harness/run.sh` no longer sources `repro/scripts/_paths.sh` and no
> longer calls `repro/scripts/*.py`; every path is anchored at the repository root and can be
> overridden by environment variables or `*.local.env`. `check_pins.py` reads `data/repo.lock.tsv`
> (falling back to the root-level lock file only if it is missing), and the default directories of
> `07_audit_bug_table.py` became `data/` and `results/out/`. The root `Makefile` is an equivalent
> entry point; `make help` lists every target.
>
> If you hold a clone older than 2026-12-02, run `git pull` first. `make goast` failing with
> `cannot find main module` has the same cause (a missing `code/tools/goast/go.mod`) and is fixed by
> pulling.

---

## 5.6 Provenance & License

**Paper and artifact**

| Item | Content |
|---|---|
| Paper | Understanding Real-World Concurrency Bugs in Go (Tu, Liu, Song, Zhang; ASPLOS'19) |
| Paper PDF | https://songlh.github.io/paper/go-study.pdf |
| Official artifact | https://github.com/system-pclub/go-concurrency-bugs |
| Artifact data table | `bug table.xlsx` (parsed by `00_parse_artifact.py` into `data/bug_table_*.csv`) |

**The six upstream repositories under test and their pinned commits** (identical to
`data/repo.lock.tsv`, which is the authoritative record of the starting code version)

| app | Upstream repository | Pinned commit | Date | Commits (vs. the paper's Table 1) | Clone mode |
|---|---|---|---|---|---|
| boltdb | https://github.com/boltdb/bolt.git | `fd01fc79c553a8e99d512a07e8e0c63d4a3ccfc5` | 2018-03-02 | 816 / 816 ✅ | full |
| etcd | https://github.com/etcd-io/etcd.git | `346589edd1dcb04016594774cef0c0273eeaeb60` | 2018-05-21 | 14101 / 14101 ✅ | full |
| grpc-go | https://github.com/grpc/grpc-go.git | `f66923519395abb416ec5da1ed0db04588a9dfb6` | 2018-05-21 | 2528 / 2528 ✅ | full |
| docker (moby) | https://github.com/moby/moby.git | `9bd5d9912f0cb4fe22b994ac1e7e10038e3be65a` | 2018-05-22 | 35149 / 35149 ✅ | treeless |
| cockroachdb | https://github.com/cockroachdb/cockroach.git | `cc4511e1be866da968b94432d7537cf2bba5af3b` | 2018-05-22 | 29485 / 29485 ✅ | treeless |
| kubernetes | https://github.com/kubernetes/kubernetes.git | `1f0d9505790c4793d5fbb64bfa20241ff739fc6b` | 2018-05-22 | 65684 / 65684 ✅ | treeless |

**Licenses**

| Scope | License |
|---|---|
| Our additions (drivers, `code/analysis`, `code/tools/goast`, experiment data, figures, documentation) | MIT, see the root `LICENSE` |
| boltdb/bolt | MIT |
| etcd-io/etcd, grpc/grpc-go, moby/moby, kubernetes/kubernetes | Apache-2.0 |
| cockroachdb/cockroach | CockroachDB Community License (includes BSL terms), not an OSI-standard open-source license |
| The paper and the official artifact | Copyright the original authors; not redistributed here, only linked |

**No upstream source is redistributed**: the six repositories are cloned on the local machine by
`00_setup_repos.sh` and are excluded by `.gitignore` (`6app/`, `repos/`, `upstream-repos/`, `src/`).
Anyone re-running the experiments must comply with the licenses listed above.

---

## 5.7 Modified Files vs Upstream

**Definitions**: `real-repo` = the upstream function body runs unchanged, we only add a driver and do
not touch the code under test; `minimal` = the call sequence is reconstructed from the patch and
rewritten on the standard library in a few dozen lines, **no upstream source involved**; `unlabelled` =
early cases whose form the existing documentation does not record.

### A. `code/cases/` — 33 case directories

| Case directory | Relation to upstream | Form |
|---|---|---|
| `blocking/boltdb-392` | upstream bolt source + new driver and experiment scripts; the body is unchanged | real-repo |
| `blocking/boltdb-begin-lock-leak` | outside the set (boltdb commit `defdb743c`), standalone reproducer | unconfirmed |
| `blocking/cockroachdb-1cc69980` | outside the set, call sequence reconstructed from the patch | unconfirmed |
| `blocking/etcd-4033` | upstream etcd source + new driver | real-repo |
| `blocking/etcd-4474` | upstream etcd source + new driver | real-repo |
| `blocking/etcd-4679` | call sequence reconstructed from the patch, rewritten on the standard library | minimal |
| `blocking/etcd-5509` | call sequence reconstructed from the patch, rewritten on the standard library | minimal |
| `blocking/etcd-6278` | upstream etcd source + new driver | real-repo |
| `blocking/etcd-6873-double-lock` | outside the set (etcd #6873 + double-lock, 2 bugs); real source | real-repo |
| `blocking/etcd-6937` | call sequence reconstructed from the patch, rewritten on the standard library | minimal |
| `blocking/grpc-793` | upstream grpc-go source + official test driver | real-repo |
| `blocking/grpc-1293` | same as above | real-repo |
| `blocking/grpc-1424` | same as above (Xu Ruxuan's independent evidence also lives here) | real-repo |
| `blocking/grpc-1459` | same as above, probe injection | real-repo |
| `blocking/grpc-1850` | same as above, probabilistic (8/50) | real-repo |
| `blocking/kubernetes-30872` | call sequence reconstructed from the patch | minimal |
| `blocking/kubernetes-62464-20697` | outside the set (#62464 + #20697, 2 bugs), minimal reproducer | minimal |
| `blocking/moby-0d9e543` | outside the set, docker source fragment | unconfirmed |
| `blocking/moby-17176` | early case | unlabelled |
| `blocking/moby-256` | upstream moby 1.3 source + old Go 1.5.4 toolchain | real-repo |
| `blocking/moby-27782` | real-repo was attempted and failed; fell back to a minimal reproducer (the hang site is unrelated to the patch) | minimal |
| `blocking/moby-8909` | upstream moby source + old Go toolchain | real-repo |
| `non-blocking/boltdb-341` | early case; the patch's own test is ineffective, replaced by independent probes | unlabelled |
| `non-blocking/boltdb-7fb06fee` | early case | unlabelled |
| `non-blocking/cockroachdb-17112` | call sequence reconstructed from the patch | minimal |
| `non-blocking/etcd-4997` | outside the set; measured with `-race`, includes `real-source-evidence/` | unconfirmed |
| `non-blocking/grpc-1546` | outside the set, WriteStatus race | unconfirmed |
| `non-blocking/grpc-1667` | early case | unlabelled |
| `non-blocking/grpc-1687` | early case (the first run was recorded as `NOTRUN` because the test package directory was wrong) | unlabelled |
| `non-blocking/kubernetes-36377` | call sequence reconstructed from the patch | minimal |
| `non-blocking/kubernetes-9926` | outside the set; measured with `-race` | unconfirmed |
| `non-blocking/moby-28682` | call sequence reconstructed from the patch | minimal |
| `non-blocking/moby-2d21996` | to be confirmed (probably out-of-set Moby #16309) | unconfirmed |

Auxiliary files (not cases): `code/cases/README.md` (owner and symptom of each bug),
`code/cases/real-repo-notes.md` (VM environment for the real-repo cases and three toolchain traps),
`code/cases/non-blocking/{make_figures.py, run_race.sh, xu-2684-nonblocking-overview.md}`.

### B. Everything else new under `code/` (all written by us)

| Path | Content |
|---|---|
| `code/analysis/00_env_report.py` … `09_fig23.py` | P0–P6 analysis pipeline: artifact parsing, keyword mining, static primitive counting, cell-by-cell comparison with the paper's tables and figures, lifetime CDF, feasibility screening, bug-table audit, primitive evolution, Fig 2/3 reconstruction |
| `code/analysis/{check_pins.py, extract_fig23.py, _paths.sh, local.env, README.md}` | commit-alignment check, vector-curve extraction from the paper PDF, paths and environment variables, script notes |
| `code/analysis/grpc-c-creation`, `grpc-c-primitives`, `table3-dynamic` | the C-side comparison for paper §3.1/§3.2 (thread creation sites, `gpr_mu_*` 746 calls, the 5.06 ratio of Table 3) |
| `code/tools/goast` | our Go AST counter (5 primitive classes, goroutine creation sites) |
| `code/harness/p4_case.sh`, `p4_probe.sh`, `p4_deps.sh`, `p4_grpc_logs.sh` | official-test driver (A), probe driver (B), dependency fetch, bulk grpc logs |
| `code/harness/00_setup_repos.sh`, `00_pin_exact.sh` | clone the 6 repositories and pin the commits |
| `code/harness/08_repro_boltdb.sh`, `xu_boltdb_setup.sh`, `xu_boltdb_run.sh` | dedicated reproductions for the two boltdb cases (Go 1.6.4) |
| `code/harness/{Makefile, run.sh, local.env, _paths.sh, README.md}` | wrapper layer and environment template |
| `code/p5_run_one.sh` | single-case entry point for the P5 detector evaluation |
| `code/extension/` | extension experiment: effect of a GOMAXPROCS sweep on trigger rate / intensity and on `-race` detection rate (5 bugs, 980 runs) |

### C. Data and documentation (written by us)

| Path | Content |
|---|---|
| `data/repo.lock.tsv` | pinned commits of the 6 repositories (source of the table above) |
| `data/artifact_manifest.csv` | file manifest and provenance of the official artifact |
| `data/bug_table_blocking.csv`, `data/bug_table_non_blocking.csv`, `data/bug_table_application.csv`, `data/bugs_master.csv` | bug tables parsed from the official artifact (41 targets / 44 patch commits) |
| `data/repro_targets.csv`, `data/etcd_targets.csv`, `data/docker_targets.csv`, `data/feasibility_44.csv` | the 41 reproduction targets, per-application detail, the 44-row feasibility screening |
| `data/tables/*.csv` | recomputed Tables 6/7/9/10/11 (the script self-checks against the paper's numbers) |
| `data/evolution_primitive_usage.csv`, `data/fig2_paper_raw.csv`, `data/fig3_paper_raw.csv`, `data/fig23_compare.csv` | measured primitive evolution for Fig 2/3, values extracted from the paper's figures, point-by-point comparison |
| `data/bug_lifetime.csv`, `data/lifecycle_cdf.csv` | bug lifetime and CDF for Fig 4 |
| `data/grpc_c_creation_sites.csv`, `data/table3_dynamic.csv` | gRPC-C thread creation sites, measured dynamic goroutine counts for Table 3 |
| `results/data/repro_summary.csv` | machine-readable summary of the 33 reproduction records |
| `results/attempts-11-21/` | three etcd negative results (tried, not reproduced, not counted in the numerator) |
| `report/appendix/*.md`, `report/figures/*.svg` | six appendices (P0/P1/P2/P4/P6, Table 3, Tables 6–11, gRPC-C comparison) and the figures |
| `docs/{PLACEMENT,MIGRATION,COMPLETION-STATUS,REPRODUCTION-TABLE,PRESENTATION-REQUIREMENTS,BATCH-11-18,BATCH-11-21}.md` | placement rules, migration map, the 19 experiments item by item, the 41→24 detail, the presentation breakdown, the supplementary batches |

### D. Excluded by `.gitignore`, not distributed with the repository (not counted as changes)

`6app/`, `repos/`, `upstream-repos/`, `src/` (upstream source, ≈427 MB), `code/harness/_work/` (build
snapshots, ≈14 MB), `*.pdf` (the paper PDF, for copyright reasons), build products such as
`*.exe/*.test/*.so`, and `*.local.env` (machine-specific paths).

---

# 6. How to Run

The environment depends on the age of the code under test:

| Target | Toolchain | Mode |
|---|---|---|
| grpc-go (around 2018) | Go 1.10.8, `GOROOT=/usr/local/go1.10.8` | `GO111MODULE=off`, GOPATH |
| boltdb (around 2015, the Xu Ruxuan set) | Go 1.6.4 | GOPATH |
| moby 1.3 / k8s 1.6 real source | Go 1.5.4 / 1.7.6, needs a `CC=gcc-nopie` wrapper | GOPATH (`vendor/src` layout) |
| all other minimal reproducers | any Go 1.8–1.26 (standard library only) | module |

```bash
# grpc official tests (793 / 1293 / 1424 / 1687)
cd code/cases/blocking/grpc-793 && bash run.sh

# probe-based cases (1459 / 1667 / 1850)
cd code/cases/blocking/grpc-1459 && bash run.sh 3 30
cd code/cases/blocking/grpc-1850 && bash run_loop.sh 50   # probabilistic; three runs will not show it

# Wu Decheng's projects
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh

# the two boltdb cases (Li Zhenwei's set)
bash code/harness/08_repro_boltdb.sh

# the 7 cases added on 11-21: each directory has its own run.sh and infers the case name
cd code/cases/blocking/moby-8909        && RUNS=3 bash run.sh
cd code/cases/blocking/moby-256         && RUNS=3 bash run.sh
cd code/cases/blocking/moby-27782       && RUNS=3 bash run.sh
cd code/cases/blocking/kubernetes-30872 && RUNS=3 bash run.sh
cd code/cases/non-blocking/moby-28682   && RUNS=3 bash run.sh
cd code/cases/non-blocking/kubernetes-36377 && RUNS=3 bash run.sh
cd code/cases/non-blocking/cockroachdb-17112 && RUNS=3 bash run.sh

# the two real-repo cases need the VM (upstream source + old Go)
bash code/cases/blocking/moby-8909/run_real.sh
bash code/cases/blocking/moby-256/run_real.sh
```

Those 7 cases print their verdict on the first line: `VERDICT: DEADLOCK` (stalled beyond the
threshold, exit code 2), `VERDICT: BUG` (a logic assertion failed, exit code 3), `VERDICT: OK` (exit
code 0). The verdict is also written to each case's `results/verdict.txt`, and a case counts as
`REPRODUCED` only when the buggy side fails and the fixed side has 0 failures.

`run.sh` takes the repository path from `P4_REPO`, defaulting to
`$HOME/gopath/src/google.golang.org/grpc`. The verdict vocabulary
(`PASS`/`FAIL`/`TIMEOUT`/`NOTRUN`/`ERROR`/`DEADLINE`) is defined in `code/harness/README.md`.

---

# 7. Expected Output

After running a case you should be able to match what is below. Artifacts come in four shapes, all of
which are real formats already present in the repository.

## 7.1 The Six Verdicts

| Value | Meaning | Produced by |
|---|---|---|
| `PASS` | the test / program completed normally | `p4_case.sh`, `run.sh` |
| `FAIL` | a test assertion failed, or the program panicked | same |
| `TIMEOUT` | the per-run timeout expired and the process was killed | same |
| `NOTRUN` | the `-run` regex matched no test yet the tool printed `ok`; **must not count as a pass** | `p4_case.sh` |
| `ERROR` | build failure, missing repository, other environment errors | same |
| `DEADLINE` | the RPC hit the test's own deadline (only counted when `P4_DEADLINE_HIT=1`) | `p4_case.sh` |

## 7.2 Four Shapes of Artifacts

| Shape | File | Cases |
|---|---|---|
| Per-run verdict summary | `logs/summary.txt` | all grpc cases (793 / 1293 / 1424 / 1459 / 1546 / 1667 / 1687 / 1850) |
| Single-line conclusion | `results/verdict.txt`, e.g. `buggy=HANG fixed=PASS` | the minimal dual-binary cases added on 11-21 |
| Machine-readable per-round table | `results/summary.csv`, with `exit_code`, `wall_clock_ms`, `deadlocked` | boltdb-392, etcd-6873, k8s-62464, cockroachdb-1cc69980 |
| Machine-readable global table | `results/data/repro_summary.csv` (33 rows, all cases) | the whole repository |

## 7.3 Real Samples

Go's native detector, end of `code/cases/blocking/boltdb-392/results/raw/buggy-01.log`:

```
fatal error: all goroutines are asleep - deadlock!
```

The same case's `results/summary.csv`:

```
mode,run,exit_code,wall_clock_ms,deadlock_reported,timed_out,last_trace_ms,result_line,log_file
buggy,01,2,422,1,0,14.492,"NA",results/raw/buggy-01.log
```

A `-race` case, `code/cases/non-blocking/etcd-4997/results/real-source-evidence/sample_race_report.log`:

```
WARNING: DATA RACE
Write at 0x00c0000c6048 by goroutine 8:
  main.(*consistentIndex).setConsistentIndex()
```

On a hit the exit code is **66**, not 0 — that is how "ran but did not hit" is told apart from "passed
cleanly".

## 7.4 What Counts as "This Bug Is Reproduced"

- **blocking** (paper §5): the buggy side must hang (`TIMEOUT`, Go's native deadlock, or exit 2) and
  the fixed side must exit cleanly;
- **non-blocking** (paper §6): the buggy side must report a race or crash (`WARNING: DATA RACE` /
  exit 66, SIGSEGV, panic) and the fixed side must be clean;
- `NOTRUN` is not a pass, and a timeout is not a bug — first rule out an environment-induced Dial hang
  using the fixed side and a blank run;
- for probabilistic bugs, three runs missing the bug is normal (`grpc#1850` triggers 8 times in 50);
  count over many runs instead of reporting a single one;
- the expected verdict of every case is in the `buggy` / `fixed` columns of
  [results/data/repro_summary.csv](results/data/repro_summary.csv); details are in
  `code/cases/<class>/<bug>/README.md`.

---

# 8. Runtime

The accounting first: the wall-clock figures below are **upper bounds derived from the script
parameters** (rounds × per-run timeout × 2 sides), not measured medians. They **exclude** the first
clone of the six upstream repositories, the installation of the old Go 1.5.4 / 1.6.4 / 1.7.6 / 1.10.8
toolchains, and the first build of the old projects. The only case with a complete measurement is
`boltdb-392`: 40 trials in about **75 s** (line 67 of `code/cases/blocking/boltdb-392/report/report.md`;
per-trial wall clock in `results/summary.csv`).

| Driver family | Representative case | Script parameters | Wall-clock bound per case |
|---|---|---|---|
| Upstream official tests | grpc-793 / 1459 / 1667 | 3 runs × 30 s × 2 sides | ≈ 3 min |
| same | grpc-1293 / 1424 / 1687 | 3 runs × 60 s × 2 sides | ≈ 6 min |
| same | grpc-1546 | 3 runs × 120 s × 2 sides | ≈ 12 min |
| same (probabilistic) | grpc-1850 | 50 runs × 40 s × 2 sides | bound ≈ 67 min; returns on a hit, usually 3–5 min |
| Go native detector | boltdb-392 | 10 rounds × 5 s × 2 modes | ≈ 100 s (75 s measured) |
| same | kubernetes-62464-20697 (2 bugs) | 20 rounds × 5 s × 2 modes | ≈ 7 min |
| same | etcd-6873-double-lock (2 bugs) | 20 rounds × 8 s × 2 modes | ≈ 11 min |
| same | cockroachdb-1cc69980 | 20 rounds × 2 sides, no outer timeout | seconds; most time is `go build` |
| minimal dual binary | the 7 cases added on 11-21 | 3 rounds × 2 sides, watchdog 2–10 s | ≈ 1–2 min |
| real-repo (VM + old Go) | moby-8909 / moby-256 | one build + one run | first build 10–20 min, then seconds |
| `-race` counting | etcd-4997 / kubernetes-9926 | 20 rounds × 5000 iter, two Go toolchains | all 120 runs finish in about 12 s measured |

**Running the whole repository from scratch**: 33 cases including cloning, installing several Go
toolchains and the first build of the old projects add up to roughly **half a day to a day**; re-running
only the already-built core cases takes about **2–3 hours**.

To validate quickly without waiting for full rounds, the scripts accept compressed parameters:

```bash
REPEAT=3 TIMEOUT_SEC=2s bash scripts/run_experiments.sh   # the boltdb-392 / etcd-6873 / k8s-62464 family
RUNS=1 bash run.sh                                        # the minimal dual-binary family
N=3 ITERS=100 bash scripts/run_experiments.sh             # the etcd-4997 / k8s-9926 family
bash run.sh 1 10                                          # grpc cases: 1 round × 10 s
```

Time yourself with `/usr/bin/time -p bash run.sh`, not with the shell builtin `time`, whose default
output is hard to compare.

---

# 9. Known Limitations

- **17 of the 41 remain**: etcd 7, docker 3, grpc 3, kubernetes 2, cockroachdb 1, boltdb 1. Three of
  them (etcd#3593 / #8183 / #3060) were **tried and not reproduced**; the negative results are kept in
  `results/attempts-11-21/` and are not counted in the numerator.
- **Table 8's real-repo denominator is only 6** (Table 12's upstream subset only 4); neither table may
  be padded with minimal results — `-race` has 9 tested and 5 detected overall, but 5 of the 9 are
  minimal, so cross-study comparison uses the upstream row only.
- **The lifetime column of Table 3 cannot be aligned**, so only the ratio column is reported
  (5.06 vs 5).
- **CockroachDB's shape does not match in Fig 2/3** (MAE 3.3 pp, r ≈ 0), which is the same thing as
  its −18% Total in Table 4. It is labelled as such; no tuning was done to make it look better.
- **Two bugs have independent evidence from two members**: `boltdb#341` and `grpc#1424`; both sets of
  logs are kept and cross-check each other.
- **Some cases are mechanism-level minimal reproductions**, not the whole Docker / Kubernetes / etcd
  running; each README states the reduced scope, with no exaggeration.
- **The per-stage summaries are not in the repository**: the early per-student READMEs have been merged
  into the case READMEs and this file, so that a single number never has two definitions.

## Commit Convention

The course checks every member's substantive commits weekly, and **a commit message must carry the
student ID and full name**, otherwise that week's contribution cannot be attributed.

One-time setup per clone (use the email bound to your own GitHub account, so the commit links to your
profile):

```bash
git config user.name  "<your name in pinyin>"
git config user.email "<the email bound to your GitHub account>"
```

Branching: working on `main` is fine at this size of project. Rebase before pushing if the remote has
moved; do not force-push a commit that someone else has built on.
