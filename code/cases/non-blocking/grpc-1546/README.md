# grpc#1546 · Concurrent WriteStatus Sends on a Closed Channel

| Item | Value |
|---|---|
| Class | **non-blocking** (data race → panic) |
| Repository | `google.golang.org/grpc` |
| Paper ID | grpc#1111 (ASPLOS'19 dataset BugID); upstream is PR #1546 |
| buggy commit | `cf79c849790fd644fab2ef0996e07c177f7b689c` (the fix commit's first parent) |
| Fix commit | `22c3f92f5faea8db492fb0f5ae4daf0d2752b19e` — *transport: fix racey send to writes channel in WriteStatus (#1546)* |
| Trigger test | `TestHandlerTransport_HandleStreams_MultiWriteStatus` (in the `transport` package, from the patch) |
| Verdict | buggy **FAIL(panic) ×3** / fixed **PASS ×3** |
| Owner | Xu Ruxuan 1240011357 |

## Symptom

Several goroutines on the same stream finish concurrently and `WriteStatus` sends a function to the already closed
`writes` channel:

```
panic: send on closed channel

goroutine 148 [running]:
google.golang.org/grpc/transport.(*serverHandlerTransport).do(...)
	transport/handler_server.go:170
```

The process is terminated by the panic (`exit status 2`) but **does not hang**, hence non-blocking.

## Verdict Criteria

| Side | iter1 | iter2 | iter3 |
|---|---|---|---|
| buggy | FAIL (panic) | FAIL (panic) | FAIL (panic) |
| fixed | PASS | PASS | PASS |

Inside the lock `WriteStatus` checks only `streamDone` and then releases it, with the send and `close(ht.writes)` both
outside the lock; the old version set `streamDone = true` after `close` under a separate lock acquisition, so the check
and the set were not in the same critical section, and other goroutines could still pass the check in between. The fix
moves the set into the critical section where the check happens.

With `-count=1` both sides pass all 20 runs (see `logs/neg_count1.txt`), so each round repeats the test with `-count=200`
within the same process. `200` is the repetition budget chosen for this case and does not mean every round hits: all three
rounds archived here hit, with the crash occurring at repetitions 14, 33 and 4; a separate retest hit in two of three
rounds (repetitions 8 and 101) and one round ran all 200 without triggering. Such fluctuation is inherent to a race
window, so the verdict is counted per round, not per execution. `p4_case.sh` fixes `-count=1`, so this case is driven
separately.

## Evidence

- `logs/summary.txt` (per-round verdict, exit code and `=== RUN` count), `logs/env.txt`
- `logs/grpc_{buggy,fixed}_iter{1,2,3}.log`, `*_last.log`
- `logs/neg_count1.txt` (`-count=1`, both sides pass all 20 runs)
- `patches/1546.patch` (full fix), `patches/1546-test.patch` (test files only)
- `env.txt` records the sha256 of both sides' `handler_server.go`, test file and `go.mod`/`go.sum`

## Re-run

```bash
bash run.sh                # 3 rounds × -count=200 each
bash run.sh 200 3 120      # count iters timeout
```

The first run downloads both source trees by commit into `$HOME/grpc1546/{buggy,fixed}`, applies the test patch, verifies
the hashes of the product file, test file and dependency files, and only then runs; if the directory contents do not
match the commit it errors out, and a re-download needs `GRPC1546_REBUILD=1`. Source directories can be set with
`GRPC1546_BUGGY` / `GRPC1546_FIXED`, the log directory with `GRPC1546_LOGDIR`.

Exit codes: `0` contrast holds, `2` buggy not reproduced, `3` fixed did not fully pass, `4` source/build/environment
problem.

## Semliii's personal deployment and validation

From the repository root, install the exact personal Go 1.6.4/1.22.9 toolchains
without changing the existing VM setup or the other members' toolchains:

```bash
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh grpc1546
```

Reruns write to `.xu-work/`; existing evidence remains preserved. See the
[personal replication guide](../../../../docs/SEMLIII-README.md) for prerequisites, environment pins,
expected results, timing, sources and the complete file-level change inventory.
