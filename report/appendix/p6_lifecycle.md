# P6 · Replicating Figure 4 "Bug Life Time"

> Corresponding paper: ASPLOS'19 §3.2 Figure 4. The definition given in the text (page 5, right column):
> *"the time from when the buggy code was added (committed) to the software to when it is being fixed in the software (a bug-fixing patch is committed)"*
>
> That is, **lifetime = the time difference between the introducing commit and the fixing commit**. The paper gives
> only the CDF curve; the text gives no quantile numbers at all.

---

## 1 Method

| Step | Approach |
|---|---|
| Fix point | `fix_commit` in `data/bugs_master.csv` |
| Introduction point | take `fix^` (first parent), run `git blame -w` over the **old lines** the patch covers, and take the commit of the **earliest** change among those lines (a B-SZZ approximation) |
| Lifetime | the difference in committer time between `fix` and `intro`, in days |
| Insert-only patches | when the old-line count is 0, use the blame time of the line preceding the insertion as a context proxy (an upper bound), flagged `method=context` |
| Exclusions | no old lines and no usable context, introduction later than the fix, or a missing fix commit |

Script: `code/analysis/04_lifecycle.py` (re-runnable; `--fig-only` only redraws the figure).

## 2 Coverage (important)

| Application | Bugs | Included | Reason |
|---|---:|---|---|
| etcd | 37 | ✅ | full clone |
| grpc-go | 23 | ✅ | full clone |
| boltdb | 3 | ✅ | full clone (2 more rows have no `fix_commit`) |
| docker | 44 | ❌ | `filter=tree:0` on-demand clone, no file content locally |
| kubernetes | 34 | ❌ | as above |
| cockroachdb | 28 | ❌ | as above |

Blame in the three `tree:0` repositories requires fetching blobs over the network, and that is blocked by the proxy in
practice:

```
fatal: unable to access 'https://github.com/moby/moby.git/': CONNECT tunnel failed, response 502
fatal: could not fetch 8a7e12b4... from promisor remote
```

**So this figure replicates 63/171 bugs (37%) across 3/6 applications**, not the full set. The report must state this;
to complete it, docker / kubernetes / cockroachdb must be re-cloned (without `--filter`) on a machine with direct
GitHub access.

Distribution: shared memory **33** bugs, message passing **30**; `method=blame` 55, `method=context` 8.

## 3 Results vs the Paper

### 3.1 Quantiles

| Metric | Paper (recovered from the figure) | This work (63 bugs) | Difference |
|---|---:|---:|---:|
| shared memory median | ≈ 74 days | **59.9 days** | −14 days |
| message passing median | ≈ 96 days | **106.5 days** | +11 days |
| shared memory P75 | ≈ 175 days | 298.7 days | +124 days |
| message passing P75 | ≈ 192 days | 197.8 days | +6 days |

> The paper's quantiles are obtained by linear interpolation between the 100-day sample points (SM: 0→0.039, 100→0.660; MP: 100→0.523, 200→0.769).

### 3.2 Point-by-Point CDF (every 100 days)

| Days | Paper SM | Our SM | Diff | Paper MP | Our MP | Diff |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | 0.039 | 0.152 | +0.113 | 0.014 | 0.000 | −0.014 |
| 100 | 0.660 | 0.576 | −0.084 | 0.523 | 0.433 | −0.090 |
| 200 | 0.780 | 0.697 | −0.083 | 0.769 | 0.733 | −0.036 |
| 300 | 0.898 | 0.758 | −0.140 | 0.861 | 0.800 | −0.061 |
| 400 | 0.939 | 0.788 | −0.151 | 0.892 | 0.800 | −0.092 |
| 500 | 0.979 | 0.879 | −0.100 | 0.969 | 0.900 | −0.069 |
| 600 | 0.979 | 0.909 | −0.070 | 0.969 | 0.900 | −0.069 |
| 700 | 1.000 | 0.939 | −0.061 | 1.000 | 1.000 | 0.000 |

> The paper's values come from the vector paths of that figure on PDF page 5 (`get_drawings`, the red and black
> polylines, whose sample points fall exactly on 0/100/…/700); converting and taking `1 − y` gives the CDF. The
> reference screenshot is `report/figures/fig4_paper_reference.png`.

**Verdict: partially supported.**

- The qualitative conclusion holds: both classes are long-tailed, with 10~25% still unfixed at day 300, matching the paper's "most bugs have long life time".
- Quantitatively there is a systematic bias: apart from day 0, our CDF is **4~15 percentage points low** at every sample point, i.e. "fixed more slowly".
- The relative relationship between the two classes is consistent: shared memory is fixed faster within 100 days (0.58 vs 0.43), and message passing overtakes it after day 300 — matching where the paper's curves cross (200~300 days).

## 4 Explaining the Deviation

1. **Different sample composition**: etcd accounts for 37 of our 63 (59%), but only 22% of the paper's 171. etcd had one concentrated fix burst on 2014-09-03 (several on the same day), pushing the shared-memory day-0 CDF to 15%.
2. **Definitional difference**: we use committer time; if the paper used author time, rebasing/merging would shift fix times a few days later overall, consistent in direction with what we observe (our CDF low).
3. **Only 3 applications covered**: docker/kubernetes bugs typically live longer, and their absence would **raise** our CDF, so the true gap may be larger than the table shows.

## 5 Limitations

- 37% coverage; we cannot claim to have replicated the full distribution.
- B-SZZ only looks at the old lines the fix patch touches; if the fix is "add a check", the introduction point falls on surrounding code (8 `context` cases).
- The paper mentions that "the time a bug was reported is close to the fix time"; we have no data for that (the artifact has no issue timestamps), so it was not replicated.

## 6 Re-running

```bash
python code/analysis/04_lifecycle.py \
    --repos <6app directory> \
    --data data/bugs_master.csv \
    --out-dir data \
    --fig report/figures/fig4_bug_lifetime.svg
```

Outputs: `data/bug_lifetime.csv` (63 valid rows), `data/lifecycle_cdf.csv`,
`report/figures/fig4_bug_lifetime.svg`.
