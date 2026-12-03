# report/ — what is here, and what is not

This directory holds the **appendix set** of the replication, not the final report. The course requires a separate
report (English, PDF) and a presentation deck; both are delivered through the course channel and are **deliberately
not versioned here**. This file exists so that a reader does not mistake the appendix for the whole deliverable.

## 1. Appendix files

Every appendix file is a self-contained write-up of one paper experiment: what the paper claims, what we measured, how
the number can be recomputed, and where it diverges. The last column is the point of the appendix — a number that
cannot be traced to a script and an input file is not evidence.

| File | Paper item | Produced by | Input data |
|---|---|---|---|
| `p0_repo_pin.md` | Table 1 (six applications' metadata) | `code/harness/00_pin_exact.sh`, `code/analysis/check_pins.py` | `data/repo.lock.tsv` |
| `p1_limitation.md` | §4 keyword filtering (3,211 candidates) | `code/analysis/01_mine_commits.py` | artifact commit history |
| `p2_static.md` | Table 2 / Table 4 (creation sites, primitives) | `code/tools/goast`, `code/analysis/02_static_metrics.py`, `03_compare_paper.py` | `data/*_targets.csv`, upstream source |
| `p4_feasibility.md` | target selection / feasibility | `code/analysis/06_feasibility.py` | `data/feasibility_44.csv` |
| `p4_repro_boltdb.md` | §5 blocking bugs (boltdb group) | `code/harness/08_repro_boltdb.sh` | `code/cases/non-blocking/{boltdb-341,boltdb-7fb06fee}/logs` |
| `p6_lifecycle.md` | Figure 4 (bug lifetime) | `code/analysis/04_lifecycle.py`, `code/cases/non-blocking/make_figures.py` | `data/bug_lifetime.csv`, `data/lifecycle_cdf.csv` |
| `table3_dynamic.md` | Table 3 (dynamic goroutine/thread ratio) | `code/analysis/table3-dynamic/` | `data/table3_dynamic.csv` |
| `tables_6_11.md` | Tables 6 / 7 / 9 / 10 / 11 | `code/analysis/05_stats_figures.py` | `data/tables/*.csv` |
| `fig23_evolution.md` | Figures 2 / 3 (primitive shares over time) | `code/analysis/09_fig23.py`, `extract_fig23.py` | `data/fig23_compare.csv`, `data/fig{2,3}_paper_raw.csv` |
| `grpc_c_vs_go.md` | §3.1 / §3.2 gRPC-C comparison | `code/analysis/grpc-c-{creation,primitives}/` | `data/grpc_c_creation_sites.csv` |
| `xu-1357-report.md` | Xu Ruxuan's four cases | `scripts/xu_run.sh` | `code/cases/**/logs` (see the file) |

`xu-1357-summary.csv` is the machine-readable companion of the last file.

## 2. Figures

| File | Content |
|---|---|
| `fig2_shared_memory.svg`, `fig3_message_passing.svg` | Figures 2 / 3, plotted from `data/fig23_compare.csv` |
| `fig4_bug_lifetime.svg` | Figure 4, plotted from `data/lifecycle_cdf.csv` |
| `fig4_paper_reference.png` | The paper's own Figure 4, kept for visual comparison |

Only Figure 4 has a side-by-side copy of the paper's original. Figures 2 / 3 are compared **numerically** instead, in
`fig23_evolution.md` (per-application mean deviation and worst single point), because the paper prints them as line
charts without tabulated values.

## 3. Regenerating

```bash
python3 code/analysis/05_stats_figures.py     # Tables 6/7/9/10/11, exits non-zero on a mismatched cell
python3 code/analysis/09_fig23.py             # Fig 2/3 data + SVGs
python3 code/cases/non-blocking/make_figures.py   # Fig 4 SVG
```

`05_stats_figures.py` rewrites `tables_6_11.md`; the committed copy is the generated text after light copy-editing
(see the note at the top of that file). The numbers are identical — only wording differs.
