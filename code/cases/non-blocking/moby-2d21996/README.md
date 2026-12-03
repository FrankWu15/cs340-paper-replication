# moby#16309 — `Count()` / `List()` of `volumeStore` Read the Shared Map Without Locking

## Metadata

| Item | Value |
|---|---|
| Paper uid | `Moby#16309` (note capital `M`, inconsistent with `moby#17176`'s lowercase form; normalize before joining) |
| Behaviour class | non-blocking (paper's `cause_group = shared_memory`) |
| Fix commit | `2d21996eec8d3e6100f19fa0d0fa7adad25285ca` (`volumes: add synchronization to Count and List`) |
| buggy version | `59311faaed4e3384fc8da738a57a25f17ae07e05` (fix's parent commit) |
| Real source file | `daemon/volumes.go` |
| Paper set | **not in the 41-bug reproduction set** (inside the 171-bug master table, `reproduced` field empty) |
| Original package environment | Ubuntu 22.04 / Linux amd64 / **Go 1.18.1** / `-race` |
| Reproduction form | minimal reproduction (a stdlib simulation of volumeStore), not a full Docker service |

## 1 Symptom

`volumeStore` keeps a mutex-guarded `vols` map. The write side (`Increment` / `Decrement`) **locks**, the read side
(`Count` / `List`) **does not** — inconsistent synchronisation that triggers a data race outright under concurrency.

Two manifestations:

| Mode | Manifestation |
|---|---|
| `count before` | race detector reports `WARNING: DATA RACE`; the conflicting pair is `Increment()` writing vs `Count()` reading `volumeCounter.count` |
| `list before` | race detector reports a data race, **and** the runtime reports `fatal error: concurrent map iteration and map write` — `Increment()` inserts a new key while `List()` iterates |

The `list` one is worse than a plain data race: Go aborts outright on concurrent map iteration and write, not the milder
"read stale data".

## 2 Mechanism

```go
func (s *volumeStore) Count(v volume.Volume) int {
	vc, exists := s.vols[v.Name()]   // ← unlocked read
	...
}

func (s *volumeStore) List() []volume.Volume {
	var ls []volume.Volume
	for _, vc := range s.vols {       // ← unlocked iteration
		ls = append(ls, vc.Volume)
	}
}

func (s *volumeStore) Increment(v volume.Volume) {
	s.mu.Lock()                       // ← write side locks
	defer s.mu.Unlock()
	...
}
```

With the read side not taking the lock, `s.mu` does not exist for it, and the lock only guards the write side against
itself — the textbook "half a lock".

## 3 Fix

Upstream adds the same lock to both read methods (`results/source_comparison/volumes.diff`, +2 lines per method):

```diff
 func (s *volumeStore) Count(v volume.Volume) int {
+	s.mu.Lock()
+	defer s.mu.Unlock()
 	vc, exists := s.vols[v.Name()]
@@
 func (s *volumeStore) List() []volume.Volume {
+	s.mu.Lock()
+	defer s.mu.Unlock()
 	var ls []volume.Volume
```

Note this is `Lock()` not `RLock()`: `s.mu` is a `sync.Mutex` with no read/write distinction. The fix means "bring reads
under the same exclusive lock", not "switch to a read-write lock" — do not write it up as "added a read lock".

## 4 Verdict Criteria

| Verdict | Condition |
|---|---|
| RACE | output contains `WARNING: DATA RACE` (the primary criterion for non-blocking) |
| MAP_ABORT | output contains `concurrent map iteration and map write` (the extra form of `list before`, also counted as triggered) |
| CLEAN | output contains `Test completed` and neither of the above |

For a `-race` report **the stacks must land in the target code**. This case's target frames are `volumeStore.Count` /
`volumeStore.List` / `volumeStore.Increment`; framework frames such as `testing.(*common).FailNow` alone are false
positives and are not counted (as was hit in `boltdb-7fb06fee`, see `docs/P5-CHECKLIST.md` §7).

## 5 How to Re-run

```bash
cd code/cases/non-blocking/moby-2d21996
./run.sh
```

`run.sh` builds the two binaries and runs the four combinations (`count`/`list` × `before`/`after`), writing one log per
combination to `logs/{count,list}-{before,after}.log` and the one-line summary to `logs/verdict.txt`. Those five files
are **generated at run time and are not committed** — this case has not been re-run by this repository's harness. What
is committed is the author's own transcript, `logs/raw-test-summary.txt`, plus the four screenshots under `shots/`. The
author is Zhu Yiming (1240012557): the case came in with the 2026-11-21 commit "add two cases by Zhu Yiming
1240012557", and he ran it on Ubuntu 22.04 / Go 1.18.1, i.e. on a machine where `-race` actually loads. "Original
package" in this file therefore means *that* run, not an unknown third party; that is also why the table in §5.1 is
labelled "original package result, not re-verified".

⚠️ **`-race` needs cgo/gcc**. A Windows machine reports `0xc0000139` (missing runtime DLL), so it must run in Linux /
WSL2.

### 5.1 Recheck Status

**Not rechecked during this consolidation** (the VM was off on 2026-11-21), and no re-run is required for the verdict:
the table below is the author's (Zhu Yiming) own run under Ubuntu 22.04 / Go 1.18.1, taken from
`logs/raw-test-summary.txt`. It is kept as-is rather than re-measured, because the Windows host this repository was
consolidated on cannot load the race runtime (`0xC0000139`), and a re-run on a Linux VM would only re-produce the same
numbers:

| Combination | Iterations | Original package result |
|---|---|---|
| `count before` | 100,000 | `WARNING: DATA RACE`, Found 1 data race, pair `Increment` write vs `Count` read |
| `count after` | 100,000 | `Test completed`, no race |
| `list before` | 100,000 | `WARNING: DATA RACE` + `fatal error: concurrent map iteration and map write` |
| `list after` | 10,000 | `Test completed`, no race |

Until the recheck is done, the report must label these numbers "original package result, not independently rechecked".

## 6 Fidelity Notes and Boundaries

- `code/volume_race.go` keeps the original package's file name under `reproduction_code/`, **unchanged word for word**: `before` / `after` switch via a `fixed bool` parameter so both sides share one piece of code, avoiding "two files that quietly differ elsewhere".
- What is reproduced is the **missing lock** in `Count`/`List`, not a full Docker volume lifecycle: no daemon, no real volume driver.
- **The iteration count has a historical discrepancy**: the original package used 100,000 first, `list after` was too slow and got interrupted, so 10,000 was adopted afterwards; the historical result table records the counts actually used then (explained at the end of `logs/raw-test-summary.txt`). The current code fixes 10,000.
- The `volume_race` binary built by the original package (2.4MB) is not included in the repository — it can be rebuilt by `run.sh` and is a build artifact.
- The original English notes and results are kept unchanged in `logs/original-README.md` and `logs/raw-test-summary.txt`.
