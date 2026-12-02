# Build Environment and Source Provenance

## Sources

| Side | Directory | Commit | Provenance |
|---|---|---|---|
| Defective | `$HOME/grpc1546/buggy` | `cf79c849790fd644fab2ef0996e07c177f7b689c` | first parent of the fix commit; `run.sh` downloads the full tree by commit |
| Fixed | `$HOME/grpc1546/fixed` | `22c3f92f5faea8db492fb0f5ae4daf0d2752b19e` | the fix commit's full tree, likewise downloaded by commit |

The download goes through `https://codeload.github.com/grpc/grpc-go/tar.gz/<sha>`, and file hashes are verified before
proceeding:

| File | sha256 |
|---|---|
| buggy `transport/handler_server.go` | `221095b5340a5a222b135d6dd7b6d1829b495f7ac344b3859f765e47671a94ee` |
| fixed `transport/handler_server.go` | `e31892c63815574b668597cbbea2f623bc3f9a70256dff0b600e6a55ed2b663e` |
| both sides' `transport/handler_server_test.go` (after patching) | `efa63412682bbdda47677d07faaed9a1a13aea4d18f9bb63904ede8adf6ec6f8` |

`run.sh` writes the actual commit hash into the source directory's `.src_sha` and records the sha256 of both sides'
`handler_server.go`, test file, `go.mod` and `go.sum` in `logs/env.txt`; if the directory contents do not match the
commit it errors out rather than making do with a leftover local directory. The official patch and commit metadata are in
`patches/1546.patch`.

## Toolchain

| Item | Value |
|---|---|
| System | WSL2, Ubuntu 22.04.5, kernel 6.18.40.1-microsoft-standard-WSL2 |
| Go | 1.22.9 (`/usr/local/go-versions/go1.22.9/bin/go`) |
| Dependency management | module mode (the sources are from 2017, predating go.mod, so `go.mod`/`go.sum` are added at build time) |
| Cores | 12 (`nproc`) |

## Dependency Pin

```
module google.golang.org/grpc

go 1.22.9

require (
	github.com/golang/protobuf v0.0.0-20170808021621-1909bc2f63dc
	golang.org/x/net v0.0.0-20170809000501-1c05540f6879
	google.golang.org/genproto v0.0.0-20170731182057-09f6ed296fc6
)

require golang.org/x/text v0.0.0-20170730040918-3bd178b88a81 // indirect
```

The same version set as the existing `grpc-1424` case (August 2017), identical on both sides, with the only variable
being the position of `streamDone`'s assignment in `handler_server.go`.

## Environment Variables

```bash
export GO111MODULE=on
export GOFLAGS=-mod=mod
export GOPROXY=https://goproxy.cn,direct
export GOSUMDB=off          # 2017 pseudo-versions cannot be verified by the checksum database
export GOPATH=$HOME/go
export GOMODCACHE=$HOME/go/pkg/mod
```

`GOPATH` / `GOMODCACHE` must be set explicitly: this machine's `go env` retained a leftover `GOPATH=/root/go` (a
configuration left from earlier root usage), and a normal user running directly gets
`could not create module cache: stat /root/go/pkg/mod: permission denied`.

## Build Notes

- Do not build under `/tmp`; this machine's `/tmp` is cleaned periodically and the dependency resolution state may be lost mid-build.
- Go 1.22 reports vet errors on 2017-era test files (`conversion from untyped int to string`), so every command carries `-vet=off`.
- The defective version has no regression test, so only `patches/1546-test.patch` is applied; not a line of product code is changed.
- With `-count=1` both sides pass all 20 runs, so the verdict uniformly repeats with `-count=200` within the same process; `200` is the chosen repetition budget and does not guarantee a hit every round, so counting is per round. Reasons and measurements are in `README.md`'s "Verdict Criteria" section.
