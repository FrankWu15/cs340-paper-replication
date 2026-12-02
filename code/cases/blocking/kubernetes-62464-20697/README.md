# Minimal Reproductions of Kubernetes Concurrency Bugs (Supplementary Experiment)

**Two more Kubernetes blocking bugs** are measured beyond `boltdb#392`, to cover the **Mutex / shared-memory class** in the
paper's Table 6 (complementing the message-passing / `Chan w/` class). This directory is a standalone supplementary
experiment; **`boltdb392-replication/` was not modified, and nothing here was uploaded to GitHub**.

## 1 Which Two Bugs Were Chosen

Sources: `go-concurrency-bugs-master` (the paper's official dataset) and `bug table.xlsx` (sheet `blocking`).

| | Bug A | Bug B |
|---|---|---|
| BugID | `kubernetes#62464` | `kubernetes#20697` |
| fix commit | `c1b19fce903675b82e9fdd1befcc5f5d658bfe78` | `d3639aff7397dd0f0d3553b82043401ff834a356` |
| Dataset row | `blocking` row 28 | `blocking` row 36 |
| Title | avoid dobule RLock() in cpumanager | Fix deadlock in watch cache |
| Upstream file | `pkg/kubelet/cm/cpumanager/state/state_mem.go` | `pkg/storage/watch_cache.go` |
| Dataset classification | circular / non-traditional / rwlock / shared memory / Syn Remove / lock-patch / 2 lines | circular / traditional / lock related / shared memory / Syn Add / mis-unlock / lock-patch / 1 line |

**Bug A (double read lock)**: `GetCPUSetOrDefault()` takes `RLock()` and then calls `GetCPUSet()`, which takes `RLock()`
again internally. Go's `sync.RWMutex` is writer-preferring: once a writer is queued, the same goroutine's second `RLock()`
queues behind it, while the writer waits for the first `RUnlock()` — circular waiting. The fix deletes those two lock
lines in the outer function.

**Bug B (missing unlock)**: `WaitUntilFreshAndList()` puts `defer w.RUnlock()` after the loop, so on the timeout error
path that returns early the defer is not yet registered, the read lock leaks permanently, and any later writer blocks.
The fix registers the defer immediately after `RLock()`.

Both correspond to what the paper's Section 5.1.1 describes as "28 blocking bugs caused by lock misuse, including double
locking, conflicting lock order and forgetting to unlock", and to Table 7's `Syn Remove` / `Syn Add` / `lock-patch`
repair strategies.

## 2 Environment and Running

Measured environment: WSL2 Ubuntu 26.04 LTS, kernel `6.18.33.2-microsoft-standard-WSL2`, Go `1.26.8 linux/amd64`, 12
logical CPUs, `GOTRACEBACK=all`, `GOPROXY=off` (standard library only, offline build). Full snapshot in
`results/environment.txt`.

```bash
# clean Linux machine; only Go >= 1.20, bash, coreutils, python3 needed
bash scripts/run_experiments.sh            # default 4 groups × 20 runs
REPEAT=30 TIMEOUT_SEC=5s bash scripts/run_experiments.sh
python3 scripts/analyze.py                 # recompute mean ± SD and figures separately

# single run
go build -o bin/repro ./cmd/repro
./bin/repro -bug=double-rlock -mode=buggy  -run-id=demo-1   # rc=2, reports deadlock
./bin/repro -bug=double-rlock -mode=fixed  -run-id=demo-2   # rc=0
./bin/repro -bug=miss-unlock  -mode=buggy  -run-id=demo-3   # rc=2, reports deadlock
./bin/repro -bug=miss-unlock  -mode=fixed  -run-id=demo-4   # rc=0
```

`buggy` expects Go's built-in deadlock detector to print `fatal error: all goroutines are asleep - deadlock!` (exit code
2); `fixed` expects a normal exit (code 0). Each group takes about 3–8 seconds, all 80 runs about 20 seconds.

## 3 Results (20 runs per group, 80 in all)

| Bug | Mode | n | Deadlock detected | Duration mean ± SD (ms) |
|---|---|---:|---:|---:|
| double-rlock | buggy | 20 | 20/20 (100%) | 236.30 ± 37.68 |
| double-rlock | fixed | 20 | 0/20 | 128.05 ± 8.00 |
| miss-unlock | buggy | 20 | 20/20 (100%) | 188.50 ± 53.08 |
| miss-unlock | fixed | 20 | 0/20 | 125.85 ± 6.17 |

SD is the sample standard deviation (n−1). Durations are measured outside the process with `date +%s%N`, so they include
Go runtime startup and the detector's reaction time; the internal trace shows the business part needs only 0.5–7 ms.
Raw data `results/summary.csv`, statistics `results/statistics.csv`, table `results/table_results.md`, figure
`results/figK1_detection_rate.svg`, and 80 untouched logs in `results/raw/`.

**Conclusion**: both buggy versions were judged deadlocked by the built-in detector in 20/20 runs, and after their
respective 1–2 line patches, 0/20 — on the same machine with the same workload, the only variable is the patch itself,
which makes this a `controlled re-run`.

## 4 Mapping to the Paper (usable directly in the group report)

| Paper location | What this experiment can fill in |
|---|---|
| Table 6 (blocking bug root causes) | two `Mutex`/`RWMutex` cases, complementing boltdb#392's `Chan w/` class |
| Section 5.1.1 | concrete instances of double locking and forgetting to unlock |
| Table 7 (repair strategies) | `Syn Remove` (deleting two RLock/RUnlock lines), `Syn Add` (defer hoisted earlier), `lock-patch` |
| Section 5.3 / Table 8 | measured evidence that "the built-in detector is equally effective on these two traditional lock deadlocks"; note these are not two of the paper's 21 reproduced bugs, so the `Reproduced?` column must be checked against the table before writing |

## 5 Deviation Table (copy as-is when writing the report)

| # | Item | Paper's original setting | This experiment's setting | Reason |
|---|---|---|---|---|
| D1 | Code under test | real Kubernetes historical versions | pure Go standard-library minimal reproduction, logic extracted line by line from the upstream fix patch | building 2018-era k8s dependencies under GOPATH on Go 1.26 is infeasible; the minimal reproduction is the approach group member Zhu Yiming used for the Docker bug and that the course allows |
| D2 | Trigger | the bug report's original input | a channel sync point plus a 5 ms sleep, guaranteeing the writer queues between the two RLock calls | the paper's Section 4 explicitly allows "manually add sleep" for deterministic triggering; the lock logic itself is untouched |
| D3 | Go / OS / kernel | not reported in the paper | Go 1.26.8 / Ubuntu 26.04 / WSL2 6.18.33.2 | a pinnable environment is needed; `original setting = not reported` |
| D4 | Scale | 6 applications, 171 bugs | 2 bugs of 1 application | reduced scale, permitted for coursework but must be declared |
| D5 | Detection | the paper evaluates 21 reproduced blocking bugs with the built-in deadlock detector | the same built-in detector, judged by exit code + the `fatal error` keyword | consistent with the paper's Table 8 detection method, which makes comparison easy |

## 6 Directory Layout

```
go.mod, Makefile
cmd/repro/main.go                    CLI entry point
internal/bugs/double_rlock.go        Bug A, with buggy / fixed versions
internal/bugs/miss_unlock.go         Bug B, with buggy / fixed versions
scripts/run_experiments.sh           batch runs + environment snapshot + CSV
scripts/analyze.py                   mean ± SD, table, SVG figures (standard library only)
results/                             80 raw logs, CSV, tables, figures, environment snapshot
```

**Not uploaded**: this directory currently exists only locally. To merge it into the team repository, say so
explicitly; the suggestion then is to submit it as a new `1240012684/kubernetes-extra/` subdirectory so that the existing
`boltdb#392` evidence chain is not muddled.
