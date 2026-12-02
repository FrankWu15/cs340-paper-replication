#!/usr/bin/env bash
# Fetch the source snapshots required by the two cases and lay them out for the GOPATH layout
#
# Usage:
#   bash setup.sh
#
# Environment variables:
#   WORK      working directory, default ./_work
#   GOPROXY   prefix of the source download proxy, default https://ghproxy.net/
#             if GitHub is directly reachable from this machine, set GOPROXY to an empty string
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HERE/_work}"
PREFIX="${GOPROXY-https://ghproxy.net/}"

# case directory name : buggy commit : fixed commit
CASES=(
  "02-close-race:55af28c19cd84431e1f3c5b132a07c1deecff10b:e929eba364732aa3a7eb76e2c9c38b7d23b8a980"
  "03-begin-lock-leak:01bc9be72f46f0f1978b1f1581440c399b3a7684:defdb743cdca840890fea24c3111a7bffe5cc0a3"
)

fetch_zip() {  # $1=owner/repo  $2=sha  $3=target directory
  local repo=$1 sha=$2 dst=$3
  if [ -f "$dst/db.go" ]; then
    echo "  already present, skipping"
    return 0
  fi
  local tmp; tmp=$(mktemp -d)
  local url="${PREFIX}https://github.com/$repo/archive/$sha.zip"
  echo "  downloading $repo@${sha:0:8}"
  if ! curl -fsSL --retry 2 -o "$tmp/a.zip" "$url"; then
    echo "  download failed: $url" >&2
    echo "  if GitHub is directly reachable, try: GOPROXY= bash setup.sh" >&2
    rm -rf "$tmp"; return 1
  fi
  unzip -q -o "$tmp/a.zip" -d "$tmp/x"
  mkdir -p "$dst"
  cp -r "$tmp"/x/*/. "$dst"/
  rm -rf "$tmp"
}

mkdir -p "$WORK"

for line in "${CASES[@]}"; do
  name=${line%%:*}; rest=${line#*:}
  buggy=${rest%%:*}; fixed=${rest#*:}
  echo "=== $name ==="
  for variant in buggy fixed; do
    if [ "$variant" = buggy ]; then sha=$buggy; else sha=$fixed; fi
    gp="$WORK/$name/$variant"
    echo " [$variant]"
    fetch_zip boltdb/bolt "$sha" "$gp/src/github.com/boltdb/bolt"
    echo "$sha" > "$gp/SHA"
  done
done

echo
echo "done. sources are under $WORK"
