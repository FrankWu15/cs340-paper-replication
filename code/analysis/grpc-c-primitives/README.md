# gRPC-C Primitive Comparison (paper §3.2, final paragraph: 746 vs 786)

The paper's sentence:

> gRPC-C only uses lock, and it is used in 746 places (5.3 primitive usages per
> KLOC). gRPC-Go uses eight different types of primitives in 786 places (14.8
> primitive usages per KLOC).

This item involves no running program, only counting source, but the paper states no counting rule. This case pins the
rule down, turns it into scripts, and aims to put each of the two numbers 746 / 786 onto a definition we can re-check.

## How to Run

```bash
# gRPC-C (C/C++ implementation): gitee mirror, with full default-branch history
git clone --filter=blob:none https://gitee.com/mirrors/grpc.git grpc-c
cd grpc-c && git checkout v1.12.0 && cd ..

python count_primitives.py --root grpc-c --json out/grpc-c_v1.12.0.json

# gRPC-Go: the same goast as the P2 stage in this repository
python make_comparison.py --c-json out/grpc-c_v1.12.0.json \
    --go-repo <grpc-go repository> --goast ./goast --out out/grpc_c_vs_go.csv
```

`count_primitives.py` needs only the standard library; `make_comparison.py` needs the goast binary, built with
`go build -o goast ../../../2026-11-11/code/tools/goast`.

## Definitions

| Item | Value | Basis |
|---|---|---|
| Scope | `src/core/` + `include/` | only the C core; the php/ruby/python bindings are "clients using gRPC", not gRPC-C itself |
| Exclusions | `third_party/`, non-C/C++ files | symmetric with excluding vendor on the Go side |
| Counting | **call sites** of `gpr_mu_lock` / `gpr_mu_unlock` / `gpr_mu_trylock` | same definition as goast's `lock_calls`: both lock and unlock count, because Table 4's Mutex column is also per call site |
| Not counted | `gpr_mu_init/destroy` (object lifetime), `gpr_cv_*` (the paper says "only uses lock") | — |

## Results

| Version | Lock usage sites | Core code lines (raw / code) | per KLOC (raw lines) |
|---|---:|---:|---:|
| v1.10.0 | 726 | 118.1K / 78.7K | 6.15 |
| **v1.11.0** | **746** | 134.5K / 88.8K | 5.55 |
| **v1.12.0** | **746** | 135.4K / 89.3K | 5.51 |
| v1.20.0 | 663 | 171.9K / — | 3.86 |
| paper | 746 | ≈140K | 5.3 |

**Both v1.11.0 and v1.12.0 give 746, identical site by site.** This is not forced: the three functions are counted
separately (329 + 411 + 6 = 746), and the count changes with version (v1.10 is 20 off, v1.20 is 83 off, because in 2019
gRPC-C replaced its synchronisation primitives with the C++ `Mutex`/`MutexLock` abstraction).

The paper's `140K` differs from our `135.4K` by 3.4%, and the density 5.51 vs 5.3 by 4.0%, showing the paper's LOC
counts **raw lines** (including comments and blanks); on code lines alone (comments and blanks removed) there are only
89.3K, which would give a density of 8.35.

## Comparison with gRPC-Go

| | Primitive kinds | Usage sites | Code lines | per KLOC |
|---|---:|---:|---:|---:|
| gRPC-C v1.12.0 | 1 (lock) | 746 | 89.3K | 8.35 |
| gRPC-Go f6692351 | 7 columns / 8 classes | 771 (paper 786, −1.9%) | 32.1K (excluding tests) | 24.0 |
| Ratio | 1 : 8 | 1 : 1.03 | | **1 : 2.87** |

"8 classes" are `sync.Mutex`, `sync.RWMutex`, `sync.Once`, `sync.WaitGroup`, `sync.Cond`, `sync.Pool`, `sync/atomic`
and `chan` — Table 4 merges the first two into one column, hence 7 columns in the table.

## Three Points That Disagree with the Paper

**1) The two densities use inconsistent denominators.** The paper's Go density 14.8 = 786 / 53.1K, where 53.1K is
**test-inclusive** code lines; the C density 5.3 = 746 / 140K, where 140K is **raw lines**. The two denominators are
not the same thing, so 14.8/5.3 = 2.79 cannot be cited directly as "a 2.8× density difference". Normalised to "code
lines excluding tests" the two sides are 24.0 and 8.35, a ratio of 2.87 — same order of magnitude, but the individual
numbers do not match the paper.

**2) "only uses lock" is imprecise.** gRPC-C uses 80 condition variables (`gpr_cv_wait` 31 + `gpr_cv_signal` 35 +
`gpr_cv_broadcast` 14). What really holds is "only one kind of lock, and no channel/atomic/Once/WaitGroup", not "locks
are the only primitive used".

**3) 746 is version-sensitive.** The same definition gives 726 on v1.10 and 663 on v1.20. The paper writes 746 without
stating a version, so a replication cannot tell whether it used the same snapshot; only because v1.11/v1.12 both yield
746 does the number stand.

## Outputs

```
data/grpc-c_v1.10.0.json  … v1.20.0.json   item-by-item counts for four versions (raw script output)
data/grpc_c_vs_go.csv                      the two-side comparison table
```
