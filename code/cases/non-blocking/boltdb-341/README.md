# boltdb#341 · Close Does Not Wait for an Unfinished Write Transaction

| Item | Value |
|---|---|
| Class | **non-blocking** (close timing race) |
| Repository | `github.com/boltdb/bolt` |
| buggy commit | `55af28c19cd84431e1f3c5b132a07c1deecff10b` |
| Fix commit | `c69cb102` (merge PR #377), the actual change being `e929eba` ("Wait for pending tx on close.") |
| Detection | timing observation + crash (SIGSEGV / panic) |
| Verdict | buggy **crashes** / fixed **Close blocks until the transaction ends, then commits normally** |
| Owner | Li Zhenwei 1240012318, Xu Ruxuan 1240011357 (each reproduced independently; merged in this directory) |

## Symptom

The buggy `Close()` proceeds having taken only `metalock`, and `metalock` protects just the meta page — it does not
exclude a transaction in progress:

```go
func (db *DB) Close() error {
	db.metalock.Lock()
	defer db.metalock.Unlock()
	return db.close()          // opened=false, freelist=nil, munmap, close files
}
```

With a write transaction still running, `Close()` happily nils the freelist, unmaps the data region and closes the fd;
the write transaction's later `Commit()` then sees these structures in an invalid state. The fix makes `Close()`
additionally take the write lock and the mmap read lock, waiting for the write transaction to finish.

**Note this is not a deadlock**: nobody is blocked forever; the process crashes inside `Commit`, hence non-blocking.

## Verdict Criteria

Both members observed the same behaviour with different crash sites (both occurred on the buggy side):

| Source | buggy | fixed |
|---|---|---|
| Li Zhenwei (independent probe, Go 1.10.8) | `Close()` returns in 0ms, `Commit` SIGSEGV (`db.go:603` → `tx.go:162`) | `Close()` blocks 159–168ms, `Commit` succeeds |
| Xu Ruxuan (`main.go`, Go 1.6.4) | `Close` returns in 35.92µs, then `Commit` panics (`bucket.go:692`, inside `Bytes()`) | `Close` blocks 55.24ms, `Commit` succeeds |

## Evidence

| Source | Path |
|---|---|
| Li Zhenwei | `logs/boltdb_341_buggy.log` (`VERDICT=BUG close_returned_early closeMs=0`), `logs/boltdb_341_fixed.log`, `logs/boltdb_341_sigsegv_evidence.log`, `shots/boltdb341_{buggy,fixed}.png` |
| Xu Ruxuan | `logs/b2_buggy.log`, `logs/b2_fixed.log`, `code/main.go`, `code/README-upstream.md` |
| `-race` re-measurement (2026-11-28) | `logs/vm-1128/` (`SUMMARY.md`, `boltdb341.csv`, `boltdb341C.csv`, 18 run logs), `scripts/run_341_race.sh`, `scripts/run_341_race_C.sh` |
| Fix patch | `patches/02-close-race.patch` |

## A Pit Already Hit: the Patch's Own Test Is Ineffective

`db` inside `TestDB.Close()` is a `*TestDB` (a wrapper type), so the call goes to `TestDB.Close()` → `MustCheck()` → open
a write transaction, and stalls on `rwlock`; `bolt.DB.Close()` is never executed once. A method of the same name silently
hijacked the call. So this case must be judged with an independent probe, not the official test.

## `-race` Measurement (2026-11-28 · VM, adding evidence for Table 12)

Three probe sets × two sides × 3 rounds = 18 runs, **0 `WARNING: DATA RACE`** (go1.10.8, buggy `55af28c` / fixed
`c69cb102`).

| Probe | buggy | fixed |
|---|---|---|
| A as-is (no Commit) | `VERDICT=BUG close_returned_early closeMs=0` ×3 | `VERDICT=OK close_waited closeMs=160` ×3 |
| B concurrent Put + Close | `puts≈0.97–1.00M`, **no crash** ×3 | `puts≈1.09–1.36M` ×3 |
| C keep Committing after Close | **SIGSEGV ×3** | `COMMIT_OK` + `CLOSE_DONE` ×3 |

- **Probe B is the necessary counter-example**: "concurrent" is not "triggering" — bolt's `Put` writes only to the transaction's in-memory nodes, and only `Commit` lands in the mmap;
- **Probe C is the real path**: crash stack `Tx.Commit → Bucket.spill → Cursor.search → Bucket.pageNode` (`bucket.go:692`);
- **`-race` cannot see it**: this is an object-lifetime / `munmap` problem outside TSan's domain, and the process SIGSEGVs before any report could be produced.

**Conclusion: Table 12 records "measured, not detected" (0 / 9 rounds)**; this case's reproduction evidence is "Close returns early / Commit SIGSEGV", independent of the detector.

Evidence is in `logs/vm-1128/` (`SUMMARY.md`, the two CSVs, 18 logs), probes and driver scripts in `scripts/`.

## Re-run

- Li Zhenwei's setup: `code/harness/08_repro_boltdb.sh` (Go 1.10.8 + GOPATH, probe written under `$GOPATH/src/boltprobe`)
- Xu Ruxuan's setup: Go 1.6.4, `code/main.go` run directly with `go run`, each version's source snapshot in its own GOPATH

Details in `code/README-upstream.md` and `report/appendix/xu-1357-report.md`.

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
