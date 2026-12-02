#!/usr/bin/env bash
# P0 supplement: pin each repository's cut point exactly to the commit whose count matches the paper's
# (or comes closest).
#
# Background: the Date column of the paper's Table 1 is 2018-05-21, but the paper's commit counts are what the
#   authors cloned at some moment during 2018-05-21, not the count at the end of that day.
#   Using --before=2018-05-22 gives the bound that includes all of 5-21 and is systematically too high
#   (measured: kubernetes +41, cockroachdb +41, docker +11, etcd +6, grpc-go +3).
#
# Method: walk back along first-parent from the 5-21 bound commit, recomputing rev-list --count each step,
#   and take the commit whose count is closest to the paper's. Counts along the first-parent chain are monotone
#   (a normal commit +1, a merge commit +1 plus the side-branch commits), so walking back the count decreases
#   monotonically and converges linearly.
#
# Output: $LOG_DIR/pin_exact.tsv (default repro/logs/)
#   app  cut_commit  cut_count  exact_commit  exact_count  paper  delta  kind
#   kind: exact = count equals the paper exactly; near = equality is impossible, closest one taken
#
# Usage:
#   ./scripts/00_pin_exact.sh                 # all repositories
#   ./scripts/00_pin_exact.sh kubernetes      # one repository
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/_paths.sh"

ROOT="$REPO_ROOT"
LOG="$LOG_DIR"
SNAP="${SNAP:-2018-05-22}"
OUT="$LOG/pin_exact.tsv"

# app|paper commit count
declare -A PAPER=(
  [boltdb]=816
  [etcd]=14101
  [grpc-go]=2528
  [docker]=35149
  [cockroachdb]=29485
  [kubernetes]=65684
)
ORDER=(boltdb etcd grpc-go docker cockroachdb kubernetes)

WANT=("$@")
pick() {
  local want=$1; shift
  [[ ${#WANT[@]} -eq 0 ]] && return 0
  local w; for w in "${WANT[@]}"; do [[ "$w" == "$want" ]] && return 0; done
  return 1
}

# The results file keeps history: existing rows are not recomputed (recomputing would overwrite the
# "bound -> exact" derivation record with an information-free "HEAD is already at the cut point").
# To recompute, delete that row or the whole file.
[[ -f "$OUT" ]] || printf "app\tcut_commit\tcut_count\texact_commit\texact_count\tpaper\tdelta\tkind\n" > "$OUT"

for app in "${ORDER[@]}"; do
  pick "$app" || continue
  dir="$ROOT/$app"
  [[ -d "$dir/.git" ]] || { echo "[x] $app not cloned, skipping"; continue; }
  if grep -q "^$app	" "$OUT" 2>/dev/null; then
    echo "[=] $app already recorded, skipping (to recompute delete its row from $OUT)"
    continue
  fi
  target=${PAPER[$app]}

  cut=$(git -C "$dir" rev-list -1 --first-parent --before="$SNAP" HEAD 2>/dev/null)
  [[ -z "$cut" ]] && { echo "[x] $app has no cut point"; continue; }
  cut_count=$(git -C "$dir" rev-list --count "$cut")

  if (( cut_count < target )); then
    echo "[!] $app bound $cut_count is already below the paper's $target, cannot walk back"
    printf "%s\t%s\t%s\t-\t-\t%s\t-\tunderflow\n" \
      "$app" "${cut:0:12}" "$cut_count" "$target" >> "$OUT"
    continue
  fi

  # walk back along first-parent, keeping two candidates: the smallest count still >= target, and the largest below it
  cur=$cut; cur_count=$cut_count
  prev_count=-1
  steps=0
  while :; do
    p=$(git -C "$dir" rev-parse --verify --quiet "$cur^1") || break
    pc=$(git -C "$dir" rev-list --count "$p")
    steps=$((steps+1))
    if (( pc >= target )); then
      cur=$p; cur_count=$pc
      (( steps > 200 )) && break          # guard: normally only a few dozen steps
    else
      prev_count=$pc; prev_sha=$p
      break
    fi
  done

  if (( cur_count == target )); then
    sha=$cur; cnt=$cur_count; kind=exact
  elif (( prev_count >= 0 )) && (( target - prev_count < cur_count - target )); then
    sha=$prev_sha; cnt=$prev_count; kind=near
  else
    sha=$cur; cnt=$cur_count; kind=near
  fi

  d=$(( cnt - target ))
  echo "[ok] $app  ${sha:0:12}  count=$cnt (paper $target, $(printf '%+d' $d))  $kind  [walked $steps steps back from ${cut:0:8}]"
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%+d\t%s\n" \
    "$app" "${cut:0:12}" "$cut_count" "${sha:0:12}" "$cnt" "$target" "$d" "$kind" >> "$OUT"

  # also pin HEAD. This step matters: a treeless clone (--no-checkout) has no working tree,
  # but HEAD still points at the latest commit of the default branch master (2026-era code!).
  # Left alone, anyone running `git -C repos/kubernetes rev-parse HEAD` sees the modern version and
  # `rev-list --count HEAD` returns 142542 instead of 65684.
  # update-ref only moves the HEAD ref and leaves the index and working tree alone, so no blob download is triggered.
  if [[ "$(git -C "$dir" rev-parse HEAD)" != "$sha" ]]; then
    git -C "$dir" update-ref --no-deref HEAD "$sha" \
      && echo "     -> HEAD detached to ${sha:0:12}"
  fi
done

echo
column -t -s $'\t' "$OUT" 2>/dev/null || cat "$OUT"
