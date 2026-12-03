# Repository Gap List (against the course requirements and the paper)

- Audited: 2026-11-21
- Subject: `origin/main` = `cc996c6` (2026-11-21, Zhu Yiming's "add two cases"), 28 commits, 1114 files, 5.4 MB
- Basis: `2609_CS340_Research_Paper_Replication.pdf` (§1 report, §3 Git check) + `go-study.pdf` (ASPLOS'19)

> **This is a snapshot as of `cc996c6`, not the current state.** The 11-18 and 11-21 batches have since closed
> Table 6/7/9/10/11, Fig 2/3, the Table 3 goroutine count and the 7 supplementary reproductions, so half of the ❌
> below no longer hold. For current completeness see [`COMPLETION-STATUS.md`](COMPLETION-STATUS.md); this document
> is kept as a record of "what was missing then".

---

## A. Hard Course Requirements (Git / repository)

| # | Requirement | State at the time | Verdict | What was still missing |
|---|---|---|---|---|
| A1 | Tag the final version `v1.0` | only `backup/before-rollback`, `pre-unify-2026-11-14` | ❌ | tag `v1.0` before the presentation (as the last step) |
| A2 | At least one substantive commit per week | W43 3, W45 7, W46 10, W47 8; **W44 (10/26–11/01) 0** | ❌ one week short | cannot be made up (late work counts only for the next week); can only be explained in the report or by email |
| A3 | Every commit message carries the student ID and full name | **9 of 28 missing** | ❌ | mandatory from now on; the 9 historical ones are not worth rewriting history for |
| A4 | Every member commits substantively from their own account | Wu Decheng 13, Li Zhenwei 6, Xu Ruxuan 6, Zhu Yiming 3 | 🟡 | Zhu Yiming has only 3 and W46 is blank; the commit trail is the only record of who did what |
| A5 | Runnable on a clean machine from the README alone | purpose, run commands, verdict vocabulary, known limitations | 🟡 | missing dependency installation from scratch, **expected output**, **runtime** |
| A6 | Version pinning (Dockerfile / image / setup script) | `00_setup_repos.sh` + `00_pin_exact.sh` + `p4_deps.sh` (`GOROOT=/usr/local/go1.10.8` hard-wired); `repo.lock.tsv` records the 6 commits | 🟡 | no Dockerfile; installation of Go 1.6.4 / 1.8.7 / 1.18 / 1.26 not scripted |
| A7 | No hard-coded paths | one place only, `code/cases/blocking/grpc-1424/notes/env.md` | 🟡 | replace with a `<REPO>` placeholder |
| A8 | Upstream provenance, license, initial commit, list of modified files | `repo.lock.tsv` has commits; `third_party/bolt/LICENSE` present | ❌ | **no root `LICENSE` / `NOTICE`**; no list of files changed relative to upstream |
| A9 | A Makefile or build script | `code/harness/Makefile` (setup-repos / check-pins / parse / static / compare) | ✅ | optional: a root-level `make all` entry point |
| A10 | `.gitignore`, no build outputs / large files / credentials | `.gitignore` present; largest file < 1 MB, whole repository 5.4 MB | ✅ | — |

**Per-member × per-week commit matrix** (evidence for A2/A4):

| Member | W43 | W44 | W45 | W46 | W47 |
|---|---|---|---|---|---|
| Wu Decheng 1240012684 | 3 | — | 3 | 7 | 0 |
| Li Zhenwei 1240012318 | 0 | — | 1 | 3 | 2 |
| Xu Ruxuan 1240011357 | 0 | — | 1 | 0 | 5 |
| Zhu Yiming 1240012557 | 0 | — | 2 | 0 | 1 |

> Note: one person may appear under several git identities (`Frank Wu` / `FrankWu15` / `Wu Decheng`; `Li Zhenwei` /
> `icecream1293`); the table above merges them.

---

## B. The Final Report (70% of the grade; at the time the repository held none)

`report/` holds only 7 stage appendices — **no main report, and no English draft of any kind**.

> **2026-12-03 — scope note.** The report and the deck are submitted through the course channel and are **not kept in
> this repository by design**. The rows below therefore describe an out-of-repo deliverable, not a repository gap: they
> are left as the audit snapshot they were, and nothing here is to be "filled in" with a PDF or slides.

| # | Report requirement | State at the time | Verdict |
|---|---|---|---|
| B1 | Submitted in English, as PDF | none | ❌ |
| B2 | Introduction + 1–3 claims, each tied to a paper table/figure | none | ❌ |
| B3 | Initial code / commit / which files changed | supportable from `MIGRATION.md` and `repo.lock.tsv` | 🟡 material exists, not written up |
| B4 | Environment: hardware / OS / kernel / compiler versions | only scattered records such as `boltdb-392/results/environment.txt` | 🟡 no global section |
| B5 | Workload / input and how it is obtained | scattered across case READMEs | 🟡 |
| B6 | Deviation table (item / original setting / actual / reason) | none | ❌ |
| B7 | Paper vs. Ours comparison table | only `boltdb-392/results/table_paper_vs_ours.md` | ❌ no global table |
| B8 | At least 3 runs, mean ± standard deviation | only `boltdb-392/results/statistics.csv` (40 runs) | ❌ none for the other 20 cases |
| B9 | Figures (numbered, referenced in the text) | only 3 SVGs in `boltdb-392/results/figures/`; `report/figures/` and `results/shots/` empty | ❌ |
| B10 | Every number traceable to a log | each case's `logs/` is complete — the repository's strongest point | ✅ |
| B11 | Verdict per claim (supported / partial / not / inconclusive) | none | ❌ |
| B12 | Quantified deviations + controlled re-run explanation + limitations | none | ❌ |
| B13 | Extension (change one factor at a time) | none | ❌ |
| B14 | Contribution statement + AI usage statement | none | ❌ |

---

## C. Against the Paper (tables / figures / experiments)

| Paper output | Content | Repository state at the time | Verdict | What was missing |
|---|---|---|---|---|
| Table 1 | metadata of the 6 applications | `data/bug_table_application.csv` + `report/appendix/p0_repo_pin.md` | ✅ | — |
| Table 2 | goroutine creation sites | `report/appendix/p2_static.md`, mean deviation 4.5% in the Total column | ✅ | — |
| Table 3 | dynamic creation-site measurement | none | ❌ | P3 not done |
| Table 4 | concurrency primitive usage | `p2_static.md` §4, Mutex total deviation +1.8% | ✅ | CockroachDB off by −18%, needs explaining in the report |
| Table 5 | two-dimensional classification (85/86, 105/66) | the original tables in `data/bug_table_{blocking,non_blocking}.csv` plus a recomputation | ✅ | — |
| Table 6 | blocking cause distribution | no output table | ❌ | `04_stats_figures.py` missing |
| Table 7 | blocking fix strategies + lift | none | ❌ | same, lift not computed |
| Table 8 | deadlock detector 2/21 | only `boltdb-392/results/race_check.txt` (10/10) in the repository | 🟡 1/13 | 1/13 was the denominator **at the time of this snapshot**; the current document reports **1/6** because only the in-set real-repo row is comparable (see `COMPLETION-STATUS.md` §3) — the 5 minimal detections are all outside the paper's 41 and are no longer folded in |
| Table 9 | non-blocking cause distribution | none | ❌ | statistics script missing |
| Table 10 / 11 | non-blocking fix strategies + lift | none | ❌ | same |
| Table 12 | `-race` 10/20 | etcd#4997 RACE 20/20, k8s#9926 RACE 20/20, grpc#1667 ×3 | 🟡 3/6 (later **5/9**, upstream 1/4 — see `COMPLETION-STATUS.md` §3) | lacked 100-run statistics and the first-hit index |
| Fig 2 / Fig 3 | creation-site evolution over time | none | ❌ | the tail of P2 had not been plotted |
| Fig 4 | bug lifetime | `report/appendix/p6_lifecycle.md` + `fig4_bug_lifetime.svg`, 63/171 bugs (3/6 applications) | ✅ reduced scale | missing the docker/k8s/cockroachdb applications (partial clones lack the local blobs) |
| §4 | reproduce the 41 | **25 bug points** in the repository, of which **14 fall within the paper's 41** (blocking 10/21, non-blocking 4/20) | 🟡 14/41 | another 11 are outside the set and cannot fill the numerator. Note the arithmetic: the "14 inside" = **11 already pushed** (listed below) **+ 3 etcd cases still local** at the time of writing |

**Intersection of reproduced items with the paper's 41** (as pushed at `cc996c6` — 11 of the 14; the other 3 were the
etcd cases still sitting in the local `ALL/11-18`):

- Inside the set (11 pushed here): boltdb#392, grpc#793, #1293, #1424, #1459, #1850, moby#17176, boltdb#341,
  boltdb@7fb06fee, grpc#1667, #1687
- Inside the set, not yet pushed (3): etcd#4033, #4474, #6278
- Outside the set (11): boltdb `defdb743c`, cockroachdb `1cc69980`, etcd#6873, etcd `double-lock`, k8s#62464,
  #20697, etcd#4997, grpc#1546, k8s#9926, docker `0d9e543`, Moby#16309

---

## D. What to Push Right Now (in priority order)

| Priority | Content | Why |
|---|---|---|
| 1 | Update `results/data/repro_summary.csv` and the README results table: 20 → 22 | today's new `moby-0d9e543` and `moby-2d21996` directories are already in the repository, but the summary table and the README still say 20 — **the two are already inconsistent** |
| 2 | `LICENSE` + `NOTICE` (attribution for the paper and the artifact) | a direct A8 deduction, ten minutes to fix |
| 3 | the three etcd cases from `ALL/11-18` plus the P5 measurement list and logs | done locally, absent from the repository; they directly support Table 8 / Table 12 |
| 4 | `04_stats_figures.py` and its outputs (Table 6/7/9/10/11 plus both lift sets) | the biggest blank in the paper comparison; pure statistics, half a day |
| 5 | `setup_go_versions.sh` or a `Dockerfile` | A6: five Go versions were documented only verbally |
| 6 | README gains "from scratch on a clean machine + expected output + runtime" | A5 |
| 7 | the final report as an English PDF plus figures | all of B — **out of scope here**: submitted through the course channel, not versioned in this repository |
| 8 | tag `v1.0` | A1, save for last |

---

## E. One-Sentence Conclusion

The **engineering side of the repository was already in shape** (22 self-contained cases, traceable logs, a clean
`.gitignore`, 5.4 MB with no large files). What was missing came in **three blocks**: ① not one copy of the report
itself; ② the second half of the paper comparison (Table 6/7/9/10/11 + lift) undone; ③ a few management actions
(`v1.0`, LICENSE, syncing the summary tables, the W44 gap).
