# data/ — what each file is, and the one rule that will bite you

All tables here are transcribed or computed from the official artifact
(`system-pclub/go-concurrency-bugs`), except `repo.lock.tsv` (pinned upstream commits) and the `*_paper_raw.csv`
curves (digitised from the paper's PDF).

## The application-name rule

**The application name is not spelled consistently, and this is deliberate, not an oversight.**

`bug_table_blocking.csv` and `bug_table_non_blocking.csv` are **verbatim transcriptions** of the artifact's own columns,
so they keep the artifact's capitalisation: `Docker`, `Kubernetes`, `Cockroachdb`, `grpc`. Every derived table uses
lower case (`docker`, `kubernetes`, `cockroachdb`) and the repository name for gRPC (`grpc-go`).

Consequences:

- a join keyed on the raw string silently drops rows — filtering `bug_table_blocking.csv` for `kubernetes` returns
  3 rows instead of 17;
- any script that joins these tables must normalise first. `code/analysis/05_stats_figures.py` does this in `app_key()`
  (lower-case, then map to the display name); if you write your own, copy that mapping.

`data/app_map.csv` is the authoritative mapping: `raw → canonical → display`, plus where each spelling appears.

| raw | canonical | display |
|---|---|---|
| `Docker`, `docker` | `docker` | Docker |
| `Kubernetes`, `kubernetes` | `kubernetes` | Kubernetes |
| `Cockroachdb`, `cockroachdb` | `cockroachdb` | CockroachDB |
| `grpc`, `grpc-go` | `grpc-go` | gRPC-Go |
| `etcd` | `etcd` | etcd |
| `boltdb` | `boltdb` | BoltDB |

## Files

| File | Content |
|---|---|
| `repo.lock.tsv` | the six upstream repositories and their pinned commits (source of the table in README §5.2) |
| `artifact_manifest.csv` | manifest of the official artifact's files and provenance |
| `bug_table_blocking.csv`, `bug_table_non_blocking.csv` | the artifact's two label tables, verbatim (85 / 86 data rows) |
| `bug_table_application.csv` | the artifact's per-application summary |
| `bugs_master.csv` | the 171-bug master table; 44 rows carry the artifact's `Reproduced?=1` marker, but they are **41 distinct bugs** (`etcd#4876` has four patch commits) |
| `repro_targets.csv` | the 41 replication targets, one row per patch commit — **44 rows**, because `etcd#4876` contributes 4 patch commits. `boltdb@7fb06fee` has an empty `BugID` in the artifact, so joins must fall back to `uid` for that row |
| `feasibility_44.csv` | the 44 patch commits with their feasibility tier |
| `etcd_targets.csv`, `docker_targets.csv` | per-application detail |
| `bug_lifetime.csv`, `lifecycle_cdf.csv` | bug lifetimes and the CDF behind Fig 4 |
| `evolution_primitive_usage.csv`, `fig2_paper_raw.csv`, `fig3_paper_raw.csv`, `fig23_compare.csv` | Fig 2/3: measured evolution, digitised paper curves, per-point comparison (83 rows) |
| `grpc_c_creation_sites.csv`, `table3_dynamic.csv` | gRPC-C thread creation sites; Table 3's dynamic measurements |
| `tables/*.csv` | the cross-tabulations behind Table 6/7/9/10/11 (self-checked against the paper) |
| `app_map.csv` | the mapping above |

## Regenerating

`bash code/harness/run.sh parse` rewrites `bug_table_*.csv`, `bugs_master.csv` and `artifact_manifest.csv` from the
artifact, and the audit write-back keeps `n_patch_commits` / `is_first_patch`. The `tables/*.csv` files come from
`python3 code/analysis/05_stats_figures.py`. `repo.lock.tsv` is never regenerated — it is the pin record.
