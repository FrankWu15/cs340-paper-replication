# grpc#793 · A Second GracefulStop Deadlocks Itself

| Item | Value |
|---|---|
| Class | **blocking** (deadlock) |
| Repository | `google.golang.org/grpc` |
| buggy commit | `5a547ed7^` |
| Fix commit | `5a547ed72c09faf4050739d54caea1d51f4d276d` |
| Trigger test | `TestServerGracefulStopIdempotent` (in the `test` package, from the patch) |
| Verdict | buggy **TIMEOUT ×3** / fixed **PASS ×3** |
| Owner | Li Zhenwei 1240012318 |

## Symptom

Calling `Server.GracefulStop()` twice in a row makes the process stop making progress, and `go test` times out at 30s.
On the buggy side the stacks show `Serve` stuck in `sync.(*Mutex).Lock` at `server.go:318`:

```
goroutine 23 [semacquire]:
sync.(*Mutex).Lock(0xc4200c54f8)
google.golang.org/grpc.(*Server).Serve(...)  server.go:318
```

The second `GracefulStop` waits for `Serve` to exit while holding `s.mu`, and `Serve` must take that same `s.mu` before
it can exit — a self-lock. The fix commit tidies the stop-state check and the lock order so that an idempotent call
returns directly.

## Verdict Criteria

Blocking class: the buggy side must hang (`test timed out` → TIMEOUT), and the fixed side must pass cleanly.

| Side | iter1 | iter2 | iter3 |
|---|---|---|---|
| buggy | TIMEOUT | TIMEOUT | TIMEOUT |
| fixed | PASS | PASS | PASS |

## Evidence

- `logs/summary.txt`: per-iteration verdicts for both sides plus a SUMMARY
- `logs/env.txt`: fix commit, package name, GOROOT, `go version`, kernel
- `logs/grpc_{buggy,fixed}_iter{1,2,3}.log`, `*_last.log`: raw output
- `shots/grpc793_repro.png`: terminal screenshot

## Re-run

```bash
bash run.sh          # 3 iterations × 30s timeout
P4_REPO=/path/to/grpc-go bash run.sh 5 60
```

Depends on `code/harness/p4_case.sh`: on the buggy side it checks out `fix^1` and applies only the patch's `*_test.go`
part, leaving the non-test code buggy.
