# etcd#5509 — Reversed Double-Lock Order Between acquire and reconnect (ABBA)

## Metadata

| Item | Value |
|---|---|
| Paper uid | `etcd#5509` |
| Behaviour class | blocking |
| Fix commit | `1d8813052292e6053957fae01d080fde9717f3fc` |
| buggy version | `1d88130522^` |
| Real source files | `clientv3/remote_client.go`, `clientv3/client.go` |
| Paper set | inside the 41 (`Reproduced?=1`), counting in Table 8's denominator |
| Environment | Ubuntu 18.04 / Linux 4.15.0-213-generic / Go 1.10.8 linux/amd64 |

## 1 Symptom

When `Get` and connection re-establishment happen at the same time, the client **hangs forever**: `Get` does not return,
reconnect does not complete, and the two goroutines wait for each other until the runtime prints
`fatal error: all goroutines are asleep - deadlock!` (exit code 2). Upstream's own reproduction is "`kv.Get` stalls
while `cli.Close()` is called concurrently" inside `TestKVGetErrConnClosed`.

## 2 Mechanism

Two locks, two paths, opposite orders:

```
acquire():                 reconnect() -> retryConnection():
  client.mu.RLock()          r.mu.Lock()
  r.mu.Lock()                client.mu.Lock()      // write lock
```

`client.mu` is a `sync.RWMutex` and `retryConnection()` takes the **write lock**, which cannot coexist with the read
lock `acquire()` already holds. Hence:

1. G1 holds `client.mu.RLock` in `acquire()` and wants `r.mu`;
2. G2 holds `r.mu` in `reconnect()` and wants `client.mu`'s write lock;
3. both wait for each other, closing the cycle.

`Acquire`'s read lock is supposed to be released in `release()`, but the code path stalls before taking `r.mu` and never
reaches the release.

## 3 Fix

Upstream **swaps the two locks** in `acquire()`, unifying the order with `reconnect()` as `r.mu → client.mu`:

```go
func (r *remoteClient) acquire(ctx context.Context) error {
	for {
		r.mu.Lock()
		r.client.mu.RLock()
		closed := r.client.cancel == nil
		c := r.client.conn
		match := r.conn == c
		r.mu.Unlock()
		...
	}
}
```

Once the order is unified the cycle cannot form: `acquire()` holds no lock while waiting for `r.mu`, so `reconnect()`
always completes.

## 4 Verdict Criteria

| Verdict | Condition |
|---|---|
| DEADLOCK | output contains `all goroutines are asleep - deadlock!`, exit code 2 |
| CLEAN | exit code 0 and the fixed side prints `rounds=500 acquire_ok=500` |

ABBA is inherently probabilistic, so **the buggy side fixes the interleaving with two handshake points**
(`acqHeld`/`recHeld`), guaranteeing the cycle on every run rather than relying on luck; **the fixed side drops the
handshake and runs 500 concurrent rounds**, using "all complete" to prove no cycle forms.

## 5 Measurement

| Side | Result | Evidence |
|---|---|---|
| buggy | **DEADLOCK** | `logs/buggy.log`: `fatal error: all goroutines are asleep - deadlock!`, one goroutine at `sync.Mutex.Lock` (waiting for `r.mu`) and the other on the `client.mu` write-lock path, `exit=2` |
| fixed | **CLEAN** | `logs/fixed.log`: `rounds=500 acquire_ok=500 conn_changed=0` / `no deadlock detected`, `exit=0` |

## 6 How to Re-run

```bash
cd code/cases/blocking/etcd-5509
./run.sh
GO=/usr/local/go1.10.8/bin/go ./run.sh
```

Outputs as above: `logs/buggy.log`, `logs/fixed.log`, `logs/environment.txt`, `logs/verdict.txt`.

## 7 Fidelity Notes

- `results/real-source.txt` exports the whole of `1d88130522^`'s `clientv3/remote_client.go` and the `ActiveConnection`/`retryConnection` sections of `clientv3/client.go`, so `acquire()`'s original lock order can be checked directly;
- the minimal reproduction keeps the real lock pair — `client.mu` (RWMutex, write-lock path) and `remoteClient.mu` (Mutex) — plus the real call chain `acquire`, `reconnect`, `retryConnection`, `ActiveConnection`;
- difference: the grpc connection becomes an `int` counter and `reconnectWait`'s network wait becomes handshake channels. The lock semantics are unchanged, which is exactly where the defect lies.
