# etcd#6937 — watchBroadcast Takes the Write Lock then the Read Lock; the Goroutine Self-Locks

## Metadata

| Item | Value |
|---|---|
| Paper uid | `etcd#6937` |
| Behaviour class | blocking |
| Fix commit | `91ff6f30b50a14158ec10cdd24836d775a336f52` |
| buggy version | `91ff6f30b5^` |
| Real source file | `proxy/grpcproxy/watch_broadcast.go` |
| Paper set | inside the 41 (`Reproduced?=1`), counting in Table 8's denominator |
| Environment | Ubuntu 18.04 / Linux 4.15.0-213-generic / Go 1.10.8 linux/amd64 |

## 1 Symptom

The grpc-proxy watch broadcast **hangs outright on the first broadcast or on watcher deletion**; the process stops
answering any request and reports no error. No external service is involved: with a single watcher, `bcast()` never
returns once entered.

## 2 Mechanism

`watchBroadcast` guards `receivers` with a `sync.RWMutex`. Both `bcast()` and `delete()` hold the **write lock** for
the whole block, yet their bodies call `size()` / `empty()`, which take the **read lock** themselves:

```go
func (wb *watchBroadcast) bcast(wr clientv3.WatchResponse) {
	wb.mu.Lock()
	defer wb.mu.Unlock()
	...
	if wb.size() > 0 {                 // wb.mu.RLock() inside size()
		eventsCoalescing.Add(float64(wb.size() - 1))
	}
}

func (wb *watchBroadcast) size() int {
	wb.mu.RLock()
	defer wb.mu.RUnlock()
	return len(wb.receivers)
}
```

`sync.RWMutex` is not reentrant: taking the read lock while the same goroutine holds the write lock blocks forever. With
no other goroutine able to make progress, the runtime decides everything is asleep, prints
`fatal error: all goroutines are asleep - deadlock!` and exits with code 2.

## 3 Fix

Upstream replaces both `size()`/`empty()` calls with direct map-length reads, taking no lock (`wb.mu` is already held):

```go
if len(wb.receivers) > 0 {
	eventsCoalescing.Add(float64(len(wb.receivers) - 1))
}
```

`fixed/main.go` changes only these two spots; everything else is identical to buggy.

## 4 Verdict Criteria

| Verdict | Condition |
|---|---|
| DEADLOCK | output contains `all goroutines are asleep - deadlock!`, exit code 2 |
| CLEAN | exit code 0 and `bcast: done` / `delete: done` printed |

Per the paper's §5.3 convention the blocking class runs once: such blocking is deterministically triggered and repeats
add no information.

## 5 Measurement

| Side | Result | Evidence |
|---|---|---|
| buggy | **DEADLOCK** | tail of `logs/buggy.log` is `fatal error: all goroutines are asleep - deadlock!` with the stack top `sync.(*RWMutex).RLock` ← `watchBroadcast.size` ← `watchBroadcast.bcast`, `exit=2` |
| fixed | **CLEAN** | `logs/fixed.log` prints `bcast: done, responses=1 coalesced=1` / `delete: done, receivers=1`, `exit=0` |

## 6 How to Re-run

```bash
cd code/cases/blocking/etcd-6937
./run.sh                 # uses go from PATH
GO=/usr/local/go1.10.8/bin/go ./run.sh   # pin the older toolchain
```

Outputs: `logs/buggy.log`, `logs/fixed.log`, `logs/environment.txt`, `logs/verdict.txt` (shaped like
`buggy=DEADLOCK fixed=CLEAN`). Script exit code 0 means the contrast holds.

## 7 Fidelity Notes

This directory is a **minimal reproduction**, not a full etcd build:

- `results/real-source.txt` is the real file exported from the local etcd clone via `git show 91ff6f30b5^:proxy/grpcproxy/watch_broadcast.go`;
- `buggy/main.go` keeps the real code's **method set, lock positions and call structure** (`bcast`/`add`/`delete`/`size`/`empty` all with the same names and order), replacing only `clientv3.WatchResponse`, metrics and grpc dependencies with local types;
- so the same defect is triggered, not something that merely "looks equivalent". The rationale matches 11-14's `etcd-6873`.
