#!/usr/bin/env bash
# _paths.sh -- shared path resolution; every script sources this file.
#
# Purpose: satisfy the rubric's "no hard-coded paths" requirement -- moving to another machine or renaming a directory
# must not require editing the scripts.
# Priority: environment variable > local.env > auto-detection inside the project > error
#
# Usage (inside a script):
#   source "$(dirname "${BASH_SOURCE[0]}")/_paths.sh"
#   echo "$REPO_ROOT"   # upstream repository directory (repos/ or 6app/, either is accepted)
#
# Machine-specific settings (Go toolchain, binary directory) live in code/harness/local.env or *.local.env, which is not versioned.
# See code/harness/local.env for the template.

set -u

_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPRO_DIR="$(cd "$_HERE/.." && pwd)"
PROJECT_DIR="$(cd "$REPRO_DIR/.." && pwd)"

# Machine-specific overrides (optional)
if [[ -f "$REPRO_DIR/local.env" ]]; then
  # shellcheck disable=SC1091
  source "$REPRO_DIR/local.env"
fi

# ---- upstream repository directory: by default under the project root, avoiding the "must be called repos" assumption ----
if [[ -z "${REPO_ROOT:-}" ]]; then
  for _cand in repos 6app upstream-repos src; do
    if [[ -d "$PROJECT_DIR/$_cand" ]]; then
      REPO_ROOT="$PROJECT_DIR/$_cand"
      break
    fi
  done
fi
if [[ -z "${REPO_ROOT:-}" ]]; then
  echo "[!] no upstream repository directory found. Place repos/ or 6app/ under the project root, or set REPO_ROOT." >&2
  REPO_ROOT="$PROJECT_DIR/repos"
fi

# ---- other directories -------------------------------------------------------
LOG_DIR="${LOG_DIR:-$REPRO_DIR/logs}"     # pin tables, clone logs
OUT_DIR="${OUT_DIR:-$REPRO_DIR/out}"      # reports and intermediate results
DATA_DIR="${DATA_DIR:-$REPRO_DIR/data}"   # parsed data tables
# binaries no longer default to the Desktop: a self-built exe in Desktop triggers winapi error #5 on Windows
BIN_DIR="${BIN_DIR:-${TMPDIR:-/tmp}/go-concurrency-bugs-bin}"

# ---- Go toolchain: fall back to the go on PATH when unspecified ---------------
GO_MODERN="${GO_MODERN:-$(command -v go 2>/dev/null || true)}"
GO_LEGACY="${GO_LEGACY:-}"

export REPRO_DIR PROJECT_DIR REPO_ROOT LOG_DIR OUT_DIR DATA_DIR BIN_DIR GO_MODERN GO_LEGACY
