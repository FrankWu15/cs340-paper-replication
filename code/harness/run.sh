#!/usr/bin/env bash
# code/harness/run.sh -- revised version (replacing the existing file of the same name)
#
# What it fixes: the original assumed the old repro/ layout (sourcing repro/scripts/_paths.sh,
# calling repro/scripts/*.py, writing artefacts to repro/out), but after the layout was unified:
#   * analysis scripts live in code/analysis/, drivers in code/harness/, goast in code/tools/goast
#   * repro/ is gitignored and simply does not exist in a fresh clone -> the original failed at step one
#   * the python scripts derive PROJECT from __file__, which is fine; but check_pins.py hard-codes
#     its lock-file path as <repo>/repo.lock.tsv while the versioned lock file is data/repo.lock.tsv
#
# Principles of this version:
#   1. Does not depend on _paths.sh (there is one in code/harness and one in code/analysis; REPRO_DIR would
#      resolve to code/, pushing default artefacts into code/data and colliding with the real data/)
#   2. All paths are anchored at the repository root, overridable via environment variables or local.env,
#      with no hard-coded absolute paths
#   3. Every python script gets explicit arguments instead of its own stale defaults
#
# Usage:
#   ./run.sh help
#   ./run.sh setup-repos
#   ./run.sh check-pins
#   ./run.sh doctor        # prints each script's --help, to check the CLIs did not change during restructuring
#
# Environment variables: REPO_ROOT LOG_DIR OUT_DIR DATA_DIR BIN_DIR GO_MODERN GO_LEGACY PYTHON UNTIL

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # code/harness
CODE="$(cd "$HERE/.." && pwd)"                          # code
PROJECT="$(cd "$CODE/.." && pwd)"                       # repository root
ANALYSIS="$CODE/analysis"

# ---- optional local configuration (template is code/harness/local.env; personal overrides as *.local.env, ignored) ----
for f in "$HERE/local.env" "$HERE"/*.local.env; do
  [[ -f "$f" ]] && { set -a; source "$f"; set +a; }
done 2>/dev/null

# ---- upstream repository directory: env var > common directory names under the project root ----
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
  echo "[!] no upstream repository directory: place 6app/ or repos/ under the project root, or set REPO_ROOT" >&2
  echo "    to fetch them first run: ./run.sh setup-repos" >&2
  exit 1
}

# ---- artefact directories: aligned with the repository's existing structure ----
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
  # NB: Windows' WindowsApps directory holds a python3 stub that command -v finds but that prints nothing when run,
  # so decide on the actual output of --version rather than command -v alone.
  for _c in python3 python; do
    if [[ -n "$("$_c" --version 2>/dev/null)" ]]; then PY="$_c"; break; fi
  done
  if [[ -z "$PY" ]]; then
    echo "[x] no usable python3 / python found: install Python 3, or set PYTHON=/path/to/python" >&2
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
Build / run entry point (unified-layout version)

  ./run.sh help                 show this text
  ./run.sh setup-repos          clone the 6 upstream repositories and pin them to the paper's commits (~430MB)
  ./run.sh setup-artifact       clone the official artifact (go-concurrency-bugs) that parse/audit need
  ./run.sh check-pins           verify the 6 repositories sit on the commits recorded in data/repo.lock.tsv
  ./run.sh parse                official artifact -> data/bug_table_*.csv, bugs_master.csv
  ./run.sh env-report           environment and snapshot summary -> results/out/p0_env_report.md
  ./run.sh goast                build the Go AST counter -> bin/goast
  ./run.sh mine                 P1 keyword mining (6 repositories)
  ./run.sh static               P2 static primitive counts (needs goast first)
  ./run.sh compare              P2 cell-by-cell comparison with the paper's Table 2/4
  ./run.sh static-all           static + compare
  ./run.sh feasibility          P4 prerequisite: feasibility table for the 41 target bugs
  ./run.sh audit                bug-table consistency audit
  ./run.sh test                 smoke test: check-pins + parse
  ./run.sh doctor               print each script's --help to check CLI arguments

Paths resolved right now (override with environment variables on another machine; do not edit the script):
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
    echo "[i] cloning and pinning done. Next run: ./run.sh check-pins"
    ;;

  setup-artifact)
    # The official artifact is not redistributed here (copyright stays with the authors), so a clean clone has to
    # fetch it before parse/audit/test can run. It lives at $ARTIFACT, which .gitignore excludes.
    if [[ -d "$ARTIFACT" ]]; then
      echo "[i] artifact already present: $ARTIFACT"
    else
      echo "[>] cloning the official artifact into $ARTIFACT"
      git clone --depth 1 https://github.com/system-pclub/go-concurrency-bugs.git "$ARTIFACT" || exit 1
    fi
    if git -C "$ARTIFACT" rev-parse --short HEAD >/dev/null 2>&1; then
      echo "[i] artifact commit: $(git -C "$ARTIFACT" rev-parse HEAD)"
    fi
    echo "[i] artifact ready. Next run: ./run.sh parse (or ./run.sh test)"
    ;;

  check-pins)
    need_repos
    # prerequisite: check_pins.py's lock-file path must point at data/repo.lock.tsv, see the notes at the end
    "$PY" "$ANALYSIS/check_pins.py" || exit 1
    ;;

  parse)
    # NB: the script's default --outdir is code/data (a leftover from before the unified layout), so point it at the repo-root data/ explicitly
    "$PY" "$ANALYSIS/00_parse_artifact.py" --artifact "$ARTIFACT" --outdir "$DATA_DIR" || exit 1
    # the committed bugs_master.csv also carries n_patch_commits / is_first_patch, which the audit adds back;
    # running it here keeps `parse` (and `test`) from leaving a one-column diff in the working tree
    "$PY" "$ANALYSIS/07_audit_bug_table.py" \
      --data-dir "$DATA_DIR" --report "$OUT_DIR/bug_table_audit.md" --write || exit 1
    echo "[ok] bug_table_*.csv and bugs_master.csv under $DATA_DIR"
    ;;

  env-report)
    "$PY" "$ANALYSIS/00_env_report.py" \
      --tsv "$LOG_DIR/repos.tsv" \
      --out "$OUT_DIR/p0_env_report.md" || exit 1
    echo "[ok] $OUT_DIR/p0_env_report.md"
    ;;

  goast)
    if [[ -z "$GO_MODERN" ]]; then
      echo "[x] go not found: put go on PATH, or set GO_MODERN in code/harness/local.env" >&2
      exit 1
    fi
    # goast is a standalone small module (code/tools/goast/go.mod) and must be built in its own directory;
    # building under code/ reports "cannot find main module" (which is exactly how the old version failed)
    ( cd "$CODE/tools/goast" && "$GO_MODERN" build -o "$GOAST" . ) && echo "[ok] $GOAST"
    ;;

  mine)
    need_repos
    for app in "${APPS[@]}"; do
      echo "=== $app ==="
      "$PY" "$ANALYSIS/01_mine_commits.py" \
        --repo "$REPO_ROOT/$app" --app "$app" --until "$UNTIL" \
        --out "$OUT_DIR/commits_${app}.csv" --calibrate || echo "[!] $app failed"
    done
    ;;

  static)
    need_repos
    [[ -x "$GOAST" ]] || { echo "[x] run ./run.sh goast first"; exit 1; }
    for app in "${APPS[@]}"; do
      echo "=== $app ==="
      "$PY" "$ANALYSIS/02_static_metrics.py" \
        --repo "$REPO_ROOT/$app" --app "$app" --goast-cmd "$GOAST" \
        --out "$OUT_DIR/static_${app}.json" || echo "[!] $app failed"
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
    "$PY" "$ANALYSIS/07_audit_bug_table.py" \
      --data-dir "$DATA_DIR" --report "$OUT_DIR/bug_table_audit.md" --write || exit 1
    echo "[ok] smoke test passed"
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
    echo "[x] unknown target: $1" >&2
    usage
    exit 1
    ;;
esac

# ============================================================================
# Two companion mini-patches (1-3 lines each; without them check-pins / audit still read the wrong paths)
#
# code/analysis/check_pins.py, around line 17:
#   - LOCK = PROJECT / "repo.lock.tsv"
#   + LOCK = PROJECT / "data" / "repo.lock.tsv"
#   + if not LOCK.exists():
#   +     LOCK = PROJECT / "repo.lock.tsv"      # also accepts the older root-level lock file
#
# code/analysis/07_audit_bug_table.py argparse defaults (overridden when called through run.sh, but still
# hard-code the old layout when invoked on their own; worth changing as well):
#   - ap.add_argument("--data-dir", default="repro/data")
#   + ap.add_argument("--data-dir", default=str(PROJECT / "data"))
#   - ap.add_argument("--report", default="repro/out/bug_table_audit.md")
#   + ap.add_argument("--report", default=str(PROJECT / "results" / "out" / "bug_table_audit.md"))
#
# code/harness/Makefile has the same two stale paths and must be fixed as well (otherwise make clean / make
# env-report miss their targets):
#   - 	@$(RUN) env-report        # run.sh already writes results/out
#   - 	@rm -f repro/out/*.json repro/out/commits_*.csv
#   + 	@rm -f $(PROJECT)/results/out/*.json $(PROJECT)/results/out/commits_*.csv
# Simpler still: delete the "/Makefile" line from the root .gitignore and use the new repository-root Makefile as the entry point.
# ============================================================================
