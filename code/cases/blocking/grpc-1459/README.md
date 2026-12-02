# grpc#1459 — Client Keepalive Wake Token Is Not Restored, Later RPCs Deadlock

| Item | Content |
|---|---|
| Repository | google.golang.org/grpc |
| Type | blocking (deadlock) |
| buggy | `c29d6389^1` (before 2017-08-25) |
| Fix commit | `c29d6389` · transport: Fix deadlock in client keepalive. (#1460) |
| Patch size | `transport/http2_client.go` +4 lines |
| Probe | `probe/keepalive_awaken_probe_test.go` (`package grpc_test`, placed at the repository root) |

## Symptom

After the connection has been idle for a while, new RPCs never return; a `context` deadline cannot rescue them either
and only an external timeout can kill the process. The established connection looks fine (TCP unbroken, `ClientConn`
still READY).

## Root Cause

`awakenKeepalive` is a capacity-1 "doorbell" that semantically **must stay writable while the keepalive goroutine sleeps**:

```
newHTTP2Client:  t.awakenKeepalive <- struct{}{}      // fill it first, normally unwritable
keepalive():     <-t.awakenKeepalive                  // clear the bell when dormant (holding t.mu)
                 select { case <-t.awakenKeepalive: } // wait for a new stream to ring
NewStream():     case t.awakenKeepalive <- struct{}{}: // ring on 0→1, then send PING
```

The buggy version does not put the token back after ringing, so the doorbell becomes "empty". Once this PING round ends
and the connection goes idle again, the keepalive goroutine enters the dormant branch and **blocks forever on
`<-t.awakenKeepalive` — while still holding `t.mu`**. Every later `NewStream` must take `t.mu` first, so everything
deadlocks together.

The fix is those 4 lines: after ringing, add one token back so the doorbell is unwritable again.

## Trigger Method

1. `grpc.WithKeepaliveParams(keepalive.ClientParameters{Time: 100ms, Timeout: 100ms})`, compressing the keepalive period to milliseconds;
2. send one RPC so `activeStreams` goes from 0 to 1 and wakes keepalive;
3. then send RPCs consecutively: the 2nd still passes (keepalive is still waiting on the PING timer), and **from the 3rd on** they stall at `t.mu.Lock` in `NewStream`;
4. the probe sends 4 RPCs in total, 700ms apart, with no watchdog — `go test -timeout` simply kills the stuck process, and the stacks are the evidence.

## Verdict

| Side | Expected | Note |
|---|---|---|
| buggy | TIMEOUT | `go test` does not return within 30s; stacks contain `NewStream → sync.Mutex.Lock` and `keepalive`'s `chan receive` |
| fixed | PASS | all 4 RPCs return |

## Measurement

| Side | iter1 | iter2 | iter3 | SUMMARY |
|---|---|---|---|---|
| buggy | TIMEOUT | TIMEOUT | TIMEOUT | pass=0 timeout=3 |
| fixed | PASS | PASS | PASS | pass=3 timeout=0 |

Crash site (`logs/grpc_buggy_last.log`):

```
goroutine ... [semacquire]
sync.(*Mutex).Lock
google.golang.org/grpc/transport.(*http2Client).NewStream      transport/http2_client.go:389

goroutine 14 [chan receive]:
google.golang.org/grpc/transport.(*http2Client).keepalive      transport/http2_client.go:1308
```

Both stacks point at the same mutex, exactly the "keepalive blocks holding the lock, NewStream fights for it" case above.

## Evidence

- `logs/`: `summary.txt`, `env.txt`, 3 raw outputs per side + `*_last.log`
- Re-run: `bash run.sh`
