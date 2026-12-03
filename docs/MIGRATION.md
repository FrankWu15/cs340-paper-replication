# Migration Cross-Reference: `before/` → `11-14/`

The original material was neither deleted nor modified; it is still in `../before/`. This file records where every
item went, and what was left behind and why.

> **On path notation**: `before/` and `11-14/` below are relative locations from the local organising work. In the
> repository, the contents of `11-14/` are the root directory (`code/ data/ docs/ report/ results/`), and the
> pre-merge state (four per-student-ID directories) is preserved on the tag `pre-unify-2026-11-14`; `git checkout`
> that tag whenever you need to compare.

## General Principles

1. **Reproduced bugs are split into blocking / non-blocking**, one self-contained directory per bug.
2. A member's **original project is moved whole** (Wu Decheng's four Go modules, Zhu Yiming's moby directory), with
   its internal structure intact — their `scripts/`, `internal/` and `go.mod` reference each other by relative path,
   so splitting them breaks the build.
3. Members whose **code and evidence were produced separately** (Li Zhenwei, Xu Ruxuan) are folded into the unified
   layout: programs into `code/`, patches into `patches/`, logs into `logs/`, screenshots into `shots/`.
4. The **stage-level summary documents** in the original directories (such as `2026-11-4-1552/README.md`) are not
   moved: their conclusions are already merged into each case README and into the master tables here, and keeping
   them would give the same data two definitions.

## 1240012318 Li Zhenwei

| Original path | Current path |
|---|---|
| `2026-11-4-1552/code/repro/scripts/{00_parse_artifact,00_env_report,01_mine_commits,02_static_metrics,03_compare_paper,06_feasibility,07_audit_bug_table,check_pins}.py` | `code/analysis/` |
| `2026-11-4-1552/code/repro/scripts/{p4_case.sh,p4_deps.sh,p4_grpc_logs.sh,08_repro_boltdb.sh,00_pin_exact.sh,00_setup_repos.sh,_paths.sh}` | `code/harness/` (`p4_case.sh` and `p4_deps.sh` taken from the **2026-11-13** version: it adds `P4_EXTRA_ARGS` and `P4_DEADLINE_HIT` over 11-04, and `grpc-1850` depends on the latter) |
| `2026-11-4-1552/code/repro/local.env` | `code/harness/local.env`, `code/analysis/local.env` (read from nearby by `_paths.sh`) |
| `2026-11-4-1552/code/{run.sh,Makefile}` | `code/harness/` |
| `2026-11-13/code/harness/p4_probe.sh` (the new probe driver from that round) | `code/harness/p4_probe.sh` |
| `2026-11-4-1552/code/repro/tools/goast/` | `code/tools/goast/` |
| `2026-11-4-1552/code/repro/data/*.csv`, `code/repo.lock.tsv` | `data/` |
| `2026-11-4-1552/report/{p0_repo_pin,p1_limitation,p2_static,p4_feasibility,p4_repro_boltdb}.md` | `report/appendix/` |
| `2026-11-4-1552/results/logs/grpc/grpc793/` | `code/cases/blocking/grpc-793/logs/` |
| `…/grpc1293/` | `code/cases/blocking/grpc-1293/logs/` |
| `…/grpc1424/` | `code/cases/blocking/grpc-1424/logs/` |
| `…/grpc1687/` | `code/cases/non-blocking/grpc-1687/logs/` |
| `2026-11-4-1552/results/logs/boltdb_341_*.log` | `code/cases/non-blocking/boltdb-341/logs/` |
| `2026-11-4-1552/results/logs/boltdb_7fb06_*.log` | `code/cases/non-blocking/boltdb-7fb06fee/logs/` |
| `2026-11-4-1552/results/shots/*.png` | the respective case's `shots/` (matched by filename) |
| `2026-11-13/code/cases/grpc-1459/`, `2026-11-13/results/logs/grpc-1459/` | `code/cases/blocking/grpc-1459/` (`code/` and `logs/`) |
| `2026-11-13/code/cases/grpc-1667/`, `…/logs/grpc-1667/` | `code/cases/non-blocking/grpc-1667/` |
| `2026-11-13/code/cases/grpc-1850/`, `…/logs/grpc-1850/` | `code/cases/blocking/grpc-1850/` |

Three things were changed on the way in, all of them shifts in the path base:

- `ROOT="$HERE/../../"` in three `run.sh` scripts and one `run_loop.sh` became `../../..`, because each case gained
  a `blocking/` level;
- in three case READMEs, `results/logs/<case>/` became `logs/`, and `bash code/cases/<case>/run.sh` became `bash run.sh`.

## 1240011357 Xu Ruxuan

| Original path | Current path |
|---|---|
| `code/boltdb/cases/02-close-race/{main.go,README.md}` | `code/cases/non-blocking/boltdb-341/code/` (the README renamed to `README-upstream.md`) |
| `code/boltdb/patches/02-close-race.patch` | `code/cases/non-blocking/boltdb-341/patches/` |
| `results/boltdb/b2_*.log` | `code/cases/non-blocking/boltdb-341/logs/` |
| `code/boltdb/cases/03-begin-lock-leak/{main.go,README.md}` | `code/cases/blocking/boltdb-begin-lock-leak/code/` |
| `code/boltdb/patches/03-begin-lock-leak.patch` | `code/cases/blocking/boltdb-begin-lock-leak/patches/` |
| `results/boltdb/b3_*.log` | `code/cases/blocking/boltdb-begin-lock-leak/logs/` |
| `code/grpc-go/cases/01-lbwatcher-leak/case.md` | `code/cases/blocking/grpc-1424/code/xu-case.md` |
| `code/grpc-go/patches/01-lbwatcher-leak.patch` | `code/cases/blocking/grpc-1424/patches/` |
| `code/grpc-go/notes/` | `code/cases/blocking/grpc-1424/notes/` |
| `results/grpc-go/grpc_{buggy,fixed}.log` | `code/cases/blocking/grpc-1424/logs/xu/` |
| `code/boltdb/{setup.sh,run.sh}` | `code/harness/xu_boltdb_{setup,run}.sh` (shared by the two boltdb cases) |
| `report/REPORT.md` | `report/appendix/xu-1357-report.md` |
| `results/summary.csv` | `report/appendix/xu-1357-summary.csv` |

His `code/grpc-go/README.md` and `code/boltdb/README.md` were not moved separately: their content duplicates
`case.md` and `REPORT.md`, and the target case READMEs have been rewritten.

## 1240012557 Zhu Yiming

| Original path | Current path |
|---|---|
| `1240012557/` (the whole directory: README, `Reproduction code/`, `Screenshot/`, `Source_comparison/`) | `code/cases/blocking/moby-17176/` |

The internal structure is untouched. The `Docker_moby17176_Experiment/` written in the original README was the local
directory name at commit time and does not affect the content.

## 1240012684 Wu Decheng

| Original path | Current path |
|---|---|
| `blocking bugs/boltdb-extra/` | `code/cases/blocking/boltdb-392/` |
| `blocking bugs/cockroachdb-extra/` | `code/cases/blocking/cockroachdb-1cc69980/` |
| `blocking bugs/etcd-extra/` | `code/cases/blocking/etcd-6873-double-lock/` |
| `blocking bugs/kubernetes-extra/` | `code/cases/blocking/kubernetes-62464-20697/` |
| `non-blocking bugs/etcd-consistent-index-race/` | `code/cases/non-blocking/etcd-4997/` |
| `non-blocking bugs/kubernetes-capabilities-race/` | `code/cases/non-blocking/kubernetes-9926/` |
| `non-blocking bugs/make_figures.py` | `code/cases/non-blocking/make_figures.py` |
| `non-blocking bugs/README.md` | `code/cases/non-blocking/xu-2684-nonblocking-overview.md` |

The directory names changed from `*-extra` to bug numbers; the internal structure and READMEs are untouched. Sentences
such as "This directory is submitted as `1240012684/boltdb-extra/`" in the original READMEs refer to the old
location — this table is authoritative. `etcd-extra` (2 bugs) and `kubernetes-extra` (2 bugs) were not split; the
reason is in `code/cases/README.md`.

## What Was Not Moved

| Content | Reason |
|---|---|
| `before/README.md` | a group-level description; one copy was made into `docs/archive/original-group-README.md` for reference (historical, banner-marked), and `11-14/README.md` is the new entry point |
| `1240012318/README.md`, `2026-11-4-1552/README.md`, `2026-11-13/README.md` | stage-level overviews. Their conclusions are merged into the case READMEs and this master table; the three already contradicted each other, and keeping them would mean three sets of numbers |
| `2026-11-13/results/README.md`, `code/cases/README.md` | indexes of the previous round's layout, superseded by `code/cases/README.md` and this file |
| `2026-11-13/results/data/grpc_repro_summary.csv` | superseded by `results/data/repro_summary.csv` (35 rows over 33 directories) |
| `2026-11-13/code/harness/README.md` | content merged into `code/harness/README.md` |
| `1240011357/code/boltdb/README.md`, `code/grpc-go/README.md` | module-level notes duplicating `REPORT.md` and `case.md`; the target case READMEs were rewritten |
| `1240012684/.gitattributes`, `non-blocking bugs/.gitignore` | repository-level git configuration, unrelated to the reproduction content |
| `*.gitkeep` | empty-directory placeholders from the previous round; this round rebuilds the layout around actual content |
| `1240012318-rollback-backup-*.tar.gz`, `2026-11-11.zip`, `2026-11-4-*.tar.gz` | historical backups, not deliverables (and outside `before/` anyway) |
| `_unreproduced-2026-11-13/` (`grpc-1662`, `grpc-639`, `grpc-1803`) | no triggering condition was constructed this round, so they do not count as reproduced and are not merged |

## Count Verification

| | `before/` | `11-14/` |
|---|---|---|
| Files | 812 | see `find . -type f \| wc -l` |
| Reproduced bugs | 19 (scattered across 4 member directories) | 19 (blocking 13 / non-blocking 6) |
