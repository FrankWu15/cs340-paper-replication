# grpc#1293 · Deleting an In-Flight Stream Does Not Notify the Peer, So the Caller Waits in Vain

| Item | Value |
|---|---|
| Class | **blocking** (never receives the termination signal) |
| Repository | `google.golang.org/grpc` |
| buggy commit | `7df48bee^` |
| Fix commit | `7df48bee8829276b13ef52bff4e1c47b9d55cd7d` |
| Trigger test | `TestInflightStreamClosing` (in the `transport` package, from the patch) |
| Verdict | buggy **FAIL ×3** / fixed **PASS ×3** |
| Owner | Li Zhenwei 1240012318 |

## Symptom

When a stream is deleted the waiting party is not notified, `RecvMsg` gets no `StreamError`, and it waits until the
test's own 5s timeout:

```
--- FAIL: TestInflightStreamClosing (5.00s)
	transport_test.go:418: Test timed out, expected a StreamError.
```

The fix commit adds the notification to the waiting party when deleting an in-flight stream, so it receives
`StreamError` and returns immediately.

## Verdict Criteria

This one manifests as "the error that should arrive never arrives" rather than the whole process hanging, so the
criterion is FAIL (the test's internal timeout assertion), not `go test`'s TIMEOUT.

| Side | iter1 | iter2 | iter3 |
|---|---|---|---|
| buggy | FAIL | FAIL | FAIL |
| fixed | PASS | PASS | PASS |

## Evidence

- `logs/summary.txt`, `logs/env.txt`
- `logs/grpc_{buggy,fixed}_iter{1,2,3}.log`, `*_last.log`
- `shots/grpc1293_repro.png`

## Re-run

```bash
bash run.sh          # 3 iterations × 60s timeout
```

Note the package directory is `transport`, not `test`.
