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
# Machine-specific settings live in local.env next to this file. That file is a TRACKED template and must stay
# unmodified; personal values go into a sibling *.local.env (e.g. me.local.env), which .gitignore excludes, or into
# a file named by $LOCAL_ENV. Loading order is: template -> personal file, so personal values win.

set -u

_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_DIR="$_HERE"                          # local.env and *.local.env live next to this script
REPRO_DIR="$(cd "$_HERE/.." && pwd)"
PROJECT_DIR="$(cd "$REPRO_DIR/.." && pwd)"

# Machine-specific overrides (optional). Template first, then the personal file.
if [[ -f "$ENV_DIR/local.env" ]]; then
  # shellcheck disable=SC1091
  source "$ENV_DIR/local.env"
fi
_personal_env=""
if [[ -n "${LOCAL_ENV:-}" && -f "${LOCAL_ENV}" ]]; then
  _personal_env="$LOCAL_ENV"
else
  for _cand in "$ENV_DIR"/*.local.env; do
    [[ -f "$_cand" ]] && { _personal_env="$_cand"; break; }
  done
fi
if [[ -n "$_personal_env" ]]; then
  # shellcheck disable=SC1090
  source "$_personal_env"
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
# Defaults match run.sh and the documented layout: results/out/ is gitignored, data/ is tracked.
LOG_DIR="${LOG_DIR:-$PROJECT_DIR/results/out/logs}"   # pin tables, clone logs
OUT_DIR="${OUT_DIR:-$PROJECT_DIR/results/out}"        # reports and intermediate results
DATA_DIR="${DATA_DIR:-$PROJECT_DIR/data}"             # parsed data tables
# <project>/bin is gitignored; never default to the Desktop (a self-built exe there triggers winapi error #5 on Windows)
BIN_DIR="${BIN_DIR:-$PROJECT_DIR/bin}"

# ---- Go toolchain: fall back to the go on PATH when unspecified ---------------
GO_MODERN="${GO_MODERN:-$(command -v go 2>/dev/null || true)}"
GO_LEGACY="${GO_LEGACY:-}"

export REPRO_DIR PROJECT_DIR REPO_ROOT LOG_DIR OUT_DIR DATA_DIR BIN_DIR GO_MODERN GO_LEGACY
