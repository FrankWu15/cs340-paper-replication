# Linux Environment Specification (for the P4 Reproduction)

> Goal: provide a reproducible, rollback-able Linux work machine for P4 (bug reproduction) and P5 (detector
> evaluation) of the ASPLOS'19 paper *Understanding Real-World Concurrency Bugs in Go*.
> Companion script: `scripts/00_provision_linux.sh` (one-shot, executed inside the VM)

---

## 0. A Fact That Must Go into the Report

**The paper does not report its experimental environment.** The full text (extracted locally as `paper_text.txt`, not committed) says only:

> "To reproduce a bug, we rolled the application back to the buggy version, built the buggy version, and ran the built program using the bug-triggering input described in the bug report."

No distribution, kernel version, Go version, CPU core count or memory size. That means **environment-level replication
in the strict sense is impossible**; we can only back-derive a "least surprise" environment from the code timeline.
This belongs in the report as a threat to validity.

Derivation basis:
- End of the data window = 2018-05-21 (the Date column of the artifact's `bug table.xlsx`)
- At that time Docker CE was 18.03, Kubernetes 1.10, etcd 3.3, CockroachDB 2.0
- In the first half of 2018 the official CI of these projects and their documentation still centred on **Ubuntu 16.04**

---

## 1. Distribution Choice

### Conclusion

```
Ubuntu 18.04.6 LTS Server (64-bit, bionic)
```

### Why Not 16.04

16.04 (xenial) is indeed closer to the real CI environment of 2018-05, but:

- Standard support ended 2021-04, ESM **expires 2026-04-30**, and it is now fully EOL
- apt sources have moved from `archive.ubuntu.com` to `old-releases.ubuntu.com`, with no security updates at all
- Installing `build-essential` or `docker-ce` needs hand-edited sources, and that path is full of traps

For a reproduction experiment, **being able to install software reliably** matters more than **an exact version year**.

### Why 18.04 Is Safe

| Feature | Actual value in 18.04 | Meaning for 2018-era code |
|---|---|---|
| Kernel | 4.15 | overlay2 and the cgroup interfaces of Docker 17.x/18.x all work |
| cgroup | **v1** (`/sys/fs/cgroup` is tmpfs) | K8s 1.10 supports v1 only; with v2 it simply refuses |
| iptables | **legacy** (nft since 20.04) | nft rules written by Docker 17/18 leave containers with no network |
| glibc | 2.27 | Go 1.10's `-race` and cgo behave normally |
| systemd | 237 | kubelet's cgroup driver works |
| gcc | 7.5 | enough for old cgo code and CGO dependencies |

ESM runs to 2028-04 and `archive.ubuntu.com/ubuntu/dists/bionic` is still online.

### Image Download

- Official: `https://releases.ubuntu.com/18.04/ubuntu-18.04.6-server-amd64.iso`
- Domestic mirror: `https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/18.04/ubuntu-18.04.6-server-amd64.iso`

Choose **Server, not Desktop**: a desktop environment keeps GNOME, tracker, gnome-software and similar processes
resident, which interferes with CPU scheduling during concurrency experiments and eats an extra 1.5 GB of memory.
All operations can be done over SSH.

---

## 2. VMware Configuration

Fill in these values when creating the virtual machine:

| Item | Value | Note |
|---|---|---|
| Guest OS | Linux → Ubuntu 64-bit | |
| CPU | **4 cores, 1 socket** | Do not give it 8 cores. More cores mean a narrower race window but longer per-round time; with 1–2 cores many races simply never surface. **Assign a fixed number, never "automatic"** |
| Memory | **8 GB** (when the host has ≥16 GB) | K8s components about 2 GB, CRDB single node 2–4 GB, Go compile peak 2–3 GB |
| Disk | **100 GB**, SCSI, **not preallocated**, on SSD | full clones of the 6 repositories about 8 GB, Go build cache 2–5 GB, Docker images 10 GB |
| Network | NAT | sufficient for single-machine reproduction; for multi-node CRDB use different ports on the same host |
| Virtualisation engine | ✅ tick "Virtualize Intel VT-x/EPT" | needed only for Docker-in-Docker or nested kind/minikube |
| Display | 3D acceleration off | no desktop, not needed |
| Shared folders | **do not enable** | `vmhgfs` compiles extremely slowly, the same problem as WSL's `/mnt/c` |

### Before Installing, Confirm Hyper-V Is Off

You installed WSL earlier (which enables `VirtualMachinePlatform`). **If the Hyper-V family of features is still on,
VMware falls back to ULM (User Level Monitor) mode and performance drops by an order of magnitude.** Check in an
administrator PowerShell:

```powershell
systeminfo | Select-String "Hyper-V"
```

If it says "A hypervisor has been detected. Features required for Hyper-V will not be displayed", Hyper-V is running.
It needs to be turned off:

```cmd
dism.exe /online /disable-feature /featurename:Microsoft-Windows-Subsystem-Linux /norestart
dism.exe /online /disable-feature /featurename:VirtualMachinePlatform /norestart
bcdedit /set hypervisorlaunchtype off
```

Then **power off completely and restart** (power off and on, not a reboot).

---

## 3. In-System Configuration (the script does this)

`scripts/00_provision_linux.sh` performs the following, each step idempotent and re-runnable:

| Step | Content | Reason |
|---|---|---|
| 1 | Verify the distribution is bionic | exit immediately on a mismatch, rather than wasting the rest of the run |
| 2 | Point apt at the Tsinghua mirror | installing 200+ packages from the official source takes tens of minutes here |
| 3 | Install `build-essential git curl gdb strace sysstat pkg-config libc6-dev` | `-race` needs gcc; `strace`/`gdb` are the key tools for analysing hangs |
| 4 | Install **Go 1.10.8** → `/usr/local/go1.10.8` | the original toolchain for 2018 code, GOPATH mode |
| 5 | Install **Go 1.27.3** → `/usr/local/go` | to build the goast static analyser and to run the "has modern Go fixed these bugs" control experiment |
| 6 | Write `/etc/profile.d/go-repro.sh` | provides the `go110` / `go127` switching functions |
| 7 | `vm.max_map_count=262144`, `fs.file-max=1048576` | mmap and file-descriptor demands of etcd/CRDB |
| 8 | `nofile` limit 1M | concurrency experiments open a great many fds at once |
| 9 | Set the timezone to UTC | no timezone offset when comparing log timestamps against bug reports |
| 10 | Disable `unattended-upgrades`, `apt-daily` | prevents overnight kernel upgrades from breaking the environment |
| 11 | Enable VMware time synchronisation | see the next section; **this has the largest effect on the reproduction rate** |
| 12 | Emit `linux_env_report.md` | records kernel/cgroup/Go/gcc/nproc/memory for citation in the report |

Only two things are left to do by hand: **take a clean snapshot before running the script, and a `base-ready`
snapshot after it**.

### Why Time Synchronisation Is Mandatory

A fair share of the blocking bugs in the paper trigger when `time.After` / `context.WithTimeout` expires. After a VM
suspend and resume, the guest clock drifts from the host RTC (VMware sets `time.synchronize.*` to FALSE by default to
save cost). Once the clock drifts, the moment of timeout verdict drifts with it, and the reproduction rate of the
same program across 10 rounds becomes erratic, polluting the Table 8 statistics directly.

The script runs:

```bash
vmware-toolbox-cmd timesync enable
```

and recommends ticking "Synchronize guest time with host" in the VM settings.

---

## 4. Go Version Matrix

| Purpose | Version | Install path | Mode |
|---|---|---|---|
| Build the 2018 snapshot code (moby/k8s/etcd/crdb/grpc-go/bolt) | **1.10.8** | `/usr/local/go1.10.8` | GOPATH (`GO111MODULE=off`) |
| Build `tools/goast`, run the modern control | **1.27.3** | `/usr/local/go` | module |

Switching (the script writes these into the profile):

```bash
go110      # GOROOT=/usr/local/go1.10.8, GO111MODULE=off
go127      # GOROOT=/usr/local/go, default
go version # confirm the version actually in use; record it per bug in repro.csv
```

**Every bug's reproduction record must state the Go version actually used**, otherwise the reproduction rate is
unexplainable — some bugs stopped reproducing after Go 1.12 because of scheduler changes.

Go 1.10 has **no module support**, only GOPATH. Repository paths must be:

```
$GOPATH/src/github.com/moby/moby
$GOPATH/src/k8s.io/kubernetes
$GOPATH/src/github.com/coreos/etcd
$GOPATH/src/github.com/cockroachdb/cockroach
$GOPATH/src/google.golang.org/grpc
$GOPATH/src/github.com/boltdb/bolt
```

Note that etcd's import path in 2018 was `github.com/coreos/etcd` (not today's `go.etcd.io/etcd`); placing it in the
wrong directory fails the build. The script's `--with-repos` clones to the correct paths.

---

## 5. Acceptance Checks After Installation

Run each of these inside the VM; the environment is ready only if all pass:

```bash
lsb_release -ds                    # Ubuntu 18.04.6 LTS
uname -r                           # 4.15.x
stat -fc %T /sys/fs/cgroup         # tmpfs (= cgroup v1)
iptables --version                 # (legacy), must not show nf_tables
gcc --version | head -1            # 7.5.0
nproc                              # 4
free -g | awk '/Mem/{print $2}'    # 8

go version                         # go1.27.3 linux/amd64
go110 && go version && cd $GOPATH/src/github.com/boltdb/bolt && go test ./... 2>&1 | tail -3
```

If the last line passes, the Go 1.10.8 + GOPATH + old code path works — that is the foundation of P4.

Then verify `-race`:

```bash
cd $GOPATH/src/github.com/boltdb/bolt
go110 && CGO_ENABLED=1 go test -race ./... 2>&1 | tail -5
```

`-race` needs `CGO_ENABLED=1` and gcc; being able to build an instrumented test binary means P5 is feasible.

---

## 6. Snapshot Strategy

Take three snapshots in this order, so problems can be rolled back precisely without reinstalling:

| Snapshot | When | Purpose |
|---|---|---|
| `00-clean` | after the OS install, before the script | return here if the environment is broken |
| `01-base-ready` | after the script and the acceptance checks | **the daily starting point**; every P4 round starts here |
| `02-per-app` | after each app's dependencies are installed | isolation when moby/k8s/crdb dependencies conflict |

Reproducing concurrency bugs means switching Go versions, changing sleeps and rebuilding over and over; without
snapshots you could reinstall the system three times in one day.

---

## 7. Disk and Network Cautions

- **Do not compile inside `/mnt/hgfs` (shared folders)**, and **do not mount a Windows directory over NFS**. Building
  something the size of K8s is 5–10× slower there and inotify events get lost.
- Keep the code on the VM's own disk at `/opt/gs` (mirroring `C:\gs` on the Windows side; short, all-ASCII path).
- A full clone of the 6 repositories is about 8 GB and takes 20–60 minutes, depending on the proxy. You can first pull
  only the three small ones (boltdb + grpc-go + etcd, about 180 MB) to get the pipeline working, and add
  moby/k8s/crdb later as needed.

---

## 8. Division of Work with the Windows Side

| Task | Where | Reason |
|---|---|---|
| artifact parsing, statistics, plotting (P1/P2/P6) | Windows | already working, platform-independent |
| goast static analysis | Windows | compiled and verified |
| `-race` detector evaluation (P5) | **either side** | Go supports the race detector on `windows/amd64`, but Linux results are closer to the paper's environment; prefer Linux |
| Starting the full old Docker / K8s / CRDB stack (P4) | **Linux only** | needs cgroup v1, iptables legacy, systemd |
| Unit tests of pure-Go projects (boltdb/etcd/grpc-go) | either side | prefer Linux, for a uniform basis of comparison |
