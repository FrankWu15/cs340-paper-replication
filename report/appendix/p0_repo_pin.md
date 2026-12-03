# P0 · Repository Pinning and Artifact Validation

## 1. Six Repositories Aligned Exactly to the Paper (cut-off 2018-05-21)

`--before` is half-open, and the paper's counts fall between "end of 5-20" and "all of 5-21", which means the sampling
instant was during 5-21. `code/harness/00_pin_exact.sh` walks back along first-parent computing
`rev-list --count`, locating per repository the commit whose count equals the paper's:

| Project     | commit         | Date       | Commits | Paper | Difference |
|-------------|----------------|------------|---------|-------|------------|
| boltdb      | `fd01fc79c553` | 2018-03-02 |     816 |   816 |         +0 |
| etcd        | `346589edd1dc` | 2018-05-21 |   14101 | 14101 |         +0 |
| grpc-go     | `f66923519395` | 2018-05-21 |    2528 |  2528 |         +0 |
| docker      | `9bd5d9912f0c` | 2018-05-22 |   35149 | 35149 |         +0 |
| cockroachdb | `cc4511e1be86` | 2018-05-22 |   29485 | 29485 |         +0 |
| kubernetes  | `1f0d9505790c` | 2018-05-22 |   65684 | 65684 |         +0 |

6/6 exactly equal, zero deviation. Full SHAs are in `code/repo.lock.tsv`.

## 2. Artifact Count Reconciliation

| Item                            | Parsed  | Paper   | Difference |
|---------------------------------|---------|---------|------------|
| blocking / non-blocking bug rows | 85 / 86 | 85 / 86 |          0 |
| Total                           | 171     | 171     |          0 |
| Bugs with a dedicated patch     | 169     | —       |          — |
| Unique uids                     | 167     | —       |         −4 |

## 3. Reproduced? Distribution (P4's ground truth)

| Group        | Marked 1 | Marked 0 | Blank | Paper |
|--------------|----------|----------|-------|-------|
| blocking     |       21 |       12 |    52 |    21 |
| non-blocking |       23 |       26 |    37 |    20 |

The blanks are as the original table stands; there is no value to fill in (see `report/appendix/p4_feasibility.md` §3).

## 4. Self-Check of the Cause Dimension

When a row is marked both shared and message, it counts as message (as in the paper; exactly 1 row: kubernetes#11298).

| Group        | shared_memory | message_passing | Total | Paper   |
|--------------|---------------|-----------------|-------|---------|
| blocking     |            36 |              49 |    85 | 36 / 49 |
| non-blocking |            69 |              17 |    86 | 69 / 17 |

## 5. Three Definitional Differences That Must Be Disclosed

1. **169 patches vs 171 bugs**: `boltdb#392` and `boltdb#240` have no commit hash in the original table (the authors put the BugID into the commit-hash column). These two happen to be the only bugs in the paper that the built-in deadlock detector can detect.
2. **171 rows = 167 unique uids**: 4 rows are multi-part fixes of the same bug (`moby#21311`×2, `etcd#4876`×4); counting bugs must deduplicate by uid.
3. **Reproduced?=1 covers 44 rows, corresponding to 41 bugs**: the paper's 41 = 21 + 20 is a bug-level count, and the whole difference comes from a single bug having multiple patch commits.

---

Reproduction commands: `bash code/harness/run.sh parse` (artifact → the 7 CSVs under `data/`), `bash code/harness/run.sh env-report`
(environment summary).
