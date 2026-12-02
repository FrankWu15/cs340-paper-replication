# etcd#4474 — Single-Node Restart Crash in raftexample

| Item | Value |
|---|---|
| Paper entry | `etcd#4474` (blocking, `cause_group=message_passing`) |
| Fix commit | `0cb304ec61019c5ff2f6260245ef30fb6dc9711a` (2016-02-09) |
| buggy baseline | `5e47ba3fa` (`0cb304ec^`) |
| Code location | `contrib/raftexample/raft.go` → `replayWAL()` / `publishEntries()` |
| Trigger | run one node once → write → terminate → **restart with the same waldir** |
| Environment | Ubuntu 18.04 / Linux 4.15.0-213 / go1.10.8 / `GOPATH=Godeps/_workspace:$GOPATH` |
| Conclusion | **REPRODUCED** — buggy SIGSEGVs on restart; fixed elects and commits normally after restart |

## Mechanism

`raftNode.waldir` is the relative path `raftexample-<id>`, so restarting in the same directory replays the same WAL.

The buggy `replayWAL()` calls `publishEntries()` directly, and that function does this for `raftpb.EntryConfChange`:

```go
rc.node.ApplyConfChange(cc)   // rc.node is not created yet — replay only replays, it builds no node
```

A single node's first run necessarily writes a `ConfChangeAddNode` (itself joining the cluster), so **when replay
reaches that entry after a restart `rc.node == nil` and a nil dereference crashes the process**. The fix makes replay go
through the normal raft loop (the nil commit signal is only sent after `lastIndex`), removing the null-pointer path on
`rc.node`.

## Measurement

```
buggy: put1=204 get1=[v1] | put2=000 get2=[]      alive_after=no
fixed: put1=204 get1=[v1] | put2=204 get2=[v2]    alive_after=yes
```

- **buggy**: the process dies outright on the second start and `put2` fails to connect (`000`). `run2.log`:

```
panic: runtime error: invalid memory address or nil pointer dereference
[signal SIGSEGV: segmentation violation code=0x1 addr=0x20 pc=0x72b05f]

main.(*raftNode).publishEntries(0xc4200a10e0, 0xc420021560, 0x3, 0x4, 0x0)
        .../contrib/raftexample/raft.go:107
main.(*raftNode).replayWAL(...)
        .../contrib/raftexample/raft.go:157
main.(*raftNode).startRaft(...)
        .../contrib/raftexample/raft.go:173
```

- **fixed**: `1 became leader at term 3` → `put2=204` → `get2=[v2]`; writable and readable after restart.

## On the Criterion

HTTP `PUT` is **optimistic** (returning 204 as soon as the write lands in `proposeC`, without waiting for commit), so
`put2` alone cannot be the criterion. The real criterion is **whether `get2` can read the value just written** — which
requires the proposal to be committed and applied by raft. On the buggy side the process has already crashed and
`get2` is empty.

This case's reproduction form is **CRASH (the restart path is unusable)**, not HANG. The fix message mentions two
symptoms ("crashes WAL replay" and "deadlock because it had the wrong raft HardState"); this environment hits the
former.

## Files

```
etcd-4474/
├── README.md
├── run.sh                          # build both sides + run "start→write→restart→write again" each
├── results/verdict.txt
└── logs/
    ├── etcd4474_buggy_run1.log     # first start normal
    ├── etcd4474_buggy_run2.log     # restart SIGSEGV
    ├── etcd4474_fixed_run1.log
    └── etcd4474_fixed_run2.log     # restart election succeeds
```

## Significance for the Paper

- Counts in the 41-bug denominator (blocking), taking etcd from 4/13 → 5/13.
- It shares raftexample with `etcd#4033`, **so the same build and environment apply** and the two together need only one `go build`.
