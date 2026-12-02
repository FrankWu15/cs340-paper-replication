# Case 02 · Close Does Not Wait for an Unfinished Write Transaction

| Item | Value |
|---|---|
| Paper dataset | `non-blocking-bugs/boltdb/c69cb102ce8f7609b57f75d0ccb10862167001e7.txt` |
| Class | non-blocking (data race / close timing) |
| buggy commit | `55af28c19cd84431e1f3c5b132a07c1deecff10b` (2015-05) |
| Fix commit | `c69cb102` (merge PR #377), the actual change in `e929eba` ("Wait for pending tx on close.") |
| Detection | direct observation of `Close()` versus the write transaction's commit, plus the crash |

## Mechanism

The buggy `Close()` proceeds having taken only `metalock`:

```go
func (db *DB) Close() error {
	db.metalock.Lock()
	defer db.metalock.Unlock()
	return db.close()          // opened=false, freelist=nil, munmap, close files
}
```

`metalock` protects only the meta page and does not exclude a transaction in progress. So as long as a write transaction
has not committed, `Close()` still nils `freelist`, unmaps the data region and closes the file descriptors. When the
write transaction later `Commit()`s and touches those structures, it finds an invalidated state.

The fix makes `Close()` additionally take the write lock and the mmap read lock:

```go
	db.rwlock.Lock()          // excludes the write transaction, waits for it to finish
	defer db.rwlock.Unlock()

	db.metalock.Lock()
	defer db.metalock.Unlock()

	db.mmaplock.RLock()       // waits for an in-progress remap to finish
	defer db.mmaplock.RUnlock()
```

## Reproduction Method

```bash
bash code/harness/xu_boltdb_run.sh 02 buggy    # expected: Close returns immediately, then Commit crashes
bash code/harness/xu_boltdb_run.sh 02 fixed    # expected: Close blocks until the transaction commits
```

The program's (`main.go`) sequence:

1. open a write transaction, write k1, **do not commit**
2. another goroutine calls `db.Close()` and records the duration
3. after 50 ms, check whether Close has already returned
4. keep using that write transaction to write k2 and `Commit()`

## Observed Results

buggy (`../logs/b2_buggy.log`):

```
[3] write transaction opened and k1 written (not yet committed)
[4] Close returned before the write transaction committed, took 35.92µs  <-- buggy behaviour
[5] write transaction keeps writing and commits ...
panic: runtime error: invalid memory address or nil pointer dereference
github.com/boltdb/bolt.(*Bucket).pageNode(...)
	.../bolt/bucket.go:692
github.com/boltdb/bolt.(*Tx).Commit(...)
	.../bolt/tx.go:151
```

fixed (`../logs/b2_fixed.log`):

```
[4] Close is waiting for the write transaction to finish  <-- fixed behaviour
[5] write transaction keeps writing and commits ...
    Commit succeeded
[6] Close finally took 55.242242ms
conclusion: no crash
```

## Additional Note

The fix's `mmaplock` uses `RLock`, so it only blocks an in-progress remap and **does not** wait for read transactions.
Measured by changing the reproduction to "read transaction held open + Close", the fixed version crashes as well — that is
the fix's coverage boundary, not a reproduction failure. The real mutual-exclusion point is `rwlock`, shared with write
transactions.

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
