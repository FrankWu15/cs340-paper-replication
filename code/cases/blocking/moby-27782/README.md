# docker#27782 — Forcing the Last Message Through After Close

| Item | Value |
|---|---|
| Type | blocking / message_passing |
| Fix commit | `a69a59ffc7e3d028a72d1195c2c1535f447eaa84` |
| Form | minimal (replicating followLogs' close timing) |
| Verdict | buggy 3/3 DEADLOCK, fixed 0/3 |

## 1 Symptom

After the `docker logs --follow` client disconnects, the daemon goroutine following the log does not exit, the fsnotify
watcher stays attached, and repeated attaches accumulate.

## 2 Mechanism

`followLogs` in `daemon/logger/jsonfilelog/read.go` does this when sending a message:

```go
select {
case logWatcher.Msg <- msg:
case <-logWatcher.WatchClose():
    logWatcher.Msg <- msg   // deliver the last message even after close
    return errDone
}
```

`Msg` is an unbuffered channel. Once the consumer has disconnected it receives no more, so this line blocks forever; and
because the same goroutine is stuck there, the `fileWatcher.Remove(name)` after it never runs either.

## 3 Fix

The patch introduces `context`: `WatchClose()` becomes `ctx.Done()`, an independent goroutine performs
`fileWatcher.Remove(name)` on cancellation, and the send side becomes `case <-ctx.Done(): return errDone`, no longer
forcing the last message through.

## 4 Verdict Criteria

The consumer reads two records, closes the watcher and stops receiving, then waits 3 seconds:

- `followLogs` returns and the watcher is removed → `VERDICT: OK`
- it returns but the watcher is still there → `VERDICT: BUG` (exit code 3)
- no return within 3s → `VERDICT: DEADLOCK` (exit code 2)

## 5 Measurement

buggy 3/3 stuck at `Msg <- msg`; fixed 3/3 returns normally with `Remove` already called.

## 6 How to Re-run

```bash
bash run.sh
```

## 7 Real-Source Reproduction: Tried, Conclusion Does Not Hold

On the VM a driver (`zz_repro_followlogs_test.go`) was tried against the real `JSONFileLogger`: write 8000 records,
follow with `ReadLogs{Follow:true}`, then `Close()` after reading one record and see whether the reader exits.

The result is unstable: one run had buggy hang / fixed pass, the next had buggy 3/3 pass / fixed 1/3 hang. Capturing
stacks showed the stall at `sync.Cond.Wait` inside `gopkg.in/fsnotify.v1.(*Watcher).Remove`, not at
`logWatcher.Msg <- msg` on `read.go:294` — on this kernel fsnotify's inotify implementation makes `Remove` wait for the
event goroutine, and that goroutine is precisely the one stuck in `followLogs`, so which one stalls first depends on
scheduling and has nothing to do with the fix.

So **the minimal version remains authoritative here**; the real-repo logs are kept under `logs/real/` purely as a record
of "tried, environment does not allow it".
