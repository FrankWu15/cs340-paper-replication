# gRPC-C vs gRPC-Go Concurrency Primitives (final paragraph of paper §3.2)

The paper wants a side-evidence for "Go uses primitives more, and more diversely": a comparison against gRPC-C, the
sibling C/C++ implementation. The original gives only two numbers — the C side with **746** usage sites and
**5.3**/KLOC, the Go side with **786**, **14.8**/KLOC and **8 kinds** of primitive. It gives no counting rule. This
section's job is to pin each of those two numbers to a re-checkable definition.

## 1. Definitions

| Item | gRPC-C | gRPC-Go |
|---|---|---|
| Scope | `src/core/` + `include/` (the C core, excluding the php/ruby bindings) | every `.go` in the repository |
| Exclusions | `third_party/` | `vendor/`, `*_test.go` (numerator) |
| Objects counted | `gpr_mu_lock` / `gpr_mu_unlock` / `gpr_mu_trylock` call sites | `lock_calls` + atomic + Once + WaitGroup + Cond + chan send/recv + Pool |
| Tool | `count_primitives.py` (regex plus line-level declaration exclusion) | `tools/goast` (go/ast, the same one as Table 2/4) |

Both sides count "lock" and "unlock" as one call site each; that is the definition of Table 4's Mutex column
(back-derived and verified during P2 against Docker 883 and BoltDB 33), not something newly invented.

## 2. Result: 746 Is an Exact Hit

| gRPC-C version | Lock usage sites | Core raw lines | Core code lines | per KLOC (raw lines) |
|---|---:|---:|---:|---:|
| v1.10.0 | 726 | 118.1K | 78.7K | 6.15 |
| **v1.11.0** | **746** | 134.5K | 88.8K | 5.55 |
| **v1.12.0** | **746** | 135.4K | 89.3K | 5.51 |
| v1.20.0 | 663 | 171.9K | 116.8K | 3.86 |
| paper | 746 | ≈140K | — | 5.3 |

746 is `329 + 411 + 6` (lock / unlock / trylock), and each of the three can be re-checked by grep.
v1.11 and v1.12 are identical site by site, showing this number was stable in the first half of 2018; v1.10 is 20
lower and v1.20 drops to 663 because in 2019 gRPC-C migrated its synchronisation primitives to the C++
`Mutex`/`MutexLock` abstraction, replacing the `gpr_mu_*` calls.

The paper's 140K differs from our 135.4K by 3.4%, and 5.3 from 5.51 by 4.0% — both inside "the same number". Conversely
this also fixes the paper's LOC as **raw lines** (including comments and blanks): on code lines alone there are only
89.3K, which would give a density of 8.35, 57% away from 5.3.

## 3. Side by Side with gRPC-Go

| | Primitive kinds | Usage sites | Code lines | per KLOC |
|---|---:|---:|---:|---:|
| gRPC-C v1.12.0 | 1 | 746 | 89.3K | 8.35 |
| gRPC-Go `f6692351` | 7 columns (8 classes) | 771 | 32.1K (excluding tests) | 24.0 |
| paper gRPC-C | 1 | 746 | 140K | 5.3 |
| paper gRPC-Go | 8 | 786 | 53.1K | 14.8 |

The Go side's 771 differs from the paper's 786 by 1.9%, the same deviation as gRPC-Go's row in Table 4
(786 / 771, −1.9%); it comes from the boundary of anonymous-function and wrapper-type recognition, not a new problem.

"8 classes" = `sync.Mutex`, `sync.RWMutex`, `sync.Once`, `sync.WaitGroup`, `sync.Cond`, `sync.Pool`, `sync/atomic`,
`chan`. Table 4 merges Mutex and RWMutex into one column, hence 7 columns in the table and 8 kinds in the text.

## 4. Three Points That Do Not Match the Paper

**① The two densities use different denominators.** Go's 14.8 = 786 / 53.1K, where 53.1K is **test-inclusive** code
lines; C's 5.3 = 746 / 140K, where 140K is **raw lines**. Mixing them yields a cross-definition conclusion such as
"densities differ by a factor of 2.79". Normalised to "code lines excluding tests": Go 24.0, C 8.35, ratio **2.88**;
normalised to "raw lines excluding tests": Go 17.5, C 5.51, ratio **3.17**. Both are 3%~14% above the paper's 2.79 —
same order of magnitude but not exact, because the paper does not publish its LOC tool.

**② "only uses lock" is imprecise.** gRPC-C has 80 condition variables (`gpr_cv_wait` 31, `gpr_cv_signal` 35,
`gpr_cv_broadcast` 14), plus 162 `gpr_mu_init/destroy` sites. What holds is "only one kind of lock, and no channel /
atomic / Once / WaitGroup".

**③ The paper gives no version.** The same definition yields 726 on v1.10 and 663 on v1.20; only v1.11/v1.12 from the
first half of 2018 yield 746. Replicating from an arbitrarily chosen tag would not reproduce this number.

## 5. Conclusion

Of the three layers of meaning in the paper's sentence, two hold:

- **Kinds**: 1 vs 8 — holds, and independent of version (the C side has only the `gpr_mu` family).
- **Absolute counts**: 746 vs 786 — exactly replicated on the C side (v1.11/v1.12), −1.9% on the Go side.
- **Density**: 5.3 vs 14.8 — a single number only holds with the paper's mixed denominators; under unified definitions the ratio lands between 2.9 and 3.2, consistent in direction and order of magnitude, but the specific factor 2.8 cannot be cited.

Outputs: `data/grpc-c_v*.json` (item-by-item counts for the four versions), `data/grpc-c_versions.csv`,
`data/grpc_c_vs_go.csv` (including the paper's rows). Reproduction commands are in `code/analysis/grpc-c-primitives/README.md`.
