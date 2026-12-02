#!/bin/bash
# Entry point for reproducing Table 3: build -> start server/client -> pprof sampling -> parse
# Requires: Linux x86_64, ss, curl, python3; the Go side uses grpc-go f6692351
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${1:?usage: run.sh <grpc-go 2018 source dir>}
LABEL=${2:-life_sync}
CONC=${3:-1}
DUR=${4:-35}

echo "== 1. Build =="
cd "$SRC"
GOFLAGS=-mod=mod GOPROXY=https://goproxy.cn,direct GOSUMDB=off \
  GOOS=linux GOARCH=amd64 CGO_ENABLED=0 \
  go build -o /tmp/bench_server_clean ./benchmark/server
GOFLAGS=-mod=mod GOPROXY=https://goproxy.cn,direct GOSUMDB=off \
  GOOS=linux GOARCH=amd64 CGO_ENABLED=0 \
  go build -o /tmp/bench_client ./benchmark/client

echo "== 2. Sampling (100 rounds x 300ms) =="
BIN=/tmp/bench_server_clean bash "$HERE/../../run_table3_life.sh" "$LABEL" "$CONC" "$DUR" 100 0.3

echo "== 3. Parse =="
python3 "$HERE/../../parse_life.py" "$HOME/repro-1121/table3" "$LABEL" 30.9 "$DUR"
