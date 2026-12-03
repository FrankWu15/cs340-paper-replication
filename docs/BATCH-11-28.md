# The 11-28 Batch

This batch does two things, both meant to finish the accounting of the two detector tables:

1. **Re-check the 5 minimal blocking cases on Linux** — to confirm that the Windows `5/5` is not a platform artifact;
2. **Re-run `boltdb#341` under `-race`** — it was the only upstream non-blocking case that had been reproduced but
   had never been run through the detector.

VM: `ubuntu1804-p4`, Ubuntu 18.04.6 / kernel 4.15.0-213 / **4 cores**; toolchains `/usr/local/go` (1.27.3) and
`/usr/local/go1.10.8`.

---

## 1. Linux re-check of the 5 minimal blocking cases

`cockroachdb-1cc69980`, `etcd#6873`, `etcd double-lock`, `kubernetes#62464`, `kubernetes#20697`,
10 rounds each, **50 runs** in total, go1.27.3.

| Result | Note |
|---|---|
| **50 / 50 all** `all goroutines are asleep - deadlock!` | identical to the 10/10 seen on Windows (go1.26.8) |

**Conclusion**: these 5 are **deterministic self-deadlocks** (a bare process, no timer, no IO goroutine, so the
`checkdead()` condition is always met), and Table 8 stays at `6 / 11` (upstream 1/6 + minimal 5/5); the minimal 5/5
only shows that "a minimal reproduction body really does self-deadlock".

**Incidental finding**: `/usr/local/go1.10.8` **cannot build these 5 cases** (they ship a `go.mod` and import each
other by module path, so go1.10 reports `cannot find package ...`). Aligning with the 2018 toolchain semantics is
therefore impossible for the minimal bodies; this belongs in threats to validity.

Artifacts: `ALL/11-28/minimal-blocking/` (`run_all.sh`, `results.csv` with 50 rows, `summary.txt`, `env.txt`,
`logs/`, `README.md`).

> **What the repository shows**: `ALL/` is a local archive and is not committed (see §4), so the raw logs of those
> 50 rounds **are not in the clone**. What can be checked in the clone is the same 5 cases' 10-round logs on Windows
> (go1.26.8), under the individual case directories
> (`code/cases/blocking/{cockroachdb-1cc69980,etcd-6873-double-lock,kubernetes-62464-20697}/`);
> the Linux re-check concludes "Table 8 stays 6/11 across all measured cases", so no number that enters a table is
> affected. Note the framing used in this batch record is the old one: of those 11 measured cases, 5 are **outside** the
> paper's 41, so the paper-comparable row is **1/6** — see `COMPLETION-STATUS.md` §3 for the three-group split.

---

## 2. The `-race` add-on run for `boltdb#341`

buggy `55af28c` versus fixed `c69cb102`, go1.10.8. Three probe sets x two sides x 3 rounds = **18 runs**:

| Probe | buggy | fixed |
|---|---|---|
| A as-is (no Commit) | `VERDICT=BUG close_returned_early closeMs=0` x3 | `close_waited closeMs=160` x3 |
| B concurrent Put + Close | `puts~0.97-1.00M`, no crash x3 | `puts~1.09-1.36M` x3 |
| C keep committing after Close | **SIGSEGV x3** | `COMMIT_OK` + `CLOSE_DONE` x3 |

**No `WARNING: DATA RACE` at all.**

- **Probe B is the necessary counter-example**: bolt's `Put` only writes nodes in transaction memory and only
  `Commit` lands in the mmap, so "concurrent" does not mean "hits the mine";
- **Probe C is the real path**: the crash stack is `Tx.Commit -> Bucket.spill -> Cursor.search -> Bucket.pageNode`
  (`bucket.go:692`, reading a page already `munmap`ped by `Close`);
- **`-race` cannot see it**: it is an object-lifetime problem, `munmap` is outside TSan's instrumentation, and the
  crash happens before any report.

Artifacts: `code/cases/non-blocking/boltdb-341/logs/vm-1128/` (`SUMMARY.md`, two CSVs, 18 logs),
`code/cases/non-blocking/boltdb-341/scripts/`. The checklist row now reads `runs=9, detected=0, status=done`.

---

## 3. Impact on the two tables

| Table | Old | New | Upstream subset |
|---|---|---|---|
| Table 8 (deadlocks) | 6/11 across all measured (upstream 1/6) | unchanged | **1 / 6** — the only comparable row |
| Table 12 (`-race`) | 3/6, later 5/8 | **5/9** | **1 / 4** |

**Accounting discipline**:

- the headline numbers describe **our own case set only**; cross-study comparability uses the upstream subset
  (`1/6`, `1/4`);
- `5/9 ~ 56%` being close to the paper's `10/20 = 50%` is pure coincidence — 5 of our 9 are minimal, while all 20
  of the paper's are upstream programs;
- `1/4` has a denominator of only 4, so any single case moves it by 25 points; therefore **counts are reported,
  percentages are not**.

---

## 4. Directory notes

Following the convention in `docs/PLACEMENT.md`, this batch's artifacts all go under **`ALL/11-28/`** (a sibling of
`ALL/11-14`, `11-18`, `11-21`):

```
ALL/11-28/
├── README.md              batch index (artifact list + rerun entry points)
├── minimal-blocking/      Linux re-check of the 5 minimal blocking cases
│   ├── run_all.sh  results.csv  summary.txt  env.txt  logs/  README.md
├── etcd-4474/             crash reproduction for 4474 (proving it is not a deadlock)
│   ├── run_4474.sh  4474.csv  logs/  README.md
└── boltdb-341-race/       summary CSVs and pointers only
    ├── boltdb341.csv  boltdb341C.csv  README.md
```

Two rules:

1. **Evidence travels with the case**: the 18 run logs and driver scripts for `boltdb#341` live in
   `code/cases/non-blocking/boltdb-341/` (`logs/vm-1128/`, `scripts/`); `ALL/` keeps only summaries, so one piece of
   evidence never exists in two places.
2. **`ALL/` is a local archive** and is not committed (the root `.gitignore` already covers `ALL/`); what enters the
   repository are the five main trees `code/ data/ docs/ report/ results/`.
3. Committed evidence follows the repository convention and sits under the **case directories**
   (`code/cases/.../logs/vm-1128/`), independent of the mirror above.
