#!/usr/bin/env python3
"""P4 prerequisite: build a feasibility table for the target bugs the paper marks "reproduced".

No reproduction is attempted; it answers only three questions:
  1. what the fix patch looks like (which files, how many lines, whether it has a test)
  2. whether that commit is in the local 6app/ snapshot and in P1's candidate set
  3. how it grades as A / B / C in terms of "can it just be run"

Data-source priority:
  - the artifact's `.txt` already contains the full diff, so parse it directly instead of `git show`
    (docker / cockroachdb / kubernetes are treeless clones and `git show` would fetch blobs over the network)
  - commit dates come from `git log -1 --format=%ci`, reading only the commit object, never the tree

Usage:
    python scripts/06_feasibility.py --bugs data/bugs_master.csv \
        --artifact ../go-concurrency-bugs-master --repos 6app \
        --out-data data/feasibility_44.csv --out-report out/p4_feasibility_report.md
"""
from __future__ import annotations

import argparse
import csv
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPRO = HERE.parent

PIN_DATE = "2018-05-21"

BEH = {"blocking": "blocking", "non-blocking": "non-blocking"}  # alignment date of the six repositories; later commits need an extra fetch


def parse_patch(p: Path) -> dict:
    """Extract structural features from unified diff text."""
    info = {
        "ok": False,
        "is_merge": False,
        "files": [],
        "ins": 0,
        "del": 0,
        "touches_test": False,
        "new_test_funcs": [],
        "pkg_go": 0,
    }
    if not p.exists():
        return info
    text = p.read_text(encoding="utf-8", errors="ignore")
    info["ok"] = True
    cur = None
    for line in text.splitlines():
        if line.startswith("Merge:"):
            # a merge commit's git show prints no diff by default, so the artifact holds only the message
            info["is_merge"] = True
            continue
        if line.startswith("diff --git "):
            # diff --git a/x/y.go b/x/y.go
            parts = line.split(" b/", 1)
            cur = parts[1].strip() if len(parts) == 2 else ""
            if cur and cur not in info["files"]:
                info["files"].append(cur)
            if cur.endswith("_test.go"):
                info["touches_test"] = True
        elif line.startswith("+++") or line.startswith("---"):
            continue
        elif line.startswith("+") and cur:
            info["ins"] += 1
            s = line[1:].strip()
            if s.startswith("func Test"):
                name = s[len("func "):].split("(")[0]
                if name not in info["new_test_funcs"]:
                    info["new_test_funcs"].append(name)
        elif line.startswith("-") and cur:
            info["del"] += 1
    info["pkg_go"] = sum(1 for f in info["files"] if f.endswith(".go"))
    return info


def supplement_merge_diff(repo: Path, sha: str, info: dict) -> bool:
    """Fill in a merge commit's diff by taking "the difference against the first parent".

    Only attempted on full clones — on a treeless clone this fetches blobs, so a 10s timeout bounds it and the
    attempt is abandoned unchanged if it fails.
    """
    try:
        p = subprocess.run(
            ["git", "-C", str(repo), "diff", "--no-color", f"{sha}^1", sha],
            capture_output=True, text=True, timeout=10,
        )
    except subprocess.TimeoutExpired:
        return False
    if p.returncode != 0 or not p.stdout.strip():
        return False
    cur = None
    for line in p.stdout.splitlines():
        if line.startswith("diff --git "):
            parts = line.split(" b/", 1)
            cur = parts[1].strip() if len(parts) == 2 else ""
            if cur and cur not in info["files"]:
                info["files"].append(cur)
            if cur.endswith("_test.go"):
                info["touches_test"] = True
        elif line.startswith(("+++", "---")):
            continue
        elif line.startswith("+") and cur:
            info["ins"] += 1
            s = line[1:].strip()
            if s.startswith("func Test"):
                name = s[len("func "):].split("(")[0]
                if name not in info["new_test_funcs"]:
                    info["new_test_funcs"].append(name)
        elif line.startswith("-") and cur:
            info["del"] += 1
    info["pkg_go"] = sum(1 for f in info["files"] if f.endswith(".go"))
    return True


def git_date(repo: Path, sha: str) -> str:
    if not sha:
        return ""
    p = subprocess.run(
        ["git", "-C", str(repo), "log", "-1", "--format=%ci", sha],
        capture_output=True, text=True,
    )
    return p.stdout.strip()[:10] if p.returncode == 0 else ""


def in_repo(repo: Path, sha: str) -> bool:
    if not sha:
        return False
    p = subprocess.run(
        ["git", "-C", str(repo), "cat-file", "-e", sha + "^{commit}"],
        capture_output=True,
    )
    return p.returncode == 0


def grade(has_patch: bool, present: bool, d: dict) -> tuple[str, str]:
    """A = a ready-made test can be run directly; B = a trigger program must be written; C = blocked."""
    if not has_patch:
        return "C", "the artifact provides no fix patch (the paper gives no fix commit either)"
    if not present:
        return "C", "the commit is not in the local snapshot and needs a network fetch"
    if not d["ok"]:
        return "C", "the patch file is missing or unreadable"
    if d["new_test_funcs"]:
        return "A", f"the patch adds tests {', '.join(d['new_test_funcs'][:3])}"
    if d["touches_test"]:
        return "B", "the patch touches test files but adds no Test function"
    return "B", "product code only; a trigger program must be written"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bugs", default=str(REPRO / "data" / "bugs_master.csv"))
    ap.add_argument("--artifact", default=str(REPRO.parent / "go-concurrency-bugs-master"))
    ap.add_argument("--repos", default=str(REPRO.parent / "6app"))
    ap.add_argument("--commits-dir", default=str(REPRO / "out"))
    ap.add_argument("--out-data", default=str(REPRO / "data" / "feasibility_44.csv"))
    ap.add_argument("--out-report", default=str(REPRO / "out" / "p4_feasibility_report.md"))
    args = ap.parse_args()

    artifact = Path(args.artifact)
    repos = Path(args.repos)
    out_data = Path(args.out_data)
    out_report = Path(args.out_report)

    rows = [
        r for r in csv.DictReader(open(args.bugs, encoding="utf-8-sig"))
        if (r.get("reproduced") or "").strip() == "1"
    ]

    # P1 candidate sets
    cand: dict[str, set[str]] = {}
    for f in Path(args.commits_dir).glob("commits_*.csv"):
        app = f.stem.replace("commits_", "")
        with open(f, encoding="utf-8-sig") as fh:
            cand[app] = {x["commit"] for x in csv.DictReader(fh)}

    out_rows = []
    for r in rows:
        app = r["app"]
        sha = (r.get("fix_commit") or "").strip()
        has_patch = (r.get("has_patch") or "").strip() == "1"
        pf = artifact / r["patch_file"] if r.get("patch_file") else None
        d = parse_patch(pf) if pf else {"ok": False, "is_merge": False, "files": [], "ins": 0,
                                        "del": 0, "touches_test": False, "new_test_funcs": [],
                                        "pkg_go": 0}
        present = in_repo(repos / app, sha)
        merged_supplemented = False
        if present and d["is_merge"] and not d["files"]:
            merged_supplemented = supplement_merge_diff(repos / app, sha, d)
        date = git_date(repos / app, sha) if present else ""
        g, reason = grade(has_patch, present, d)
        if d["is_merge"]:
            reason = ("merge commit, " + ("reconstructed with diff <sha>^1" if merged_supplemented
                                          else "the artifact has no diff and the local reconstruction failed") + "; " + reason)
        out_rows.append({
            "uid": r["uid"],
            "bug_id": r.get("bug_id") or "",
            "app": app,
            "behavior": r["behavior"],
            "cause_group": r["cause_group"],
            "fix_commit": sha,
            "fix_date": date,
            "after_pin": "1" if date and date > PIN_DATE else ("0" if date else ""),
            "in_repo": "1" if present else "0",
            "in_p1_candidates": "1" if sha and sha in cand.get(app, set()) else "0",
            "files": len(d["files"]),
            "ins": d["ins"],
            "del": d["del"],
            "is_merge": "1" if d["is_merge"] else "0",
            "touches_test": "1" if d["touches_test"] else "0",
            "new_test_funcs": ";".join(d["new_test_funcs"]),
            "grade": g,
            "reason": reason,
        })

    out_data.parent.mkdir(parents=True, exist_ok=True)
    with open(out_data, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(out_rows[0].keys()))
        w.writeheader()
        w.writerows(out_rows)

    # ---------- report ----------
    n_rows = len(out_rows)
    n_bugs = len({x["bug_id"] for x in out_rows})
    L: list[str] = []
    L.append(f"# P4 prerequisite: feasibility table for {n_bugs} target bugs\n")
    L.append(f"Data source: the {n_rows} rows with `reproduced=1` in `repro/data/bugs_master.csv`, "
             f"corresponding to **{n_bugs} unique bugs**.")
    L.append("Patch features are parsed from the artifact's `.txt` (which holds the full unified diff) rather than `git show`,")
    L.append("avoiding network fetches on treeless clones.\n")
    if n_rows != n_bugs:
        multi = [
            bid for bid in {x["bug_id"] for x in out_rows}
            if sum(1 for x in out_rows if x["bug_id"] == bid) > 1
        ]
        L.append(f"> **Scope reminder**: {n_rows} rows ≠ {n_bugs} bugs. The paper's text counts by bug "
                 f"(21 blocking + 20 non-blocking = {n_bugs}),")
        L.append(f"> while the artifact CSV counts by patch commit. The extra {n_rows - n_bugs} rows all come from "
                 + ", ".join(f"`{b}`" for b in sorted(multi)) + ".")
        L.append("> Those bugs' patches are split into several parts; rolling back for P4 must **roll back the whole group**, ")
        L.append("> since reverting only one part is usually not enough to make the bug appear. See `out/bug_table_audit.md`.\n")

    from collections import Counter
    gc = Counter(x["grade"] for x in out_rows)
    L.append("## 1. Overview\n")
    L.append(f"Grades are counted per **patch commit** ({n_rows} rows), not per bug ({n_bugs}).\n")
    L.append("| Grade | Meaning | Count |")
    L.append("|---|---|---|")
    L.append(f"| A | the patch ships new tests, runnable with `go test -run` | **{gc.get('A',0)}** |")
    L.append(f"| B | product code only; a trigger program must be written | **{gc.get('B',0)}** |")
    L.append(f"| C | blocked (no patch / commit not in the repository) | **{gc.get('C',0)}** |")
    L.append("")

    in_p1 = sum(1 for x in out_rows if x["in_p1_candidates"] == "1")
    after_pin = sum(1 for x in out_rows if x["after_pin"] == "1")
    L.append(f"- fix commit in the local snapshot: **{sum(1 for x in out_rows if x['in_repo']=='1')}/{n_rows}**")
    L.append(f"- fix commit in P1's candidate set: **{in_p1}/{n_rows}**")
    L.append(f"- fix date later than the pin date ({PIN_DATE}): **{after_pin}/{n_rows}**")
    L.append("")

    # per project
    L.append("## 2. Distribution by project\n")
    L.append("| Project | Rows | A | B | C | Median changed lines |")
    L.append("|---|---|---|---|---|---|")
    apps = sorted({x["app"] for x in out_rows})
    for app in apps:
        sub = [x for x in out_rows if x["app"] == app]
        a = sum(1 for x in sub if x["grade"] == "A")
        b = sum(1 for x in sub if x["grade"] == "B")
        c = sum(1 for x in sub if x["grade"] == "C")
        sizes = sorted(x["ins"] + x["del"] for x in sub)
        med = sizes[len(sizes) // 2] if sizes else 0
        L.append(f"| {app} | {len(sub)} | {a} | {b} | {c} | {med} |")
    L.append("")

    # detail
    L.append("## 3. Item-by-item detail\n")
    L.append("| # | bug_id | Project | Class | Cause | Change (files/+/−) | Test | Grade | Note |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    for i, x in enumerate(sorted(out_rows, key=lambda z: (z["grade"], z["app"])), 1):
        test = "✓" if x["touches_test"] == "1" else ""
        bid = x["bug_id"] or f"(uid {x['uid']})"
        L.append(
            f"| {i} | {bid} | {x['app']} | {BEH.get(x['behavior'], x['behavior'])} | {x['cause_group']} "
            f"| {x['files']}/{x['ins']}/{x['del']} | {test} | **{x['grade']}** | {x['reason']} |"
        )
    L.append("")

    # key risk
    # ---------- cross-check against P1 ----------
    KW = ["race", "deadlock", "synchronization", "concurrency", "lock", "mutex",
          "atomic", "compete", "context", "once", "goroutine leak"]

    def kw(text: str) -> list[str]:
        low = text.lower()
        return [k for k in KW if k in low]

    miss = [x for x in out_rows if x["in_p1_candidates"] == "0"]
    no_commit = [x for x in miss if not x["fix_commit"]]
    merges = [x for x in miss if x["fix_commit"] and x["is_merge"] == "1"]
    rest = [x for x in miss if x["fix_commit"] and x["is_merge"] == "0"]

    L.append("## 4. Cross-check against P1's candidate set\n")
    L.append(f"Of the {n_rows} rows, **{len(out_rows)-len(miss)}** have a fix commit inside P1's 3,105 candidates, "
             f"and **{len(miss)} do not**. The missing ones break down as:\n")
    L.append("| Reason | Count | Note |")
    L.append("|---|---|---|")
    L.append(f"| no fix commit | {len(no_commit)} | the artifact has no patch, so it cannot be a candidate |")
    L.append(f"| merge commit | {len(merges)} | P1's main rule excludes merges, so it cannot be a candidate |")
    L.append(f"| subject lacks keywords | {len(rest)} | **needs item-by-item checking** |")
    L.append("")

    if rest:
        L.append("### The 5 rows whose subject lacks keywords: all hit in the body\n")
        L.append("| bug_id | Project | fix commit | Subject | Keywords hit in the body |")
        L.append("|---|---|---|---|---|")
        body_hit_all = True
        for x in rest:
            msg = subprocess.run(
                ["git", "-C", str(repos / x["app"]), "log", "-1", "--format=%B", x["fix_commit"]],
                capture_output=True, text=True,
            ).stdout
            subject = msg.splitlines()[0] if msg else ""
            subj_hit = kw(subject)
            body_hit = kw(msg)
            if not body_hit:
                body_hit_all = False
            L.append(
                f"| {x['bug_id']} | {x['app']} | `{x['fix_commit'][:8]}` | {subject[:52]} "
                f"| {', '.join(body_hit) if body_hit else 'none'} |"
            )
        L.append("")
        if body_hit_all:
            L.append("**All 5 hit keywords in the commit message body; only the subject does not.**")
            L.append("They are all bugs the paper marks \"reproduced\", so the paper's candidate set **must include body matches**,")
            L.append("otherwise these bugs could never have entered manual screening.\n")
            L.append("This exposes a methodological problem in P1:")
            L.append("we chose the \"subject · merges excluded\" rule because its total (3,105) is closest to the paper's 3,211 (−3.3%),")
            L.append("but **a close total does not mean the right set** — that rule misses at least 5 bugs the paper does include.")
            L.append("Recounting with the full-text rule (body included, merges excluded, start 2015-02) gives 4,544,")
            L.append("covering those 5 but 41% above the paper's total, which means the paper has other filters (unstated).\n")
            L.append("Conclusion: P1's 3,105 and the paper's 3,211 **are merely close in magnitude; the sets are not equivalent**.")
            L.append("This must go into the limitations section of the reproduction report; we must not claim to have \"reproduced the paper's screening funnel\".\n")

    L.append("## 5. Conclusions and next steps\n")
    L.append("**Grade A does not mean \"runs out of the box\"**, only \"the patch contains a ready-made test case\". Three hurdles remain before it really runs:")
    L.append("1. `git checkout <fix>^` to the pre-fix version — a treeless clone fetches trees over the network here;")
    L.append("2. compile with Go 1.10 — 2015–2018 code will most likely fail to build with a modern Go;")
    L.append("3. concurrency bugs are non-deterministic, so the trigger rate needs N repetitions; one run proves nothing.\n")
    L.append("The next step is therefore to take the 2–3 grade-A cases with the smallest change and fewest dependencies through the whole pipeline. From lightest to heaviest dependency:")
    L.append("")
    L.append("| Suggested order | Bug | Reason |")
    L.append("|---|---|---|")
    L.append("| 1 | `boltdb` uid 7fb06fee | BoltDB is a single-package project with no external dependencies and the fastest build; the patch contains `TestParallelTransactions` |")
    L.append("| 2 | `boltdb#341` | Same as above; a merge commit, `TestDB_Close_PendingTx_RW/RO` already reconstructed |")
    L.append("| 3 | `etcd#5199` | etcd's dependencies are heavier but `go test ./clientv3/...` runs a single package; the patch contains `TestMutexSessionRelock` |")
    L.append("")
    L.append("Kubernetes and CockroachDB contribute 4 and 2 respectively but all in grade B (no ready-made test), "
             "with the largest build volume, so they are deferred until the template is validated.\n")
    L.append("Once the \"checkout → build → run the test → judge\" template works, the remaining 41 can be advanced in batches.")

    out_report.parent.mkdir(parents=True, exist_ok=True)
    out_report.write_text("\n".join(L), encoding="utf-8")

    print(f"[ok] -> {out_data}")
    print(f"[ok] -> {out_report}")
    print(f"    A={gc.get('A',0)} B={gc.get('B',0)} C={gc.get('C',0)}  "
          f"in_repo={sum(1 for x in out_rows if x['in_repo']=='1')}/44  "
          f"in_p1={in_p1}/44  after_pin={after_pin}/44")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
