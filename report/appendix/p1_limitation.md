# P1 · Keyword Mining and Its Limitations

Paper §4 filters the six projects' commit histories with 11 concurrency keywords (race, deadlock, synchronization,
concurrency, lock, mutex, atomic, compete, context, once, goroutine leak), yielding **3,211 candidates**. The keyword
list matches the paper item by item; but the paper **does not say whether it matched the subject or the whole message,
nor whether merge commits were included**, and the number is extremely sensitive to both.

## 1. Four Conventions Measured (snapshot of 147,763 commits)

crdb = CockroachDB, k8s = Kubernetes; "subject / full text" means whether the commit subject or the whole message is
matched, "without / with merges" whether merge commits are counted.

| Convention            | boltdb | etcd | grpc | docker | crdb | k8s  | Total     | Deviation |
|-----------------------|--------|------|------|--------|------|------|-----------|-----------|
| **subject · no merges** |     15 |  414 |  167 |    543 | 1127 |  839 | **3,105** | **−3.3%** |
| subject · with merges  |     23 |  531 |  187 |    833 | 1581 | 1192 | 4,347     | +35.4%    |
| full text · no merges  |     21 |  546 |  199 |    949 | 2226 | 1214 | 5,155     | +60.5%    |
| full text · with merges |    36 |  822 |  259 |   1420 | 3117 | 2846 | 8,500     | +164.7%   |

"Subject · no merges" is adopted as the primary convention, and the justification is not "closest to the paper" but two
methodological reasons: merge commits carry no code change and cannot introduce or fix a bug themselves, and their
keyword hits usually come merely from a PR branch name containing `lock`/`race`; matching the body pulls in a mass of
irrelevant hits (`lock` matches `block`/`clock`, and `context` appears in almost every description that touches
`context.Context`), making the full-text convention 1.66 times the subject one.

## 2. But a Close Total Does Not Mean a Correct Set

Cross-validating with the 44 patch commits, **34/44** fall inside the candidates. Of the 10 missing, **5 have a subject
with no keyword and a body that does** (`moby#27782`, `etcd#4474`, `grpc#1293`, `etcd#7816`, `etcd#3060`), and all five
are marked "reproduced" by the paper — if the paper had used subject matching, those 5 could never have entered the
manual screening stage.

Recomputing under the full-text convention gives 4,544 (covering those 5, but with a total 41% too high), which shows
the paper has further undescribed filtering conditions.

> **One should not claim to have replicated the paper's funnel on the strength of "−3.3%". Disclosing this proactively is better than being called out.**

## 3. Limitations (threats to validity)

1. The paper does not publish its convention, so the choice of the primary convention is partly inference; the full numbers for all four conventions are listed and re-checkable.
2. **The manual adjudication stage was not replicated**: the number 171 comes directly from the artifact, so what is studied is "the scale of the screening stage", not the conclusion "171 bugs were confirmed after reading 3,211 candidates by hand".
3. The snapshot-date difference from the paper's ≤41 commits was eliminated by P0 (the six repositories' commit counts are exactly equal), but it still cannot be ruled out that the authors used non-mainline branches.

Reproduction: `cd code && ./run.sh mine` (`--scope subject|message`, `--merges include|exclude` switch the convention).
