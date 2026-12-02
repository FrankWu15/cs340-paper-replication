#!/usr/bin/env bash
# User-local installation of the two exact personal toolchains; no sudo needed.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/xu_env.sh"
case "${1:-}" in
  -h|--help)
    cat <<EOF
Semliii / Xu Ruxuan (1240011357): personal experiment setup

Usage: bash scripts/00_provision_linux.sh --personal
       bash scripts/xu_setup.sh

Installs the exact Linux x86_64 toolchains for these cases:
  Go $XU_GO_BOLT_VERSION: BoltDB #341 and beginTx lock leak
  Go $XU_GO_GRPC_VERSION: gRPC #1424 (including the observation probe) and #1546

Prerequisites: bash curl tar unzip patch python3 gcc make git timeout sha256sum
Install directory: $XU_TOOLS_DIR (override with XU_TOOLS_DIR)
Downloads are SHA-256 checked; no sudo or global Go/profile changes are needed.
Next: bash scripts/xu_run.sh check
      bash scripts/xu_run.sh all
See docs/SEMLIII-README.md for dependencies, outputs and the reference environment.
EOF
    exit 0 ;;
  '') [ "$#" = 0 ] || { echo 'Unexpected empty argument' >&2; exit 2; } ;;
  *) echo 'Usage: bash scripts/xu_setup.sh [--help]' >&2; exit 2 ;;
esac
unset GOROOT
[[ "$(uname -s)/$(uname -m)" == Linux/x86_64 ]] || { echo 'Requires Linux x86_64' >&2; exit 4; }
for tool in bash curl tar unzip patch python3 gcc make git timeout sha256sum; do
  command -v "$tool" >/dev/null || { echo "Missing $tool; use scripts/xu.Dockerfile or install this prerequisite (see docs/SEMLIII-README.md)" >&2; exit 4; }
done
mkdir -p "$XU_TOOLS_DIR"
install_go() {
  local version="$1" digest="$2" target="$XU_TOOLS_DIR/go$1" tmp
  if [ -x "$target/bin/go" ]; then
    xu_require_go "$target/bin/go" "$version"
    return
  fi
  [ ! -e "$target" ] || { echo "Incomplete toolchain: $target (move it aside before retrying)" >&2; return 4; }
  tmp=$(mktemp -d "$XU_TOOLS_DIR/.download.XXXXXX")
  if ! curl -fSL --retry 2 --connect-timeout 15 --max-time 300 \
      "${XU_GO_DOWNLOAD_BASE:-https://go.dev/dl}/go${version}.linux-amd64.tar.gz" -o "$tmp/go.tgz"; then
    rm -rf -- "$tmp"; return 4
  fi
  if ! (cd "$tmp" && printf '%s  go.tgz\n' "$digest" | sha256sum -c -); then
    rm -rf -- "$tmp"; return 4
  fi
  tar -xzf "$tmp/go.tgz" -C "$tmp"
  mv "$tmp/go" "$target"
  rm -rf -- "$tmp"
  xu_require_go "$target/bin/go" "$version"
}
install_go "$XU_GO_BOLT_VERSION" "$XU_GO_BOLT_SHA256"
install_go "$XU_GO_GRPC_VERSION" "$XU_GO_GRPC_SHA256"
echo "Ready: Go $XU_GO_BOLT_VERSION + $XU_GO_GRPC_VERSION in $XU_TOOLS_DIR"
echo 'Next: bash scripts/xu_run.sh all (see docs/SEMLIII-README.md for the pinned container path)'
