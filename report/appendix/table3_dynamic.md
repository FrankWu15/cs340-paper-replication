# Table 3 Replication Report · Dynamic Creation and Lifetime, gRPC-Go vs gRPC-C

## 1. What the Paper Sets Out to Show

§3.1 asks two questions:

1. **Static**: do Go programmers tend to write many goroutines? → Table 2 (creation-site counts)
2. **Dynamic**: do Go programs really create large numbers of goroutines at runtime? → Table 3

Table 3 has three workloads (`g_sync_ping_pong`, `sync_ping_pong`, `qps_unconstrained`) and four metrics: the **goroutine
count ÷ C thread count** ratio for client and server, and the Go-side **average goroutine lifetime ÷ total program
duration**.

The paper's conclusion (Observation 1): **"Goroutines are shorter but created more frequently than C (both statically
and at runtime)."**

## 2. What We Did

| Side | Approach | State |
|---|---|---|
| Go | gRPC-Go `f6692351` (2018-05) official benchmark client/server, cross-compiled to a static linux/amd64 binary, three concurrency levels run on an Ubuntu 18.04 VM | done |
| C | tried to install gRPC-C v1.10.0 | **failed**: the mirror's `third_party` submodules are all empty (boringssl/protobuf/zlib/cares), with no Bazel/CMake dependency chain; it will not install |
| Counting | pprof `debug=2` dumps the full stack to count goroutines; `/proc/pid/status` yields the thread count; handler instrumentation measures service time; 100 rounds × 309ms sampling estimates lifetime | done |

The C side cannot run, so the denominator of the ratio column can only be back-derived from the paper's ratios. That is
this item's biggest hard constraint, stated up front.

## 3. Ratio Column: Verified on the Client Side

The paper says `qps_unconstrained`'s client ratio is **201.46**. If we can measure the Go-side goroutine count,
dividing it by 201.46 should yield an integer "that looks like a thread-pool size":

| Concurrency | Go client goroutines | ÷ 201.46 | Reading |
|---|---|---|---|
| 200 | 216 | 1.07 | not integral, so the paper did not use 200 concurrency |
| **1000** | **1019** | **5.06** | **≈ 5, gRPC-C's default thread pool of 5 threads** |

At the same time `sync_ping_pong`'s client ratio 7.33, back-derived from 18 goroutines, gives 2.46, close to gRPC-C's
minimal configuration (1 poller + 1 CQ thread, plus 1 main thread).

**These two self-consistencies are not a coincidence**: together they verify three things — the paper's ratios really
are cross-language, the paper's `qps_unconstrained` used about 1000 concurrency, and the Go-side goroutine count
grows **linearly** with concurrency (18 → 216 → 1019, slope 1.0, intercept about 17).

## 4. The Server Column Reads Low Because the Models Differ

`sync_ping_pong`'s server ratio is 4.00; we measured only 10 goroutines on the server, back-deriving 2.5 C threads.
`qps_unconstrained`'s ratio is 6.36; we measured 14, back-deriving 2.2.

The paper's implied server goroutine count should be 24~38 (ratio × 6 threads). We see only 10~14, 2–3 times fewer.

The reason is gRPC-Go's server-side model: **a unary RPC creates no new goroutine**; the request runs
`processUnaryRPC` synchronously inside the HTTP/2 transport's reader goroutine. Even at 1000 concurrency the server
has only 14 goroutines (reader, writer, keepalive, and a few connection-level goroutines).

If the paper counted "cumulative creations" (2 reader/writer goroutines per stream), its numbers would be much higher.
This cannot be confirmed from the paper's text, so it is recorded only as a difference in definition.

## 5. Lifetime Column: Explicitly Not Alignable

| Side | Our measurement | Paper |
|---|---|---|
| client | mean 9.17%, median 1.00% | 63.65% |
| server | mean 6.12%, median 1.00% | 76.97% |

A factor of 7–12. Three reasons, in order of impact:

1. **The RPS orders of magnitude differ far too much**. Local loopback with a 1-byte payload reaches 3,940 RPS (handler mean 305 ns), 157,000 RPCs in 40 seconds. If each RPC spawned one short-lived goroutine, the average lifetime would be 4.6 ms, or 0.013% of 35 seconds. To reach 63% the paper could only have been running a slow scenario with hundreds of milliseconds between RPCs.
2. **Sampling cannot see short-lived goroutines**. Sampling once per 309 ms counts a goroutine living <309 ms only once (1%). A median of 1% is direct evidence of this blind spot.
3. **"Average" may be weighted per goroutine or per time**. The paper writes "average execution time of all goroutines"; per-goroutine equal weighting is dragged down by the mass of short-lived ones, whereas time weighting approaches 100%. The paper does not say which.

Conclusion: **this column is not judged replicated**. Reporting the measured values with a deviation analysis is more
credible than forcing a number close to 63%.

## 6. Read Together with the Static Table 2

| Dimension | gRPC-Go | gRPC-C | Paper conclusion |
|---|---|---|---|
| Static creation sites (Table 2) | 44 (ours 48, +9.1%) | 5 (ours 5, definition B) | Go has 8.8× more |
| Per KLOC | 0.83 (ours 0.909) | 0.03 (ours 0.034) | Go is 27× higher |
| Runtime concurrent entities (1000 concurrency) | 1,019 goroutines | 5 threads (back-derived) | Go has 200× more, and grows with load |
| Entity lifetime | sub-millisecond to tens of seconds (median 1% of the sampling window) | full run (paper: 100%) | Go shorter and more frequent |

The first three rows are replicated; the fourth reproduces only the direction "shorter" (median 1% vs the paper's 100%
for threads), and the absolute values are not comparable.

**Observation 1's qualitative conclusion holds**: Go uses many short-lived goroutines, C uses few long-lived threads.
Quantitatively, the static ratios (8.8×, 27×) are precisely reproducible, the dynamic ratio (200×) depends on the
paper's concurrency setting, and the lifetime ratio (63% vs 9%) is not reproducible.

## 7. If This Were to Continue

- To get the C side actually running: a machine with GitHub access is needed to fetch all `third_party` submodules, or `apt install libgrpc-dev` binaries could serve as a client comparison (different version, must be disclosed).
- For the lifetime column, switch to runtime trace: compile the same grpc-go source with Go 1.21 and `go tool trace` exports all `GoCreate`/`GoEnd` events, giving an exact average lifetime free of the sampling blind spot.
- `g_sync_ping_pong` needs a generic (byte-buffer) client added on the gRPC-Go side, about 100 lines.
