# Case 03 · Deadlock from a Missing Unlock in beginTx's Error Branch

| Item | Value |
|---|---|
| Paper dataset | `blocking-bugs/boltdb/defdb743cdca840890fea24c3111a7bffe5cc0a3.txt` |
| Class | blocking (deadlock) |
| buggy commit | `01bc9be72f46f0f1978b1f1581440c399b3a7684` (2014-06) |
| Fix commit | `defdb743cdca840890fea24c3111a7bffe5cc0a3` ("Fix deadlock on remmap.") |
| Detection | Go's built-in deadlock detector (`fatal error: all goroutines are asleep - deadlock!`) |

## Mechanism

The buggy `beginTx()` takes the mmap read lock first, then the meta lock; when the database is already closed it takes
the error branch:

```go
func (db *DB) beginTx() (*Tx, error) {
	db.mmaplock.RLock()

	db.metalock.Lock()

	if !db.opened {
		db.mmaplock.RUnlock()
		return nil, ErrDatabaseNotOpen      // ← db.metalock.Unlock() is missing
	}
	...
}
```

After `Close()` sets `db.opened == false`, the first `Begin(false)` takes this branch and **`metalock` is held for good**.
Every later `Begin` / `Update` / `View` blocks at `metalock.Lock()`, and the whole database is unusable.

The fix moves `metalock` to the front and adds the unlock in the error branch:

```go
	db.metalock.Lock()
	db.mmaplock.RLock()

	if !db.opened {
		db.mmaplock.RUnlock()
		db.metalock.Unlock()                // ← added
		return nil, ErrDatabaseNotOpen
	}
```

## Reproduction Method

```bash
bash code/harness/xu_boltdb_run.sh 03 buggy    # expected: the second Begin hangs, the runtime declares deadlock
bash code/harness/xu_boltdb_run.sh 03 fixed    # expected: both Begin calls return ErrDatabaseNotOpen normally
```

Note: **the non `-race` build must be used**. A `-race` runtime carries background threads, so Go's "all goroutines are
asleep" decision never fires and only a timeout can kill the process.

Program sequence: Open → create bucket → `Close()` → `Begin(false)` (returns ErrDatabaseNotOpen, but the lock is
already leaked) → `Begin(false)` again.

## Observed Results

buggy (`../logs/b3_buggy_closed.log`):

```
[4] 1st Begin(false) returned: database not open  <-- ErrDatabaseNotOpen expected
[5] 2nd Begin(false), the buggy version hangs here ...
fatal error: all goroutines are asleep - deadlock!

goroutine 1 [semacquire]:
sync.(*Mutex).Lock(0xc82008e110)
github.com/boltdb/bolt.(*DB).beginTx(0xc82008e000, ...)
	.../bolt/db.go:349 +0x68
github.com/boltdb/bolt.(*DB).Begin(0xc82008e000, ...)
	.../bolt/db.go:339 +0x60
```

fixed (`../logs/b3_fixed_closed.log`):

```
[6] 2nd Begin(false) returned: database not open (took 127ns)
conclusion: no hang
```

## Additional Note: the `remap` Path Was Not Triggered

The fix message says "Fix deadlock on remmap", i.e. a deadlock when the DB grows and triggers an mmap remap. A
`-mode remap` stress run was also written (4 read transactions holding `mmaplock.RLock` continuously while a write
transaction kept writing 256 KB to push the DB past the mmap threshold):

```bash
bash code/harness/xu_boltdb_run.sh 03 buggy -mode remap -secs 20
```

Neither 8 seconds nor 800+ writes hung (`../logs/b3_buggy_remap.log`). Reading the code confirms it: in this snapshot
`db.mmap()` takes only `mmaplock`, and the write transaction's `metalock` is already released before `beginRWTx` returns
— it is not held during commit/allocation, so the ABBA cycle "write tx holds metalock while waiting for mmaplock, read
tx holds mmaplock while waiting for metalock" cannot form.

That is: the same fix commit covers several problems, and the one deterministically triggerable on this snapshot is the
**missing unlock in the error branch**.

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh boltdb
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../../../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.
