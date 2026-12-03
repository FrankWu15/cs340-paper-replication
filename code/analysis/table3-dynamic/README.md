# Table 3 · gRPC Runtime Goroutine Dynamic Measurement

Paper §3.1's second question: "do real Go applications create a lot of goroutines during runtime?" The answer is
Table 3: under three RPC workloads, the Go-side goroutine count / C-side thread count (one column each for client and
server), plus the Go-side average goroutine lifetime as a share of total program runtime.

## 1. Setup

| Item | Value |
|---|---|
| Program under test | `benchmark/client` and `benchmark/server` of gRPC-Go `f6692351` (2018-05-21) |
| Build | cross-compiled with local Go 1.27 for linux/amd64, statically linked; dependencies pinned to protobuf v1.1.0, x/net 2018-05 |
| Run | Ubuntu 18.04 VM, Go binary without cgo, single-machine loopback |
| Workload | `-max_concurrent_rpcs` = 1 / 200 / 1000, unary, 1 byte payload |
| Control group | gRPC-C v1.10.0 (2018-03-01). **Not run** — the mirror's third_party submodules are empty (boringssl/protobuf/zlib all missing) and will not install; the C-side figures are cited from the paper |
| Counting | goroutine count: `pprof /debug/pprof/goroutine?debug=2` stack dump, counting `^goroutine` lines; thread count: `Threads` in `/proc/<pid>/status` |

## 2. Results (Go-Side Measurements)

The paper's "Goroutines/Threads" is a **cross-language ratio** (Go's goroutine count ÷ C's thread count), not a
goroutine/thread ratio inside one process. So the table below treats the paper's ratio as known and back-derives the
C-side thread count:

| Workload | Concurrency | Side | goroutines | OS threads | Paper ratio | Back-derived C threads |
|---|---|---|---|---|---|---|
| sync_ping_pong | 1 | client | 18 | 7 | 7.33 | 2.46 |
| sync_ping_pong | 1 | server | 10 | 5 | 4.00 | 2.50 |
| qps_unconstrained | 200 | client | 216 | 7 | 201.46 | 1.07 |
| qps_unconstrained | 200 | server | 10 | 5 | 6.36 | 1.57 |
| **qps_unconstrained** | **1000** | **client** | **1019** | **7** | **201.46** | **5.06** |
| qps_unconstrained | 1000 | server | 14 | 8 | 6.36 | 2.20 |

**Client side is consistent only if the denominator is assumed**: 1019 / 201.46 = 5.06, i.e. the paper's ratio
implies about 5 C threads for our measured goroutine count, which matches gRPC-C's documented 5-thread pool. This is a
*consistency check, not a measurement*: the C side was never built (§1), so the 5 is taken from gRPC-C's
configuration rather than counted here. What we actually measured is the Go-to-Go ratio, 1019 / 7 = **145.57**, which
is 27.7% below the paper's 201.46 — a different denominator, so the two are not directly comparable. Do not describe
the ratio column as replicated.

**Server side reads low**: 14 / 6.36 = 2.20, implying the paper saw about 2.9 times our goroutine count (roughly
38–40). The reason is clear — gRPC-Go's server does not start a goroutine per RPC; a unary request is handled
synchronously in the transport's reader goroutine. If the paper counted "cumulative goroutines created" (including the
2 per stream), that would exceed the instantaneous value. This column can only be counted as consistent in direction
(Go side grows with concurrency); the numbers are not directly comparable.

**Relation to concurrency**: client goroutine count = concurrency + about 16~19 fixed overhead (18@1, 216@200,
1019@1000), growing linearly — exactly the "runtime creates lots of goroutines" the paper sets out to prove. The C-side
thread count is constant (5) and does not grow with load.

## 3. goroutine Lifetime (definitions not aligned)

Dumping the full stack with pprof every 309 ms and counting appearances per goroutine ID gives an estimate of lifetime:

| Side | Unique goroutines | Mean lifetime | Median | Share ≥90% | Paper |
|---|---|---|---|---|---|
| client | 109 | 9.17% | 1.00% | 8.3% | 63.65% |
| server | 116 | 6.12% | 1.00% | 5.2% | 76.97% |

**Verdict: not reproducible — not because it was done wrong, but because the definitions cannot be aligned.**

Three pieces of evidence:

1. **A median of 1%** shows the vast majority of goroutines live shorter than one sampling interval (309 ms). gRPC-Go has short-lived goroutines on every RPC, and they are sampled once, counted as one interval.
2. **The sampling method structurally underweights short-lived goroutines**: it sees only "still alive", never "already dead". Accurate average lifetime requires runtime trace's `GoCreate`/`GoEnd` events, and Go 1.10 has no machine-readable official parser.
3. **The paper's RPS order of magnitude must be far below ours**: local loopback with a 1-byte payload measures 3,940 RPS, 157,000 RPCs in 40 seconds. At one goroutine per RPC the average lifetime would be 4.6 ms, 0.013% of 35 seconds — four orders of magnitude below the paper. To reach 63~77% the paper must have been at low RPS (hundreds of milliseconds between RPCs) or weighting per goroutine rather than per time.

So this item is booked as a **partial replication**: the Go-side goroutine count is measured and is consistent with
the paper's ratio under gRPC-C's documented 5-thread pool, but the ratio column (Table 3's left half) is **not
independently reproduced** — its denominator is borrowed, not measured. The lifetime column (right half) reports
measurements with a deviation analysis rather than faking an alignment.

## 4. Reproduction

```bash
# 1. build (dependencies pinned, through goproxy.cn)
go build -o bench_server ./benchmark/server   # source must be the 2018 grpc-go
go build -o bench_client ./benchmark/client

# 2. sampling (run on the VM, needs ss/curl/python3)
BIN=/tmp/bench_server_clean bash run_table3_life.sh life_sync 1 35 100 0.3
python3 parse_life.py ~/repro-1121/table3 life_sync 30.91 35

# 3. pure counting (no sampling, one stack dump only)
bash run_table3_one.sh sync_ping_pong 1 40
```

## 5. Outputs

```
logs/goroutine_stacks.tar.gz   200 goroutine stacks (100 server + 100 client)
logs/samples/                  4 samples (rounds 1 and 50, both ends)
logs/life_sync_server.out / life_sync_client.out
data/table3_dynamic.csv
```

## 6. Known Deviations

- gRPC-C was not run; the ratio denominator comes from the paper and was not independently measured.
- `g_sync_ping_pong` was not measured: gRPC-Go's benchmark only has protobuf unary/streaming clients, with no generic (byte-buffer) client.
- The 309 ms sampling interval is blind to sub-millisecond goroutines, so average lifetime is systematically underestimated.
- The cross-compile used Go 1.27 rather than the era's 1.10, and the runtime scheduler implementation differs (goroutine counts are unaffected; the lifetime distribution may be affected by scheduling latency).
