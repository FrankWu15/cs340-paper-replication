# The 11-18 Batch: Three etcd Blocking Reproductions

This batch does one thing: pick 3 of the **13 etcd targets** in `data/repro_targets.csv` and reproduce them, with
output landing in this directory under the 11-14 unified structure. No report, no statistics, and no overwriting of
the existing 11-14 results.

## 1 Why These Three

Of the 13 etcd targets, 8 are blocking and 5 are non-blocking. The selection criteria, in priority order:

1. **The mechanism closes inside one machine and one process** — no etcd cluster, no multi-node Raft, no external
   network counterpart;
2. **The fix lands on one specific piece of code** — the patch can point at "which line put the lock or channel
   wrong", which makes a faithful minimal reproduction possible;
3. **The verdict signal is deterministic** — it must be caught by Go's built-in deadlock detector as
   `all goroutines are asleep - deadlock!`, not depend on a timeout or on probability.

The three selected on that basis cover three distinct blocking shapes:

| Item | Shape | Mechanism in one line |
|---|---|---|
| `etcd#6937` | lock re-entry by the same goroutine | `bcast()` holds the write lock and then calls `size()`, which takes the read lock of the same RWMutex |
| `etcd#5509` | lock-order inversion between two goroutines (ABBA) | `acquire()` goes `client→r`, `reconnect()` goes `r→client`, and the latter takes the write lock |
| `etcd#4679` | holding a lock while waiting on the awaited party | `Close()` holds `c.mu` throughout while waiting for the watcher to exit, and the watcher needs `c.mu` to exit |

All three are inside the paper's set of 41 (`Reproduced?=1`), so they go straight into **Table 8's numerator/denominator**
and are not "supplementary reproductions outside the set".

## 2 Rejected Candidates and Why

| Item | Reason for rejection |
|---|---|
| `etcd#4474` | takes the `contrib/raftexample` restart path, requiring single-node Raft plus WAL replay — a cluster is mandatory |
| `etcd#4033` | also raftexample; the deadlock depends on "writing Ready blocks" inside a raft node, so simulating it with a fake node is self-justifying and the fidelity does not hold up |
| `etcd#6278` / `#5199` / `#5349` | all deadlocks arising from election/lock key and lease semantics; they need the real etcd KV plus session expiry, and a single-machine minimisation would distort them |
| `etcd#3060` / `#3593` / `#4876` / `#7816` / `#8183` | all non-blocking (data race/atomicity) and need `-race`. The `-race` runtime is missing a DLL on this machine (`0xc0000139`), so `go1.10.8 -race` must first be confirmed usable on the VM |

Among the latter non-blocking three, `etcd#8183` (unsynchronised `fakeRevGetter.rev` in the compactor) and
`etcd#7816` (`ctx.String()` reading a mutable value) are the most compact in structure and are the next batch's first
choices.

## 3 Method and Fidelity

Following the approach of 11-14's `etcd-6873`: **minimal compilable reproduction + evidence from real source**.

- Each case's `results/real-source.txt` is the **native file** exported from the local etcd clone
  (`output/6app/etcd`) with `git show <fix>^:<path>` — not a paraphrase;
- `buggy/main.go` keeps the real code's method names, lock positions and call order, replacing only the
  `clientv3`/`grpc`/metrics dependencies with local stand-ins;
- `fixed/main.go` changes only those lines from the patch and is otherwise line-for-line identical to buggy, so
  "the only variable is the fix itself".

This differs fundamentally from "writing a little program that deadlocks": the criterion is that README section 2 can
point at specific upstream line numbers, and section 7 can state which dependencies were replaced and why the
replacement does not affect lock semantics.

## 4 Environment

| Item | Value |
|---|---|
| Host | `li@192.168.47.128` (the same machine as 11-13) |
| System | Ubuntu 18.04, Linux 4.15.0-213-generic, x86_64 |
| Go | `/usr/local/go1.10.8` (the 2018 toolchain, whose deadlock-detection semantics match the paper) |
| How it ran | the three cases were uploaded as a bundle to `~/repro-1118`, each run via `./run.sh`, logs copied back |

Paths inside the logs are on the VM (`/home/li/repro-1118/...`); no absolute host paths appear.

## 5 Results

| Item | buggy | fixed | Verdict |
|---|---|---|---|
| `etcd#6937` | DEADLOCK (exit=2) | CLEAN (exit=0) | holds |
| `etcd#5509` | DEADLOCK (exit=2) | CLEAN (500 rounds all pass) | holds |
| `etcd#4679` | DEADLOCK (exit=2) | CLEAN (exit=0) | holds |

The summary is `results/data/repro_summary_1118.csv`, and per-item evidence is in each case's `logs/`.

## 6 Suggested Order for the Remaining 10

1. `etcd#8183`, `etcd#7816` — non-blocking, smallest structure; get the `-race` path working on the VM first;
2. `etcd#3060`, `#4876`, `#3593` — the remaining non-blocking ones, still feasible as minimal reproductions;
3. `etcd#4474`, `#4033` — need raftexample; suggest merging them into one case (same raft dependency);
4. `etcd#6278`, `#5199`, `#5349` — election/lock semantics, the most expensive; leave for last or write them into
   the limitations.

## 7 Relation to 11-14

- This directory **does not copy** `code/harness/`: `p4_case.sh`, `p4_probe.sh` and the rest exist only once, in 11-14;
  this batch's `run.sh` is each case's own entry point;
- if these 3 were merged back into 11-14, they would land in `code/cases/blocking/etcd-{6937,5509,4679}/`, with 3 rows
  appended to `results/data/repro_summary.csv` and blocking updated from 13 to 16;
- before merging, decide whether to keep "batched by date" (11-13, 11-14 and 11-18 side by side) or to keep only one
  up-to-date collection.
