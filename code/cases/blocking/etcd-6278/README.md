# etcd#6278 — Election Prefix Overlaps an Existing Key, Campaigned Wait Never Ends

| Item | Value |
|---|---|
| Paper entry | `etcd#6278` (blocking, `cause_group=message_passing`) |
| Fix commit | `9497e9678cdc64785847993c96ff2748e09ef9a1` (2016-08-28) |
| buggy baseline | `48f4a7d03` (`9497e967^`) |
| Code location | `clientv3/concurrency/election.go` → `NewElection()` / `Campaign()` |
| Trigger | Put `testa`, then `NewElection(s, "test")` and `Campaign` (= the three core lines of fix's own test) |
| Environment | Ubuntu 18.04 / Linux 4.15 / go1.10.8 / etcd 3.0.0+git single-node server |
| Conclusion | **REPRODUCED** — buggy waits out the full 5s timeout, fixed is elected immediately |

## Mechanism

`NewElection(s, pfx)` stores `keyPrefix` and uses it for two things: building its own candidate key, and doing a prefix
range query in `waitDeletes()`. When the election prefix `test` overlaps the existing key `testa`:

- the existing key `testa` falls inside the range of `test` → buggy believes "someone is still queued ahead";
- but the key it actually waits for is `test/<lease>`, which never exists → **it waits forever**, and `Campaign` hangs
  until the context deadline.

The fix changes `keyPrefix` to `pfx + "/"`, putting its own and others' keys in a slash-terminated namespace, so
`testa` is no longer counted in the range of `test/`.

## Measurement

```
[buggy] HEAD=48f4a7d03
CAMPAIGN_FAIL after 5.00s: context deadline exceeded
[fixed] HEAD=9497e9678
CAMPAIGN_OK after 0.00s
```

Both sides share the same single-node etcd server (`etcdserver 3.0.0+git`); the only difference is the client library
version — which is exactly this bug's nature (pure client-side logic). `logs/etcd6278_server.log` shows the server
healthy throughout, exiting only on TERM at the end, ruling out server-side interference.

## Why Not the Integration Test

The fix's own `TestElectionOnPrefixOfExistingKey` lives in the `integration` package. Running that package here, **both
buggy and fixed stall for 300s at `member.Launch`** (`logs/../results/logs/etcd6278_integration_*.log`), which means
the test-cluster framework is incompatible with Ubuntu 18.04 + go1.10.8 rather than that it is a bug criterion. Switching
to "real server binary + a 20-line driver" produced a result in 8 seconds.

The driver `probe/main.go` corresponds line for line to the trigger conditions of fix's own test (Put `testa` →
NewSession → NewElection(`test`) → Campaign), only without the test framework.

## Files

```
etcd-6278/
├── README.md
├── run.sh                    # start server, build both clients, run each once
├── probe/main.go             # trigger (equivalent to the core path of fix's own test)
├── results/verdict.txt
└── logs/
    ├── etcd6278_buggy.log    # CAMPAIGN_FAIL 5.00s
    ├── etcd6278_fixed.log    # CAMPAIGN_OK 0.00s
    └── etcd6278_server.log   # server healthy throughout
```

## Significance for the Paper

- Counts in the 41-bug denominator (blocking), taking etcd from 5/13 → 6/13.
- Unlike #4033/#4474, this one **cannot** be judged with the built-in deadlock detector (the process does not hang; only
  the client waits on a context). The paper classes it as blocking, yet its symptom is "the call never returns", which is
  the class the detector cannot catch — so it is one more sample of "detector failure" in Table 8's denominator.
