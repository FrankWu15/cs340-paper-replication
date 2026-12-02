# Real-source Reproduction: Environment and Method (7 supplementary cases)

These notes are for `blocking/moby-8909`, `blocking/moby-256` and `blocking/moby-27782` — the only cases among the
supplementary reproductions that attempted "running upstream source directly". The other four (`moby-28682`,
`kubernetes-30872`, `kubernetes-36377`, `cockroachdb-17112`) stayed in minimal form; the reasons are in section 5.

The verdict criteria match the repository's other cases: what changed is "whose code is used", not "how it is judged".

| case | Form | Result |
|---|---|---|
| `blocking/moby-8909` | **real-repo**: `Daemon.Containers()` executed natively | 3/3 DEADLOCK vs 3/3 OK |
| `blocking/moby-256` | **real-repo**: upstream `archive.go` compiled by itself | 3/3 DEADLOCK vs 3/3 OK |
| `blocking/moby-27782` | real-repo attempted, **conclusion does not hold** (environment interference) | either side can hang; not counted |
| `non-blocking/moby-28682` | minimal | needs a running containerd |
| `blocking/kubernetes-30872` | minimal | the package compiles, but triggering needs a live federation control plane |
| `non-blocking/kubernetes-36377` | minimal | needs client-go's store wiring |
| `non-blocking/cockroachdb-17112` | minimal | crdb needs cgo + RocksDB; it will not build |

## 1. Environment

| Item | Value |
|---|---|
| Machine | VMware VM `ubuntu1804-p4`, `li@192.168.47.128` (NAT) |
| OS | Ubuntu 18.04.6, kernel 4.15.0-213, 4 vCPU / 7 GB / 57 GB available |
| Toolchains | Go 1.5.4 (docker 1.3 era), Go 1.7.6 (2016 dockerd) |
| Dependencies | `libdevmapper-dev`, `libsqlite3-dev`, `btrfs-tools`, gcc 7.5 |

The `/home/li/...` paths in `run_real.sh` are this VM's paths and must change on another machine. All three traps were
learned the hard way:

1. **Direct GitHub access is cut off.** `git ls-remote` occasionally gets through, but `git fetch` reliably reports `gnutls_handshake() failed`. Use a gitee mirror with a shallow fetch by SHA: `git fetch --depth=1 https://gitee.com/mirrors/docker <sha>`, 6 MB is enough. When the parent commit is needed use `--depth=2` — `--depth=1` marks that commit as shallow and `git rev-parse <sha>^` reports `unknown revision`.

2. **Go 1.4/1.5-era code vs GCC's default PIE.** `ld: -r and -pie may not be used together`. `CC="gcc -no-pie"` does not help (Go 1.5 treats it as a single command); write a wrapper script and set `CC=/home/li/bin/gcc-nopie`.

3. **docker 1.3 uses the `vendor/src` layout**, not Go 1.6+'s `vendor/`. `GOPATH=<repo>/vendor:<repo's parent>`; plus `-tags "exclude_graphdriver_btrfs exclude_graphdriver_devicemapper"` to skip two old cgo drivers incompatible with new headers (`btrfs_ioctl_vol_args_v2`, and the changed field names in `struct_dm_deps`).

Build verification: `go build ./daemon` produces a 2.1 MB archive in 5 seconds, showing the whole daemon is buildable
under this toolchain.

## 2. moby-8909 — the real `Daemon.Containers()`

- buggy: `4d4a7b81` (parent of fix `03ea2166`), fixed: `03ea2166`
- driver: `blocking/moby-8909/zz_repro_exited_test.go`, written inside `package daemon`, assembling a `Daemon` from the real `contStore`, the real sqlite `graphdb` and the real `filters.FromParam`, then **calling `d.Containers(job)` directly**, with `daemon/list.go` unchanged by a single line.

```bash
bash blocking/moby-8909/run_real.sh        # 3 rounds on each side
```

Result (`blocking/moby-8909/logs/real/`):

```
buggy run1-3: VERDICT: DEADLOCK  Daemon.Containers() did not return within 5s
fixed run1-3: VERDICT: OK (returned)
```

The real stack from the buggy side's timeout (`logs/real/buggy_run1.log`):

```
sync.(*Mutex).Lock(...)
  daemon.(*State).GetExitCode(...)        daemon/state.go:128
  daemon.(*Daemon).Containers.func2(...)  daemon/list.go:102
  daemon.(*Daemon).Containers(...)        daemon/list.go:152
```

That is, `writeCont` first takes `container.Lock()` (`list.go:71`, which locks the embedded `*State`'s `sync.Mutex`),
then the exited filter calls `container.GetExitCode()`, and `(*State).GetExitCode` locks `s.Lock()` again inside.
`sync.Mutex` is not reentrant, so it self-locks. The fix commit changes only that one line to read the field
`container.ExitCode`.

This is the only deadlock among the 7 supplementary cases where **the upstream function body is executed as-is**, with
evidence strength on par with the three `etcd-*` cases.

## 3. moby-256 — the real `CmdStream`

- buggy: `1d6929c8` (parent of fix `58befe30`), fixed: `58befe30`
- the 2013 `archive.go` sits at the repository root in `package docker`, but `CmdStream` depends only on four standard-library packages, so it can be **compiled as a standalone file**: `go test archive.go zz_repro_cmdstream_test.go`. The file was exported directly with `git show <sha>:archive.go`, byte-identical, not one line changed.
- child process: `sh -c 'head -c 1048576 /dev/zero 1>&2; echo done'`, filling the 64 KiB stderr pipe before writing to stdout.

```bash
bash blocking/moby-256/run_real.sh
```

```
buggy run1-3: VERDICT: DEADLOCK  CmdStream reader did not finish within 5s
fixed run1-3: VERDICT: OK (5 bytes, err=<nil>)
```

One incidental detail: the buggy version's own comment contains
`// FIXME: can this block if stderr outputs more than the size of StderrPipe()'s buffer?`
— upstream flagged the suspicion itself, and it was fixed by this commit four years later.

## 4. moby-27782 — Attempted, But the Conclusion Does Not Hold

- buggy: `6314bec`, fixed: `a69a59ff`
- driver: `blocking/moby-27782/zz_repro_followlogs_test.go`, using the real `JSONFileLogger` to write 8000 records, `ReadLogs{Follow:true}` to follow, and `Close()` after reading one.

Three runs gave contradictory results: first 1 buggy hang / fixed pass, then buggy 3/3 pass and fixed 1/3 hang. The
stack shows the stall at `sync.Cond.Wait` in `gopkg.in/fsnotify.v1.(*Watcher).Remove`, not at the
`logWatcher.Msg <- msg` on `read.go:294`.

The reason is that fsnotify v1's inotify implementation on this kernel has `Remove` waiting for the event goroutine,
and that goroutine is exactly the one `followLogs` has stalled — which of the two stalls first is decided by
scheduling and has nothing to do with the fix. **The real-repo conclusion for this case is therefore unusable**; the
minimal version remains authoritative, and the logs stay in `blocking/moby-27782/logs/real/` as a record of "tried,
but the environment does not hold up".

It is **not counted** in the real-repo column.

## 5. Why the Other Four Stay Minimal

| Bug | Obstacle |
|---|---|
| `moby-28682` | `libcontainerd` needs a genuinely running containerd plus a grpc session; starting containerd is another layer of dependency |
| `kubernetes-30872` | `federation/pkg/federation-controller/util` compiles (31 s), but the `HasSynced()` re-entry inside `ClustersSynced` is triggered by a live federation control plane through `NotifyClusterUpdate`; inserting a stub controller that re-locks would just be another minimal reproduction under a different package name |
| `kubernetes-36377` | it needs an informer wired onto `client-go`'s `cache.Store` and then reconcile mutating the shared object; the wiring is even heavier than #30872 and likewise needs a live control plane |
| `cockroachdb-17112` | crdb depends on cgo + RocksDB, and the 2017 build script needs `make` to pull in a pile of C++; it will not build |

These four are stated honestly in the report as "minimal reproductions" and are not counted in the real-repo column.
