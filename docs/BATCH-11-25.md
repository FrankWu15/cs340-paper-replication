# The 11-25 Batch

One item in this batch: take the 3 minimal non-blocking cases added on 11-21 (`moby-28682`, `kubernetes-36377`,
`cockroachdb-17112`) to a Linux VM and re-run them, **supplying the `-race` evidence that was missing**.

Why: on this Windows host `go build -race` succeeds, but the binary aborts at startup with `0xC0000139` (missing
race-runtime DLL), so on 11-21 the verdicts had to rest on observable invariants and Table 12 could not be credited.

---

## 1. Results

| Case | Invariant (10 rounds/side) | `-race` (100 rounds/side) | First hit | fixed side `-race` |
| --- | --- | --- | ---: | ---: |
| `moby-28682` | BUG 10/10 → OK 10/10 | **0/100** | — | 0/100 |
| `kubernetes-36377` | BUG 10/10 → OK 10/10 | **100/100** | 1 | 0/100 |
| `cockroachdb-17112` | BUG 10/10 → OK 10/10 | **100/100** | 1 | 0/100 |

Magnitudes on the invariant side (buggy, 10 rounds):

- `moby-28682`: over 200 trials the close-stdin send is dropped **88–115** times (median 98); the fixed side is
  constantly 0.
- `kubernetes-36377`: the object in the store is overwritten by reconcile, annotations **1 → 2**, consistent across
  all 10 rounds.
- `cockroachdb-17112`: within a 2-second window the snapshot disagrees with the decision moment **100–169** times
  (median 128); the fixed side is constantly 0.

---

## 2. Where the Races Land

Both detected races land exactly on the bug's mechanism, not on an incidental race in a side path:

| Case | Write | Read | Location |
| --- | --- | --- | --- |
| kubernetes#36377 | `main.reconcile()` (mapassign) | `len(obj.Annotations)` in `main.main.func1()` | `buggy/main.go:57` / `:71` |
| cockroachdb#17112 | append in `(*backupState).exportFile()` | `s.files` read outside the lock in `(*backupState).checkpoint()` | `buggy/main.go:41` / `:62` |

`moby-28682` has no unsynchronised access at all: `stdinClose` is mutex-protected throughout, and the defect is that
`select` picks between two simultaneously ready cases with equal probability and takes the empty branch.
**0/100 is the correct result**, not a failure to detect.

Original reports: `code/cases/non-blocking/<case>/logs/vm-1125/race/sample_buggy.log`.

---

## 3. Relation to Earlier Records

The passage in `docs/COMPLETION-STATUS.md` saying "these 3 cases were not run under `-race` and cannot be credited
to Table 12" has been rewritten around the measured results, keeping three definitional notes:

1. the form is **minimal**, not upstream source, so these 2 detections are **listed separately** and are not folded
   into the original "upstream / standalone reproduction body" table;
2. the combined statement is: `-race` measures **5/9** (3 of the original 6 plus these 2, plus `boltdb#341`
   measured on 11-28 as a non-detection; the 5/8 figure quoted in this batch became 5/9 once that rerun landed,
   see `BATCH-11-28.md`);
3. `moby-28682`'s 0/100 is attributed to the paper's point that "not all non-blocking defects are data races", and is
   not treated as a missed detection.

The paper gives only class-level counts (traditional 7/13, anonymous 3/4, library 0/2, channel 0/1), so **item-by-item
alignment is impossible**: the most we can say is "these two would have been expected to be detected had they been
run", not that the paper under-counted by 2.

---

## 4. Method and Environment

| Item | Value |
| --- | --- |
| Machine | VMware `ubuntu1804-p4`, `li@192.168.47.128` (NAT) |
| System | Ubuntu 18.04.6 LTS, kernel 4.15.0-213, 4 cores, 7.8 GB |
| Toolchain | `go1.27.3 linux/amd64`, gcc 7.5.0 (`-race` goes through cgo) |
| Part A | without `-race`, 10 rounds/side, watching the program's own invariants (exit code 3 = BUG) |
| Part B | `go build -race`, 100 rounds/side, `GORACE=halt_on_error=1`, stop on the first hit |
| Verdict | detection means `WARNING: DATA RACE` or `fatal error: concurrent map` appears in the log, regardless of exit code |
| Duration | 9 minutes 31 seconds for the whole run |

`halt_on_error=1` is a deviation: it only affects "how many races are reported in one round", not "whether that round
reports at all", so it does not affect a 100-round detection rate. To count races per round, drop the variable and
re-run.

---

## 5. Layout and Re-running

```
code/cases/non-blocking/
├── run_race.sh                      this batch's script (part A + part B, all three cases)
├── moby-28682/
│   ├── logs/vm-1125/invariant/      10 rounds × 2 sides
│   ├── logs/vm-1125/race/           100 rounds × 2 sides + hits_*.txt + sample_buggy.log
│   └── results/vm-1125.txt          summary
├── kubernetes-36377/                (same as above)
└── cockroachdb-17112/               (same as above)
```

Inside the VM:

```bash
cd code/cases/non-blocking
bash run_race.sh                                     # all three, 10 + 100
CASES=cockroachdb-17112 RUNS=3 RACE_RUNS=20 bash run_race.sh   # single case, quick run
```

---

## 6. Limitations

1. **Only 4 cores**, so the interleaving space is smaller than on the paper's machines, which in theory understates
   the detection rate. Yet both cases hit 100% on the first round, which shows the race window is wide enough not to
   depend on extreme scheduling — and conversely confirms that the 4 defects in the paper described as "needing about
   100 runs" really do have narrow windows.
2. **minimal form**: it can prove "this defect shape falls inside TSan's detection range", not "the upstream program,
   when run, would also be detected". To establish the latter you would have to reproduce it on the real repository —
   `moby-28682` needs a running containerd, `kubernetes-36377` needs client-go's store wired up, and
   `cockroachdb-17112` needs cgo + RocksDB — conditions we do not have yet.
