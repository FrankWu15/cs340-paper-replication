# P4 Pre-work · Target Bug List and Feasibility Tiers

Data source: `results/data/feasibility_44.csv` (18 columns per row). Patch features are parsed from the artifact's
`.txt` files (which contain the full unified diff) rather than `git show`, so a treeless clone never triggers a
network fetch.

## 1. Definition: 44 Rows ≠ 41 Bugs

| Definition                                       | blocking | non-blocking | Total  |
|--------------------------------------------------|----------|--------------|--------|
| Row level (patch commits, the artifact's `1`)    |       21 |           23 | **44** |
| Bug level (unique BugID)                         |       21 |           20 | **41** |
| Paper body text                                  |       21 |           20 | **41** |

Bug level equals the paper's 41 exactly, showing the artifact does not contradict the paper: the whole difference
comes from one bug having several patch commits.

Audit conclusion (`bugs_master.csv` matched row by row against the original table): 171 rows = 85 + 86, 171 unique
(uid, sha) keys, **0 inconsistent transferred values**; 2 rows cannot be found in the original table, and they are
exactly the patchless `boltdb#392` and `boltdb#240` (empty commit hash).

`Reproduced?` three-value distribution: `1` on 44 rows (41 bugs) / `0` on 38 rows (37 bugs) / **blank on 89 rows**.
The blanks are as the original table stands and there is no value to fill in — forcing `0` would fabricate 89 fake
"attempted and failed" records. From this we infer the authors actually attempted 78 bugs (41 success + 37 failure)
and left the other 89 out of the experiments. **This is an inference, not in the paper.**

## 2. Tier Overview

Counted by **patch commit** (44 rows):

| Tier | Meaning                                          | Rows   |
|------|--------------------------------------------------|--------|
| A    | the patch adds a test, directly runnable with `go test -run` | **14** |
| B    | product code only, a trigger program must be written | **28** |
| C    | blocked (no patch / commit absent from the repository) | **2**  |

The fix commit is present in the local snapshot **42/44**; inside P1's candidate set **34/44**; fix date later than
the pin date **0/44**.

| Project     | Rows | A   | B   | C   |
|-------------|------|-----|-----|-----|
| etcd        |   16 |   4 |  12 |   0 |
| grpc-go     |   10 |   5 |   5 |   0 |
| docker      |    8 |   3 |   5 |   0 |
| boltdb      |    4 |   2 |   0 |   2 |
| kubernetes  |    4 |   0 |   4 |   0 |
| cockroachdb |    2 |   0 |   2 |   0 |

## 3. Multi-patch Bugs Must Be Rolled Back as a Whole Group

Only `etcd#4876` has 4 patch commits (`91dc6b29a6`, `2c83362e63`, `e129223dbe`, `4bdfc0a46d`). When a patch is split
into pieces, rolling back any one piece alone is usually not enough to reproduce; **the whole group must be rolled
back together**. The reproduction status is identical across all rows of that bug, which shows the artifact judged by
bug, not row by row by commit.

## 4. Cross-validation Against P1's Candidate Set (P1's Real Defect)

Of the 44 rows, 34 fix commits fall inside P1's 3,105 candidates; 10 are missing:

| Reason                                            | Rows  | Nature        |
|---------------------------------------------------|-------|---------------|
| the artifact has no fix commit                    | 2     | necessarily missing |
| it is a merge commit (P1 excludes merges)         | 3     | necessarily missing |
| **the commit subject has no keyword; only the body does** | **5** | **P1's real defect** |

All five are marked "reproduced" by the paper, and all five hit keywords in the body:

- `moby#27782` · `a69a59ff` · *Decouple removing the fileWatcher from reading* — hits race / deadlock / lock
- `etcd#4474` · `0cb304ec` · *contrib/raftexample: fix restart path* — hits deadlock / lock
- `grpc#1293` · `7df48bee` · *transport: fix error handling on Stream deletion* — hits lock / context
- `etcd#7816` · `3ce31acd` · *v3client: wrap watch ctxs with blank ctx* — hits race
- `etcd#3060` · `7f95780b` · *etcdserver: init raft internal var early* — hits race

If the paper had used subject matching, these could never have entered the manual screening stage. Recomputing under
the full-text convention gives 4,544 (covering these 5, but with a total 41% too high), which shows the paper has
further undescribed filtering conditions.

> **Conclusion: one cannot claim to have replicated the paper's funnel on the strength of "−3.3%".** See `report/appendix/p1_limitation.md` for details.

## 5. Tier A Does Not Mean "Runs Straight Away"

`boltdb#341` is Tier A, but the test the patch adds is completely ineffective (`TestDB.Close()` hijacks the call to
`bolt.DB.Close()`). Three hurdles remain before it actually runs: rolling back to the pre-fix version (a treeless
clone would fetch the tree over the network), building with Go 1.10 (2015–2018 code very likely fails under modern
Go), and repeating a concurrency bug N times for statistics.

**The remaining 13 Tier A items must each be checked to confirm the test really calls the fixed function.**

Suggested execution order (dependencies from light to heavy): ① `boltdb@7fb06fee` → ② `boltdb#341` → ③ `etcd#5199`
(runnable on a single package with `go test ./clientv3/...`). Kubernetes and CockroachDB are all Tier B with the
largest build footprints, so they go after the template is validated.

---

Reproduce: `cd code && ./run.sh feasibility` (generate the feasibility table), `./run.sh audit` (generate the audit
conclusion; needs only `repro/data/`).
