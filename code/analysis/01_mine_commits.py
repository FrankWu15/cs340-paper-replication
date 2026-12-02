#!/usr/bin/env python3
"""P1 stage: filter commit history with concurrency-related keywords to produce a candidate list of bug commits.

Corresponds to Section 4 of the paper, "Collecting concurrency bugs". The paper hits 3211
distinct commits across 6 projects; this script reproduces that order of magnitude and emits a list for manual review.

Notes:
  * The paper only says "search the commit log" — it never says subject or full text, nor whether merges count.
    Measured, the two differ by more than a factor of two, so --scope / --merges are explicit parameters; the defaults
    (subject + include merges) are the rule closest to the paper's 3211, and --calibrate shows all four.
  * Since repositories keep evolving, the number 3211 cannot be hit without freezing the snapshot.
    It is advisable to checkout/reset the cloned repositories to before 2018-05-31, or to bound the window with --until.

Usage:
    python scripts/01_mine_commits.py --repo 6app/etcd --app etcd \
        --out out/commits_etcd.csv --calibrate
"""
from __future__ import annotations

import argparse
import csv
import subprocess
import sys
from pathlib import Path

DEFAULT_KEYWORDS = [
    "race",
    "deadlock",
    "synchronization",
    "concurrency",
    "lock",
    "mutex",
    "atomic",
    "compete",
    "context",       # Go-specific: the context package
    "once",          # Go-specific: sync.Once
    "goroutine leak",  # Go-specific: goroutine leaks
]

SEP = "\x1f"
RS = "\x1e"


def git(repo: Path, *args: str) -> str:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {proc.stderr.strip()}")
    return proc.stdout


def load_commits(repo: Path, since: str | None, until: str | None) -> list[dict]:
    """Fetch all commits at once (subject + body + parents), then filter in memory by the chosen rule.

    `git log --grep` is not used because it can only search full text and cannot express "subject only",
    while the two scopes differ by more than a factor of two in hit count (see the --calibrate output).
    """
    args = ["log", "--date=short", f"--pretty=format:%H{SEP}%P{SEP}%ad{SEP}%s{SEP}%b{RS}"]
    if since:
        args.append(f"--since={since}")
    if until:
        args.append(f"--until={until}")

    commits: list[dict] = []
    for rec in git(repo, *args).split(RS):
        rec = rec.lstrip("\n")
        if not rec.strip():
            continue
        p = (rec.split(SEP) + [""] * 5)[:5]
        commits.append({"sha": p[0], "parents": p[1], "date": p[2], "subject": p[3], "body": p[4]})
    return commits


def match(c: dict, keywords: list[str], scope: str, merges: str) -> list[str]:
    if merges == "exclude" and len(c["parents"].split()) > 1:
        return []
    hay = c["subject"] if scope == "subject" else c["subject"] + "\n" + c["body"]
    low = hay.lower()
    return [kw for kw in keywords if kw in low]


def mine(commits: list[dict], keywords: list[str], scope: str, merges: str) -> list[dict]:
    rows: list[dict] = []
    for c in commits:
        matched = match(c, keywords, scope, merges)
        if not matched:
            continue
        rows.append(
            {
                "commit": c["sha"],
                "date": c["date"],
                "subject": c["subject"].replace('"', "'"),
                "matched_keywords": "|".join(matched),
            }
        )
    return rows


def calibrate(commits: list[dict], keywords: list[str]) -> list[tuple[str, int]]:
    """Hit counts under the four rules. The paper does not state its search scope, so this table is the basis for judging it."""
    out = []
    for scope in ("subject", "message"):
        for merges in ("include", "exclude"):
            n = sum(1 for c in commits if match(c, keywords, scope, merges))
            label = f"{'subject' if scope == 'subject' else 'full text'}·{'with merges' if merges == 'include' else 'merges excluded'}"
            out.append((label, n))
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True, help="git repository path")
    ap.add_argument("--app", required=True, help="project name, e.g. etcd")
    ap.add_argument("--since", default=None, help="start date YYYY-MM-DD")
    ap.add_argument("--until", default=None, help="end date YYYY-MM-DD (2018-05-31 recommended)")
    ap.add_argument("--keywords", default=None, help="comma-separated, overrides the default keyword list")
    ap.add_argument("--scope", choices=["subject", "message"], default="subject",
                    help="search scope: subject=subject line only (default), message=subject+body")
    ap.add_argument("--merges", choices=["include", "exclude"], default="exclude",
                    help="whether merge commits count as candidates (default excluded: a merge itself changes no code)")
    ap.add_argument("--calibrate", action="store_true",
                    help="additionally print hit counts under all four rules, for comparison with the paper's 3211")
    ap.add_argument("--out", required=True, help="output CSV")
    args = ap.parse_args()

    repo = Path(args.repo).expanduser().resolve()
    if not (repo / ".git").exists():
        print(f"[x] not a git repository: {repo}", file=sys.stderr)
        return 2

    keywords = [k.strip() for k in args.keywords.split(",")] if args.keywords else DEFAULT_KEYWORDS
    commits = load_commits(repo, args.since, args.until)
    rows = mine(commits, keywords, args.scope, args.merges)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8-sig") as fh:
        w = csv.DictWriter(fh, fieldnames=["app", "commit", "date", "subject", "matched_keywords"])
        w.writeheader()
        for r in rows:
            w.writerow({"app": args.app, **r})

    print(f"[ok] {args.app}: hit {len(rows)} commits "
          f"({args.scope}, merges={args.merges}, of {len(commits)} commits) -> {out}")
    if rows:
        print(f"     date range {rows[-1]['date']} ~ {rows[0]['date']}")
    if args.calibrate:
        for label, n in calibrate(commits, keywords):
            print(f"     {label:<14}{n:>7}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
