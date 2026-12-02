#!/usr/bin/env bash
# CS340 P4 复现机一键部署（Ubuntu 18.04 / bionic）
#
# 对应 docs/ENVIRONMENT.md 第 3 节表格里的 12 步；每步都幂等，可重复执行。
# 不含任何个人路径：所有安装位置、镜像、版本都可用环境变量覆盖。
#
# 用法（在 VM 内）：
#   sudo bash scripts/00_provision_linux.sh                 # 系统级 12 步
#   sudo bash scripts/00_provision_linux.sh --with-repos    # 顺带拉 6 个上游仓并对齐 commit
#   sudo bash scripts/00_provision_linux.sh --report-only   # 只重写环境报告
#
# 可覆盖变量：
#   GO_LEGACY_VER=1.10.8      GO_MODERN_VER=1.27.3
#   GO_LEGACY_DIR=/usr/local/go1.10.8   GO_MODERN_DIR=/usr/local/go
#   GO_DL_BASE=https://golang.google.cn/dl     （失败时自动回退 https://go.dev/dl）
#   APT_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/ubuntu
#   FORCE_OS=1                非 bionic 也继续
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/.." && pwd)"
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
    *) echo "未知参数：$arg（可用 --with-repos / --report-only / --help）" >&2; exit 2 ;;
  esac
done

step() { printf '\n[%2d/12] %s\n' "$1" "$2"; }
need_root() { [ "$(id -u)" = 0 ] || { echo "需要 root：sudo bash $0" >&2; exit 3; }; }

# ---------------------------------------------------------------- 环境报告
write_report() {
  mkdir -p "$(dirname "$REPORT")"
  {
    echo "# Linux 环境报告（自动生成）"
    echo
    echo "生成时间（UTC）：$(date -u '+%Y-%m-%d %H:%M:%S')"
    echo
    echo "| 项 | 值 |"
    echo "|---|---|"
    echo "| 发行版 | $(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-未知}") |"
    echo "| 内核 | $(uname -r) |"
    echo "| 架构 | $(uname -m) |"
    echo "| cgroup | $(stat -fc %T /sys/fs/cgroup 2>/dev/null || echo 未知)（tmpfs = v1） |"
    echo "| iptables | $(iptables --version 2>/dev/null || echo 未安装) |"
    echo "| CPU 核数 | $(nproc) |"
    echo "| 内存 | $(free -g 2>/dev/null | awk '/^Mem/{print $2" GB"}') |"
    echo "| gcc | $(gcc --version 2>/dev/null | head -1 || echo 未安装) |"
    echo "| Go ${GO_LEGACY_VER} | $("$GO_LEGACY_DIR/bin/go" version 2>/dev/null || echo 未安装) |"
    echo "| Go ${GO_MODERN_VER} | $("$GO_MODERN_DIR/bin/go" version 2>/dev/null || echo 未安装) |"
    echo "| vm.max_map_count | $(sysctl -n vm.max_map_count 2>/dev/null || echo 未知) |"
    echo "| fs.file-max | $(sysctl -n fs.file-max 2>/dev/null || echo 未知) |"
    echo "| nofile 上限 | $(ulimit -Hn) |"
    echo "| 时区 | $(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo 未知) |"
    echo
    echo "论文没有报告实验环境（见 docs/ENVIRONMENT.md 第 0 节），本报告即 threats to validity 里需要引用的那组数字。"
  } > "$REPORT"
  echo "  -> $REPORT"
}

if [ "$REPORT_ONLY" = 1 ]; then
  write_report
  exit 0
fi

need_root

# ---------------------------------------------------------------- 1 发行版校验
step 1 "校验发行版"
# shellcheck disable=SC1091
. /etc/os-release
CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"
if [ "$CODENAME" != "bionic" ] && [ "${FORCE_OS:-0}" != "1" ]; then
  echo "  当前是 ${PRETTY_NAME:-未知}（codename=${CODENAME:-空}），不是 bionic。" >&2
  echo "  docs/ENVIRONMENT.md 要求 Ubuntu 18.04：cgroup v1 + iptables legacy 是老 Docker/K8s 的前提。" >&2
  echo "  确认要在别的发行版上继续，加 FORCE_OS=1 重跑。" >&2
  exit 4
fi
echo "  ok: ${PRETTY_NAME:-$CODENAME}"

# ---------------------------------------------------------------- 2 apt 源
step 2 "apt 源换镜像（$APT_MIRROR）"
SRC=/etc/apt/sources.list
if grep -q "$APT_MIRROR" "$SRC" 2>/dev/null; then
  echo "  已是该镜像，跳过"
else
  cp -a "$SRC" "$SRC.bak.$(date +%Y%m%d%H%M%S)"
  sed -i -E "s#https?://(archive|security)\.ubuntu\.com/ubuntu#${APT_MIRROR}#g" "$SRC"
  echo "  已改源（原文件已备份为 $SRC.bak.*）"
fi
apt-get update -qq

# ---------------------------------------------------------------- 3 依赖包
step 3 "安装 build-essential / git / gdb / strace 等"
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  build-essential git curl ca-certificates gdb strace sysstat pkg-config libc6-dev \
  jq unzip less >/dev/null
echo "  ok"

# ---------------------------------------------------------------- 4/5 Go 工具链
install_go() {  # $1=版本 $2=安装目录
  local ver="$1" dir="$2" url tmp
  if [ -x "$dir/bin/go" ] && "$dir/bin/go" version 2>/dev/null | grep -q "go${ver}"; then
    echo "  已有 go${ver} -> $dir，跳过"
    return 0
  fi
  tmp="$(mktemp)"
  for base in "$GO_DL_BASE" "https://go.dev/dl"; do
    url="${base%/}/go${ver}.linux-amd64.tar.gz"
    echo "  下载 $url"
    if curl -fSL --retry 3 --connect-timeout 15 -o "$tmp" "$url"; then
      break
    fi
    url=""
  done
  if [ -z "$url" ]; then
    echo "  下载失败：两个镜像都没取到 go${ver}（可先用 GO_DL_BASE 指定内网镜像）" >&2
    rm -f "$tmp"; return 1
  fi
  # 目标目录已存在但不是我们要的版本：改名留档，不直接删
  if [ -e "$dir" ]; then
    mv "$dir" "$dir.bak.$(date +%Y%m%d%H%M%S)"
  fi
  mkdir -p "$dir"
  tar -C "$dir" --strip-components=1 -xzf "$tmp"
  rm -f "$tmp"
  echo "  -> $("$dir/bin/go" version)"
}

step 4 "安装 Go ${GO_LEGACY_VER}（2018 年代码的原始工具链）→ $GO_LEGACY_DIR"
install_go "$GO_LEGACY_VER" "$GO_LEGACY_DIR"

step 5 "安装 Go ${GO_MODERN_VER}（goast / 现代对照）→ $GO_MODERN_DIR"
install_go "$GO_MODERN_VER" "$GO_MODERN_DIR"

# ---------------------------------------------------------------- 6 版本切换
step 6 "写 /etc/profile.d/go-repro.sh（go110 / go127 切换）"
cat > /etc/profile.d/go-repro.sh <<EOF
# CS340 P4 —— Go 版本切换（由 scripts/00_provision_linux.sh 生成）
export GOPATH="\${GOPATH:-\$HOME/gopath}"
export PATH="$GO_MODERN_DIR/bin:\$GOPATH/bin:\$PATH"
go110() { export GOROOT="$GO_LEGACY_DIR" GO111MODULE=off; export PATH="\$GOROOT/bin:\$GOPATH/bin:\$PATH"; }
go127() { export GOROOT="$GO_MODERN_DIR" GO111MODULE=on; export PATH="\$GOROOT/bin:\$GOPATH/bin:\$PATH"; }
EOF
chmod 0644 /etc/profile.d/go-repro.sh
echo "  新开一个 shell 后可用 go110 / go127 切换"

# ---------------------------------------------------------------- 7 sysctl
step 7 "sysctl：vm.max_map_count / fs.file-max"
cat > /etc/sysctl.d/90-cs340-repro.conf <<'EOF'
# etcd / CockroachDB 的 mmap 与 fd 需求（CS340 P4）
vm.max_map_count = 262144
fs.file-max = 1048576
EOF
sysctl --system >/dev/null
echo "  ok"

# ---------------------------------------------------------------- 8 nofile
step 8 "提高 nofile 上限"
cat > /etc/security/limits.d/90-cs340-repro.conf <<'EOF'
# 并发实验会瞬间打开大量 fd（CS340 P4）
*     soft  nofile  1048576
*     hard  nofile  1048576
root  soft  nofile  1048576
root  hard  nofile  1048576
EOF
echo "  ok（需重新登录生效）"

# ---------------------------------------------------------------- 9 时区
step 9 "时区设为 UTC"
timedatectl set-timezone UTC
echo "  ok: $(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)"

# ---------------------------------------------------------------- 10 自动升级
step 10 "关闭 unattended-upgrades / apt-daily"
systemctl disable --now unattended-upgrades.service >/dev/null 2>&1 || true
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
echo "  ok（防止半夜升级内核把环境改坏）"

# ---------------------------------------------------------------- 11 时间同步
step 11 "启用 VMware 时间同步"
if command -v vmware-toolbox-cmd >/dev/null 2>&1; then
  vmware-toolbox-cmd timesync enable || true
  echo "  ok"
else
  echo "  未检测到 open-vm-tools，跳过：apt-get install -y open-vm-tools 后再执行"
  echo "    vmware-toolbox-cmd timesync enable"
fi

# ---------------------------------------------------------------- 12 报告
step 12 "输出环境报告"
write_report

# ---------------------------------------------------------------- 可选：上游仓
if [ "$WITH_REPOS" = 1 ]; then
  echo
  echo "[repos] 拉 6 个上游仓库并对齐 commit（make setup）"
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    sudo -u "$SUDO_USER" -H bash -lc "cd '$PROJECT' && make setup"
  else
    ( cd "$PROJECT" && make setup )
  fi
fi

cat <<'EOF'

完成。接下来手工两件事（docs/ENVIRONMENT.md 第 6 节）：
  1. 在 VMware 里给这台机打快照 01-base-ready
  2. 逐条跑 docs/ENVIRONMENT.md 第 5 节的验收命令
EOF
