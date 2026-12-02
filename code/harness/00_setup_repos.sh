#!/usr/bin/env bash
# P0: clone the 6 upstream repositories and freeze them at the paper's data-collection date (2018-05-21).
#
# Key points:
#   * 2018-05-22 is used as the --before bound so that all of 2018-05-21 is included.
#     The Date column of the paper's Table 1 is 2018-05-21, and BoltDB cuts exactly 816 commits on that day,
#     which serves as the calibration.
#   * The clone carries core.longpaths / core.autocrlf so that Kubernetes/CockroachDB deep paths and CRLF
#     conversion cannot corrupt the patch line numbers used by P4; this applies to these repositories only
#     and does not touch the global config.
#   * A failed clone is retried up to 3 times (connect timeouts happen on and off when going through a proxy).
#
# Usage:
#   ./scripts/00_setup_repos.sh                 # clone into team/repos (derived from the script location)
#   ROOT=/d/repos ./scripts/00_setup_repos.sh   # use another directory
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_paths.sh"

ROOT="$REPO_ROOT"
SNAP="${SNAP:-2018-05-22}"
LOG="$LOG_DIR"
mkdir -p "$ROOT" "$LOG"

# app|url|paper commit count|paper LOC|clone mode
#   full  = full history + working tree (small repositories, convenient for offline reproduction)
#   treeless = --filter=tree:0 --no-checkout (large repositories: commit objects only, no trees/blobs)
#     Why: the full packs for moby / cockroach / kubernetes are 1GB+ and keep breaking behind a proxy,
#     with every retry starting over; measured, moby with tree:0 is only 31MB. P1's git log --grep only needs
#     commit objects; when P2/P4 genuinely need to read code, `git checkout` a single commit on demand
#     (partial fetch, see the notes at the end).
SPECS=(
  "boltdb|https://github.com/boltdb/bolt.git|816|9060|full"
  "etcd|https://github.com/etcd-io/etcd.git|14101|441999|full"
  "grpc-go|https://github.com/grpc/grpc-go.git|2528|53076|full"
  "docker|https://github.com/moby/moby.git|35149|786174|treeless"
  "cockroachdb|https://github.com/cockroachdb/cockroach.git|29485|520967|treeless"
  "kubernetes|https://github.com/kubernetes/kubernetes.git|65684|2297729|treeless"
)

WANT=("$@")   # only process the named apps; empty means all

[[ -f "$LOG/repos.tsv" ]] || printf "app\tcommit\tdate\tcommits\tpaper_commits\tdiff\tmode\tchecked_out\n" > "$LOG/repos.tsv"

clone_one() {
  local app=$1 url=$2 mode=${3:-full}
  local dir="$ROOT/$app"
  if [[ -d "$dir/.git" ]]; then
    echo "[=] $app already exists, skipping the clone"
    return 0
  fi
  local extra=()
  case "$mode" in
    treeless) extra=(--filter=tree:0 --no-checkout) ;;
    partial)  extra=(--filter=blob:none) ;;
  esac
  for attempt in 1 2 3; do
    echo "[>] $app cloning ($mode, attempt $attempt)"
    if git -c core.longpaths=true -c core.autocrlf=false \
         -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 \
         clone --quiet "${extra[@]}" "$url" "$dir" 2>>"$LOG/clone_$app.err"; then
      return 0
    fi
    rm -rf "$dir"
    sleep 5
  done
  echo "[x] $app clone failed, see $LOG/clone_$app.err"
  return 1
}

for spec in "${SPECS[@]}"; do
  IFS='|' read -r app url paper_commits paper_loc mode <<< "$spec"
  if [[ ${#WANT[@]} -gt 0 ]]; then
    hit=0
    for w in "${WANT[@]}"; do [[ "$w" == "$app" ]] && hit=1; done
    [[ $hit -eq 0 ]] && continue
  fi
  clone_one "$app" "$url" "$mode" || continue
  dir="$ROOT/$app"

  git -C "$dir" config core.longpaths true
  git -C "$dir" config core.autocrlf false

  # --first-parent is required: walk the mainline to find the last commit of that date.
  # Without it you can pick up a "side-branch commit merged the same day" whose ancestry is short,
  # and rev-list --count comes out far too small (measured: moby gives 2560 instead of the correct 35151).
  sha=$(git -C "$dir" rev-list -1 --first-parent --before="$SNAP" HEAD 2>/dev/null)
  if [[ -z "$sha" ]]; then
    echo "[x] $app has no commit before $SNAP"
    continue
  fi

  checked=0
  if [[ "$mode" != "treeless" ]]; then
    git -C "$dir" checkout --quiet "$sha" || { echo "[x] $app checkout failed"; continue; }
    checked=1
  fi

  commits=$(git -C "$dir" rev-list --count "$sha")
  date=$(git -C "$dir" log -1 --format=%ad --date=short "$sha")
  diff=$(( commits - paper_commits ))

  # overwrite the old row when the same app is reprocessed, so the TSV never holds duplicates
  awk -F'\t' -v a="$app" 'NR==1 || $1 != a' "$LOG/repos.tsv" > "$LOG/repos.tsv.tmp" \
    && mv "$LOG/repos.tsv.tmp" "$LOG/repos.tsv"
  printf "%s\t%s\t%s\t%s\t%s\t%+d\t%s\t%s\n" \
    "$app" "${sha:0:12}" "$date" "$commits" "$paper_commits" "$diff" "$mode" "$checked" >> "$LOG/repos.tsv"
  echo "[ok] $app  ${sha:0:8}  $date  commits=$commits (paper $paper_commits, ${diff:+$diff})  mode=$mode checkout=$checked"
done

echo
echo "=== results ==="
column -t -s $'\t' "$LOG/repos.tsv" 2>/dev/null || cat "$LOG/repos.tsv"
du -sh "$ROOT"/* 2>/dev/null
echo
echo "[note] this script pins the bound that includes all of 2018-05-21, so the commit counts run slightly above the paper's."
echo "       to align exactly with the paper's counts, run next: bash scripts/00_pin_exact.sh"
