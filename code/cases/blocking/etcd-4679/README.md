# etcd#4679 — Close Holds the Lock While Waiting for the Watcher to Exit (Blocked by Its Own Side)

## Metadata

| Item | Value |
|---|---|
| Paper uid | `etcd#4679` |
| Behaviour class | blocking |
| Fix commit | `d21d2e6624bc5400e52baa45804668f5f9b6a161` |
| buggy version | `d21d2e6624^` |
| Real source file | `clientv3/client.go` |
| Paper set | inside the 41 (`Reproduced?=1`), counting in Table 8's denominator |
| Environment | Ubuntu 18.04 / Linux 4.15.0-213-generic / Go 1.10.8 linux/amd64 |

## 1 Symptom

Calling `client.Close()` with the **connection already disconnected** never returns; `Watcher.Close()` waits for the
watch goroutine to exit, while that goroutine is waiting for the very lock `Close()` holds. Eventually every goroutine
in the process blocks and the runtime prints `fatal error: all goroutines are asleep - deadlock!`.

## 2 Mechanism

The buggy version wraps the whole of `Close()` in a critical section with `defer c.mu.Unlock()`, including the three
"shut down downstream components" calls below:

```go
func (c *Client) Close() error {
	c.mu.Lock()
	defer c.mu.Unlock()          // ← holds the lock to the end of the function
	if c.cancel == nil {
		return nil
	}
	c.cancel()
	c.cancel = nil
	c.Watcher.Close()            // waits for the watch goroutine to finish
	c.Lease.Close()
	return c.conn.Close()
}
```

On its exit path the watch goroutine reads client state (in the real code through `ActiveConnection` / reconnect
bookkeeping), which requires `c.mu`:

```
Close: holds c.mu    →  waits for watcher's donec
watcher:             →  waits for c.mu (before donec closes)
```

This is the textbook form of "hold the lock and wait, while the awaited party wants that same lock"; unlike #6937's
self-lock, this is a **cross-goroutine waiting cycle**, and it is reached only when the connection is abnormal
(`cancel` already consumed, watcher needing its cleanup path).

## 3 Fix

Upstream deletes the `defer` and moves `c.mu.Unlock()` before the three `Close()` calls:

```go
	c.cancel()
	c.cancel = nil
	c.mu.Unlock()

	c.Watcher.Close()
	c.Lease.Close()
	return c.conn.Close()
```

The lock only protects reads and writes of the `cancel` field, covering no blocking call.

## 4 Verdict Criteria

| Verdict | Condition |
|---|---|
| DEADLOCK | output contains `all goroutines are asleep - deadlock!`, exit code 2 |
| CLEAN | exit code 0 and `close ok` printed |

Deterministically triggered: taking the same path necessarily closes the cycle, so per the paper's convention it runs
once.

## 5 Measurement

| Side | Result | Evidence |
|---|---|---|
| buggy | **DEADLOCK** | `logs/buggy.log`: first prints `close: waiting for watcher to stop`, then `fatal error: all goroutines are asleep - deadlock!`; the main goroutine sits in `<-w.donec` inside `watcher.Close`, `exit=2` |
| fixed | **CLEAN** | `logs/fixed.log`: `close: waiting for watcher to stop` → `close ok`, `exit=0` |

## 6 How to Re-run

```bash
cd code/cases/blocking/etcd-4679
./run.sh
GO=/usr/local/go1.10.8/bin/go ./run.sh
```

## 7 Fidelity Notes

- `results/real-source.txt` exports the `Close`/`Dial` section of `d21d2e6624^:clientv3/client.go`, so the position of `defer c.mu.Unlock()` can be checked directly;
- the minimal reproduction keeps `client.mu`'s "hold for the whole block → unlock → close downstream" structure, and the watcher taking the same lock on its exit path;
- difference: `grpc.ClientConn`, `Lease` and `Watcher` are local stand-ins (with only `Close` and `donec` semantics), but **the lock-holding position and the waiting relationship match upstream**.
