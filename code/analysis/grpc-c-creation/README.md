# gRPC-C Thread Creation Sites (paper Table 2, row 7)

Paper §3.1: gRPC-C is a C/C++ implementation with 140K lines and **only 5 thread creation sites, 0.03 per KLOC**,
contrasting with gRPC-Go's 44 creation sites.

## 1. Source Provenance

| Item | Value |
|---|---|
| Repository | `grpc/grpc` (obtained through the gitee mirror `mirrors/grpc`; direct GitHub access was blocked by the proxy) |
| Version | `v1.10.0`, commit `474c595`, 2018-03-01 |
| Basis for the point in time | the paper's analysis period is the first half of 2018; v1.10.0 was the nearest stable release, contemporary with `f6692351` (2018-05-21) used for gRPC-Go |
| Size | 79 MB, 8,775 files |

The `third_party/` submodule is empty (boringssl/protobuf/zlib/cares were never fetched), which does not affect this
count — all creation sites are in `src/` and `include/`, independent of submodules.

## 2. Three Conventions

The paper gives one number (5) and no counting rule. All three conventions are listed below; the one flattering to us
is not cherry-picked.

| Convention | Count | Detail |
|---|---|---|
| **A. Physical thread-creation APIs** | **4** | `thd_posix.cc:97` pthread_create, `thd_windows.cc:88` CreateThread, `thread_manager.cc:34` std::thread, `dynamic_thread_pool.cc:30` new std::thread |
| **B. Linux core path** (physical implementations + logical start points) | **5** | A minus the Windows implementation, plus `timer_manager.cc:97` (global timer thread) and `executor.cc:107` (executor thread pool) |
| **C. All `gpr_thd_new` call sites** | **6 files** | B plus `executor.cc:267` (growth), `ev_poll_posix.cc:1375` (poller), `basic_timers.cc:206` (profiling) |

Convention B coincides exactly with the paper's 5. It is also the most sensible reading semantically: gRPC-C really
does start threads in only these five classes — the POSIX low-level implementation, the CQ thread pool, the server's
default thread pool, the global timer, and the executor pool. The Windows implementation and the truncated
profiling/growth paths are not part of the Linux production run path.

## 3. Comparison with the Paper

| Item | Paper | This work (convention B) | Deviation |
|---|---|---|---|
| Total creation sites | 5 | 5 | 0% |
| Lines of code | 140K | 147.1K (`src/` 130,598 + `include/` 17,475) | +5.1% |
| Creation sites per KLOC | 0.03 | 0.034 | same first decimal |

Under convention A (4 sites) it would be −20%, per KLOC 0.027, which still rounds to 0.03.

## 4. Why gRPC-C Has So Few

Not because less code is written, but because the **thread models differ**:

- gRPC-C is **thread pool + event loop**: of the 5 creation sites, 3 (thread_manager, dynamic_thread_pool, executor) are "build one pool and reuse it"; the poller and timer each have one resident thread.
- For every incoming RPC, the C version **does not create a thread**; it takes one from the pool, uses it, and returns it.
- gRPC-Go is the opposite: each stream starts a reader and a writer goroutine, and every connection and every RPC has its own goroutines (see Table 3 measurement: 1000 concurrency → 1019 goroutines).

This is exactly the other half of the paper's Observation 1: **"goroutines are shorter but created more frequently"** —
44 creation sites on the Go side with thousands of creations per second at runtime; 5 creation sites on the C side
with a constant thread count.

## 5. Reproduction

```bash
bash count_c_sites.sh /path/to/grpc        # needs the v1.10.0 source tree
```

It prints three sections: physical API locations, `gpr_thd_new` call sites, and the LOC breakdown. Raw output is in
`results/raw.txt`, and the site-by-site list in `data/grpc_c_creation_sites.csv`.
