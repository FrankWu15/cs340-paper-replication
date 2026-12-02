# Figure 2 / Figure 3: Concurrency Primitive Shares over Time

The last sentence of the paper's §3.2 concludes:

> Figures 2 and 3 present the shared-memory and message-passing primitive usages
> in the six applications from Feb 2015 to May 2018. Overall, the usages tend to
> be stable over time, which also implies that our study results will be valuable
> for future Go programmers.

That sentence has two verifiable parts: **level** (what share each application sits at) and **trend** (whether it is
stable). Table 4 gives only a snapshot's shares; the time axis has to be measured ourselves.

## 1. Method

| Item | Approach |
|---|---|
| Sampling points | 2015-02-01 … 2018-05-01, one per quarter, 14 in total — exactly the paper's 14 axis ticks |
| Which commit | the last commit before (and including) that date: `git rev-list -1 --before=<date> HEAD` |
| How to count | the same `tools/goast`, with exactly the Table 2/4 exclusion rules (drop `vendor/`, `third_party/`, `*_test.go`) |
| Shared memory | `lock_calls + atomic + Once + WaitGroup + Cond` |
| Message passing | `chan` send/recv + `sync.Pool` (Misc) |
| Share | that class / all primitives, consistent with Table 4's column definitions |

Two traps that must be handled:

**① `Godeps/_workspace` in 2015–2016 is the forerunner of vendor.** Early etcd kept its dependencies in
`Godeps/_workspace/src`, and so did k8s; goast by default only skips `vendor/`, so it counted upstream dependencies'
mutexes into the project under test. The first run gave etcd 2016-02 with 781 files and a 69.5% share; excluding
Godeps gives 292 files and 63.1% — six percentage points apart, and the trend became cleaner because of it.

**② cockroachdb 2018-05 contains a filename Windows cannot create**
(`pkg/cmd/prereqs/testdata/src/example.com/specialchars/a[]*?~ $%#.go`).
`git checkout` fails outright with `invalid path`. The fallback is `--catfile` mode: no checkout; use `ls-tree` +
`cat-file --batch` to fetch only non-test, non-vendor `.go` files into a temp directory. That mode has another benefit:
blobs that cannot be fetched are skipped explicitly rather than a few files being silently missing.

> crdb's last point (2018-05) is missing 127/1154 blobs, because the partial clone's promisor cannot fetch them from
> gitee; the script treats it as "skip the whole point if one is missing", so crdb has only 13 points.

## 2. Results

![fig2](../figures/fig2_shared_memory.svg)

![fig3](../figures/fig3_message_passing.svg)

The solid lines are our measurements; the pale dashed lines are the original curves recovered from the paper PDF
(`extract_fig23.py`, calibration residual 0.00 px, accuracy about ±0.02). Fig 2's y-axis is 0–1 as in the paper; Fig 3's
data all sit in 0.2–0.45, so it uses 0–0.6 to be legible, with the x-axis ticks unchanged.

| Application | n | Shared-memory mean | Range | Drift first→last | Paper mean | Mean per-point deviation |
|---|---:|---:|---|---:|---:|---:|
| Docker | 14 | 71.3% | 68.6–75.6% | −3.4 pp | 71.4% | **0.5 pp** |
| Kubernetes | 14 | 75.1% | 70.3–79.5% | +4.7 pp | 76.4% | **1.4 pp** |
| etcd | 14 | 62.2% | 59.3–72.2% | **−12.9 pp** | 60.7% | **1.5 pp** |
| CockroachDB | 13 | 74.8% | 71.1–78.5% | −5.7 pp | 76.0% | 3.3 pp |
| gRPC-Go | 14 | 75.7% | 72.0–81.0% | +1.3 pp | 75.2% | **1.5 pp** |
| BoltDB | 14 | 73.6% | 72.3–77.1% | −4.8 pp | paper curve occluded | — |

The message-passing side is the complement of the same numbers (Fig 3), with per-point deviations of 0.7–3.2 pp.

## 3. Three Points of Dialogue with the Paper

**① The levels agree; this layer holds.** For the five applications that can be recovered, the mean per-point
deviation is 0.5–3.3 percentage points and the correlation coefficient 0.79–0.98 (except CockroachDB, see ③). That
magnitude means the paper's Fig 2/3 y-axis readings can be compared directly against our Table 4 measurements — both
sides are the same quantity.

**② "stable over time" holds for only four applications.** Ranked by first-to-last drift:

| Application | Drift | Trajectory |
|---|---:|---|
| etcd | **−12.9 pp** | 72.2% (15-02) → 59.3% (18-05); a three-point rebound in 2016-05, otherwise essentially monotonic |
| CockroachDB | −5.7 pp | 76.8 → 71.1, with a year at high level (78.5) in 2016 |
| BoltDB | −4.8 pp | 77.1 → 72.3, concentrated in 2015, then a straight line |
| Docker | −3.4 pp | 75.6 → 72.2, slowly declining |
| Kubernetes | +4.7 pp | 74.5 → 79.3, clearly rising after 2016-11 |
| gRPC-Go | +1.3 pp | 74.6 → 75.9, genuinely "stable" |

etcd's 12.9 percentage points are not noise: they are the same phenomenon as etcd's raft-related code switching
heavily to channel synchronisation over three years (message passing rising from 27.8% to 40.7%). The paper's "tend
to be stable" is optimistic for a drift of etcd's magnitude; at the least it should read "stable except for etcd".

**③ CockroachDB is the only application whose shape does not match.** Mean per-point deviation 3.3 pp, correlation
0.02 — the only one of our six curves that disagrees with the paper's trend. This is the same phenomenon as the P2
finding "CockroachDB primitive total −18.2%, Mutex 200 low, chan 211 low": CRDB uses many wrapper types such as
`syncutil.Mutex`, which the mechanical definition counts inaccurately. It is also the only application missing a
sampling point in Fig 2; the two problems compound, so it can only be marked as mismatching.

## 4. Limitations

1. **BoltDB's paper curve cannot be recovered**: its green line survives in the PDF only from x 158→214 (the rest overlaps other lines and is occluded), and pymupdf returns only the visible segment. That segment's value is 0.727, which overlaps our interquartile range of 0.723–0.771.
2. **Docker and etcd are both pure black in the legend**, distinguishable only by the final value (0.718 vs 0.578, matching Table 4's 72.3% / 57.0%); the colour itself carries no information.
3. **Recovery accuracy ±0.02**: the figure is only 121 px wide and 1 px ≈ 0.014 of the scale, so differences within 2 pp should not be treated as conclusions.
4. **crdb is one point short**: the reason is §1's ② — not a missed measurement but blobs that cannot be fetched.

## 5. Reproduction

```bash
# 6 repositories (3 complete locally, 3 blobless clones from gitee mirrors)
python code/analysis/06_evolution.py --out data/evolution_primitive_usage.csv \
    --repo boltdb=... --repo etcd=... --repo grpc-go=...
python code/analysis/06_evolution.py --out data/evolution_primitive_usage.csv --append \
    --repo kubernetes=/tmp/evo/k8s --repo docker=/tmp/evo/moby
python code/analysis/06_evolution.py --out data/evolution_primitive_usage.csv --append --catfile \
    --repo cockroachdb=/tmp/evo/crdb          # fallback for Windows-invalid paths

# recover the paper's curves + plot
python code/analysis/extract_fig23.py --pdf ../../go-study.pdf --panel 2 --out data/fig2_paper_raw.csv
python code/analysis/extract_fig23.py --pdf ../../go-study.pdf --panel 3 --out data/fig3_paper_raw.csv
python code/analysis/07_fig23.py
```
