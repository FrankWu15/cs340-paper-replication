# Placement Guide — Where Each Kind of File Belongs

> Applies to the repository root and every organised revision after 2026-11-14 (the pre-merge local folder `11-14/`
> was promoted to the root; see [MIGRATION.md](MIGRATION.md) for the mapping). Group members should check this page
> before committing, and agents before generating files. For the history of relocations see
> [MIGRATION.md](MIGRATION.md); this page states **rules**, not a changelog.

## Four Hard Rules

1. **One self-contained directory per bug** — `code/cases/<class>/<repo>-<id>/`. Code, logs, screenshots and notes all
   live inside. Cross-directory references may only point at `code/harness/`, never at a neighbouring case.
2. **One copy of each shared script** — replication drivers live in `code/harness/`, the P0–P2 analysis in
   `code/analysis/`. Cases **call** them, never copy them. Fix one place, and the whole group benefits.
3. **One place per conclusion** — the authoritative description of the verdict vocabulary
   (`PASS`/`FAIL`/`TIMEOUT`/`NOTRUN`/`ERROR`/`DEADLINE`) is in `code/harness/README.md`; case READMEs reference it
   instead of restating it. Two copies means two sets of definitions.
4. **`data/` holds only tables that compare across cases** — one row = the **conclusion** for one repository or one
   bug. The **detail** of a single run stays in that bug's own `results/`.

## Overview

```mermaid
graph TD
    ROOT["repository root"]
    ROOT --> CODE["code/ executable"]
    ROOT --> DATA["data/ cross-case tables"]
    ROOT --> DOCS["docs/ process and conventions"]
    ROOT --> REPORT["report/ group-level report"]
    ROOT --> RESULTS["results/ cross-case conclusions"]

    CODE --> ANALYSIS["analysis/ P0–P2 pipeline"]
    CODE --> HARNESS["harness/ replication drivers p4_*.sh"]
    CODE --> TOOLS["tools/goast static statistics"]
    CODE --> CASES["cases/"]

    CASES --> BLK["blocking/ 24 bug points in 22 dirs · hang/timeout"]
    CASES --> NBLK["non-blocking/ 11 bugs in 11 dirs · only visible under -race or on crash"]
    BLK --> ONE["repo-id/ self-contained"]
    NBLK --> ONE

    DOCS --> DOC1["MIGRATION.md relocation cross-reference"]
    DOCS --> DOC2["PLACEMENT.md this page"]
    REPORT --> APP["appendix/ eleven experiment write-ups"]
    REPORT --> FIG["figures/ cross-case summary figures"]
    RESULTS --> RD["data/repro_summary.csv 35 rows / 33 dirs"]
    RESULTS --> RL["logs/p5-1118 P5 SIGQUIT evidence"]
    RESULTS --> RS["shots/ empty placeholder .gitkeep"]
```

## Directory by Directory: What Goes In, What Does Not

| Path | What goes in | What does not |
|---|---|---|
| `code/analysis/` | P0–P2 pipeline: `01_mine_commits.py` (commit mining), `02_static_metrics.py` (AST statistics), `03_compare_paper.py` (comparison with the paper), `06_feasibility.py` (feasibility screening), `07_audit_bug_table.py` (audit), `check_pins.py`, plus `_paths.sh` and `local.env` | reproduction code for any single bug |
| `code/harness/` | replication drivers: `p4_case.sh` (tier A official tests), `p4_probe.sh` (tier B probes), `p4_deps.sh`, `p4_grpc_logs.sh`, `08_repro_boltdb.sh`, `00_setup_repos.sh`, `00_pin_exact.sh`, `xu_boltdb_*.sh`, `_paths.sh`, `local.env`, `Makefile`, `run.sh` | patches or probes specific to one bug (those go to that case's `patches/`, `probe/`) |
| `code/tools/` | `goast/main.go`: the small Go AST statistics tool | one-off scripts |
| `code/cases/blocking/` | hang / timeout class, 24 bug points across 22 directories (two directories hold two bugs each) | non-blocking bugs |
| `code/cases/non-blocking/` | data race / mid-run crash class, 11 bugs in 11 directories | blocking bugs |
| `data/` | `repro_targets.csv` (41 targets), `feasibility_44.csv` (44 feasibility rows), `bugs_master.csv`, `bug_table_{blocking,non_blocking,application}.csv`, `repo.lock.tsv` (pinned commits), `artifact_manifest.csv` | a single bug's `statistics.csv` / `summary.csv` (those go to the case's `results/`), any `.log` |
| `docs/` | process documentation: this page, `MIGRATION.md`, and `archive/original-group-README.md` (historical, banner-marked) | report body text (→ `report/`), data tables (→ `data/`) |
| `report/` | the group-level report shell | a single case's `report.md` (→ inside the case) |
| `report/appendix/` | `p0_repo_pin.md`, `p1_limitation.md`, `p2_static.md`, `p4_feasibility.md`, `p4_repro_boltdb.md`, `p6_lifecycle.md`, `table3_dynamic.md`, `tables_6_11.md`, `fig23_evolution.md`, `grpc_c_vs_go.md`, `xu-1357-report.md` (+ `xu-1357-summary.csv`) — eleven write-ups, index in `report/README.md` | per-case mechanism analysis (→ case README) |
| `report/figures/` | summary figures assembled **across cases** | figures using data from a single bug (→ that case's `results/figures/`) |
| `results/data/` | `repro_summary.csv`: the buggy / fixed master table for 35 bug points | the detail of individual runs |
| `results/logs/` | `p5-1118/` — the P5 detector's 16 cross-case SIGQUIT files, which have no single owning case | any other log. Per-case logs travel with their case |
| `results/shots/` | **only `.gitkeep`** | any screenshot. Screenshots travel with their case |

> Keeping `results/logs/` and `results/shots/` empty is **deliberate**: the slots exist as a signpost telling you not
> to put anything there. To find a bug's logs, go to `code/cases/<class>/<bug>/logs/`.

## Skeleton of a Bug Directory

```
code/cases/blocking/grpc-1459/
├── README.md        required · see "six questions" below
├── run.sh           required · one command runs both the buggy and fixed sides
├── probe/           probe-type cases only: a self-written *_test.go
│   └── keepalive_awaken_probe_test.go
└── logs/            required · raw output, named by side and round
    ├── buggy_iter3.log
    └── fixed_iter3.log
```

Four shapes; pick the one the code under test actually has, do not force a fit:

| Shape | Existing cases | Where the code goes | Entry point | Raw output |
|---|---|---|---|---|
| Official-test type | `grpc-793` `1293` `1424` `1687` `1850` | no code changes; the driver checks out `fix^` and applies only the patch's `*_test.go` | `run.sh` (`1850` also has `run_loop.sh`) | `logs/` |
| Probe type | `grpc-1459` `grpc-1667` | `probe/*_test.go` | `run.sh` → `p4_probe.sh` | `logs/` |
| Engineering type | `boltdb-392`, `cockroachdb-1cc69980`, `etcd-6873-double-lock`, `etcd-4997`, `kubernetes-62464-20697`, `kubernetes-9926` | full module: `cmd/`, `internal/bugs/`, `go.mod` | `scripts/run_experiments.sh` | `results/raw/` |
| Lightweight type | `boltdb-begin-lock-leak`, `boltdb-341`, `boltdb-7fb06fee`, `moby-17176` | a single-file `code/main.go` | the command in the README | `logs/` |

**Every case README must answer six questions**; missing one means the case is not finished:

1. **Symptom** — what you see (`fatal error: all goroutines are asleep`, `WARNING: DATA RACE`, a timeout, the panic site)
2. **Mechanism** — which line, and why; quote the key code fragment, not the whole file
3. **Fix** — the fixing commit and those few changed lines
4. **Verdict vocabulary** — what counts as a hit and what does not; reference `code/harness/README.md`, do not restate
5. **Measurements** — how many runs on each side, how many hits (absolute numbers, never "it basically reproduces")
6. **How to re-run** — Go version, environment variables such as `P4_REPO`, the command verbatim

## Given a File, How to Decide Where It Goes

```mermaid
graph TD
    START["a file arrives"] --> Q1{"serves one specific bug only?"}
    Q1 -->|yes| CASE["code/cases/&lt;class&gt;/&lt;bug&gt;/<br/>then split by type: code/ probe/ patches/ logs/ shots/"]
    Q1 -->|no| Q2{"is it a replication driver?"}
    Q2 -->|yes| H["code/harness/"]
    Q2 -->|no| Q3{"is it a P0–P2 analysis script?"}
    Q3 -->|yes| A["code/analysis/"]
    Q3 -->|no| Q4{"is it a cross-bug table or dataset?"}
    Q4 -->|yes| D["data/"]
    Q4 -->|no| Q5{"is it a group-level report or figure?"}
    Q5 -->|yes| R["report/appendix/ or report/figures/"]
    Q5 -->|no| Q6{"is it about how things are organised or run?"}
    Q6 -->|yes| DOC["docs/"]
    Q6 -->|no| ASK["do not place it yet — ask in the group chat"]
```

## Five Frequent Cases of Indecision

| Dilemma | Criterion |
|---|---|
| Logs in the case or in `results/logs/` | **always in the case**. `results/logs/` holds only the cross-case P5 evidence under `p5-1118/`; `results/shots/` is still an empty placeholder, and anything else written there is not a deliverable |
| This CSV into `data/` or `results/data/` | one row = one bug's **conclusion**, to be compared with others → `data/`; the unified comparison master table of 19 → `results/data/`; per-run detail → the case's `results/` |
| Script into `harness/` or the case's `scripts/` | still runnable after swapping the bug number → `harness/`; hard-wired to one bug's commit or path → inside the case |
| Figure into `report/figures/` or the case's `results/figures/` | data from a single bug → the case; several bugs combined → `report/figures/` |
| Write-up in `docs/` or in the case README | about "how this repository is organised" → `docs/`; about "what this bug is doing" → case README |

## Checklist for Adding a Bug

- [ ] Directory name `{repo}-{id}`, all lowercase; prefer the issue number, otherwise a short sha (e.g. `boltdb-7fb06fee`)
- [ ] Classify correctly: hangs / times out → `blocking/`; only reports under `-race`, or panics mid-run → `non-blocking/`
- [ ] Fill in the header table of the README first: repository / type / buggy commit / fixing commit / conclusion
- [ ] Answer all six questions, with absolute numbers for the measurements
- [ ] `run.sh` works in a clean environment, and both sides' verdicts match the README numbers
- [ ] Commit the logs, with side and round in the filename (`buggy_iter3.log`, `fixed_50x.log`), **contents unmodified**
- [ ] Screenshots into `shots/`, referenced from the README
- [ ] Add one row to `results/data/repro_summary.csv`
- [ ] Add one row to the table in `code/cases/README.md` (including the owner)
- [ ] Add one row to the "results master table" in the top-level `README.md`, continuing the numbering
- [ ] When two bugs share a module, do not split them; put both numbers in the directory name: `etcd-6873-double-lock/`

## Naming Conventions

| Object | Rule | Example |
|---|---|---|
| case directory | `{repo}-{number}`, all lowercase, no spaces | `grpc-1850` |
| one directory, several bugs | `{repo}-{id1}-{id2}` or `{repo}-{theme}` | `kubernetes-62464-20697`, `boltdb-begin-lock-leak` |
| log | `{side}_{round}.log` or `{side}-{index}.log`, follow the case's existing habit and do not mix within one case | `buggy-01.log` |
| probe | `{mechanism}_probe_test.go` | `keepalive_awaken_probe_test.go` |
| patch | `{index}-{theme}.patch` | `03-begin-lock-leak.patch` |

Chinese directory names are forbidden; capitalised directory names with spaces are forbidden (see the exceptions below).

## Current Exceptions (recorded as they are, not as models)

| Directory | Current state | Should become | Impact |
|---|---|---|---|
| `code/cases/blocking/moby-17176/` | `Reproduction code/`, `Screenshot/`, `Source_comparison/` | `code/`, `shots/`, `patches/` (source comparison may keep `source/`) | spaces and initial capitals, so scripts must quote paths; inconsistent with other cases |
| `code/cases/blocking/boltdb-392/` | contains `docs/`, `report/`, `third_party/`, `Dockerfile`, `Makefile` | keep (a full project that will not build if split) | a `docs/` inside the case shares its name with the top-level `docs/`; use full paths in references |
| `code/cases/blocking/grpc-1424/` | also has `notes/` | keep | note-like, acceptable |
| `code/cases/blocking/etcd-6873-double-lock/`, `kubernetes-62464-20697/` | one directory, two bugs | keep | they share a `go.mod` and scripts; split, neither side runs |

## Hard Conventions for Agents

```text
# a bug has exactly two possible homes, there is no third
code/cases/blocking/{repo}-{id}/
code/cases/non-blocking/{repo}-{id}/

# top-level entries allowed inside a bug directory (whitelist; anything else is wrong)
README.md  run.sh  run_loop.sh
code/  probe/  patches/  logs/  shots/  notes/
cmd/  internal/  scripts/  results/  third_party/
go.mod  Makefile  Dockerfile  .gitignore

# forbidden
- creating a 5th top-level directory under code/cases/
- writing files into results/logs/ or results/shots/
- copying p4_case.sh / p4_probe.sh into a case (call the ones in code/harness/ instead)
- committing .log files into data/ or docs/
- creating a second "results master table": only results/data/repro_summary.csv and the top-level README count, everything else references them
```

One self-check before generating anything: **if every directory except this case were deleted, would this case still
run?** If yes, it is in the right place.
