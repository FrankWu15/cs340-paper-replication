# etcd#4033 — Proposal-Channel Deadlock in raftexample

| Item | Value |
|---|---|
| Paper entry | `etcd#4033` (blocking, `cause_group=message_passing`) |
| Fix commit | `b7cf2385e6874d07f32f183007e50f4448b7e3a2` (2015-12-19) |
| buggy baseline | `bff857dc2` (`b7cf2385^`, 2015-12-17) |
| Code location | `contrib/raftexample/raft.go` → `serveChannels()` |
| Trigger | `TestProposeOnCommit` (from the patch, 107 lines; the buggy version has no such file, so it is ported from fix) |
| Environment | Ubuntu 18.04 / Linux 4.15.0-213 / go1.10.8 / `GOPATH=Godeps/_workspace:$GOPATH` |
| Conclusion | **REPRODUCED** — buggy hangs, fixed passes |

## Mechanism

`serveChannels()` both receives client proposals and consumes `node.Ready()` in the same `select`:

```go
case prop, ok := <-rc.proposeC:
        rc.node.Propose(context.TODO(), []byte(prop))   // blocks synchronously
case rd := <-rc.node.Ready():
        ...
        rc.publishEntries(rd.Entries)                  // sends to commitC
        rc.node.Advance()
```

`node.Propose()` internally writes the proposal into raft's `propc`, and `propc` only frees up after `Ready()` has been
consumed and `Advance()` called. Under a high proposal volume `Propose()` blocks inside the same goroutine, `Ready()`
is never processed again, and it self-locks.

The fix moves "sending the proposal" into its own goroutine (`stopc` handles shutdown notification), leaving the event
loop to process raft state-machine updates only.

## Measurement

```
[buggy] HEAD=bff857dc2  test=107 lines
[buggy] exit=1  symptom=HANG(test timed out)      # 45s with no progress
[fixed] HEAD=b7cf2385e  test=107 lines
[fixed] exit=0  symptom=PASS                       # 1.414s
```

After the 45s timeout on the buggy side the runtime dumps every goroutine stack, and **all three raftexample nodes'
`serveChannels` are stuck at once**:

| goroutine | Location | Note |
|---|---|---|
| node 1 | `raft.go:207` (`publishEntries`) | blocked publishing committed entries |
| node 2 | `raft.go:207` (`publishEntries`) | same |
| node 3 | `raft.go:189` (`select`) | event loop idling, never gets an advance |

The criterion is not `-race` (this test has a variable race of its own at `raftexample_test.go:86/101`, reported on both
versions, so it cannot serve as one) but **45s with no progress for the whole process + stacks in `serveChannels`**.

## Files

```
etcd-4033/
├── README.md
├── run.sh                       # two-side reproduction (including the test ported from fix)
├── logs/etcd4033_buggy.log      # 1988 lines, with the full goroutine dump
└── logs/etcd4033_fixed.log      # 160 lines, PASS
```

## Reproduction

```bash
# VM 192.168.47.128, repository /home/li/gopath/src/github.com/coreos/etcd
bash run.sh
```

`run.sh` first does `git checkout bff857dc2`, copies the test file into the buggy tree with
`git show b7cf2385:contrib/raftexample/raftexample_test.go` and runs with a 45s timeout; then switches to `b7cf2385`
for the fixed side.

## Significance for the Paper

- Counts in the 41-bug denominator (blocking), and it is one of the six in-set etcd blocking cases this repository adds.
- This one is a **bare process with 3 nodes on one machine**, without the real server's resident IO goroutines; running
  the built-in deadlock detector (`checkdead()`) on it would very likely report `all goroutines are asleep` like
  `boltdb#392`, which could serve as a second detection point for Table 8's `real-repo` row (currently 1/6). It has
  **not** been run through the P5 detector, so it is in neither the numerator nor the denominator.
