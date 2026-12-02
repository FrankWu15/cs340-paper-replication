# cockroachdb#17112 — Decide Inside the Lock, Read the File List Outside

| Item | Value |
|---|---|
| Type | non-blocking / shared_memory |
| Fix commit | `d5a604c99d9e9741f7f2242de204abde1b47c2d9` |
| Form | minimal (replicating checkpoint's check-then-use) |
| Verdict | buggy 3/3 BUG (about 210 violations / 2s), fixed 0/3 |

## 1 Symptom

The file list a backup checkpoint stores does not match the set of files at "the moment the checkpoint was decided"; at
the same time `mu.files` is read outside the lock, forming a data race with the export goroutines' appends.

## 2 Mechanism

`pkg/ccl/sqlccl/backup.go`:

```go
doCheckpoint := timeutil.Since(mu.lastCheckpoint) > backupCheckpointInterval
if doCheckpoint { mu.lastCheckpoint = timeutil.Now() }
mu.Unlock()
... jobLogger.JobID() ...
if doCheckpoint {
    desc.Lock()
    desc.Files = append(backupFileDescriptors(nil), mu.files...)  // ← reads mu.files outside the lock
}
```

The decision uses the file count at the in-lock moment, while by the time of the actual copy `mu.files` has already been
appended to by other export goroutines. This is textbook check-then-use: the snapshot is divorced from the decision
point, and the shared slice is read unlocked.

## 3 Fix

The patch moves the copy inside the lock and only uses a local snapshot outside:

```go
s.mu.Lock()
var checkpointFiles []string
if time.Since(s.lastCheckpoint) > BackupCheckpointInterval {
    s.lastCheckpoint = time.Now()
    checkpointFiles = append([]string(nil), s.files...)
}
s.mu.Unlock()
if checkpointFiles != nil { desc.Files = checkpointFiles }
```

## 4 Verdict Criteria

8 export goroutines keep appending; the main goroutine checkpoints repeatedly for 2 seconds. Each checkpoint compares
"the length copied" with "the length seen at the in-lock decision moment":

- the two differ → record one violation
- violations > 0 → `VERDICT: BUG` (exit code 3)

The reason for not using `-race` is the same as k8s#36377: the race runtime is unavailable on this machine, so an
observable check-then-use inconsistency stands in for it.

## 5 Measurement

buggy's three rounds violate 212, 208 and 218 times respectively (2-second window, about 5.2M files at the decision
moment); fixed is 0 in all three rounds.

## 6 How to Re-run

```bash
bash run.sh
```

Single file, no external dependencies; it ends by itself after running the full 2 seconds.

## 7 Race Detection (2026-11-25, Ubuntu 18.04 VM)

`-race` is unavailable on this Windows machine (missing race runtime DLL), so on 2026-11-25 a supplementary run was made
on the VM `ubuntu1804-p4` (Ubuntu 18.04.6 / go1.27.3 / gcc 7.5 / 4 cores):

| Segment | Setting | Result |
|---|---|---|
| Invariant | no `-race`, 10 rounds per side | buggy 10/10 BUG (100–169 violations within 2s), fixed 0/10 |
| Race detection | `-race`, 100 rounds per side, `GORACE=halt_on_error=1` | **buggy 100/100, first hit on round 1**; fixed 0/100 |

The race point is precisely the mechanism "decide inside the lock, read the file list outside":

```text
Write at 0x... by goroutine 11:  main.(*backupState).exportFile()  buggy/main.go:41  s.files = append(...)
Read  at 0x... by main goroutine: main.(*backupState).checkpoint() buggy/main.go:62  append(nil, s.files...)
```

The invariant violation and the race report point at the same spot, and the fixed side is 0/100 — the two corroborate each
other. The raw report is in `logs/vm-1125/race/sample_buggy.log`.

Re-run: `CASES=cockroachdb-17112 RUNS=10 RACE_RUNS=100 bash ../run_race.sh`
Summary in `results/vm-1125.txt`.
