# grpc#1850 — Client Send Quota Leaks, Writing a Large Message Stalls to the Deadline (reproduced)

| Item | Content |
|---|---|
| Repository | google.golang.org/grpc |
| Type | blocking (the RPC stalls on a write) |
| buggy | `484b3ebb^1` (before 2018-02-13) |
| Fix commit | `484b3ebb` · transport: fix race causing flow control discrepancy when sending messages over server limit (#1859) |
| Patch size | `transport/http2_client.go` +2, `transport/http2_server.go` +2, `test/end2end_test.go` +44 |
| Tier | A (the patch ships `TestClientDoesntDeadlockWhileWritingErrornousLargeMessages`) |
| Conclusion | **Reproduced**: two rounds of 50 each on the buggy side, hitting 8 / 10 times (16%, 20%); fixed side PASS 50/50 |

## The Defect Itself

`Write()` in `transport/http2_client.go` requests three send quotas in a row inside one loop:

```go
streamQuota, _, err = s.sendQuotaPool.get(math.MaxInt32, s.waiters)  // stream window
if err != nil { return err }

tq, _, err := t.sendQuotaPool.get(size, s.waiters)                   // connection window
if err != nil { return err }

ltq, _, err := t.localSendQuota.get(size, s.waiters)                 // local soft quota
if err != nil {
    return err                                                       // ← buggy: swallows tq
}
```

`localSendQuota` is a **connection-wide shared** 128KB soft quota (`defaultLocalSendQuota = 128 * 1024`), returned only
by the callback `f()` after a `dataFrame` is actually written out. When it runs out, `get` blocks — and by then every
waiting `Write` has already borrowed `tq`. If the stream is RST or the context cancelled while waiting, those `Write`
calls exit via the third `return err` and **the borrowed connection-level quota is never returned**.

One leak is at most 16KB (`http2MaxFrameLen`). Once leaks accumulate beyond the connection window
(`defaultWindowSize = 65535`), every `Write` on that connection parks forever in `t.sendQuotaPool.get` and the RPC never
returns.

The fix adds one line, `t.sendQuotaPool.add(tq)` (the server side has the mirror image of the same bug).

## Why 3 Iterations Miss It and 50 Catch It

This bug is not a "certain deadlock" but a **timing-probability leak**. To leak, all three must hold at once:

1. loopyWriter's enqueue rate stays faster than its dequeue rate until the 128KB local soft quota is exhausted;
2. at that moment a `Write` is queued on `localSendQuota.get` while already holding `tq`;
3. those streams are RST or context-cancelled during the wait.

A single official round finishes 1000 RPCs in 0.22s, with all three quotas round-tripping fast on loopback, so the window
for condition 1 is narrow. The previous round ran only 3 iterations (plus 10 more and 5 under `-race`), all PASS, which
led to the wrong conclusion "loopback is too fast to trigger it".

After 50 iterations it hits reliably:

| Round | Side | Result |
|---|---|---|
| round 1, 50 runs | buggy | PASS 40 / **DEADLINE 10** |
| round 1, 50 runs | fixed | PASS 50 |
| round 2, 50 runs (archived) | buggy | PASS 42 / **DEADLINE 8** |
| round 2, 50 runs (archived) | fixed | PASS 50 |

## Corrected Verdict Criteria (the Miss of the Previous Round)

The previous round judged only by `go test`'s overall timeout:

```
output contains "test timed out" → TIMEOUT   (was triggered)
starts with ok                   → PASS
starts with FAIL                 → FAIL      (was treated as noise)
```

But the official test sets a 10s deadline on every RPC. When the RPC stalls on a write, this deadline is what expires
first, and the log looks like:

```
--- FAIL: TestClientDoesntDeadlockWhileWritingErrornousLargeMessages (10.05s)
    end2end_test.go:6035: TestService/UnaryCall(_,_) = _.
        rpc error: code = DeadlineExceeded desc = context deadline exceeded,
        want code: ResourceExhausted
```

All 10 goroutines got `DeadlineExceeded` instead of the expected `ResourceExhausted` — direct evidence of "cannot write,
RPC stalls", only it was binned as OTHER.

`p4_case.sh` now has a `P4_DEADLINE_HIT=1` switch that judges `DeadlineExceeded` as `DEADLINE` (a hit). Off by default,
so existing conclusions for other cases are unaffected.

## How to Run

```bash
# 50-iteration loop (recommended, 16%–20% hit rate)
bash run_loop.sh 50

# single 3-iteration contrast (baseline for both sides, usually all PASS, may show nothing)
bash run.sh 3
```

Override the repository path with `P4_REPO`, defaulting to `$HOME/gopath/src/google.golang.org/grpc`.

The script itself was validated on the VM with one round of 10: buggy `pass=9 deadline=1`, fixed `pass=10 deadline=0`.

Two easy traps (both handled):
- The official test's `-only_env` is a flag of the test package itself and must be passed after `-args`. The script
  hands `P4_EXTRA_ARGS="-args -only_env=tcp-clear"` to `p4_case.sh`, otherwise the test runs the broken `tcp-tls`
  environments, both sides show TIMEOUT, and it looks "reproduced" when it is really an environment problem.
- On a hit it is `FAIL + DeadlineExceeded`, not `test timed out`, so watch the `DEADLINE` count with
  `P4_DEADLINE_HIT=1` enabled.

## About TLS / Other Environments

On this machine the `tcp-tls` and `no-balancer` environments stall in `Dial` (`WithBlock` retrying forever), while
`tcp-clear-round-robin` and `handler` panic outright, so the test uniformly uses `-args -only_env=tcp-clear`. That only
narrows environment coverage and has nothing to do with triggering this bug.

## Evidence

- `logs/summary.txt` — overview and mechanism of both runs
- `logs/loop50/buggy_summary.txt` — line-by-line verdicts for the 50 runs (pass=42 deadline_hit=8)
- `logs/loop50/fixed_summary.txt` — 50 runs, all PASS
- `logs/loop50/buggy_hit_iter{4,6,8,16,25,26,28,43}.log` — 8 raw hit outputs
- `logs/iter3/` — the previous 3-iteration contrast (all PASS), kept as the "few iterations show nothing" reference
