# grpc#1667 — `ccBalancerWrapper.subConns` Is a Map Without Synchronisation

| Item | Content |
|---|---|
| Repository | google.golang.org/grpc |
| Type | non-blocking (data race, judgeable by `-race`) |
| buggy | `a62701e4^1` (before 2017-11-28) |
| Fix commit | `a62701e4` · Eliminate data race in ccBalancerWrapper (#1688) |
| Patch size | `balancer_conn_wrappers.go` +7 lines (adds `ccb.mu sync.RWMutex`) |
| Probe | `probe/balancer_subconns_map_probe_test.go` (`package grpc_test`) |

## Symptom

Under `-race` it reports a `mapassign` / `mapaccess` data race; without `-race` it manifests as an occasional
`fatal error: concurrent map writes` or `concurrent map iteration and map write`, killing the process outright.

## Root Cause

`ccBalancerWrapper.subConns` is accessed in three places, **not one of them locked** (buggy):

| Location | Operation |
|---|---|
| `watcher()`'s `case <-ccb.done:` branch | `for acbw := range ccb.subConns` — read |
| `NewSubConn()` | `ccb.subConns[acbw] = struct{}{}` — write |
| `RemoveSubConn()` | `delete(ccb.subConns, acbw)` — write |

`NewSubConn`/`RemoveSubConn` are called by the balancer on its own goroutine, while `watcher` is another goroutine inside
gRPC (taking the iteration branch when `ClientConn` closes). There is no synchronisation between the two, so write-write
and read-write are all races.

The fix adds `mu sync.RWMutex` to `ccBalancerWrapper` and wraps the three sites with `Lock`/`RLock` respectively.

## Trigger Method

A self-written balancer:

1. `HandleResolvedAddrs` creates 8 SubConns on receiving addresses, populating the map;
2. start **4 goroutines** hammering `NewSubConn` + `RemoveSubConn` on the same ClientConn concurrently — concurrent writes to one map;
3. the main goroutine waits 500ms then calls `cc.Close()`, making `watcher`'s close branch `range` over that map;
4. `go test -race` throughout.

The key is step 2 using several goroutines: a single goroutine's accesses are serial, and only concurrent writes hit
reliably.

## Verdict

| Side | Expected |
|---|---|
| buggy | RACE (`WARNING: DATA RACE`, write site at `ccb.subConns[...] = ...` in `balancer_conn_wrappers.go`) |
| fixed | PASS |

## Measurement

| Side | iter1 | iter2 | iter3 | SUMMARY |
|---|---|---|---|---|
| buggy | RACE | RACE | RACE | pass=0 race=3 |
| fixed | PASS | PASS | PASS | pass=3 race=0 |

Race stack (`logs/grpc_buggy_iter1.log`):

```
WARNING: DATA RACE
Write at 0x00c42008dc50 by goroutine 12:
  runtime.mapassign_fast64()
  google.golang.org/grpc.(*ccBalancerWrapper).NewSubConn      balancer_conn_wrappers.go:198
  google.golang.org/grpc_test.(*churnBalancer).churn()
```

## Note

The probe's first version had `churnBuilder.lb` as a plain field assigned by `Build()` in the resolver goroutine, and
`-race` reported **the probe's own** race (`Build()` writing / the test reading). Only after switching to a locked read
did the target stack appear. When writing a probe it is worth checking whether the first race report is about the code
under test.

## Evidence

- `logs/`: `summary.txt`, `env.txt`, 3 raw outputs per side + `*_last.log`
- Re-run: `bash run.sh`
