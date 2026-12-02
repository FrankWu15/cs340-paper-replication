# boltdb · Deadlock from a Missing Unlock in beginTx's Error Branch

> The dataset has no issue number, so this is recorded by the dataset path `blocking-bugs/boltdb/defdb743c…`.

| Item | Value |
|---|---|
| Class | **blocking** (deadlock) |
| Repository | `github.com/boltdb/bolt` |
| buggy commit | `01bc9be72f46f0f1978b1f1581440c399b3a7684` |
| Fix commit | `defdb743cdca840890fea24c3111a7bffe5cc0a3` ("Fix deadlock on remmap.") |
| Detection | Go's built-in deadlock detector (`fatal error: all goroutines are asleep - deadlock!`) |
| Verdict | buggy **deadlock** / fixed **returns `ErrDatabaseNotOpen` normally** |
| Owner | Xu Ruxuan 1240011357 |

## Symptom

`beginTx()` takes the mmap read lock first, then the meta lock; when the database is already closed it takes the error
branch and releases only `mmaplock`, missing `metalock`:

```go
db.mmaplock.RLock()
db.metalock.Lock()
if !db.opened {
    db.mmaplock.RUnlock()
    return nil, ErrDatabaseNotOpen   // ← db.metalock.Unlock() is missing
}
```

The first `Begin` leaks the write lock; the second `Begin` blocks at `Mutex.Lock` on `db.go:349`, the runtime decides
all goroutines are asleep, and it exits with a deadlock (exit 2). The fix adds `db.metalock.Unlock()` in the error
branch.

## Verdict Criteria

| Side | Behaviour |
|---|---|
| buggy | `fatal error: all goroutines are asleep - deadlock!`, stack at `db.go:349` |
| fixed | the 2nd `Begin` returns `database not open` in 85ns, no hang |

## Evidence

| File | Content |
|---|---|
| `logs/b3_buggy_closed.log` | the buggy side's deadlock stack (`DB.beginTx` → `db.go:349`) |
| `logs/b3_fixed_closed.log` | both `Begin` calls on the fixed side return the error normally |
| `logs/b3_buggy_remap.log` / `b3_fixed_remap.log` | **side experiment**: 8s concurrent stress, 800+ writes, neither side hung |
| `code/main.go` | the trigger program (`runClosed` takes the error branch, `runRemap` the stress branch) |
| `code/README-upstream.md` | the original record: mechanism, commits, reliability notes |
| `patches/03-begin-lock-leak.patch` | the fix commit's patch text |

## Known Limitations

The fix commit's message says it is a deadlock on the remap path, but that path cannot be provoked on the `01bc9be7`
snapshot (the side experiment hung on neither side). What actually reproduces is the **missing unlock in the error
branch fixed by the same commit**, with the stack matching `db.go:349` exactly. `logs/b3_*_remap.log` keeps the failed
attempt; it is not presented as positive evidence.

## Re-running

Environment: Linux + **Go 1.6.4**, GOPATH mode (this code predates go.mod).

```bash
GOROOT=/usr/local/go-versions/go1.6.4 \
GOPATH=<separate gopath> go run code/main.go
```

The two versions' source snapshots sit under separate GOPATHs to avoid contaminating each other; download and switch
steps are in section 8 of `report/appendix/xu-1357-report.md`.

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh boltdb
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.
