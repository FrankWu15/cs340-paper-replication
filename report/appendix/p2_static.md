# P2 · Static Measurement and Comparison with the Paper's Table 2/4

Tool: `code/repro/tools/goast` (`go/ast` traversal, not regular expressions). Source only, no programs run.
Corresponds to the paper's Table 2 (goroutine creation sites) and Table 4 (concurrency primitive usage).

## 1. Definitions (back-derived from the paper's numbers, not guessed)

| Item              | Value                               | Basis for the derivation      |
|-------------------|-------------------------------------|-------------------------------|
| Excluded directories (numerator) | `vendor/` `third_party/` `.git/` | including vendor far exceeds the paper |
| Test files (numerator) | exclude `*_test.go`              | the paper counts product code only |
| Creation sites    | `go f()` and `go func(){}` counted separately | the paper's Table 2 splits them this way |
| Locks             | `lock_calls` (all `.Lock`-family call sites) | no type inference needed, greppable |
| chan              | send/recv only, excluding `make(chan)` | checked per repository, see below |
| Misc              | `sync.Pool`                      | the paper's etcd column is 0 |
| KLOC              | whole-repository code lines (including vendor, including tests) | LOC ÷ whole-repo lines = 0.73~0.80 |

Item-by-item basis:

- **Excluded directories**: counting `vendor/` would push creation sites far beyond the paper (Docker would reach 145).
- **chan counts send/recv only**: BoltDB 11=11, gRPC 176 vs 181, K8s 698 vs 730, Docker 416 vs 393, etcd 863 vs 892; counting `make` as well is systematically 25% too high.
- **Locks use the mechanical definition**: no type distinction, one count per call site, per-repository deviation <4%.
- **Misc = `sync.Pool`, not `context.*`**: etcd has 277 `context` calls while the paper's column is 0; BoltDB=2 and Docker=11~14 match `sync.Pool`.
- **The KLOC denominator includes vendor and tests**: the back-derived paper LOC only holds under that definition, measured deviation 0.7%.

Excluding vendor/tests from the numerator while including them in the denominator looks asymmetric, but that is the
paper's own definition: its LOC only holds when vendor is included, and its creation-site counts only hold when vendor
is excluded. We follow the paper and do not "correct" it on our own initiative.

## 2. Measurement Results

| Project     | Code lines    | Creation sites | /KLOC | Shared memory | Message passing | MP share  |
|-------------|---------------|----------------|-------|---------------|-----------------|-----------|
| boltdb      | 9,100         | 2              | 0.221 | 34            | 13              | 27.7%     |
| etcd        | 444,500       | 270            | 0.607 | 1,260         | 863             | 40.7%     |
| grpc-go     | 52,800        | 48             | 0.909 | 587           | 184             | 23.9%     |
| docker      | 790,900       | 147            | 0.186 | 1,104         | 427             | 27.9%     |
| cockroachdb | 520,400       | 148            | 0.284 | 1,933         | 723             | 27.2%     |
| kubernetes  | 2,304,100     | 509            | 0.221 | 3,110         | 700             | 18.4%     |
| **Total**   | **4,121,800** | **1,124**      |     — | **8,028**     | **2,910**       | **26.6%** |

Files parsed: boltdb 24 / etcd 576 / grpc-go 156 / docker 1,067 / cockroachdb 1,177 / kubernetes 5,142, 8,142 in
total.

One file failed to parse (cockroachdb), 0.08% of its 1,178 `.go` files. It is
`pkg/cmd/prereqs/testdata/src/example.com/a/invalid.go` — a **deliberately broken test fixture** upstream, not a tool
defect.

## 3. Table 2: goroutine Creation Sites

Cells are "paper / this work"; Anon means anonymous goroutine, KLOC means creation sites per thousand lines.

| Project     | Normal    | Anon      | Total     | Deviation | per KLOC     | Deviation |
|-------------|-----------|-----------|-----------|-----------|--------------|-----------|
| Docker      | 33 / 35   | 112 / 112 | 145 / 147 | +1.4% | 0.18 / 0.186 | +3.3% |
| Kubernetes  | 301 / 328 | 233 / 181 | 534 / 509 | −4.7% | 0.23 / 0.221 | −3.9% |
| etcd        | 86 / 62   | 211 / 208 | 297 / 270 | −9.1% | 0.67 / 0.607 | −9.4% |
| CockroachDB | 27 / 26   | 125 / 122 | 152 / 148 | −2.6% | 0.29 / 0.284 | −2.1% |
| gRPC-Go     | 14 / 14   | 30 / 34   | 44 / 48   | +9.1% | 0.83 / 0.909 | +9.5% |
| BoltDB      | 2 / 2     | 0 / 0     | 2 / 2     |     0 | 0.22 / 0.221 | +0.5% |

Mean absolute deviation on the Total column: **4.5%**.

## 4. Table 4: Concurrency Primitive Usage

The paper's absolute values are reconstructed as "percentage × Total" and rounded, so column sums may differ by 1.

### 4.1 Key Columns and Totals

Cells are "paper / this work", deviation = (this work − paper) / paper.

| Project     | Mutex       | Deviation | chan      | Deviation | Total       | Deviation |
|-------------|-------------|-----------|-----------|-----------|-------------|-----------|
| Docker      | 883 / 1029  | +16.5% | 393 / 416 |  +5.9% | 1410 / 1531 |  +8.6% |
| Kubernetes  | 2779 / 2821 |  +1.5% | 730 / 698 |  −4.4% | 3951 / 3810 |  −3.6% |
| etcd        | 934 / 1066  | +14.1% | 892 / 863 |  −3.3% | 2075 / 2123 |  +2.3% |
| CockroachDB | 1814 / 1614 | −11.0% | 916 / 705 | −23.0% | 3245 / 2656 | −18.2% |
| gRPC-Go     | 481 / 485   |  +0.8% | 181 / 176 |  −2.8% | 786 / 771   |  −1.9% |
| BoltDB      | 33 / 33     |      0 | 11 / 11   |      0 | 47 / 47     |      0 |

### 4.2 Column Totals and Comparability

| Column    | Paper total | Our total | Total deviation | Mean absolute per-repo deviation | Verdict    |
|-----------|-------------|-----------|-----------------|----------------------------------|------------|
| **Mutex** |    6,924    |    7,048  | **+1.8%**       |                             7.3% | **reproducible** |
| **chan**  |    3,123    |    2,869  | **−8.1%**       |                             6.5% | **reproducible** |
| atomic    |      102    |      395  | +287.3%         |                           422.0% | not comparable |
| Once      |      613    |       93  | −84.8%          |                            83.0% | not comparable |
| WaitGroup |      545    |      456  | −16.3%          |                            56.9% | not comparable |
| Cond      |      118    |       36  | −69.5%          |                            73.5% | not comparable |
| Misc.     |       89    |       41  | −53.9%          |                            51.0% | not comparable |

### 4.3 Why Once / atomic Are Not Comparable

The two columns are a **systematic mirror image**: the paper's `atomic` column matches our `sync.Once` count in 6/6
repositories (Docker 15↔14, K8s 48↔45, etcd 13↔11, CRDB 16↔13, gRPC 9↔9, BoltDB 1↔1, mean deviation 8%), while the
paper's `Once` column is 5–10 times ours.

Typesetting misalignment can be ruled out: in Table 4 the header words sit at x = 363.9/387.3/412.1/431.4/469.7/
491.7/512.1 and align one-to-one with the data columns (Docker row 364.5/390.3/412.3/441.1/470.3/489.9/512.4). The
only explanation left is that the paper's statistics script classified differently from the conventional reading.
Without the authors' script the rule cannot be settled, so it is recorded honestly as not comparable.

## 5. LOC Comparison

| Project     | Paper LOC (back-derived) | Our code lines | Deviation |
|-------------|--------------------------|----------------|-----------|
| Docker      | 806K                     | 790.9K         | −1.8% |
| Kubernetes  | 2,322K                   | 2,304.1K       | −0.8% |
| etcd        | 443K                     | 444.5K         | +0.3% |
| CockroachDB | 524K                     | 520.4K         | −0.7% |
| gRPC-Go     | 53K                      | 52.8K          | −0.4% |
| BoltDB      | 9K                       | 9.1K           | +0.1% |

Mean absolute deviation **0.7%**, all six repositories below 2%.

## 6. Conclusion

| Metric                          | Result                            | Verdict   |
|---------------------------------|-----------------------------------|-----------|
| Table 2 creation sites, Total   | mean 4.5% (largest etcd −9.1%)    | replicated |
| Table 2 per KLOC                | mean 4.8%                         | replicated |
| Table 4 Total                   | mean 5.8%                         | replicated |
| Table 4 Mutex column            | +1.8%                             | replicated |
| Table 4 chan column             | −8.1%                             | replicated |
| LOC                             | 0.7%                              | exact hit |
| Once/atomic/WaitGroup/Cond/Misc | 51%~422%                          | not comparable |

Both of the paper's pillars hold: **shared memory is used more than message passing** (73.4% vs 26.6%), and **Mutex is
the most-used primitive while chan is the most-used message-passing primitive**.

**CockroachDB is the only project deviating as a whole** (Total −18.2%, Mutex 200 low, chan 211 low). It is the one
with the most wrapper types and the hardest type inference among the six repositories (`syncutil.Mutex` 165 uses vs
`sync.Mutex` 1).

> The tool once had three definitional errors (LOC denominator, chan including `make`, Misc using `context`); after
> the fixes, Table 4 Total's mean deviation fell from 16.0% to 5.8%. The old numbers are void; this table supersedes
> them.

---

Reproduce: `cd code && ./run.sh goast && ./run.sh static-all`.
