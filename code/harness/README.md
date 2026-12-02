# harness — reproduction driver scripts

All scripts assume the repository sits under `$GOPATH/src` (pre-2018 code has no go.mod). The Go version is chosen
per project under test; `p4_*.sh` pins `GOROOT=/usr/local/go1.10.8` by default.

## Generic Reproduction Drivers

| Script | Purpose | Usage |
|---|---|---|
| `p4_case.sh` | **Tier A**: judge buggy/fixed with the official test that comes with the patch | `p4_case.sh <repo> <fix_sha> <test_regex> <pkg> [iters=3] [timeout=30]` |
| `p4_probe.sh` | **Tier B**: inject a self-written probe, swapping only the source under test on each side; supports `-race` | `p4_probe.sh <repo> <fix_sha> <pkg> <test_regex> <probe_dir> [iters] [timeout] [race\|norace]` |
| `p4_deps.sh` | pulls circa-2018 dependencies (x/net, protobuf, glog, etc.) into GOPATH | `p4_deps.sh` |
| `p4_grpc_logs.sh` | runs four official grpc tests in a batch and archives the logs | `p4_grpc_logs.sh` |

`p4_case.sh`'s key behaviour: after checking out `fix^` on the buggy side it **applies only the `*_test.go` part of the
patch**, leaving non-test code buggy — otherwise what is being tested is the fixed version.

Two environment variables:

```bash
# the test package's own flags must come after -args
P4_EXTRA_ARGS="-args -only_env=tcp-clear" bash p4_case.sh ...
# also count "the RPC hitting the test's own deadline" as a hit (used by grpc#1850)
P4_DEADLINE_HIT=1 bash p4_case.sh ...
```

Verdict vocabulary (five states): `PASS` / `FAIL` / `TIMEOUT` / `NOTRUN` / `ERROR`, plus `DEADLINE` (must be
explicitly enabled). `NOTRUN` specifically means the `-run` regex matched no test yet `ok` was still printed — **this
must not be treated as a pass**; grpc#1687's first run failed exactly this way (the package directory was given as
`test` when it is actually in `transport`).

## Per-bug Specialised Scripts

| Script | Purpose |
|---|---|
| `08_repro_boltdb.sh` | probes + 10-round statistics for the two boltdb cases (`#341`, `7fb06fee`) |
| `00_setup_repos.sh` / `00_pin_exact.sh` | fetch the 6 upstream repositories and pin them to the paper's commits |
| `xu_boltdb_setup.sh` / `xu_boltdb_run.sh` | Xu Ruxuan's boltdb reproduction (Go 1.6.4, shared by both bugs) |
| `run.sh` / `Makefile` | top-level wrapper: `make check-pins`, batch runs, etc. |

## Environment Template

`local.env` is the path-override template (`REPO_ROOT`, `GO_MODERN`/`GO_LEGACY`, etc.), read by `_paths.sh` after
environment variables. The defaults work unfilled, as long as the repositories are under `$GOPATH/src`.
