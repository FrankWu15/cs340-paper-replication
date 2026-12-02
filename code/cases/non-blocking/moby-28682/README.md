# docker#28682 — ready and ctx.Done Both Ready, select Randomly Drops close-stdin

| Item | Value |
|---|---|
| Type | non-blocking / message_passing |
| Fix commit | `4e262f63876018ca78d54a98eee3f533352b0ac9` |
| Form | minimal (replicating the two-case select in start()) |
| Verdict | buggy 3/3 BUG (85–105/200), fixed 0/3 |

## 1 Symptom

When a container is stopped right after starting, stdin is sometimes left open. It shows up as an intermittently failing
integration test that passes on a rerun — classic flakiness.

## 2 Mechanism

`start()` in `libcontainerd/container_unix.go`:

```go
go func() {
    select {
    case <-ready:
        ctr.sendCloseStdin()
    case <-ctx.Done():
    }
}()
```

When the container becomes ready quickly (ready closed) and is stopped immediately (ctx cancelled), both cases are
runnable. Go's select **picks uniformly at random** among multiple ready cases, and picking `ctx.Done()` skips
`sendCloseStdin()`.

## 3 Fix

The patch makes it two-stage: first wait for either event, then separately check whether ready is already closed (a
closed channel is always readable, with `default` as the fallback):

```go
select {
case <-ready:
case <-ctx.Done():
}
select {
case <-ready:
    ctr.sendCloseStdin()
default:
}
```

## 4 Verdict Criteria

Run 200 rounds, each `close(ready)` immediately followed by `cancel()`, counting how often `sendCloseStdin` was not
called:

- misses > 0 → `VERDICT: BUG` (exit code 3)
- misses == 0 → `VERDICT: OK`

Expected: buggy about 50% (both cases equiprobable), fixed always 0.

## 5 Measurement

buggy's three rounds miss 85, 105 and 98 / 200; fixed is 0/200 in all three. Consistent with the "uniformly random"
prediction.

## 6 How to Re-run

```bash
RUNS=5 bash run.sh
```

Single file, no external dependencies.

## 7 Race Detection (2026-11-25, Ubuntu 18.04 VM)

On this Windows machine the `-race` binary exits with `0xC0000139` immediately (missing race runtime DLL), so the detector
had never been run. On 2026-11-25 it was added on the VM `ubuntu1804-p4` (Ubuntu 18.04.6 / go1.27.3 / gcc 7.5 / 4 cores):

| Segment | Setting | Result |
|---|---|---|
| Invariant | no `-race`, 10 rounds per side | buggy 10/10 BUG (misses 88–115 / 200), fixed 0/10 |
| Race detection | `-race`, 100 rounds per side, `GORACE=halt_on_error=1` | **buggy 0/100, fixed 0/100** |

0/100 is the correct result, not a detector failure: this defect is `select` choosing uniformly at random when both cases
are ready, `stdinClose` is guarded by a mutex throughout, and there is no unsynchronised access for ThreadSanitizer to
report. This is precisely an instance of the paper's reason "not all non-blocking defects are data races".

Re-run: `CASES=moby-28682 RUNS=10 RACE_RUNS=100 bash ../run_race.sh`
Per-round logs in `logs/vm-1125/`, summary in `results/vm-1125.txt`.
