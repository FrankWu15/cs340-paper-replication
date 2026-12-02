#!/usr/bin/env bash
# code/harness/run.sh —— 修正版（替换仓库里现有的同名文件）
#
# 修的是什么：原版假设仓库还是旧的 repro/ 布局（source repro/scripts/_paths.sh、
# 调 repro/scripts/*.py、产物写 repro/out），而统一布局后：
#   * 分析脚本在 code/analysis/，驱动脚本在 code/harness/，goast 在 code/tools/goast
#   * repro/ 已被 .gitignore 屏蔽，新克隆的仓库里根本不存在 → 原版第一步就挂
#   * python 脚本以 __file__ 推导 PROJECT，本身是 OK 的；但 check_pins.py 的锁文件
#     路径写死成 <repo>/repo.lock.tsv，而受版本管理的锁文件在 data/repo.lock.tsv
#
# 本版原则：
#   1. 不依赖 _paths.sh（它在 code/harness 与 code/analysis 各有一份，REPRO_DIR 会解析成
#      code/，导致默认产物目录跑到 code/data，与仓库里真实的 data/ 冲突）
#   2. 所有路径以仓库根为锚，可用环境变量或 local.env 覆盖，不写死绝对路径
#   3. 每个 python 脚本都显式传参，不吃它们各自过时的默认值
#
# 用法：
#   ./run.sh help
#   ./run.sh setup-repos
#   ./run.sh check-pins
#   ./run.sh doctor        # 打印每个脚本的 --help，用来核对 CLI 有没有在重构中改过
#
# 可用环境变量：REPO_ROOT LOG_DIR OUT_DIR DATA_DIR BIN_DIR GO_MODERN GO_LEGACY PYTHON UNTIL

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # code/harness
CODE="$(cd "$HERE/.." && pwd)"                          # code
PROJECT="$(cd "$CODE/.." && pwd)"                       # 仓库根
ANALYSIS="$CODE/analysis"

# ---- 可选的本机配置（模板是 code/harness/local.env；个人覆盖写 *.local.env，已被忽略）----
for f in "$HERE/local.env" "$HERE"/*.local.env; do
  [[ -f "$f" ]] && { set -a; source "$f"; set +a; }
done 2>/dev/null

# ---- 上游仓库目录：环境变量 > 项目根下的常见目录名 ----
if [[ -z "${REPO_ROOT:-}" ]]; then
  for cand in 6app repos upstream-repos src; do
    [[ -d "$PROJECT/$cand" ]] && REPO_ROOT="$PROJECT/$cand" && break
  done
fi
MISSING_REPOS=0
if [[ -z "${REPO_ROOT:-}" ]]; then
  REPO_ROOT="$PROJECT/6app"
  MISSING_REPOS=1
fi
need_repos() {
  [[ "$MISSING_REPOS" == "0" ]] && return 0
  echo "[!] 找不到上游仓库目录：先在项目根放 6app/ 或 repos/，或设置 REPO_ROOT" >&2
  echo "    缺仓库时先跑: ./run.sh setup-repos" >&2
  exit 1
}

# ---- 产物目录：统一到仓库已有的目录结构 ----
OUT_DIR="${OUT_DIR:-$PROJECT/results/out}"
LOG_DIR="${LOG_DIR:-$OUT_DIR/logs}"
DATA_DIR="${DATA_DIR:-$PROJECT/data}"
BIN_DIR="${BIN_DIR:-$PROJECT/bin}"
ARTIFACT="${ARTIFACT:-$PROJECT/go-concurrency-bugs-master}"
UNTIL="${UNTIL:-2018-05-21}"
mkdir -p "$OUT_DIR" "$LOG_DIR" "$BIN_DIR"

export REPO_ROOT OUT_DIR LOG_DIR DATA_DIR BIN_DIR ARTIFACT PROJECT_DIR="$PROJECT"

# ---- Python ----
if [[ -n "${PYTHON:-}" ]]; then
  PY="$PYTHON"
else
  PY=""
  # 注意：Windows 的 WindowsApps 目录下有个 python3 存根，能 command -v 找到但执行无输出，
  # 必须用 --version 的实际输出判断，不能只看 command -v。
  for _c in python3 python; do
    if [[ -n "$("$_c" --version 2>/dev/null)" ]]; then PY="$_c"; break; fi
  done
  if [[ -z "$PY" ]]; then
    echo "[x] 找不到可用的 python3 / python：请安装 Python 3，或设置 PYTHON=/path/to/python" >&2
    exit 1
  fi
fi

# ---- Go ----
if [[ -z "${GO_MODERN:-}" ]]; then GO_MODERN="$(command -v go 2>/dev/null || true)"; fi
GO_LEGACY="${GO_LEGACY:-}"
GOAST="$BIN_DIR/goast"
[[ "$(uname -s)" == MINGW* || "$(uname -s)" == MSYS* || "$(uname -s)" == CYGWIN* ]] && GOAST="$BIN_DIR/goast.exe"

APPS=(boltdb etcd grpc-go docker cockroachdb kubernetes)

usage() {
  cat <<'EOF'
构建 / 运行入口（统一布局版）

  ./run.sh help                 显示本说明
  ./run.sh setup-repos          克隆 6 个上游仓库并钉到论文 commit（约 430MB）
  ./run.sh check-pins           校验 6 仓是否停在 data/repo.lock.tsv 记录的 commit
  ./run.sh parse                官方 artifact -> data/bug_table_*.csv、bugs_master.csv
  ./run.sh env-report           环境与快照汇总 -> results/out/p0_env_report.md
  ./run.sh goast                编译 Go AST 统计器 -> bin/goast
  ./run.sh mine                 P1 关键词挖掘（6 个仓库）
  ./run.sh static               P2 静态原语统计（需先 goast）
  ./run.sh compare              P2 与论文 Table 2/4 逐格对照
  ./run.sh static-all           static + compare
  ./run.sh feasibility          P4 前置：41 条目标 bug 可行性表
  ./run.sh audit                bug 表一致性审计
  ./run.sh test                 冒烟测试：check-pins + parse
  ./run.sh doctor               打印各脚本 --help，核对 CLI 参数

当前解析出的路径（换机器请用环境变量覆盖，不要改脚本）：
EOF
  printf '  PROJECT   %s\n  REPO_ROOT %s\n  DATA_DIR  %s\n  OUT_DIR   %s\n  LOG_DIR   %s\n  BIN_DIR   %s\n' \
    "$PROJECT" "$REPO_ROOT" "$DATA_DIR" "$OUT_DIR" "$LOG_DIR" "$BIN_DIR"
}

case "${1:-help}" in
  help|-h|--help) usage ;;

  setup-repos)
    bash "$HERE/00_setup_repos.sh" || exit 1
    echo
    bash "$HERE/00_pin_exact.sh" || exit 1
    echo
    echo "[i] 克隆与钉版完成。接着跑: ./run.sh check-pins"
    ;;

  check-pins)
    need_repos
    # 前置：check_pins.py 的锁文件路径需指向 data/repo.lock.tsv，见文末补丁
    "$PY" "$ANALYSIS/check_pins.py" || exit 1
    ;;

  parse)
    # 注意：该脚本的 --outdir 默认值是 code/data（统一布局前遗留），必须显式指到仓库根的 data/
    "$PY" "$ANALYSIS/00_parse_artifact.py" --artifact "$ARTIFACT" --outdir "$DATA_DIR" || exit 1
    echo "[ok] $DATA_DIR 下的 bug_table_*.csv、bugs_master.csv"
    ;;

  env-report)
    "$PY" "$ANALYSIS/00_env_report.py" \
      --tsv "$LOG_DIR/repos.tsv" \
      --out "$OUT_DIR/p0_env_report.md" || exit 1
    echo "[ok] $OUT_DIR/p0_env_report.md"
    ;;

  goast)
    if [[ -z "$GO_MODERN" ]]; then
      echo "[x] 未找到 go：请把 go 放进 PATH，或在 code/harness/local.env 里设置 GO_MODERN" >&2
      exit 1
    fi
    # goast 是独立小模块（code/tools/goast/go.mod），必须在它自己的目录里 build，
    # 在 code/ 下 build 会报 "cannot find main module"（旧版正是这么挂的）
    ( cd "$CODE/tools/goast" && "$GO_MODERN" build -o "$GOAST" . ) && echo "[ok] $GOAST"
    ;;

  mine)
    need_repos
    for app in "${APPS[@]}"; do
      echo "=== $app ==="
      "$PY" "$ANALYSIS/01_mine_commits.py" \
        --repo "$REPO_ROOT/$app" --app "$app" --until "$UNTIL" \
        --out "$OUT_DIR/commits_${app}.csv" --calibrate || echo "[!] $app 失败"
    done
    ;;

  static)
    need_repos
    [[ -x "$GOAST" ]] || { echo "[x] 先跑 ./run.sh goast"; exit 1; }
    for app in "${APPS[@]}"; do
      echo "=== $app ==="
      "$PY" "$ANALYSIS/02_static_metrics.py" \
        --repo "$REPO_ROOT/$app" --app "$app" --goast-cmd "$GOAST" \
        --out "$OUT_DIR/static_${app}.json" || echo "[!] $app 失败"
    done
    ;;

  compare)
    "$PY" "$ANALYSIS/03_compare_paper.py" \
      --static-dir "$OUT_DIR" --out "$OUT_DIR/table2_table4_compare.md" || exit 1
    echo "[ok] $OUT_DIR/table2_table4_compare.md"
    ;;

  static-all) bash "$0" static && bash "$0" compare ;;

  feasibility)
    need_repos
    "$PY" "$ANALYSIS/06_feasibility.py" \
      --bugs "$DATA_DIR/bugs_master.csv" \
      --artifact "$ARTIFACT" \
      --repos "$REPO_ROOT" \
      --commits-dir "$OUT_DIR" \
      --out-data "$DATA_DIR/feasibility_44.csv" \
      --out-report "$OUT_DIR/p4_feasibility_report.md" || exit 1
    ;;

  audit)
    "$PY" "$ANALYSIS/07_audit_bug_table.py" \
      --data-dir "$DATA_DIR" --report "$OUT_DIR/bug_table_audit.md" || exit 1
    echo "[ok] $OUT_DIR/bug_table_audit.md"
    ;;

  test)
    "$PY" "$ANALYSIS/check_pins.py" || exit 1
    "$PY" "$ANALYSIS/00_parse_artifact.py" --artifact "$ARTIFACT" --outdir "$DATA_DIR" || exit 1
    echo "[ok] 冒烟测试通过"
    ;;

  doctor)
    for s in check_pins 00_parse_artifact 00_env_report 01_mine_commits 02_static_metrics \
             03_compare_paper 06_feasibility 07_audit_bug_table; do
      echo "=== $s.py ==="
      "$PY" "$ANALYSIS/$s.py" --help 2>&1 | head -20
      echo
    done
    ;;

  *)
    echo "[x] 未知目标: $1" >&2
    usage
    exit 1
    ;;
esac

# ============================================================================
# 配套的两个小补丁（各 1–3 行，否则 check-pins / audit 仍会读错路径）
#
# code/analysis/check_pins.py 第 ~17 行：
#   - LOCK = PROJECT / "repo.lock.tsv"
#   + LOCK = PROJECT / "data" / "repo.lock.tsv"
#   + if not LOCK.exists():
#   +     LOCK = PROJECT / "repo.lock.tsv"      # 兼容旧的根级锁文件
#
# code/analysis/07_audit_bug_table.py 的 argparse 默认值（用 run.sh 时已被显式传参覆盖，
# 但单独调用时仍写死旧布局，建议一并改）：
#   - ap.add_argument("--data-dir", default="repro/data")
#   + ap.add_argument("--data-dir", default=str(PROJECT / "data"))
#   - ap.add_argument("--report", default="repro/out/bug_table_audit.md")
#   + ap.add_argument("--report", default=str(PROJECT / "results" / "out" / "bug_table_audit.md"))
#
# code/harness/Makefile 里两处旧路径同样要改（否则 make clean / make env-report 打偏）：
#   - 	@$(RUN) env-report        # run.sh 内部已改为写 results/out
#   - 	@rm -f repro/out/*.json repro/out/commits_*.csv
#   + 	@rm -f $(PROJECT)/results/out/*.json $(PROJECT)/results/out/commits_*.csv
# 更省事的做法：直接删掉根 .gitignore 里的 "/Makefile" 一行，用仓库根新给的 Makefile 当入口。
# ============================================================================
