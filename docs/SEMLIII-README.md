# Semliii / Xu Ruxuan / 1240011357 — personal replication guide

This guide covers my two BoltDB cases, two gRPC-Go cases, the independent
DialContext observation probe, and their deployment/validation scripts. It does
not claim the other members' experiments. Commands below start at the repository
root. Existing committed evidence is preserved; reruns go to `.xu-work/`.

The entry point for **my four cases** is `bash scripts/00_provision_linux.sh --personal`.
It checks prerequisites and installs Go 1.6.4 and 1.22.9 locally; it does not change
the existing VM setup's default Go versions or install other members' environments.
Use `--personal --help` to inspect the requirements without installing anything.

## 1. Goal, scope and expected results

| Case | Buggy commit | Fixed commit | Expected buggy → fixed |
|---|---|---|---|
| BoltDB #341, pending writer vs Close | `55af28c19cd84431e1f3c5b132a07c1deecff10b` | `e929eba364732aa3a7eb76e2c9c38b7d23b8a980` | panic / exit 2 → Commit succeeds / exit 0 |
| BoltDB beginTx error-path lock leak | `01bc9be72f46f0f1978b1f1581440c399b3a7684` | `defdb743cdca840890fea24c3111a7bffe5cc0a3` | runtime deadlock / exit 2 → second Begin returns ErrDatabaseNotOpen / exit 0 |
| gRPC #1424, closed balancer | `39c8c3866d926d95e11c03508bf83d00f2963f91` | `4e56696c6c5a8cd7b711a1eb8936463559361da5` | 3/3 official assertions fail → 3/3 pass |
| gRPC #1111 / PR #1546, WriteStatus | `cf79c849790fd644fab2ef0996e07c177f7b689c` | `22c3f92f5faea8db492fb0f5ae4daf0d2752b19e` | target send-on-closed-channel panic observed → 3/3 pass, each round budget 200 repetitions |

The separate #1424 observation measures goroutines after real DialContext calls
return: cancel/deadline buggy residue = N; fixed residue = 0; nonblocking control
residue = 0. The default matrix has 30 independent processes. #1546 is
probabilistic: 200 repetitions are a budget, not a promise of a hit every round.
No target panic in any buggy round yields NOT REPRODUCED (exit 2), not a false pass.

## 2. Clean-machine reference deployment (recommended: Docker)

Prerequisites: Git, Docker Engine on Linux x86_64 (or Docker using WSL2), network
access to Docker Hub, snapshot.debian.org, go.dev, GitHub and the Go module proxy.
Docker Engine itself is not part of the measured program. The container fixes
Debian 12, gcc 12.2.0, Python 3.11, Bash/coreutils and Go 1.22.9 through an immutable
official image digest. Extra packages are patch `2.7.6-7` and unzip `6.0-28`, from
the signed Debian snapshot `20241101T000000Z`. Go 1.6.4 is checked against its
official SHA-256. Exact pins are in [the lock file](../scripts/xu_environment.lock)
and [Dockerfile](../scripts/xu.Dockerfile); no floating apt repository is used.

```bash
git clone https://github.com/FrankWu15/cs340-paper-replication.git
cd cs340-paper-replication
docker build --platform linux/amd64 -f scripts/xu.Dockerfile -t cs340-semliii:local .
mkdir -p .xu-work
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$PWD/.xu-work:/workspace/.xu-work" cs340-semliii:local check
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$PWD/.xu-work:/workspace/.xu-work" cs340-semliii:local all
```

**Host kernel is separately pinned.** Containers share the host kernel; an image
digest cannot fix it. The strict reference is
`6.18.58.1-microsoft-standard-WSL2`. `check` and every run reject another kernel
with exit 4. Preserve a VM/WSL snapshot of the reference host. To provision the
same WSL kernel on another machine, the official source is pinned as follows:

```bash
# On the Linux machine used to build the WSL kernel, install build prerequisites:
sudo apt-get install -y build-essential flex bison libssl-dev libelf-dev bc dwarves git cpio qemu-utils rsync
git clone https://github.com/microsoft/WSL2-Linux-Kernel.git .xu-work/WSL2-Linux-Kernel
cd .xu-work/WSL2-Linux-Kernel
git checkout --detach a989171929bed4ea681be8d77333845ce1c1732a
# Official tag: linux-msft-wsl-6.18.58.1
make -j"$(nproc)" KCONFIG_CONFIG=Microsoft/config-wsl
make KCONFIG_CONFIG=Microsoft/config-wsl INSTALL_MOD_PATH="$PWD/modules" modules_install
make KCONFIG_CONFIG=Microsoft/config-wsl headers_install INSTALL_HDR_PATH="$PWD/headers"
make -C tools/perf NO_JEVENTS=1 NO_JVMTI=1 NO_LIBTRACEEVENT=1 install DESTDIR="$PWD/perf" prefix=/
./Microsoft/scripts/gen_artifacts_vhdx.sh "$PWD/modules" "$PWD/headers" "$PWD/perf" \
  "$(make -s KCONFIG_CONFIG=Microsoft/config-wsl kernelrelease)" modules.vhdx
make -s KCONFIG_CONFIG=Microsoft/config-wsl kernelrelease
# Expected: 6.18.58.1-microsoft-standard-WSL2
```

These steps follow [the pinned upstream build instructions](https://github.com/microsoft/WSL2-Linux-Kernel/blob/a989171929bed4ea681be8d77333845ce1c1732a/README.md).
Copy `arch/x86/boot/bzImage` and `modules.vhdx` to stable Windows paths. Set the
`kernel` and `kernelModules` keys in the `[wsl2]` section of `%UserProfile%\.wslconfig`
to those respective paths, preserving the other settings. Follow
[Microsoft's custom-kernel configuration](https://learn.microsoft.com/en-us/windows/wsl/wsl-config#configuration-settings-for-wslconfig)
for path escaping. Restart WSL with `wsl --shutdown`, start the distribution, and
verify `uname -r` before using the container commands above. This kernel setup is
needed only when the host does not already have the reference kernel; it does
not require rebuilding the applications' Docker/Kubernetes stacks.

For an explicitly different-kernel comparison, pass
`-e XU_ALLOW_KERNEL_DRIFT=1` to `docker run` (or set that variable for a native
run). The result records the reference and actual kernel plus the deviation;
such a run must not be described as the strict reference environment.

## 3. Native Linux / WSL alternative

This path reproduces the mechanisms on the recorded host; the container above is
the path that also pins the userspace/compiler dependency set. The historical
personal evidence used Ubuntu 22.04.5, gcc 11.4.0, Go 1.6.4/1.22.9 and a different
WSL kernel. Those measurements are retained, not relabelled as container results.

```bash
# Ubuntu/Debian prerequisites, from the repository root:
sudo apt-get install -y bash curl ca-certificates tar unzip patch python3 gcc make git coreutils
bash scripts/00_provision_linux.sh --personal
bash scripts/xu_run.sh check
bash scripts/xu_run.sh all
```

`--personal` is user-local: it installs Go 1.6.4 and 1.22.9 under `.xu-tools/`,
verifies both downloads' SHA-256, and changes no system Go/profile/sysctl setting.
It does not run the group's bionic/Go 1.10.8+1.27.3 provisioning path. An existing
custom toolchain can be selected with `XU_GO_BOLT`, `GO1424`, and `GO1546`; each
entry point checks the exact expected Go version before using it. `XU_TOOLS_DIR`
can relocate the toolchains; `XU_WORK` can relocate reruns and caches.

## 4. Individual commands, outputs and timing

```bash
bash scripts/xu_run.sh boltdb    # both BoltDB cases, both sides
bash scripts/xu_run.sh grpc1424  # official test, both sides, 3 rounds
bash scripts/xu_run.sh leak      # real DialContext probe, 30 processes
bash scripts/xu_run.sh grpc1546  # both sides, 3 rounds, -count=200
```

Every command prints its fresh `.xu-work/runs/<UTC>-<pid>/` directory. It contains
`environment.txt`, per-case output, per-round logs, and (for `leak`) metrics JSON,
goroutine dumps, summary CSV and verdict. `environment.txt` records OS/kernel,
compiler, Go versions, package versions, GOMAXPROCS, proxy and tool hashes.
Default `GOMAXPROCS=4`; all parameters in the source programs remain unchanged.
Source workspaces and Go caches are under `.xu-work/`; the source commit markers
and gRPC file/module hashes are written by the original case drivers. No absolute
path tied to a student's computer is needed.

Planning estimates, excluding network and first compilation: BoltDB pair <1 min;
#1424 official tests <1 min; observation matrix about 3 min; #1546 <2 min on this
machine (timeout upper bound 21 min for 6 rounds). A cold image/toolchain build
and full first run may take 10–20 min depending on network/cache. These are not
new performance claims; per-test durations and elapsed data in the run logs are
the measured values. The old case logs/report remain the source of historical
numbers.

For manual BoltDB runs, use `bash code/harness/xu_boltdb_setup.sh`, then
`bash code/harness/xu_boltdb_run.sh 02 buggy`, `02 fixed`, `03 buggy`, or `03 fixed`
from the root. The harness has the same exact toolchain checks; setup downloads
the four pinned snapshots. Buggy exit 2 is expected here, whereas the aggregate
`xu_run.sh boltdb` returns 0 when the whole expected contrast is confirmed.

## 5. Archive validation and tests

```bash
mkdir -p .xu-work/archive-check
XU_OBS_JUDGE_ONLY=1 XU_OBS_RES="$PWD/.xu-work/archive-check" \
  bash code/cases/blocking/grpc-1424/code/xu-observe-leak.sh
python3 scripts/tests/test_xu_archive.py -v
python3 scripts/tests/test_xu_setup.py -v
```

Judge-only verifies the complete matrix, successful process metadata
(`exit_code=0`, `verdict=OK`), source/probe hashes, required logs/dumps and valid
numeric fields. It rejects failed, missing or malformed records with exit 4;
fixed/control residue exits 3, absent buggy effect exits 2. Valid archives exit 0.
The original evidence retains its original probe hash, pinned in
`scripts/xu_environment.lock`; new runs use the current English probe's hash.
This preserves the teammate's translation without rewriting historical evidence.
The regression suite uses isolated temporary fixtures, including a failed fixed
record that the previous implementation incorrectly accepted. Original evidence
is read only when a separate result directory is specified, as above.

## 6. Sources, licenses and complete code-change inventory

Paper: Tu et al., *Understanding Real-World Concurrency Bugs in Go*, ASPLOS 2019,
[paper](https://songlh.github.io/paper/go-study.pdf),
[dataset](https://github.com/system-pclub/go-concurrency-bugs).
BoltDB sources: [boltdb/bolt](https://github.com/boltdb/bolt), MIT;
gRPC sources: [grpc/grpc-go](https://github.com/grpc/grpc-go), Apache-2.0.
Downloaded snapshots retain their upstream license files. Group-authored drivers,
probe and documentation use the scope stated in the root [LICENSE](../LICENSE).
Go is distributed under its bundled BSD-style LICENSE; the container packages
retain their `/usr/share/doc/<package>/copyright` notices. The optional WSL kernel
retains its upstream COPYING/LICENSES (GPL-2.0 with the Linux syscall note).

The eight starting commits are listed in section 1. We do not edit the product
`.go` files in those snapshots. The following is the file-level inventory of
everything added to or replaced inside the downloaded build trees:

| Build tree | File | Modification |
|---|---|---|
| BoltDB #341, both sides | `src/repro/main.go` | copy of `code/cases/non-blocking/boltdb-341/code/main.go`; independent triggering program |
| BoltDB lock leak, both sides | `src/repro/main.go` | copy of `code/cases/blocking/boltdb-begin-lock-leak/code/main.go` |
| Both BoltDB workspaces | `SHA` | exact upstream snapshot commit marker |
| gRPC #1424, both sides | `go.mod`, `go.sum` | copies of `notes/01-lbwatcher-leak.go.mod` / `.go.sum`; exact dependency pins |
| gRPC #1424, buggy side | `clientconn_test.go` | replaced with fixed-side official test file, SHA checked; product code unchanged |
| gRPC #1424 probe, both sides | `xu_dialcontext_leak_test.go` | identical copy of `probe/xu_dialcontext_leak_test.go` |
| gRPC #1546, both sides | `go.mod`, `go.sum` | copies of the case's `notes/go.mod` / `go.sum` |
| gRPC #1546, buggy side | `transport/handler_server_test.go` | only `patches/1546-test.patch` applied; product code unchanged |
| Both gRPC workspaces | `.src_sha` | exact upstream snapshot commit marker |

Version-controlled personal files (paths relative to the repository):

| Area | Files |
|---|---|
| BoltDB #341 | `code/cases/non-blocking/boltdb-341/code/main.go`, `code/README-upstream.md`, `patches/02-close-race.patch`, `logs/b2_buggy.log`, `logs/b2_fixed.log` (all paths after the first are relative to the same case) |
| BoltDB lock leak | `code/cases/blocking/boltdb-begin-lock-leak/README.md`, `code/main.go`, `code/README-upstream.md`, `patches/03-begin-lock-leak.patch`, `logs/b3_buggy_closed.log`, `logs/b3_fixed_closed.log`, `logs/b3_buggy_remap.log`, `logs/b3_fixed_remap.log` |
| Shared BoltDB personal harness | `code/harness/xu_boltdb_setup.sh`, `code/harness/xu_boltdb_run.sh` |
| gRPC #1424 | under `code/cases/blocking/grpc-1424/`: personal `code/xu-case.md`, `code/xu-run-1229.sh`, `code/xu-observe-leak.sh`, `probe/xu_dialcontext_leak_test.go`, `patches/01-lbwatcher-leak.patch`, `notes/01-lbwatcher-leak.go.mod`, `notes/01-lbwatcher-leak.go.sum`, `notes/env.md`, `notes/source-diff.txt`; independent evidence in `logs/xu/`, `results/xu/`; the case README describes both members' evidence |
| gRPC #1546 | under `code/cases/non-blocking/grpc-1546/`: `README.md`, `run.sh`, `notes/env.md`, `notes/go.mod`, `notes/go.sum`, `patches/1546.patch`, `patches/1546-test.patch`; evidence in `logs/` |
| Personal report | `report/appendix/xu-1357-report.md`, `report/appendix/xu-1357-summary.csv` |
| Personal deployment/QA | `scripts/00_provision_linux.sh`, `scripts/xu_setup.sh`, `scripts/xu_env.sh`, `scripts/xu_run.sh`, `scripts/xu_environment.lock`, `scripts/xu.Dockerfile`, `scripts/tests/test_xu_archive.py`, `scripts/tests/test_xu_setup.py`, this guide |
| Minimal shared entry/config updates | root `README.md` personal-guide link; `.gitignore` personal cache/output rules; `.dockerignore` excludes generated build context |

Raw-evidence directories contain many per-round files; their exact tracked names
can be listed without guessing from directory-level descriptions:

```bash
git ls-files code/cases/blocking/grpc-1424/logs/xu \
  code/cases/blocking/grpc-1424/results/xu code/cases/non-blocking/grpc-1546/logs
```

My contribution statement: two BoltDB contrasts, the independent Go 1.22.9 module
path for #1424, its DialContext observation probe and evidence, #1546 replication,
and the personal deployment/validation changes documented here. Other members'
independent #341/#1424 evidence remains attributed to them. This statement should
be carried into the final team report without claiming their work.
