# CS340 Research Paper Replication — Group Deliverable

Macau University of Science and Technology, CS340 Research Paper Replication (AY 2026–2027)

Replicated paper: *Understanding Real-World Concurrency Bugs in Go* (Tu, Liu, Song, Zhang; ASPLOS'19)
Dataset: <https://github.com/system-pclub/go-concurrency-bugs>

> **Current progress (2026-12-02)** Of the **41** targets the paper marks as reproduced, we have completed **24 (59%)**;
> blocking **17/21 (81%)**, non-blocking **7/20 (35%)**. Of the paper's 19 experiments,
> **9 tables are directly deliverable, and 6 of them match the paper** — Table 5 recomputed from the artifact labels,
> and Table 6/7/9/10/11 asserted cell by cell against the paper's numbers by script; the two detector experiments
> (Table 8 / Table 12) have measurements, but on a smaller denominator than the paper. The item-by-item list is in
> [docs/REPRODUCTION-TABLE.md](docs/REPRODUCTION-TABLE.md).

This repository has exactly one structure: the output of all four members has been merged into a unified layout —
**one self-contained directory per bug, split into blocking / non-blocking** (33 directories, 35 bug points). Where a
file belongs is defined in [docs/PLACEMENT.md](docs/PLACEMENT.md); where the older material moved is in
[docs/MIGRATION.md](docs/MIGRATION.md).

## Deliverables at a Glance

`report/` is the **appendix set**, not the final report. The course requires three separate deliverables. The report
and the deck are **delivered through the course channel and are deliberately not versioned here** — this table states
what does and does not live in the repository, so that a reader does not mistake the appendix for the whole submission.

| Deliverable | Required by | State in this repository |
|---|---|---|
| Code, data, per-case evidence | weekly repository check | ✅ complete — `code/`, `data/`, `results/`, `report/appendix/`, `report/figures/` |
| Final report (English, PDF) | course submission | **not kept here by design** — submitted outside the repository; the eleven appendix reports it is assembled from are in `report/appendix/` |
| Presentation deck (PPT or PDF, page numbers) | `docs/PRESENTATION-REQUIREMENTS.md` | **not kept here by design** — structure requirements are in `docs/PRESENTATION-REQUIREMENTS.md` |
| `v1.0` tag | `docs/GAP-LIST.md` item A1 | ❌ **not yet created** — only the process tags `pre-unify-2026-11-14` and `backup/before-rollback` exist |

The appendix files are written so that each number in the final report can be traced back to a script and a CSV
(see the mapping table in [report/README.md](report/README.md)).

## Team Members

| GitHub | Name | Student ID |
|---|---|---|
| FrankWu15 | Wu Decheng | 1240012684 |
| Dream1ng318 | Zhu Yiming | 1240012557 |
| icecream1293 | Li Zhenwei | 1240012318 |
| Semliii | Xu Ruxuan | 1240011357 |

Semliii's four cases, pinned personal environment, complete rerun commands and file-level changes:
[Personal replication guide](docs/SEMLIII-README.md).

## Selected Paper

- **Title**: Understanding Real-World Concurrency Bugs in Go (ASPLOS 2019)
- **Authors**: Tengfei Tu, Xiaoyu Liu, Linhai Song, Yiying Zhang
- **Paper**: <https://songlh.github.io/paper/go-study.pdf>
- **Artifacts**: <https://github.com/system-pclub/go-concurrency-bugs>

## Milestones

- Team formation: 2026-10-25
- Paper change deadline: 2026-11-01
- Final presentation: 2026-12-01
- Weekly commit check: every Sunday 23:59

---

# Part I — Where We Are Now

## 1.1 In One Sentence

The paper selects 41 bugs out of 171 for replication experiments (blocking 21 + non-blocking 20). We reproduced
**24** of them, and record the "reproduction form" in two separate columns — **15 run against real upstream source,
9 are minimal reproduction bodies**. Every one of the 24 rows is labelled; the item-by-item list is in Part III. This
split is kept deliberately, because the two forms carry very different evidential weight — the reasoning is in Part III.

## 1.2 By Application

| Application | Paper targets | Reproduced | Coverage | Not done |
|---|---:|---:|---:|---:|
| etcd | 13 | 6 | 46% | 7 |
| grpc-go | 10 | 7 | 70% | 3 |
| boltdb | 4 | 3 | 75% | 1 |
| docker | 8 | 5 | 63% | 3 |
| kubernetes | 4 | 2 | 50% | 2 |
| cockroachdb | 2 | 1 | 50% | 1 |
| **Total** | **41** | **24** | **59%** | **17** |

## 1.3 By Type

| Type | Paper targets | Reproduced | Coverage | Not done |
|---|---:|---:|---:|---:|
| blocking | 21 | 17 | 81% | 4 |
| non-blocking | 20 | 7 | 35% | 13 |
| **Total** | **41** | **24** | **59%** | **17** |

Almost the entire gap is in non-blocking. Two reasons, both documented in the repository:

1. Race-type bugs depend on `-race` exposing them under a particular Go version combination, while on this machine
   any `go build -race` binary aborts at startup with `0xC0000139` (missing race-runtime DLL), so we fall back to
   observable invariants as evidence;
2. The trigger window for non-blocking bugs is narrower than for blocking ones, so 3 samples routinely miss it and
   tens to hundreds of rounds are needed.

## 1.4 The Repository Has More Bug Points Than 24

The repository holds **35 bug points** in total: 24 fall inside the paper's 41, the other **11 are outside the set**
(`defdb743c`, `1cc69980`, etcd#6873, etcd double-lock, k8s#62464, #20697, etcd#4997, grpc#1546, k8s#9926,
docker `0d9e543`, Moby#16309). Work outside the set is **not counted in the numerator** — this is a matter of
definition, not modesty: the paper's 41 is a specific subset, and counting outside work towards coverage would be
an overclaim.

---

# Part II — Item-by-Item Comparison with the Paper

The paper contains 19 experimental activities. **"19" is our own decomposition** — the paper has no numbered list of
experiments, so we split its tables, figures and empirical sections into countable items; the mapping from item number
to paper location is the table in [docs/COMPLETION-STATUS.md](docs/COMPLETION-STATUS.md) §2, and it is the only place
that numbering is defined. They are grouped below into "matches / has a gap / disagrees with the paper / not done",
with the criterion for each group stated in its heading.

## 2.1 Matches (10 rows covering 12 of the 19 items; 9 tables directly deliverable)

| # | Paper experiment | Paper output | Our result | Deviation / verdict |
|---:|---|---|---|---|
| 1 | Metadata of the six applications | Table 1 | Per-repository backtracking to the commit count equal to the paper's | **6/6 exact, zero deviation** |
| 2 | Goroutine creation sites | Table 2 | `goast` walks the AST (not regex) over six repositories | Total column: **mean absolute deviation 4.5%** |
| 3 | Two-dimensional classification | Table 5 | Recomputed from artifact labels | Identical to the original table |
| 4 | Concurrency primitive usage | Table 4 | Same tool, Mutex / chan | **Mutex total +1.8%, chan −8.1%** |
| 5 | Blocking cause distribution | Table 6 | Cross-tabulation of the artifact's two one-hot tables | **6×6 identical cell by cell, zero differences** |
| 6 | Blocking fix strategies + lift | Table 7 | Same as above | Identical cell by cell; lift Mutex×Moves **1.52**, Chan×Adds **1.42**, same values as the paper |
| 7 | Non-blocking cause distribution | Table 9 | Same as above | **6×6 identical cell by cell** |
| 8 | Non-blocking fix strategies + lift | Table 10 / 11 | Same as above | Identical cell by cell; anon.×Data Private **2.23**, chan×Moves **2.21**, same values |
| 9 | Primitive ratio evolution over time | Fig 2 / Fig 3 | 6 applications × 14 quarters, except CockroachDB 13 points (83 points in total) | **Per-application mean** deviation 0.5–3.3 pp (shared-memory side; 0.7–3.2 pp on message-passing); worst single point **8.2 pp** |
| 10 | gRPC-C vs gRPC-Go comparison | §3.1, Table 4 | Measured on v1.11/v1.12 source | C side **746 exact hit** (paper: 746), Go side 771 (−1.9%) |

These 10 rows cover **12** of the paper's 19 items (Table 10 and 11, Fig 2 and 3 each count twice; the gRPC-C row maps
to paper §3.1/§3.2 and is not one of the numbered 19). What they have in common is that **they depend only on source
code and artifact labels, not on runtime**, which is why they come out comparatively clean.

Six of them match the paper, but by two different routes: **five tables — Table 6/7/9/10/11 — are zero-difference cell
by cell**, because the scripts embed the paper's reference dictionary and exit non-zero on any mismatched cell; this is
not a human "close enough" comparison. **Table 5** is the sixth, and it is a weaker kind of match: it is recomputed
from the artifact's own labels, so it agrees with the paper by construction rather than by assertion against a
transcribed reference.

## 2.2 Has a Gap (4 items: right direction, smaller denominator)

| Paper experiment | Paper | This work | Nature of the gap |
|---|---|---|---|
| Table 8 · built-in deadlock detector | detects **2** of 21 blocking | **6** comparable cases measured, **1** detected; 5 further detections exist outside the paper's 41 and are not counted | **Denominator cannot be 11**: 5 of our 11 measured cases are outside the set, and 11 in-set blocking cases were never run through the detector |
| Table 12 · `-race` detection rate | detects **10** of 20 non-blocking | 9 measured, **5** detected (upstream subset 4 measured, **1** detected) | Denominator 9 vs 20 |
| Fig 4 · bug lifetime | 171 bugs, all 6 applications | 63 bugs, 3/6 applications | Reduced scale, matching shape |
| Table 3 · dynamic creation sites | `qps_unconstrained` client ratio **201.46** (goroutines ÷ threads, not a thread count) | Go side measured at 1000 concurrency: 1019 goroutines / 7 threads = **145.57**, i.e. **−27.7%** against 201.46 | **Ratio column not replicated**: the measured ratio is 28% low; the C side never built, so the denominator is borrowed from the paper rather than measured |

**Why Table 8 cannot be reported as 6/11.** The paper's 2/21 means "the real program ran and the Go runtime itself
caught the deadlock". Two different denominators have to be kept apart here, because the repository contains blocking
cases **outside** the paper's 41 as well as inside it:

| Group | Blocking bug points | Through the detector | Detected | Comparable with the paper? |
|---|---:|---:|---:|---|
| **Inside the paper's 41** — the 17 we reproduced | **17** | **6** | **1** | **yes — this is 1/6** |
| ↳ of which not measured: `etcd` #4033/4474/4679/5509/6278/6937, `moby` #17176/#8909/#256/#27782, k8s#30872 | 11 | 0 | 0 | no row, or a row still marked `todo` |
| **Outside the 41** — supplementary, counted nowhere | 7 | 5 | 5 | **no** — see below |
| Repository total | 24 | 11 | 6 | — |

The paper-comparable row is therefore **1/6**, not 6/11: only `boltdb-392` and the five grpc cases sit on the same
footing as the paper's 21, and only `boltdb-392` is reported. The 5 detections in the out-of-set row come from minimal
reproduction bodies (`cockroachdb-1cc69980`, `etcd-6873` ×2, `kubernetes-62464`/`#20697`); their `DEADLOCK` label only
proves that the reproduction body itself locks up, not that Go caught a real bug, so folding them into the numerator
would inflate the result against a denominator they do not belong to.

The 11 in-set blocking cases that the detector never saw are not one homogeneous gap: the 6 etcd cases were reproduced
on 11-18 and 11-21 and are **absent from `results/data/p5_checklist.csv` altogether**; `moby-17176` has a row still
marked `todo`; and `moby-8909`, `moby-256`, `moby-27782`, `kubernetes-30872` were added after the P5 run and have no row
at all. Their `VERDICT: DEADLOCK` was decided by a 3–5 second external timeout on the driver side, and the logs contain
no `all goroutines are asleep`, so even if they were run they would enter neither the numerator nor the denominator by
the current criterion.

**Why none of the five grpc cases reports.** The deadlock is real (provable from SIGQUIT stacks); the reason it is
not reported has been confirmed empirically: `checkdead()` requires every goroutine to be asleep with no timers
pending and no netpoll events, while a real server always keeps IO / select goroutines alive. This is **a design
boundary of the detector**, not a failure on our side.

## 2.3 Where We Disagree with the Paper (3 points, recorded as found)

These are not our mistakes: they arise when **recomputing from the paper's own data**. Recording them is safer than
hiding them, because a grader checking the paper's tables will find them anyway.

**One — Table 7's prose contradicts its own table.** The text claims "all remaining combinations are below 1.16",
but under the same formula Chan×Changes = **1.63**, higher than both 1.42 and 1.52 that it reports. Only when the
"sample count > 10" filter is also applied to the fix side (Chan×Changes has just 9 fix samples) does the ordering
return to 1.52 / 1.42. The paper does not say which dimension the filter applies to, so we report both conventions.

**Two — `chan × Channel`'s 2.7 cannot be recomputed from Table 11.** We obtain 3.11 (15% off). Reproducing 2.7
would require `n(Channel) = 22` or `N ≈ 75`, which suggests the paper's `P(B)` counts "occurrences of channel in
patches" rather than "bugs that use channel". We do not bend the numbers to match.

**Three — Table 4's `atomic` / `Once` columns are mirrored wholesale.** The paper's `atomic` column agrees with our
`sync.Once` count in 6/6 repositories (Docker 15↔14, K8s 48↔45, etcd 13↔11, CRDB 16↔13, gRPC 9↔9, BoltDB 1↔1),
while its `Once` column is 5–10× ours. A layout offset has been ruled out (header and data column x-coordinates
align one by one), so the only remaining explanation is that the original authors' script classified differently
from the conventional reading. Without their script we mark it **not comparable** and do not guess the rule.

## 2.4 Not Done (2 items) and Half Done (1 item)

(The paper's sixth item, "reproduce the bugs", is not on this list — it is the subject of Part I: 24/41.)

- **§7 self-built anonymous-function detector** ❌: the paper uses a purpose-built detector to find concurrency bugs
  related to anonymous functions. That requires implementing a static analyser of our own, which is work independent
  of replication, and the paper's description of the tool's rules is not sufficient to implement it faithfully.
  **Out of scope for this round.**
- **Manual adjudication of 3,211 candidates** ⬜: the paper had humans read commits and patches to select 171 real
  bugs. We use the artifact labels directly (which are declared), and do not redo the manual adjudication — redoing
  it would introduce subjective bias and would not be reproducible.
- **The 11-keyword filtering funnel** 🟡: only "numerically close" was achieved. Recomputing over the full corpus
  gives 4,544 candidates, back-derived from patches 3,105 (paper: 3,211, 3.3% off); but the paper's manual
  narrowing from 3,211 to 171 was not replicated, so the middle of the funnel is empty.

---

# Part III — Reproduction Form: Two Columns, Never Mixed

This is the most important definitional rule in the repository. "Reproduced" is the same word, but the strength of
the evidence differs a lot:

| Form | Meaning | Count | Which |
|---|---|---:|---|
| **real-repo** | The upstream function body runs as-is; we only add a driver | **15** | `boltdb-392`, grpc 793/1293/1424/1459/1850, `etcd-4033`/`4474`/`6278`, `moby-8909`, `moby-256`, `boltdb-341`, `boltdb-7fb06fee`, `grpc-1667`, `grpc-1687` |
| **minimal** | The call sequence is reconstructed from the patch; the standard library is rewritten in a few dozen lines | **9** | `etcd-4679`/`5509`/`6937`, `moby-27782`, `moby-28682`, `kubernetes-30872`, `kubernetes-36377`, `cockroachdb-17112`, `moby-17176` |

The last four real-repo cases were confirmed from the case directories, not from memory: `boltdb-341`'s
`code/main.go` imports `github.com/boltdb/bolt` and drives the real `Close`/`Update` path; `boltdb-7fb06fee`
runs upstream's own `TestParallelTransactions` inside the real checkout (`cd $GOPATH/src/github.com/boltdb/bolt`,
`go test -race`); `grpc-1667` and `grpc-1687` compile their probe (`package grpc_test`) and the `transport`
package test against the real `google.golang.org/grpc` tree at the buggy and fixed commits
(`code/cases/non-blocking/grpc-1667/run.sh`, `grpc-1687/run.sh`). `moby-17176` stays minimal: its reproduction
body is a hand-written `moby17176.go`; the official Docker regression test was executed alongside as
corroboration, not as the measurement.

**What minimal can prove.** That "this call sequence self-locks / reads dirty state", and that "after applying the
patch it no longer happens". For mechanism classification of the Table 6/7 kind, that is sufficient evidence.

**What minimal cannot prove.** It cannot prove that "the upstream program, when really run, must fail in the same
way" — in a real environment some other goroutine may happen to resolve it, it may crash elsewhere first, or an
upper-layer timeout may mask it. So it cannot stand in for a Table 8 detection.

**`moby-27782` is a special case.** We tried to make it real-repo, but the hang we reproduced lands in `fsnotify`'s
`sync.Cond.Wait`, not on the line the patch touches, so it is unrelated to whether the fix is applied — **the
conclusion does not hold**, and we fell back to minimal without counting it as real-repo. The evidence and commands
are in [code/cases/real-repo-notes.md](code/cases/real-repo-notes.md).

---

# Part IV — Classification Principle

| | blocking (paper §5) | non-blocking (paper §6) |
|---|---|---|
| Behaviour | Process stalls, makes no progress | Process always finishes |
| Typical signal | `fatal error: all goroutines are asleep - deadlock!`, `go test` timeout | Silent without `-race`; with it, `WARNING: DATA RACE`, or a panic along the way |
| Criterion | buggy must stall, fixed must pass cleanly | buggy must report a race/crash, fixed must be clean |
| Common pitfall | A timeout is not a bug — first rule out a Dial hang caused by the environment | A single run may sample "happened not to crash"; statistics over multiple runs are mandatory |

Under this criterion the repository holds 24 blocking bug points (22 directories, of which
`etcd-6873-double-lock/` and `kubernetes-62464-20697/` each contain two) and 11 non-blocking directories. Per-item
owners and symptoms are in [code/cases/README.md](code/cases/README.md).

---

# Part V — Layout

```
.
├── README.md            this file
├── Makefile             root wrapper: setup / test / cases / static / compare / doctor
├── LICENSE              MIT (plain, so automated detection works)
├── NOTICE               what the MIT license does not cover (upstream repos, paper, artifact)
├── code/
│   ├── analysis/        P0–P2 analysis scripts (commit mining, AST static statistics, paper comparison, feasibility screening)
│   ├── harness/         replication drivers (p4_case.sh / p4_probe.sh / p4_deps.sh / 08_repro_boltdb.sh etc.)
│   ├── tools/           goast: Go AST statistics tool
│   ├── extension/       extension experiment: effect of parallelism (GOMAXPROCS) on trigger rate/intensity and -race detection (980 runs)
│   ├── p5_run_one.sh    single-case entry point for the P5 detector evaluation
│   └── cases/
│       ├── blocking/        22 directories / 24 items (paper §5)
│       ├── non-blocking/    11 directories / 11 items (paper §6)
│       └── real-repo-notes.md   VM environment and three toolchain pitfalls for the real-repo cases
├── data/                cross-case data: 41 targets, 44 feasibility rows, bug tables, repo.lock.tsv, tables/
├── scripts/             Ubuntu provisioning, Xu Ruxuan's pinned personal environment (xu_*.sh, Dockerfile, tests/)
├── docs/                15 Markdown files, process and definitions:
│   ├── PLACEMENT.md          placement rules
│   ├── MIGRATION.md          relocation cross-reference
│   ├── COMPLETION-STATUS.md  item-by-item status of the 19 experiments (source of §2 in this file)
│   ├── REPRODUCTION-TABLE.md per-item detail and gap list for 41 → 24
│   ├── P5-CHECKLIST.md       detector measurement skeleton (22 rows)
│   ├── GAP-LIST.md           outstanding-work list at the time it was written (historical)
│   ├── REPLICATION-PLAN.md   original plan (historical snapshot)
│   ├── ENVIRONMENT.md        machine and toolchain notes
│   ├── PRESENTATION-REQUIREMENTS.md  breakdown of the presentation requirements
│   ├── SEMLIII-README.md     Xu Ruxuan's personal replication guide
│   ├── BATCH-11-18.md / BATCH-11-21.md / BATCH-11-25.md / BATCH-11-28.md   batch records
│   └── archive/original-group-README.md   the pre-merge README, kept for provenance only (banner-marked as historical)
├── report/
│   ├── README.md        index of the appendix set and the mapping number → script → data
│   ├── appendix/        eleven appendix reports (plus one summary CSV): P0/P1/P2/P4/P6, the P4 boltdb rerun, Table 3, Tables 6–11, Fig 2/3, gRPC-C comparison, Xu's rerun report
│   └── figures/         Fig 2 / Fig 3 / Fig 4 as SVG, plus the paper's own Fig 4 for comparison
└── results/
    ├── data/            repro_summary.csv (35 rows / 33 directories / 35 bug points), p5_checklist.csv,
    │                    repro_summary_1118.csv, repro_summary_1121.csv
    ├── attempts-11-21/  negative results: three etcd cases attempted and not reproduced, plus one method-blocked record
    ├── logs/p5-1118/    the P5 detector's grpc SIGQUIT stacks (16 files) — the evidence behind Table 8's "0 detected"
    └── shots/           (empty placeholder) screenshots live with their case
```

**One self-contained directory per bug** is the key convention: description, runnable code, raw logs and screenshots
all live in `code/cases/<class>/<bug>/`, so each case can be re-run on its own and there is never a broken chain of
"code in A, evidence in B". The cost is that per-case logs are not collected centrally; `results/logs/` therefore holds
only the one cross-case artefact that has no single owning case — the P5 detector stacks under `p5-1118/` — and
`results/shots/` is a placeholder.

---

## 5.1 Setup

> Run the commands below in order, all from the repository root. On Windows use Git Bash or WSL; `make` and the
> `.sh` scripts depend on bash.

**Step 1 — Clone the repository**

```bash
git clone https://github.com/FrankWu15/cs340-paper-replication.git
cd cs340-paper-replication
```

**Step 2 — System dependencies**

```bash
sudo apt-get install -y build-essential git python3 python3-pip   # Debian/Ubuntu
python3 -m pip install pymupdf                                    # only needed to re-digitise Fig 2/3 from the PDF
```

`pymupdf` is used by exactly one script, `code/analysis/extract_fig23.py` (recovering the vector curves from the paper's
PDF). Everything else in `code/analysis/` is standard library only — `00_parse_artifact.py` reads `bug table.xlsx` as
zip + XML and states so explicitly. **If you only want to recompute the comparison, you do not need it**: the digitised
curves are already committed as `data/fig2_paper_raw.csv` / `data/fig3_paper_raw.csv`.

**Step 3 — Go toolchains (four versions, mapped to the scripts that need them)**

The mistake to avoid is assuming "boltdb = one Go version". The two boltdb groups are pinned differently, and using the
wrong one fails at compile time.

| Purpose | Version | Installation | Used by |
|---|---|---|---|
| Analysis scripts, goast, minimal reproduction bodies (pure standard library) | any ≥ 1.18 (1.20+ recommended) | Official installer, put on PATH, recorded as `GO_MODERN` | `code/analysis/*.py`, `code/tools/goast`, `code/cases/**/run.sh` |
| grpc-go (circa 2018) | 1.10.8 | Extract to `/usr/local/go1.10.8`, recorded as `GO_LEGACY` | `code/harness/p4_*.sh`, grpc cases |
| boltdb — Li Zhenwei's set (`boltdb#341`, `boltdb 7fb06fee`) | **1.10.8** | `/usr/local/go1.10.8` (same toolchain as grpc) | `code/harness/08_repro_boltdb.sh` |
| boltdb — Xu Ruxuan's `boltdb-begin-lock-leak`, and the 2015-era cases | **1.6.4** | Extract to `/usr/local/go1.6.4` | `code/cases/blocking/boltdb-begin-lock-leak/code/main.go` |
| moby 1.3 / k8s 1.6 real source | 1.5.4 / 1.7.6 | Extract to `/usr/local/go1.5.4`, `/usr/local/go1.7.6`; compiling needs a `CC=gcc-nopie` wrapper | `moby-256`, `moby-8909`, `kubernetes-*` real-repo paths |

`08_repro_boltdb.sh` checks this itself: it greps `go1.10` and aborts with a clear message if `$GO` points elsewhere.

Always take old Go versions from the historical releases page at `https://go.dev/dl/`; do not use the `golang`
package from apt (too new, 2018-era code will not compile).

**Step 4 — Record your local paths (optional but recommended)**

```bash
cp code/harness/local.env code/harness/me.local.env   # personal copy, ignored by git
# fill in REPO_ROOT / GO_MODERN / GO_LEGACY / BIN_DIR / OUT_DIR in code/harness/me.local.env
# then: export LOCAL_ENV=$PWD/code/harness/me.local.env   (or edit _paths.sh once and leave it out of git)
```

`code/harness/local.env` is a **tracked template** and must stay unmodified — `.gitignore` excludes `*.local.env`
precisely so that personal paths never make the working tree dirty. Editing the template directly contradicts the
"a re-run leaves the working tree clean" property claimed in Step 8.

**Step 5 — Clone the 6 upstream repositories and pin them to the paper's commits (about 430MB, 10–30 minutes the first time)**

```bash
bash code/harness/00_setup_repos.sh
bash code/harness/00_pin_exact.sh
```

Or use the root Makefile (equivalent): `make setup-repos`

**Step 6 — Clone the official artifact (a few MB, seconds)**

The artifact is not redistributed here (the copyright stays with its authors), so a clean clone must fetch it;
`parse`, `audit` and `test` all read it. It lands in `go-concurrency-bugs-master/`, which `.gitignore` excludes.

```bash
bash code/harness/run.sh setup-artifact
# or: make setup-artifact
# expected: "[i] artifact commit: <40-hex sha>" — record that sha if you need to pin the artifact too
```

**Step 7 — Verify the deployment (if this step fails, every number afterwards is untrustworthy)**

```bash
python3 code/analysis/check_pins.py     # expected: 6/6 repositories with commit counts matching paper Table 1
make test                               # check-pins + artifact parsing
```

`make setup` runs Steps 5–7 in one go (6 repositories + artifact + pin check).

**Step 8 — Build the bug tables and run the first case to validate the environment**

```bash
bash code/harness/run.sh parse                  # -> data/bug_table_*.csv, data/bugs_master.csv
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh
# expected: "fatal error: all goroutines are asleep - deadlock!" on the buggy side;
# 4 modes × 10 trials = 40 runs, a measured 75 seconds in total
```

`parse` also runs the audit write-back, so `data/bugs_master.csv` keeps the `n_patch_commits` /
`is_first_patch` columns and a re-run leaves the working tree clean (`data/p0_artifact_checks.md` is a
per-machine report and is ignored).

**Step 9 — Run whatever you need afterwards**

```bash
make cases                              # list the 33 cases
make case CASE=blocking/grpc-793        # run a single case
make goast && make static && make compare   # P2 static statistics and comparison against Table 2/4
```

> The legacy `repro/` paths have been fixed in `run.sh` and the root `Makefile` (`check_pins.py` now points at
> `data/repo.lock.tsv`, and `07_audit_bug_table.py` defaults to the repository root). If a script still reports a
> missing file, it is one that `run.sh` does not call; use `make doctor` to print each script's `--help` and check.

---

## 5.2 Provenance & License

**Paper and artifact**

| Item | Content |
|---|---|
| Paper | Understanding Real-World Concurrency Bugs in Go (Tu, Liu, Song, Zhang; ASPLOS'19) |
| Paper PDF | https://songlh.github.io/paper/go-study.pdf |
| Official artifact | https://github.com/system-pclub/go-concurrency-bugs |
| Paper artifact data table | `bug table.xlsx` (parsed into `data/bug_table_*.csv` by `00_parse_artifact.py`) |

**The 6 upstream repositories under test and their pinned commits** (identical to `data/repo.lock.tsv`, which is
the authoritative record of the initial code revisions)

| app | Upstream repository | Pinned commit | Date | Total commits (against paper Table 1) | Clone mode |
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
| Content added by this group (driver scripts, `code/analysis`, `code/tools/goast`, experimental data, figures, documentation) | MIT, see `LICENSE` at the repository root; what the license does *not* cover is in `NOTICE` |
| boltdb/bolt | MIT |
| etcd-io/etcd, grpc/grpc-go, moby/moby, kubernetes/kubernetes | Apache-2.0 |
| cockroachdb/cockroach | CockroachDB Community License (includes BSL terms), not OSI-approved open source |
| The paper and the official artifact | Copyright remains with the original authors; not distributed here, only linked |

**Upstream source is not distributed**: the 6 repositories are cloned locally by `00_setup_repos.sh` and excluded by
`.gitignore` (`6app/`, `repos/`, `upstream-repos/`, `src/`). Anyone re-running this must comply with each
repository's license listed above.

---

## 5.3 Modified Files vs Upstream

**Convention**: `real-repo` = the upstream function body runs as-is, only a driver is added, the code under test is
not modified; `minimal` = the call sequence is reconstructed from the patch and the standard library is rewritten in
a few dozen lines, **with no upstream source brought in**. Every one of the 33 directories is labelled from its own
files (imports, `go.mod`, `run.sh`), with no unlabelled row: 24 directories are inside the paper's 41 (15 real-repo +
9 minimal), and 9 directories hold the 11 bug points outside the set (7 blocking + 4 non-blocking).

### A. `code/cases/` — 33 case directories

| Case directory | Relationship to upstream | Form |
|---|---|---|
| `blocking/boltdb-392` | Upstream bolt source + new driver and experiment scripts; the body itself unmodified | real-repo |
| `blocking/boltdb-begin-lock-leak` | Outside the set (boltdb commit `defdb743c`); `code/main.go` imports `github.com/boltdb/bolt` and runs against separate Go 1.6.4 GOPATH snapshots | real-repo |
| `blocking/cockroachdb-1cc69980` | Outside the set; stdlib reimplementation of the gossip call sequence (module `cockroachdbrepro`, no upstream imports) | minimal |
| `blocking/etcd-4033` | Upstream etcd source + new driver | real-repo |
| `blocking/etcd-4474` | Upstream etcd source + new driver | real-repo |
| `blocking/etcd-4679` | Call sequence reconstructed from the patch, standard library rewritten | minimal |
| `blocking/etcd-5509` | Call sequence reconstructed from the patch, standard library rewritten | minimal |
| `blocking/etcd-6278` | Upstream etcd source + new driver | real-repo |
| `blocking/etcd-6873-double-lock` | Outside the set (etcd #6873 + double-lock, 2 bugs); real source | real-repo |
| `blocking/etcd-6937` | Call sequence reconstructed from the patch, standard library rewritten | minimal |
| `blocking/grpc-793` | Upstream grpc-go source + official test driver | real-repo |
| `blocking/grpc-1293` | Same as above | real-repo |
| `blocking/grpc-1424` | Same as above (plus Xu Ruxuan's independent evidence) | real-repo |
| `blocking/grpc-1459` | Same as above, probe injection | real-repo |
| `blocking/grpc-1850` | Same as above, probabilistic (8/50) | real-repo |
| `blocking/kubernetes-30872` | Call sequence reconstructed from the patch | minimal |
| `blocking/kubernetes-62464-20697` | Outside the set (#62464 + #20697, 2 bugs), minimal reproduction | minimal |
| `blocking/moby-0d9e543` | Outside the set; two hand-written programs (`code/moby_0d9e543.go` with its own watchdog, `detector/runtime_deadlock.go` for the runtime detector); the docker excerpts are kept for comparison only | minimal |
| `blocking/moby-17176` | Hand-written minimal reproduction (`Reproduction code/moby17176.go`); the official Docker regression test runs alongside as corroboration | minimal |
| `blocking/moby-256` | Upstream moby 1.3 source + old Go 1.5.4 toolchain | real-repo |
| `blocking/moby-27782` | real-repo attempted and failed, fell back to minimal (the hang site is unrelated to the patch) | minimal |
| `blocking/moby-8909` | Upstream moby source + old Go toolchain | real-repo |
| `non-blocking/boltdb-341` | Upstream bolt source: `code/main.go` imports `github.com/boltdb/bolt`; the patch's own test proved ineffective, so three probes drive the real `Close` / `Update` API | real-repo |
| `non-blocking/boltdb-7fb06fee` | Upstream bolt source: runs the repository's own `TestParallelTransactions` under `-race` in the real checkout | real-repo |
| `non-blocking/cockroachdb-17112` | Call sequence reconstructed from the patch | minimal |
| `non-blocking/etcd-4997` | Outside the set; stdlib reimplementation (module `etcdconsistentindexrace`, `buggy/main.go` + `fixed/main.go`) measured under `-race` | minimal |
| `non-blocking/grpc-1546` | Outside the set; runs the official `transport` test against real grpc source trees (`$HOME/grpc1546/{buggy,fixed}`) at `cf79c849` / `22c3f92f`, `-count=200` per round | real-repo |
| `non-blocking/grpc-1667` | Upstream grpc-go source at the buggy/fixed commits + probe test in `package grpc_test` | real-repo |
| `non-blocking/grpc-1687` | Upstream grpc-go source at the buggy/fixed commits + the official `transport` package test (first run recorded as `NOTRUN` because the test package directory was wrong) | real-repo |
| `non-blocking/kubernetes-36377` | Call sequence reconstructed from the patch | minimal |
| `non-blocking/kubernetes-9926` | Outside the set; stdlib reimplementation (module `k8scapabilitiesrace`, `buggy/main.go` + `fixed/main.go`) measured under `-race` | minimal |
| `non-blocking/moby-28682` | Call sequence reconstructed from the patch | minimal |
| `non-blocking/moby-2d21996` | Outside the set (Moby#16309, fix `2d21996`); stdlib simulation of `volumeStore`, its own README records the form as minimal | minimal |

Supporting files (not cases): `code/cases/README.md` (per-item owners and symptoms),
`code/cases/real-repo-notes.md` (VM environment and three toolchain pitfalls for the real-repo cases),
`code/cases/non-blocking/{make_figures.py, run_race.sh, xu-2684-nonblocking-overview.md}`.

### B. The Rest of `code/` (all original to this group)

| Path | Content |
|---|---|
| `code/analysis/00_env_report.py` … `09_fig23.py` | P0–P6 analysis pipeline: artifact parsing, keyword mining, static primitive statistics, cell-by-cell comparison against the paper's Tables/Figures, lifetime CDF, feasibility screening, bug-table audit, primitive evolution, Fig 2/3 replication |
| `code/analysis/{check_pins.py, extract_fig23.py, _paths.sh, local.env, README.md}` | commit alignment check, vector-curve recovery from the PDF, paths and environment variables, script documentation |
| `code/analysis/grpc-c-creation`, `grpc-c-primitives`, `table3-dynamic` | C-side comparison for paper §3.1/§3.2 (thread creation sites, 746 `gpr_mu_*` calls, the measured 145.57 goroutine/thread ratio against Table 3's 201.46) |
| `code/tools/goast` | Purpose-built Go AST statistics tool (5 classes of synchronisation primitives, goroutine creation sites) |
| `code/harness/p4_case.sh`, `p4_probe.sh`, `p4_deps.sh`, `p4_grpc_logs.sh` | official-test driver (tier A) / probe driver (tier B) / dependency fetch / batched grpc logs |
| `code/harness/00_setup_repos.sh`, `00_pin_exact.sh` | cloning the 6 repositories and pinning commits |
| `code/harness/08_repro_boltdb.sh`, `xu_boltdb_setup.sh`, `xu_boltdb_run.sh` | dedicated reproduction of the two boltdb groups — `08_repro_boltdb.sh` runs Li Zhenwei's cases on Go 1.10.8, the `xu_*` pair runs Xu Ruxuan's `boltdb-begin-lock-leak` on Go 1.6.4 |
| `code/harness/{Makefile, run.sh, local.env, _paths.sh, README.md}` | top-level wrapper and environment template (`run.sh` rewritten for the current layout) |
| `code/p5_run_one.sh` | single-case entry point for the P5 detector evaluation |
| `code/extension/` | extension experiment: GOMAXPROCS sweep and its effect on trigger rate/intensity and `-race` detection (5 bugs, 980 runs) |

### C. Data and Documentation (original to this group)

| Path | Content |
|---|---|
| `data/repo.lock.tsv` | pinned commits of the 6 repositories (source of the table above) |
| `data/artifact_manifest.csv` | manifest of official artifact files and provenance |
| `data/bug_table_blocking.csv`, `data/bug_table_non_blocking.csv`, `data/bug_table_application.csv`, `data/bugs_master.csv` | bug tables parsed from the official artifact (41 targets / 44 patch commits) |
| `data/repro_targets.csv`, `data/etcd_targets.csv`, `data/docker_targets.csv`, `data/feasibility_44.csv` | the 41 replication targets, per-application detail tables, 44 feasibility screening results |
| `data/tables/*.csv` | recomputed results for Table 6/7/9/10/11 (scripts self-check against the paper's numbers) |
| `data/evolution_primitive_usage.csv`, `data/fig2_paper_raw.csv`, `data/fig3_paper_raw.csv`, `data/fig23_compare.csv` | measured primitive evolution for Fig 2/3, figure digitisation from the paper, per-point comparison |
| `data/bug_lifetime.csv`, `data/lifecycle_cdf.csv` | bug lifetimes and CDF for Fig 4 |
| `data/grpc_c_creation_sites.csv`, `data/table3_dynamic.csv` | gRPC-C thread creation sites, measured dynamic goroutines for Table 3 |
| `results/data/repro_summary.csv` | machine-readable master table: 35 rows over 33 directories and 35 bug points |
| `results/attempts-11-21/` | 3 negative results (etcd#3593/#8183/#3060, attempted, not reproduced, not counted) **plus 1 `METHOD_BLOCKED` record** for etcd#6278 — the integration framework would not start, the bug was later reproduced another way and is counted in the 24. See `results/attempts-11-21/README.md` |
| `report/appendix/*.md`, `report/figures/*.svg` | eleven appendix reports plus one summary CSV (P0/P1/P2/P4/P6, the P4 boltdb rerun, Table 3, Tables 6–11, Fig 2/3, the gRPC-C comparison, Xu Ruxuan's rerun report) and figures |
| `docs/{PLACEMENT,MIGRATION,ENVIRONMENT,COMPLETION-STATUS,P5-CHECKLIST,REPRODUCTION-TABLE,GAP-LIST,REPLICATION-PLAN,PRESENTATION-REQUIREMENTS,BATCH-11-18,BATCH-11-21,BATCH-11-25,BATCH-11-28}.md` | placement rules, relocation cross-reference, environment notes, item-by-item status of the 19 experiments, the P5 checklist, 41→24 detail, gap list, replication plan, presentation breakdown, records of the four batches |
| `docs/SEMLIII-README.md` | Xu Ruxuan's personal replication guide (4 cases, pinned environment, rerun commands, file-level changes) |
| `scripts/{00_provision_linux.sh, xu_setup.sh, xu_run.sh, xu_env.sh, xu_environment.lock, xu.Dockerfile, tests/}` | Ubuntu provisioning and Xu Ruxuan's pinned personal environment, runners and script tests |

### D. Excluded by `.gitignore`, Not Distributed (Not Counted as Changes)

`6app/`, `repos/`, `upstream-repos/`, `src/` (upstream source, about 427MB), `code/harness/_work/` (build snapshots,
about 14MB), `*.pdf` (the paper PDF, for copyright reasons), build outputs such as `*.exe/*.test/*.so`, and
`*.local.env` (local paths).

---

# Part VI — How to Run

Two environment sets, depending on the age of the code under test (four Go versions in total — see Step 3 for the
script-by-script mapping; the two boltdb groups do **not** share a toolchain):

| Target | Toolchain | Mode |
|---|---|---|
| grpc-go (circa 2018) | Go 1.10.8, `GOROOT=/usr/local/go1.10.8` | `GO111MODULE=off`, GOPATH |
| boltdb#341 / boltdb 7fb06fee (Li Zhenwei's set) | Go 1.10.8 | GOPATH, driven by `08_repro_boltdb.sh` |
| boltdb `defdb743c` (`boltdb-begin-lock-leak`, Xu Ruxuan's set, circa 2015) | Go 1.6.4 | GOPATH |
| moby 1.3 / k8s 1.6 real source | Go 1.5.4 / 1.7.6, with a `CC=gcc-nopie` wrapper | GOPATH (`vendor/src` layout) |
| All other minimal reproduction bodies | any Go 1.8~1.26 (pure standard library) | module |

```bash
# grpc official test cases (793 / 1293 / 1424 / 1687)
cd code/cases/blocking/grpc-793 && bash run.sh

# probe cases (1459 / 1667 / 1850)
cd code/cases/blocking/grpc-1459 && bash run.sh 3 30
cd code/cases/blocking/grpc-1850 && bash run_loop.sh 50   # probabilistic, 3 runs will not show it

# Wu Decheng's work
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh

# the two boltdb cases (Li Zhenwei's set)
bash code/harness/08_repro_boltdb.sh

# the 7 cases added on 11-21: each directory has its own run.sh, the directory name is inferred automatically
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

For these 7 cases the verdict is printed on the first line: `VERDICT: DEADLOCK` (stalled beyond the threshold, exit
code 2), `VERDICT: BUG` (a logic assertion failed, exit code 3), `VERDICT: OK` (exit code 0). The verdict is also
written to each case's own `results/verdict.txt`, and only `buggy fails + fixed has 0 failures` counts as
`REPRODUCED`.

`run.sh` takes its repository path from `P4_REPO`, defaulting to `$HOME/gopath/src/google.golang.org/grpc`. The
verdict vocabulary (`PASS`/`FAIL`/`TIMEOUT`/`NOTRUN`/`ERROR`/`DEADLINE`) is defined in `code/harness/README.md`.

---

# Part VII — Expected Output

After running a case you should be able to match the items below. Artifact shapes fall into four classes by
execution paradigm, all of them formats that already exist in the repository.

## 7.1 The Six Verdict States

| Value | Meaning | Produced by |
|---|---|---|
| `PASS` | The test / program completed normally | `p4_case.sh`, `run.sh` |
| `FAIL` | A test assertion failed or the program panicked | same |
| `TIMEOUT` | The process was killed after exceeding the per-run timeout | same |
| `NOTRUN` | The `-run` pattern matched no test yet the output said `ok`, **which must not count as a pass** | `p4_case.sh` |
| `ERROR` | Environment error such as a compile failure or a missing repository | same |
| `DEADLINE` | The RPC hit the test's own deadline (only counted with `P4_DEADLINE_HIT=1`) | `p4_case.sh` |

## 7.2 The Four Artifact Shapes

| Shape | File | Cases that produce it |
|---|---|---|
| Per-run verdict summary | `logs/summary.txt` | all grpc cases (793 / 1293 / 1424 / 1459 / 1546 / 1667 / 1687 / 1850) |
| Single-line conclusion | `results/verdict.txt`, e.g. `buggy=HANG fixed=PASS` | the minimal dual-binary cases added on 11-21 |
| Per-round machine-readable | `results/summary.csv`, with `exit_code`, `wall_clock_ms`, `deadlock_reported` | boltdb-392, etcd-6873, k8s-62464, cockroachdb-1cc69980 |
| Machine-readable master table | `results/data/repro_summary.csv` — 35 rows over 33 directories and 35 bug points (two directories carry two bugs each, so rows = directories + 2) | the whole repository |

## 7.3 Real Examples

Go native detector class, end of `code/cases/blocking/boltdb-392/results/raw/buggy-01.log`:

```
fatal error: all goroutines are asleep - deadlock!
```

`results/summary.csv` for the same case:

```
mode,run,exit_code,wall_clock_ms,deadlock_reported,timed_out,last_trace_ms,result_line,log_file
buggy,01,2,422,1,0,14.492,"NA",results/raw/buggy-01.log
```

`-race` class, `code/cases/non-blocking/etcd-4997/results/real-source-evidence/sample_race_report.log`:

```
WARNING: DATA RACE
Write at 0x00c0000c6048 by goroutine 8:
  main.(*consistentIndex).setConsistentIndex()
```

On a hit the exit code is **66**, not 0 — this is what separates "ran but did not hit" from "passed cleanly".

## 7.4 What Counts as "This Case Is Reproduced"

A case is counted as reproduced when the buggy side shows the bug **and** the fixed side does not. The criterion
differs by class, and two sub-classes need their own rule — without them, three blocking cases and one non-blocking
case would be silently inconsistent with the headline criterion.

- **blocking, stall form** (paper §5, the default): the buggy side must stall (`TIMEOUT`, or a Go native deadlock,
  exit 2), and the fixed side must exit cleanly. This is the only form that can also be fed to the Table 8 detector,
  because the detector needs the process to be stuck with every goroutine asleep.
- **blocking, assertion form** (`grpc-1293`, `grpc-1424`, `grpc-1850`): the buggy side terminates with a failed
  assertion — `FAIL ×3`, or `DEADLINE 8/50` for the probabilistic one — instead of stalling, and the fixed side passes.
  The patch-side behaviour is still two-sided and the mechanism is identified from the patch, so these are counted as
  reproduced; they are **not** counted towards Table 8, because the process is not stuck and `checkdead()` never runs.
  The verdict in `repro_summary.csv` keeps the raw signal (`FAIL`/`DEADLINE`) rather than being rewritten as `TIMEOUT`.
- **non-blocking** (paper §6): the buggy side must report a race or crash (`WARNING: DATA RACE` / exit 66, SIGSEGV,
  panic), and the fixed side must be clean.
- **non-blocking, probabilistic** (`boltdb-7fb06fee`, and by extension any instability-driven case): a single run proves
  nothing, so the rule is a **separation of failure-rate intervals over repeated rounds** — buggy failure rate ≥ 50%
  and fixed failure rate ≤ 10%, with the two observed intervals disjoint. `boltdb-7fb06fee` measures 80–100% vs 0–10%
  over three rounds of ten, so it qualifies; the case README reports the per-round **pass** counts rather than
  claiming a clean fixed side it does not have (fixed side: 9/10, 9/10, 10/10 — one failure in ten in two of the
  three rounds).
- `NOTRUN` is not a pass, and a timeout is not a bug — first use the fixed side and one idle run to rule out a Dial hang
  caused by the environment;
- for probabilistic bugs it is normal that a few runs show nothing (`grpc#1850` is 8/50); statistics over many runs are
  required, and a single run must not be reported as the result;
- the expected verdict for each case is in the buggy / fixed columns of [results/data/repro_summary.csv](results/data/repro_summary.csv); details are in `code/cases/<class>/<bug>/README.md`.

---

# Part VIII — Runtime

A word on definitions first: the wall-clock values below are **upper bounds derived from the script parameters**
(rounds × per-run timeout × both sides), not measured medians. They **exclude** the first-time clone of the 6
upstream repositories, installation of the old Go 1.5.4 / 1.6.4 / 1.7.6 / 1.10.8 toolchains, and the first build of
the old projects. The only case with a complete measured record is `boltdb-392`: 40 trials in about **75 seconds**
(`code/cases/blocking/boltdb-392/report/report.md`, line 67; per-run wall clock in `results/summary.csv`).

| Execution paradigm | Representative case | Script parameters | Per-case wall-clock bound |
|---|---|---|---|
| Upstream official tests | grpc-793 / 1459 / 1667 | 3 runs × 30s × 2 sides | ≈ 3 minutes |
| Same | grpc-1293 / 1424 / 1687 | 3 runs × 60s × 2 sides | ≈ 6 minutes |
| Same | grpc-1546 | 3 runs × 120s × 2 sides | ≈ 12 minutes |
| Same (probabilistic) | grpc-1850 | 50 runs × 40s × 2 sides | bound ≈ 67 minutes; returns on the first hit, usually 3–5 minutes |
| Go native detector | boltdb-392 | 4 modes × 10 trials = 40 runs | measured **75 seconds** (per-run wall clock in `results/summary.csv`) |
| Same | kubernetes-62464-20697 (2 bugs) | 20 rounds × 5s × 2 modes | ≈ 7 minutes |
| Same | etcd-6873-double-lock (2 bugs) | 20 rounds × 8s × 2 modes | ≈ 11 minutes |
| Same | cockroachdb-1cc69980 | 20 rounds × 2 sides, no outer timeout | seconds; most of the time is `go build` |
| Minimal dual-binary | the 7 cases added on 11-21 | 3 rounds × 2 sides, watchdog 2–10s | ≈ 1–2 minutes |
| real-repo (VM + old Go) | moby-8909 / moby-256 | one compile plus run | 10–20 minutes for the first build, seconds afterwards |
| `-race` probabilistic statistics | etcd-4997 / kubernetes-9926 | 20 rounds × 5000 iter, dual Go toolchains | measured about 12 seconds for all 120 runs |

**Running the whole repository from scratch**: 33 cases, including cloning, installing several Go toolchains and the
first build of the old projects — roughly **half a day to a day** in total; re-running only the already-built core
cases takes about **2–3 hours**.

To sanity-check quickly without waiting out full round counts, these scripts accept reduced parameters:

```bash
REPEAT=3 TIMEOUT_SEC=2s bash scripts/run_experiments.sh   # boltdb-392 / etcd-6873 / k8s-62464 family
RUNS=1 bash run.sh                                        # minimal dual-binary family
N=3 ITERS=100 bash scripts/run_experiments.sh             # etcd-4997 / k8s-9926 family
bash run.sh 1 10                                          # grpc family: 1 round × 10s
```

To time a run yourself use `/usr/bin/time -p bash run.sh`; do not rely on the shell builtin `time`'s default output,
which is hard to compare.

---

# Part IX — Known Limitations

- **17 of the 41 remain**: etcd 7, docker 3, grpc 3, kubernetes 2, cockroachdb 1, boltdb 1. Three of them
  (etcd#3593 / #8183 / #3060) were **attempted without success**; the negative results are kept in
  `results/attempts-11-21/` and, by definition, are not counted in the numerator. A fourth record in that directory is
  not a negative result but a **method that was abandoned** (`etcd#6278` via the 2016 integration framework), and that
  bug *is* counted — it was reproduced another way.
- **Three blocking cases are counted although they do not stall** (`grpc-1293`, `grpc-1424`, plus `grpc-1850` with
  `DEADLINE`): they fail an assertion instead of hanging. The rule and its justification are in §7.4; they are excluded
  from Table 8's denominator, because the detector needs a stuck process.
- **Table 8's real-repo denominator is only 6, and Table 12's is 9** (upstream subset 4, of which 1 detected);
  neither table may be padded with minimal results.
- **Table 3's ratio column is not replicated, and its lifetime column is not alignable in definition.** The paper's
  `qps_unconstrained` client ratio is 201.46 (goroutines ÷ threads); we measure 145.57 at 1000 concurrency, 27.7% lower.
  The C side could not be built (the mirror's submodules are empty), so the true denominator is unknown and no ratio can
  be reported as equal to the paper's — only the Go-side numerator is measured.
- **CockroachDB's shape does not match in Fig 2/3** (MAE 3.3 pp, r≈0), which is the same phenomenon as its Total
  −18% in Table 4; it is labelled as found, and no parameters were tuned to make it look better.
- **Two bugs carry independent evidence from two members**: `boltdb#341` and `grpc#1424`, where both log sets coexist
  and cross-validate each other.
- **Some cases are mechanism-level minimal reproductions**, not full runs of Docker / Kubernetes / etcd; each README
  states the reduced scope, with no exaggeration.
- **One pre-merge README survives, under `docs/archive/`**: the early per-student-ID READMEs were merged into the case
  READMEs and this file, and are no longer used as entry points. A single copy of the old group README is kept for
  provenance, banner-marked as historical and not to be quoted for numbers.

## Commit Convention

The course checks each member's substantive commits every week, so **every commit message must carry the student ID
and the name**, otherwise that week's contribution cannot be credited.

One-time setup per clone (use the email bound to your own GitHub account, so commits link to your profile):

```bash
git config user.name  "<your name in pinyin>"
git config user.email "<the email bound to your GitHub account>"
```

Branching: working on `main` is fine at this project size. Rebase before pushing if the remote has moved; never
force-push a commit that someone else has built on.
