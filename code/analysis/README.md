# analysis — P0–P6 analysis scripts

The first half of replicating the paper: turning "what the paper says" into numbers that can be checked. Scripts are
numbered by pipeline stage; `_paths.sh` provides the path and Go-toolchain variables, and `local.env` can override them.

| Script | What it does | Output |
|---|---|---|
| `00_parse_artifact.py` | parses the official artifact (`bug table.xlsx` etc.) and exports the bug tables | `data/bug_table_{blocking,non_blocking,application}.csv`, `bugs_master.csv` |
| `00_env_report.py` | records an environment snapshot (Go version, kernel, toolchain paths) | environment record |
| `01_mine_commits.py` | filters concurrency defects by keyword from the 6 repositories' commit histories | candidate commit set |
| `02_static_metrics.py` | calls `code/tools/goast` to count 5 primitive classes (mutex/chan/atomic/waitgroup/cond) | per-repository LOC, per-KLOC, primitive counts |
| `03_compare_paper.py` | compares against the paper's Table/Figure numbers | difference tables (see `report/appendix/p2_static.md`) |
| `06_feasibility.py` | feasibility screening of the 44 targets (can they be reproduced on this machine) | `data/feasibility_44.csv` |
| `07_audit_bug_table.py` | audits the bug table: three-value `Reproduced?` statistics, provenance of blank rows | audit conclusion (see `p1_limitation.md`) |
| `check_pins.py` | verifies the 6 repositories' commit counts match the paper | pass/fail |
| `04_lifecycle.py` | computes the bug lifetime CDF from introduction/fix times (paper Figure 4) | `data/bug_lifetime.csv`, `data/lifecycle_cdf.csv`, `report/figures/fig4_bug_lifetime.svg` |
| `05_stats_figures.py` | recomputes Table 6/7/9/10/11 and both lift sets from the artifact's one-hot tables, with a built-in self-check against the paper's numbers (any mismatched cell exits non-zero) | `data/tables/*.csv`, `report/appendix/tables_6_11.md` |
| `08_evolution.py` | 6 applications × 14 quarters sampling, computing how primitive shares evolve over time (the self-measured data for Figure 2/3) | `data/evolution_primitive_usage.csv` |
| `09_fig23.py` | recovers the paper PDF's vector curves, interpolates them onto the 14 ticks and plots them with our measurements on one figure (helper script `extract_fig23.py`) | `report/figures/fig{2,3}_*.svg`, `data/fig23_compare.csv` |

## Three Measurement Subdirectories (the C-side comparison of paper §3.1 / §3.2)

Not numbered with the Go-side pipeline; each has its own directory containing scripts, raw output and a description:

| Directory | What it does | Output |
|---|---|---|
| `grpc-c-creation/` | counts gRPC-C thread creation sites, verifying Table 2's row 7 with 5 and 0.03/KLOC | creation-site list, version sensitivity (v1.10/1.11/1.12/1.20) |
| `grpc-c-primitives/` | counts gRPC-C's `gpr_mu_*` calls, verifying §3.2's 746 | 746 exact hit, C vs Go comparison table |
| `table3-dynamic/` | measures runtime goroutine counts and compares them with Table 3's 201.46 ratio | 1000 concurrency → 1019 goroutines / 7 threads = **145.57** (−27.7% vs 201.46); the C side was never built, so the ratio is not independently reproduced |

## Known Conclusions (do not recompute these three)

- P1's 3,105 and the paper's 3,211 are **merely close numbers**; the screening funnel was not replicated: only 34 of the 44 patch commits fall inside the candidate set, and the full-text convention recomputes to 4,544 (41% high), showing the paper has further undescribed filtering conditions.
- The 89 blank rows in the bug table are **not missing data**: the original `Reproduced?` column is three-valued anyway (1 on 44 rows, 0 on 38, blank on 89), and filling in 0 would fabricate 89 fake records. The external wording is uniformly "41 reproduced bugs, corresponding to 44 patch commits".
- Tier A does not mean runnable: `boltdb#341` is Tier A, but the test the patch adds is completely ineffective (`TestDB.Close()` hijacks `bolt.DB.Close()`), so a standalone probe is required. The evidence is in `code/cases/non-blocking/boltdb-341/`.

## Dependencies

Python 3 (standard library only) and `code/tools/goast` (built with `go build ./...` then placed in `bin/`).

One optional exception: `extract_fig23.py` needs `pymupdf` (imported as `fitz`) to recover the curves from the paper's
PDF. It is the only third-party package in `code/analysis/`, and it is not needed to recompute anything that is already
committed — the digitised curves ship as `data/fig2_paper_raw.csv` / `data/fig3_paper_raw.csv`. `00_parse_artifact.py`
deliberately does **not** use `openpyxl`: an xlsx is zip + XML, parsed with the standard library.

Before running, use `00_setup_repos.sh` + `00_pin_exact.sh` to pin the 6 repositories to the paper's commits.
