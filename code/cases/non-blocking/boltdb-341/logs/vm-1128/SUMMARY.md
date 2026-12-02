# `-race` Measurement of boltdb#341 (2026-11-28 · VM)

Environment: Ubuntu 18.04.6 / 4 cores / **go1.10.8 linux/amd64** / gcc 7.5.0
commits: buggy `55af28c` vs fixed `c69cb102`

## Three Probes

| Probe | What it does | Purpose |
|---|---|---|
| **A** as-is | open a write transaction → `Close()` → see whether it returns early (no Commit) | align with the existing verdict |
| **B** concurrent Put | the main goroutine loops `b.Put` while another path calls `Close()` | make the two overlap in time |
| **C** Commit after Close | after `Close()` overlaps the write transaction, **keep Committing** | bolt's `Put` writes only in-memory nodes, and only Commit lands in the mmap — the path that really hits the munmap |

## Results (2 sides × 3 probes × 3 rounds = 18 runs)

| Probe | buggy | fixed |
|---|---|---|
| A | `race=0`, `VERDICT=BUG close_returned_early closeMs=0` ×3 | `race=0`, `VERDICT=OK close_waited closeMs=160` ×3 |
| B | `race=0`, `puts≈0.97–1.00M`, **no crash** ×3 | `race=0`, `puts≈1.09–1.36M` ×3 |
| C | `race=0`, **SIGSEGV ×3** | `race=0`, `COMMIT_OK` + `CLOSE_DONE` ×3 |

**0 `WARNING: DATA RACE`.**

Probe C buggy crash stack (`C_buggy_run1.log`):

```
Tx.Commit → Bucket.spill → Cursor.search → Bucket.pageNode
    bolt/bucket.go:692   (reading a page already munmap'ed by Close)
```

## Verdict

`-race` **did not detect it** (0/9 buggy rounds). Reasons:

1. it is an **object-lifetime / memory-mapping** problem, not "two memory accesses missing a happens-before";
2. `munmap` is outside TSan's instrumentation, and the process SIGSEGVs before a report could be printed.

So this case is recorded in Table 12 as "measured, not detected", with the evidence being "Close returns early / Commit
SIGSEGV", independent of the detector.

## Re-run

```bash
bash scripts/run_341_race.sh     # A/B probes
bash scripts/run_341_race_C.sh   # C probe
```

Both read `$HOME/gopath/src/github.com/boltdb/bolt` and write results to
`$HOME/repro1128/11-28/boltdb341-race/`.
