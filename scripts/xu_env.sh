#!/usr/bin/env bash
# Shared only by Semliii's entry points. No global Go configuration is changed.
XU_PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$XU_PROJECT/scripts/xu_environment.lock"
XU_TOOLS_DIR="${XU_TOOLS_DIR:-$XU_PROJECT/.xu-tools}"
GO1424="${GO1424:-${XU_GO_GRPC:-$XU_TOOLS_DIR/go${XU_GO_GRPC_VERSION}/bin/go}}"
GO1546="${GO1546:-$GO1424}"
XU_GO_BOLT="${XU_GO_BOLT:-$XU_TOOLS_DIR/go${XU_GO_BOLT_VERSION}/bin/go}"
export XU_PROJECT XU_TOOLS_DIR XU_GO_BOLT GO1424 GO1546

xu_go_root() {
  local resolved
  resolved=$(readlink -f -- "$1") || return 4
  dirname "$(dirname "$resolved")"
}

xu_require_go() {
  local exe="$1" version="$2" actual goroot
  [ -x "$exe" ] || {
    echo "Missing Go $version: $exe; run bash scripts/00_provision_linux.sh --personal" >&2
    return 4
  }
  goroot=$(xu_go_root "$exe") || return 4
  # Go 1.6 cannot infer GOROOT when installed outside /usr/local/go.
  actual=$(GOROOT="$goroot" "$exe" version 2>/dev/null) || {
    echo "Missing Go $version: $exe; run bash scripts/00_provision_linux.sh --personal" >&2
    return 4
  }
  if [ "$actual" != "go version go${version} linux/amd64" ]; then
    echo "Expected Go $version linux/amd64, got: $actual" >&2
    return 4
  fi
}
