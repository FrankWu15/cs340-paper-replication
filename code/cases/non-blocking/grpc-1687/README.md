# grpc#1687 · Repeated WriteStatus Sends on a Closed Channel

| Item | Value |
|---|---|
| Class | **non-blocking** (data race → panic) |
| Repository | `google.golang.org/grpc` |
| buggy commit | `c6b46087^` |
| Fix commit | `c6b46087ab923e9f453ec433f99174cdd45b9b89` |
| Trigger test | `TestHandlerTransport_HandleStreams_WriteStatusWrite` (in the `transport` package, from the patch) |
| Verdict | buggy **FAIL ×3 (panic)** / fixed **PASS ×3** |
| Owner | Li Zhenwei 1240012318 |

## Symptom

The handler transport writes a status again after the stream has already finished writing, sending to a closed channel:

```
panic: send on closed channel

goroutine 9 [running]:
google.golang.org/grpc/transport.(*serverHandlerTransport).do(...)
	transport/handler_server.go:170
```

The process is terminated by the panic (`exit status 2`) but **does not hang** — the program runs to its end before
crashing, hence non-blocking. The fix commit checks the stream state before writing status, avoiding the duplicate write.

## Verdict Criteria

| Side | iter1 | iter2 | iter3 |
|---|---|---|---|
| buggy | FAIL (panic) | FAIL | FAIL |
| fixed | PASS | PASS | PASS |

Note the package directory is `transport`, not `test`. With the wrong package directory `go test -run` still prints `ok`,
but that is a false pass from "no test matched", which `p4_case.sh` lists separately as `NOTRUN`.

## Evidence

- `logs/summary.txt`, `logs/env.txt`
- `logs/grpc_{buggy,fixed}_iter{1,2,3}.log`, `*_last.log`
- `shots/grpc1687_repro.png`

## Re-run

```bash
bash run.sh          # 3 iterations × 60s timeout
```
