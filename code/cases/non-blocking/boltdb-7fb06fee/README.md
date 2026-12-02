# boltdb@7fb06fee · Read Transactions Share the Meta Page Pointer

| Item | Value |
|---|---|
| Class | **non-blocking** (data race, manifesting as panic / assertion failure) |
| Repository | `github.com/boltdb/bolt` |
| buggy commit | `7fb06fee^` |
| Fix commit | `7fb06fee` |
| Trigger test | `TestParallelTransactions` (that commit's Makefile ships `go test -v -race -test.run=Parallel`) |
| Verdict | buggy **failure rate 80%–100%** / fixed **failure rate 0%–10%** (10 runs × 3 rounds each) |
| Owner | Li Zhenwei 1240012318 |

## Symptom

Read transactions reference `db.meta` directly (shared), so they race with a write transaction modifying `meta.txnid`,
and a concurrent read can see a torn page — surfacing as an `invalid page type: meta` panic or an assertion failure:

```
github.com/boltdb/bolt.(*Cursor).search(...)   cursor.go:118
github.com/boltdb/bolt.(*Transaction).Get(...)
github.com/boltdb/bolt.TestParallelTransactions.func1...
exit status 2
FAIL	github.com/boltdb/bolt	1.279s
```

The fix makes `Transaction.init` copy the meta so each transaction holds its own copy. **Not a deadlock**: the process
always runs to completion and exits; it just crashes in the middle, hence non-blocking.

## Verdict Criteria: Look at the Relative Difference Between Sides, Not a Single Run

A concurrency bug can, on a single run, land on the side that happens to pass, so the failure composition of 10 runs is
fixed as the measure:

| Round | buggy passes | fixed passes |
|---|---|---|
| 1 | 0/10 | 9/10 |
| 2 | 0/10 | 9/10 |
| 3 | 2/10 | 10/10 |

buggy's failure composition: 1–2 panics + 6–9 assertion failures. 80% vs 0% — the two ranges do not overlap, so the
verdict holds.

There is also interference **unrelated to bolt**: the test itself is unstable, since multiple reader goroutines calling
`t.FailNow()` concurrently race inside `testing.(*common).FailNow()`, and `local := current` copies only the slice header.
So a single PASS/FAIL is not used as the criterion.

## Evidence

- `logs/boltdb_7fb06_buggy.log`: the buggy side's panic stack
- `logs/boltdb_7fb06_buggy_last.log`, `logs/boltdb_7fb06_fixed_last.log`: each side's final complete output
- `shots/boltdb7fb06_run4.png`: terminal screenshot

## Re-run

Go 1.10.8 + GOPATH mode:

```bash
cd $GOPATH/src/github.com/boltdb/bolt
go test -v -run=Parallel -count=1        # or -race
```

The full three-round statistics script is `code/harness/08_repro_boltdb.sh`.
