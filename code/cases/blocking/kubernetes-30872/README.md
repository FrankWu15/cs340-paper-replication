# kubernetes#30872 — Calling HasSynced() While Holding the Lock, the Callback Takes the Same Lock Again

| Item | Value |
|---|---|
| Type | blocking / shared_memory |
| Fix commit | `681d153050930f67945fc308ad10566ec299edd5` |
| Form | minimal (replicating ClustersSynced's lock-held check) |
| Verdict | buggy 3/3 DEADLOCK, fixed 0/3 |

## 1 Symptom

The federation controller hangs permanently when the cluster count changes; the log stops near the sync check, and every
reconcile depending on that informer stalls afterwards.

## 2 Mechanism

`federation/pkg/federation-controller/util/federated_informer.go`:

```go
func (fs *federatedStoreImpl) ClustersSynced(clusters []*Cluster) bool {
    fs.federatedInformer.Lock()
    defer fs.federatedInformer.Unlock()
    for _, cluster := range clusters {
        if targetInformer, found := fs.federatedInformer.targetInformers[cluster.Name]; found {
            if !targetInformer.HasSynced() {   // ← the callback takes the same lock
```

`HasSynced()` triggers the informer's sync callback, and the callback goes through an update path such as
`NotifyClusterUpdate`, which wants `federatedInformer.Lock()` as well. `sync.Mutex` is not reentrant, so it self-deadlocks.

## 3 Fix

The patch narrows the lock's scope to "collect the list only": copy the informers to check into a slice while holding the
lock, then call `HasSynced()` on each after unlocking.

```go
okSoFar, informersToCheck := func() (bool, []informer) {
    fs.federatedInformer.Lock()
    defer fs.federatedInformer.Unlock()
    ...
}()
if !okSoFar { return false }
for _, in := range informersToCheck { if !in.HasSynced() { return false } }
```

## 4 Verdict Criteria

`ClustersSynced` runs in a goroutine and the main goroutine waits 3 seconds:

- returns → `VERDICT: OK`
- timeout → `VERDICT: DEADLOCK` (exit code 2)

## 5 Measurement

buggy 3/3 hangs; fixed 3/3 returns `synced=true updates=2` (each of the two informers fires one callback).

## 6 How to Re-run

```bash
bash run.sh
```

A real-source reproduction needs a Linux + k8s 1.5 build environment, which this machine lacks, hence the minimal form.
