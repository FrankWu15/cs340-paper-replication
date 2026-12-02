# kubernetes#36377 — The Store Returns a Shared Pointer and reconcile Mutates It Directly

| Item | Value |
|---|---|
| Type | non-blocking / shared_memory |
| Fix commit | `647b826d697abdc50aa4808fa21604c9f6fe80a4` |
| Form | minimal (replicating the GetByKey → in-place mutation path) |
| Verdict | buggy 3/3 BUG, fixed 0/3 |

## 1 Symptom

The namespace controller's reconcile touches the same `Namespace` object concurrently with other readers, a data race;
in the extreme it triggers `fatal error: concurrent map read and map write`.

## 2 Mechanism

`federation/pkg/federation-controller/namespace/namespace_controller.go`:

```go
baseNamespaceObj, exist, err := nc.namespaceInformerStore.GetByKey(namespace)
baseNamespace := baseNamespaceObj.(*api_v1.Namespace)
if baseNamespace.DeletionTimestamp != nil {
    if err := nc.delete(baseNamespace); err != nil {   // mutating the store's internal object
```

`GetByKey`'s lock protects only "fetch the pointer" — the returned pointer aims at the object inside the informer store.
Any write afterwards in reconcile (annotations, finalizer, deletionTimestamp) lands directly on the shared object,
racing with other goroutines reading it concurrently.

## 3 Fix

The patch `DeepCopy`s the object first and mutates only the copy:

```go
namespaceObj, err := conversion.NewCloner().DeepCopy(namespaceObjFromStore)
baseNamespace, ok := namespaceObj.(*api_v1.Namespace)
```

## 4 Verdict Criteria

Two goroutines each run 100,000 iterations: one repeatedly does `GetByKey` then reads the `Annotations` length, the other
repeatedly reconciles. Afterwards the number of annotations on the store's internal object is checked:

- still 1 → `VERDICT: OK`
- rewritten → `VERDICT: BUG` (exit code 3)

The original record (2026-11-21) did not use `-race` (unavailable on this Windows machine) but judged by the invariant
"is the shared object polluted". On 2026-11-25 a detector run was added on a Linux VM, see section 7.

## 5 Measurement

buggy 3/3 shows `annotations goes from 1 to 2`; fixed 3/3 keeps 1. buggy never triggered the runtime's map concurrency
fatal error, so under this machine's scheduling the invariant violation was hit before the map check.

## 6 How to Re-run

```bash
bash run.sh
```

## 7 Race Detection (2026-11-25, Ubuntu 18.04 VM)

`-race` is unavailable on this Windows machine (missing race runtime DLL), so on 2026-11-25 a supplementary run was made
on the VM `ubuntu1804-p4` (Ubuntu 18.04.6 / go1.27.3 / gcc 7.5 / 4 cores):

| Segment | Setting | Result |
|---|---|---|
| Invariant | no `-race`, 10 rounds per side | buggy 10/10 BUG (annotations 1→2), fixed 0/10 |
| Race detection | `-race`, 100 rounds per side, `GORACE=halt_on_error=1` | **buggy 100/100, first hit on round 1**; fixed 0/100 |

The race point falls on the mechanism itself, not an incidental race elsewhere:

```text
Read  at 0x... by goroutine 8:  main.main.func1()  buggy/main.go:71   len(obj.Annotations)
Write at 0x... by goroutine 9:  main.reconcile()   buggy/main.go:57   ns.Annotations[...] = "true"
```

The fixed side is 0/100, showing the detector really reports the access that DeepCopy removes. The raw report is in
`logs/vm-1125/race/sample_buggy.log`.

Re-run: `CASES=kubernetes-36377 RUNS=10 RACE_RUNS=100 bash ../run_race.sh`
Summary in `results/vm-1125.txt`.
