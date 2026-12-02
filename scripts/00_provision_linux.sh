#!/usr/bin/env bash
# CS340 P4 one-shot provisioning of the reproduction machine (Ubuntu 18.04 / bionic)
#
# Covers the 12 steps tabulated in section 3 of docs/ENVIRONMENT.md; every step is idempotent and re-runnable.
# No personal paths anywhere: install locations, mirrors and versions are all overridable by environment variables.
#
# Usage (inside the VM):
#   bash scripts/00_provision_linux.sh --personal          # Semliii: Go 1.6.4/1.22.9, no sudo
#   bash scripts/00_provision_linux.sh --personal --help   # personal requirements and usage
#   sudo bash scripts/00_provision_linux.sh                 # the 12 system-level steps
#   sudo bash scripts/00_provision_linux.sh --with-repos    # also fetch the 6 upstream repos and pin their commits
#   sudo bash scripts/00_provision_linux.sh --report-only   # only rewrite the environment report
#
# Overridable variables:
#   GO_LEGACY_VER=1.10.8      GO_MODERN_VER=1.27.3
#   GO_LEGACY_DIR=/usr/local/go1.10.8   GO_MODERN_DIR=/usr/local/go
#   GO_DL_BASE=https://golang.google.cn/dl     (falls back to https://go.dev/dl on failure)
#   APT_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/ubuntu
#   FORCE_OS=1                continue even on a non-bionic distribution
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/.." && pwd)"
if [ "${1:-}" = --personal ]; then
  shift
  exec bash "$HERE/xu_setup.sh" "$@"
fi
REPORT="$PROJECT/results/out/linux_env_report.md"

GO_LEGACY_VER="${GO_LEGACY_VER:-1.10.8}"
GO_MODERN_VER="${GO_MODERN_VER:-1.27.3}"
GO_LEGACY_DIR="${GO_LEGACY_DIR:-/usr/local/go${GO_LEGACY_VER}}"
GO_MODERN_DIR="${GO_MODERN_DIR:-/usr/local/go}"
GO_DL_BASE="${GO_DL_BASE:-https://golang.google.cn/dl}"
APT_MIRROR="${APT_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/ubuntu}"

WITH_REPOS="${WITH_REPOS:-0}"
REPORT_ONLY=0

for arg in "$@"; do
  case "$arg" in
    --with-repos)  WITH_REPOS=1 ;;
    --report-only) REPORT_ONLY=1 ;;
    -h|--help)
      sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "unknown argument: $arg (available: --personal / --with-repos / --report-only / --help)" >&2; exit 2 ;;
  esac
done

step() { printf '\n[%2d/12] %s\n' "$1" "$2"; }
need_root() { [ "$(id -u)" = 0 ] || { echo "root required: sudo bash $0" >&2; exit 3; }; }

# ---------------------------------------------------------------- environment report
write_report() {
  mkdir -p "$(dirname "$REPORT")"
  {
    echo "# Linux environment report (generated)"
    echo
    echo "Generated (UTC): $(date -u '+%Y-%m-%d %H:%M:%S')"
    echo
    echo "| Item | Value |"
    echo "|---|---|"
    echo "| Distribution | $(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-unknown}") |"
    echo "| Kernel | $(uname -r) |"
    echo "| Architecture | $(uname -m) |"
    echo "| cgroup | $(stat -fc %T /sys/fs/cgroup 2>/dev/null || echo unknown) (tmpfs = v1) |"
    echo "| iptables | $(iptables --version 2>/dev/null || echo not installed) |"
    echo "| CPU cores | $(nproc) |"
    echo "| Memory | $(free -g 2>/dev/null | awk '/^Mem/{print $2" GB"}') |"
    echo "| gcc | $(gcc --version 2>/dev/null | head -1 || echo not installed) |"
    echo "| Go ${GO_LEGACY_VER} | $("$GO_LEGACY_DIR/bin/go" version 2>/dev/null || echo not installed) |"
    echo "| Go ${GO_MODERN_VER} | $("$GO_MODERN_DIR/bin/go" version 2>/dev/null || echo not installed) |"
    echo "| vm.max_map_count | $(sysctl -n vm.max_map_count 2>/dev/null || echo unknown) |"
    echo "| fs.file-max | $(sysctl -n fs.file-max 2>/dev/null || echo unknown) |"
    echo "| nofile limit | $(ulimit -Hn) |"
    echo "| Time zone | $(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo unknown) |"
    echo
    echo "The paper does not report its experimental environment (see section 0 of docs/ENVIRONMENT.md); this report"
    echo "is the set of numbers to cite in threats to validity."
  } > "$REPORT"
  echo "  -> $REPORT"
}

if [ "$REPORT_ONLY" = 1 ]; then
  write_report
  exit 0
fi

need_root

# ---------------------------------------------------------------- 1 distribution check
step 1 "check the distribution"
# shellcheck disable=SC1091
. /etc/os-release
CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"
if [ "$CODENAME" != "bionic" ] && [ "${FORCE_OS:-0}" != "1" ]; then
  echo "  this is ${PRETTY_NAME:-unknown} (codename=${CODENAME:-empty}), not bionic." >&2
  echo "  docs/ENVIRONMENT.md requires Ubuntu 18.04: cgroup v1 + iptables legacy are the prerequisites for old Docker/K8s." >&2
  echo "  to continue on another distribution anyway, rerun with FORCE_OS=1." >&2
  exit 4
fi
echo "  ok: ${PRETTY_NAME:-$CODENAME}"

# ---------------------------------------------------------------- 2 apt sources
step 2 "point apt at a mirror ($APT_MIRROR)"
SRC=/etc/apt/sources.list
if grep -q "$APT_MIRROR" "$SRC" 2>/dev/null; then
  echo "  already on that mirror, skipping"
else
  cp -a "$SRC" "$SRC.bak.$(date +%Y%m%d%H%M%S)"
  sed -i -E "s#https?://(archive|security)\.ubuntu\.com/ubuntu#${APT_MIRROR}#g" "$SRC"
  echo "  sources rewritten (original backed up as $SRC.bak.*)"
fi
apt-get update -qq

# ---------------------------------------------------------------- 3 packages
step 3 "install build-essential / git / gdb / strace and friends"
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  build-essential git curl ca-certificates gdb strace sysstat pkg-config libc6-dev \
  jq unzip less >/dev/null
echo "  ok"

# ---------------------------------------------------------------- 4/5 Go toolchains
install_go() {  # $1=version $2=install dir
  local ver="$1" dir="$2" url tmp
  if [ -x "$dir/bin/go" ] && "$dir/bin/go" version 2>/dev/null | grep -q "go${ver}"; then
    echo "  go${ver} already present at $dir, skipping"
    return 0
  fi
  tmp="$(mktemp)"
  for base in "$GO_DL_BASE" "https://go.dev/dl"; do
    url="${base%/}/go${ver}.linux-amd64.tar.gz"
    echo "  downloading $url"
    if curl -fSL --retry 3 --connect-timeout 15 -o "$tmp" "$url"; then
      break
    fi
    url=""
  done
  if [ -z "$url" ]; then
    echo "  download failed: neither mirror served go${ver} (point GO_DL_BASE at an internal mirror first)" >&2
    rm -f "$tmp"; return 1
  fi
  # the target dir exists but holds another version: rename it aside for the record instead of deleting it
  if [ -e "$dir" ]; then
    mv "$dir" "$dir.bak.$(date +%Y%m%d%H%M%S)"
  fi
  mkdir -p "$dir"
  tar -C "$dir" --strip-components=1 -xzf "$tmp"
  rm -f "$tmp"
  echo "  -> $("$dir/bin/go" version)"
}

step 4 "install Go ${GO_LEGACY_VER} (the original toolchain for 2018 code) -> $GO_LEGACY_DIR"
install_go "$GO_LEGACY_VER" "$GO_LEGACY_DIR"

step 5 "install Go ${GO_MODERN_VER} (goast / modern comparison) -> $GO_MODERN_DIR"
install_go "$GO_MODERN_VER" "$GO_MODERN_DIR"

# ---------------------------------------------------------------- 6 version switching
step 6 "write /etc/profile.d/go-repro.sh (switch between go110 / go127)"
cat > /etc/profile.d/go-repro.sh <<EOF
# CS340 P4 -- Go version switching (generated by scripts/00_provision_linux.sh)
export GOPATH="\${GOPATH:-\$HOME/gopath}"
export PATH="$GO_MODERN_DIR/bin:\$GOPATH/bin:\$PATH"
go110() { export GOROOT="$GO_LEGACY_DIR" GO111MODULE=off; export PATH="\$GOROOT/bin:\$GOPATH/bin:\$PATH"; }
go127() { export GOROOT="$GO_MODERN_DIR" GO111MODULE=on; export PATH="\$GOROOT/bin:\$GOPATH/bin:\$PATH"; }
EOF
chmod 0644 /etc/profile.d/go-repro.sh
echo "  in a new shell, go110 / go127 switch the toolchain"

# ---------------------------------------------------------------- 7 sysctl
step 7 "sysctl: vm.max_map_count / fs.file-max"
cat > /etc/sysctl.d/90-cs340-repro.conf <<'EOF'
# mmap and fd requirements of etcd / CockroachDB (CS340 P4)
vm.max_map_count = 262144
fs.file-max = 1048576
EOF
sysctl --system >/dev/null
echo "  ok"

# ---------------------------------------------------------------- 8 nofile
step 8 "raise the nofile limit"
cat > /etc/security/limits.d/90-cs340-repro.conf <<'EOF'
# concurrent experiments open a large number of fds in bursts (CS340 P4)
*     soft  nofile  1048576
*     hard  nofile  1048576
root  soft  nofile  1048576
root  hard  nofile  1048576
EOF
echo "  ok (takes effect after logging in again)"

# ---------------------------------------------------------------- 9 time zone
step 9 "set the time zone to UTC"
timedatectl set-timezone UTC
echo "  ok: $(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)"

# ---------------------------------------------------------------- 10 auto upgrades
step 10 "disable unattended-upgrades / apt-daily"
systemctl disable --now unattended-upgrades.service >/dev/null 2>&1 || true
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
echo "  ok (an overnight kernel upgrade can no longer break the environment)"

# ---------------------------------------------------------------- 11 time sync
step 11 "enable VMware time sync"
if command -v vmware-toolbox-cmd >/dev/null 2>&1; then
  vmware-toolbox-cmd timesync enable || true
  echo "  ok"
else
  echo "  open-vm-tools not detected, skipping: install it with apt-get install -y open-vm-tools, then run"
  echo "    vmware-toolbox-cmd timesync enable"
fi

# ---------------------------------------------------------------- 12 report
step 12 "emit the environment report"
write_report

# ---------------------------------------------------------------- optional: upstream repos
if [ "$WITH_REPOS" = 1 ]; then
  echo
  echo "[repos] fetch the 6 upstream repositories and pin their commits (make setup)"
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    sudo -u "$SUDO_USER" -H bash -lc "cd '$PROJECT' && make setup"
  else
    ( cd "$PROJECT" && make setup )
  fi
fi

cat <<'EOF'

Done. Two manual follow-ups remain (section 6 of docs/ENVIRONMENT.md):
  1. take snapshot 01-base-ready of this machine in VMware
  2. run the acceptance commands in section 5 of docs/ENVIRONMENT.md one by one
EOF
