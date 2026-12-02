# P4 · Reproduction of Two Target boltdb Bugs

Environment: Ubuntu 18.04.6 / **Go 1.10.8** / GOPATH mode (no `go.mod`). The paper's study period (2015-02~2018-05)
corresponds to Go 1.4~1.10, and the new toolchain is incompatible with the old code (see §5).

## 1. Conclusion

| bug               | buggy       | fixed      |
|-------------------|-------------|------------|
| `boltdb#341`      | `55af28c`   | `c69cb102` |
| `boltdb@7fb06fee` | `7fb06fee^` | `7fb06fee` |

- **`boltdb#341`**: on the buggy side `Close()` returns in **0ms**, then `Commit` gets nil through `DB.page()` → SIGSEGV (`db.go:603` → `tx.go:162`); on the fixed side `Close()` blocks for **159~168ms** waiting for the transaction to finish, and `Commit` succeeds.
- **`boltdb@7fb06fee`**: three 10-round statistics; the buggy side's failure rate is **80%~100%** (`invalid page type: meta` panic or assertion failure), the fixed side's **0%~10%**.

Both satisfy "buggy triggers / fixed does not", **2/2 reproduced successfully**.

## 2. Method

The paper's §4 text (`paper_text.txt:843-855`):

> To reproduce a bug, we rolled the application back to the buggy version, built the buggy version, and ran the built program using the bug-triggering input described in the bug report. We leveraged the symptom mentioned in the bug report to decide whether we have successfully reproduced a bug. … Sometimes, we needed to run a buggy program a lot of times.

Put into practice as four steps: **roll back** (`git checkout <fix>^`, taking `^1` for a merge) → **trigger** (prefer
the patch's own test, write a minimal program if it is ineffective) → **verdict** (use the symptom the bug report
describes, not "does the test pass") → **run repeatedly** (concurrency bugs must be measured statistically).

## 3. boltdb#341 (close-race)

`DB.Close()` does not synchronise with unfinished transactions: after `munmap` inside `close()`, a transaction's
`Commit` accesses `DB.page()` and gets nil → SIGSEGV. Fix `c69cb102` added `db.rwlock.Lock()` +
`db.mmaplock.RLock()` to `Close()`.

**The test the patch adds is ineffective** — the most critical problem for this bug:

```go
db := NewTestDB()   // db is *TestDB, not *bolt.DB
db.Close()          // calls TestDB.Close() → MustCheck() → Update(), which opens a write transaction
                    // and blocks on rwlock; bolt.DB.Close() is never reached even once
```

A same-named method on a wrapper type silently hijacked the call. Judging with a standalone probe is unambiguous:

| Version          | `Close()` behaviour           | The subsequent `Commit()`            |
|------------------|-------------------------------|--------------------------------------|
| buggy `55af28c`  | returns at 0ms, no waiting    | SIGSEGV (`db.go:603` → `tx.go:162`)  |
| fixed `c69cb102` | blocks 159~168ms until the transaction ends | succeeds                |

## 4. boltdb@7fb06fee (parallel-tx)

Read transactions reference `db.meta` directly (shared), so a write transaction modifying `meta.txnid` races with
them and concurrent reads can see torn pages. Fix `7fb06fee` makes `Transaction.init` copy the meta, so each
transaction holds its own copy. That commit's own Makefile contains `go test -v -race -test.run=Parallel`; the
authors' reproduction method is simply running the race detector.

| Version                  | Round 1          | Round 2          | Round 3          |
|--------------------------|------------------|------------------|------------------|
| buggy `7fb06fee^` passes | 0/10             | 0/10             | 2/10             |
| fixed `7fb06fee` passes  | 9/10             | 9/10             | 10/10            |
| buggy failure makeup     | 1 panic + 9 assertions | 2 panics + 8 assertions | 2 panics + 6 assertions |

**The criterion is the relative difference between the two sides, not a single-side absolute value.** Round 3 rose to
2/10 passes on buggy and 10/10 on fixed, yet 80% vs 0% still do not overlap. A single run might land in the 20% where
buggy passes — exactly why the paper stresses "run a buggy program a lot of times".

The test itself is unstable too: several reader goroutines calling `t.FailNow()` concurrently produces a race in
`testing.(*common).FailNow()` (**unrelated to bolt**), and `local := current` copies only the slice header. So the
verdict is fixed to the failure makeup over 10 runs, never a single PASS/FAIL.

## 5. Environment Adaptation (old code must be handled)

1. **`ExampleDB_Begin_ReadOnly has malformed example suffix`** — Go 1.13+ tightened the vet check on Example naming. Use Go 1.10.8, or add `-vet=off` under 1.27.
2. **`flag provided but not defined: -test.paniconexit0`** — `quick_test.go` calls `flag.Parse()` in `init()`, earlier than Go 1.13+'s `testing.Init()`. Use Go 1.10.8, or comment that line out.
3. **`-race` reports `0xc0000139` on Windows** — the CGO native toolchain is missing; it must run on Linux.

Also, after every checkout you must `rm -rf $GOPATH/pkg`, otherwise external test packages link against the previous
version's build products.

## 6. Implications for the Other 39

1. **Tier A ≠ runnable straight away**: the feasibility tiers need an extra judgement layer, "does the test actually touch the fixed code path", starting with same-named methods on wrapper types.
2. **Race reports must be read by stack-frame ownership**: races reported inside `_test.go` are mostly the test's own defects and do not count as bug reproduction.
3. **Concurrency bugs must be measured repeatedly**: a single PASS proves nothing, and a single FAIL may come from a test defect.
4. **Multi-patch bugs must be rolled back as a whole group** (`etcd#4876` has 4 commits).

## 7. Evidence and Re-running

The boltdb screenshots in `results/shots/` come from real terminal sessions:

| File                   | Content                                                        |
|------------------------|----------------------------------------------------------------|
| `boltdb341_buggy.png`  | `55af28c` side probe: `VERDICT=BUG close_returned_early closeMs=0` |
| `boltdb341_fixed.png`  | `c69cb102` side probe: `VERDICT=OK close_waited closeMs=159`   |
| `boltdb7fb06_run4.png` | round 4 of the concurrency test: the `invalid page type: meta` panic scene |

Both #341 screenshots show the prompt, the `git checkout` switch output, the `go run` output and the `tee` destination
in full, so the comparison "switch to `55af28c` gives BUG, switch to `c69cb102` gives OK" can be checked directly.

Raw logs are in `results/logs/`: `boltdb_341_buggy/fixed.log` (verdict output),
`boltdb_341_sigsegv_evidence.log` (full crash stack),
`boltdb_7fb06_buggy_last.log` (the panic scene).

```bash
bash code/repro/scripts/08_repro_boltdb.sh          # 10-round statistics by default
REPRO_ITERS=20 bash code/repro/scripts/08_repro_boltdb.sh
```

Prerequisites: `$GOPATH/src/github.com/boltdb/bolt` (with `.git`) plus `github.com/stretchr/testify@v1.2.2`. The
script hard-codes no absolute paths; `GOPATH` / `GO110` / `OUT` / `REPRO_ITERS` can all be overridden by environment
variables.
