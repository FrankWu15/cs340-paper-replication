# ext-v2 Results

## D1 Trigger Rate (plain binary, trigger rate + Wilson 95% CI)

| case | class | gp=1 | gp=2 | gp=4 | gp=8 | gp=12 |
|---|---|---|---|---|---|---|
| cockroachdb-17112 | non-blocking | 18/30 (60% [42,75]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) |
| kubernetes-30872 | blocking | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) |
| kubernetes-36377 | non-blocking | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) |
| moby-28682 | non-blocking | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) | 30/30 (100% [89,100]) |
| moby-8909 | blocking | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) | 12/12 (100% [76,100]) |

## D1b False-negative Probability of "3 Runs, All Clean → Judge Not Reproduced"

For each trigger probability p, the misjudgement probability = (1-p)^3.

| case | gp=1 | gp=2 | gp=4 | gp=8 | gp=12 |
|---|---|---|---|---|---|
| cockroachdb-17112 | 6.4% | 0.0% | 0.0% | 0.0% | 0.0% |
| kubernetes-30872 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| kubernetes-36377 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| moby-28682 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| moby-8909 | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |

## D2 Race Detection Rate (`-race` binary, occurrence rate of 'WARNING: DATA RACE' + Wilson 95% CI)

| case | gp=1 | gp=2 | gp=4 | gp=8 | gp=12 |
|---|---|---|---|---|---|
| cockroachdb-17112 | 30/30 (100%) | 30/30 (100%) | 30/30 (100%) | 30/30 (100%) | 30/30 (100%) |
| kubernetes-36377 | 24/30 (80%) | 30/30 (100%) | 30/30 (100%) | 30/30 (100%) | 30/30 (100%) |
| moby-28682 | 0/30 (0%) | 0/30 (0%) | 0/30 (0%) | 0/30 (0%) | 0/30 (0%) |

## D1c Trigger Intensity (triggered runs only; mean count of violations/disagreements)

This is the dimension where parallelism matters most: "whether it triggers" saturates at gp≥2, but "how hard it
triggers" scales by an order of magnitude with the core count.

| case | gp=1 | gp=2 | gp=4 | gp=8 | gp=12 |
|---|---|---|---|---|---|
| cockroachdb-17112 | 1.3 | 96.7 | 149.2 | 152.8 | 156.9 |
| kubernetes-30872 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| kubernetes-36377 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| moby-28682 | 101.4 | 100.7 | 100.3 | 99.8 | 100.7 |
| moby-8909 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |

## Control Group: Trigger Rate of the fixed Builds (should all be 0)

- `cockroachdb-17112`: 0/10 triggered
- `kubernetes-30872`: 0/10 triggered
- `kubernetes-36377`: 0/10 triggered
- `moby-28682`: 0/10 triggered
- `moby-8909`: 0/10 triggered
