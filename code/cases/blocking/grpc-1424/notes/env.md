# Build Environment Record

## Differences from the BoltDB Part

| Item | BoltDB part | gRPC-Go part |
|---|---|---|
| Go version | 1.6.4 | 1.22.9 |
| Dependency management | GOPATH mode (no go.mod) | module mode (go.mod generated temporarily) |
| Dependency source | sources placed by hand under `src/github.com/...` | downloaded through a proxy, pinned to August 2017 |
| Rationale | the sources are 2014 commits, predating the go.mod mechanism | see below |

gRPC-Go likewise predates the go.mod mechanism, but GOPATH mode was not used, for three reasons:

1. This snapshot depends on 4 external repositories; under GOPATH mode that means placing 4 sources by hand and keeping them mutually compatible, a much larger surface for error.
2. The latest `golang.org/x/net` has raised its minimum Go version to 1.26 and cannot be resolved by a plain `go get`; historical versions must be specified precisely, which module mode does more directly.
3. The fix commit ships its own regression test, the test file has no external test-framework dependency, and module mode introduces no extra variable.

This difference is a matter of build method and does not affect the validity of the before/after contrast: the defective and fixed versions use exactly the same `go.mod` / `go.sum` / Go version, with that 9-line `defer` as the only variable (see `source-diff.txt`).

## Dependency Versions

Pinned to around the fix commit's date (2017-08-04), recorded in `01-lbwatcher-leak.go.mod`:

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

The `go.sum` copy is in `01-lbwatcher-leak.go.sum`, 8 lines.

## Environment Variables

```bash
export GO111MODULE=on
export GOPROXY=https://goproxy.cn,direct
export GOSUMDB=off
export GOFLAGS=-mod=mod
export PATH=/usr/local/go-versions/go1.22.9/bin:$PATH
```

`GOSUMDB=off` is required: the target versions are 2017 pseudo-versions whose hashes the checksum database cannot verify.

## Known Operational Issues

- `go get <module>@<12-char sha>` falls back to a direct connection to `golang.org` for `golang.org/x/text` and `google.golang.org/genproto`, which fails on this machine's network. The full pseudo-version must be written by hand (shaped like `v0.0.0-20170731182057-09f6ed296fc6`, timestamp plus a 12-character sha prefix) for resolution to go through the proxy.
- The build working directory must not sit under `/tmp`. `/tmp` on this machine is cleaned periodically, and being wiped mid-build loses the dependency resolution state. The current working directories are `/home/xlm/grpctest` (fixed) and `/home/xlm/grpcbuggy` (defective).

## Source Snapshot Locations

```
/home/xlm/grpccases/leak/buggy/gopath/src/google.golang.org/grpc   defective build 39c8c386
/home/xlm/grpccases/leak/fixed/gopath/src/google.golang.org/grpc   fixed build 4e56696c
```

The `gopath` segment in the two-level path is a leftover from downloading in the earlier GOPATH layout; the actual build now uses module mode, so the name does not affect results and it was not renamed when archiving.
