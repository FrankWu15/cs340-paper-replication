#!/usr/bin/env python3
"""P0 stage: summarise environment and data preparation into results/out/p0_env_report.md.

Inputs:
    $LOG_DIR/repos.tsv          produced by 00_setup_repos.sh / 00_pin_exact.sh
    data/bugs_master.csv        produced by 00_parse_artifact.py
    data/p0_artifact_checks.md  likewise
    (both default to <project>/data; override with $DATA_DIR)

Path resolution matches _paths.sh: environment variable > code/harness/local.env > in-project auto-detection.
Moving to another machine needs no edit of this file.

Usage:
    python scripts/00_env_report.py            # summary only
    python scripts/00_env_report.py --static   # additionally run goast over every repository (slow, Kubernetes takes a while)
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import os
import shutil
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPRO = HERE.parent
PROJECT = REPRO.parent


def _load_local_env(path: Path) -> None:
    """Read a local.env file (KEY="VALUE" lines) without overriding existing environment variables."""
    if not path.exists():
        return
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def _repo_root() -> Path:
    """Detect the upstream repository directory under the project root, without assuming it must be named repos."""
    if root := os.environ.get("REPO_ROOT"):
        return Path(root)
    for cand in ("repos", "6app", "upstream-repos", "src"):
        if (PROJECT / cand).is_dir():
            return PROJECT / cand
    return PROJECT / "repos"


_load_local_env(REPRO / "harness" / "local.env")
for _p in sorted((REPRO / "harness").glob("*.local.env")):
    _load_local_env(_p)

REPO_ROOT = _repo_root()
OUT_DIR = Path(os.environ.get("OUT_DIR") or PROJECT / "results" / "out")
LOG_DIR = Path(os.environ.get("LOG_DIR") or OUT_DIR / "logs")
DATA_DIR = Path(os.environ.get("DATA_DIR") or PROJECT / "data")
BIN_DIR = Path(os.environ.get("BIN_DIR") or Path(os.environ.get("TMPDIR", "/tmp")) / "gcbugs-bin")

_goast = BIN_DIR / ("goast.exe" if os.name == "nt" else "goast")
GOAST = Path(os.environ["GOAST"]) if os.environ.get("GOAST") else _goast
TOOLCHAINS = {
    "modern": Path(os.environ.get("GO_MODERN") or (shutil.which("go") or "go")),
    "legacy": Path(os.environ.get("GO_LEGACY") or "(not configured)"),
    "system": Path(os.environ.get("GO_SYSTEM") or (
        "C:/Program Files (x86)/Go/bin/go.exe" if os.name == "nt" else "/usr/local/go/bin/go")),
}



def go_version(exe: Path) -> str:
    if not exe.exists():
        return "(not installed)"
    try:
        out = subprocess.run([str(exe), "version"], capture_output=True, text=True, timeout=60)
        return out.stdout.strip() or out.stderr.strip()
    except Exception as exc:  # noqa: BLE001
        return f"(execution failed: {exc})"


def run_static(repo: Path) -> dict | None:
    if not GOAST.exists():
        return None
    try:
        out = subprocess.run([str(GOAST), "-root", str(repo)],
                             capture_output=True, text=True, timeout=1800)
        return json.loads(out.stdout)
    except Exception:  # noqa: BLE001
        return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tsv", default=str(LOG_DIR / "repos.tsv"))
    ap.add_argument("--out", default=str(OUT_DIR / "p0_env_report.md"))
    ap.add_argument("--static", action="store_true", help="also run goast over every repository")
    args = ap.parse_args()

    tsv = Path(args.tsv)
    rows = []
    if tsv.exists():
        with tsv.open(encoding="utf-8") as fh:
            rows = list(csv.DictReader(fh, delimiter="\t"))

    master = []
    mf = DATA_DIR / "bugs_master.csv"
    if mf.exists():
        with mf.open(encoding="utf-8-sig") as fh:
            master = list(csv.DictReader(fh))

    L = ["# P0 environment and data preparation report", ""]
    L += [f"Generated at: {dt.datetime.now():%Y-%m-%d %H:%M}", ""]

    # ---- toolchains ----
    L += ["## Toolchains", "", "| Purpose | Path | Version |", "|---|---|---|"]
    L.append(f"| Modern (builds goast / control experiments) | `{TOOLCHAINS['modern']}` | {go_version(TOOLCHAINS['modern'])} |")
    L.append(f"| Legacy (builds 2015–2018 code) | `{TOOLCHAINS['legacy']}` | {go_version(TOOLCHAINS['legacy'])} |")
    L.append(f"| Preinstalled (32-bit, recorded only) | `{TOOLCHAINS['system']}` | {go_version(TOOLCHAINS['system'])} |")
    L.append("")
    L += ["> The preinstalled Go is **windows/386 (32-bit)** and does not support `-race`, so P5 cannot use it for detector evaluation.",
          "> An amd64 build was prepared separately, leaving the original installation untouched.", ""]

    # ---- repositories ----
    L += ["## Repository snapshots (cut-off 2018-05-21)", "",
          "| Project | commit | Date | Commits | Paper | Delta | Clone mode |", "|---|---|---|---|---|---|---|"]

    ok = 0
    for r in rows:
        d = Path(r.get("path") or (REPO_ROOT / r["app"]))
        size = ""
        if d.exists():
            try:
                size = subprocess.run(["du", "-sh", str(d)], capture_output=True,
                                      text=True, timeout=60).stdout.split("\t")[0]
            except Exception:  # noqa: BLE001
                size = "?"
        diff = int(r["diff"])
        flag = "✅" if abs(diff) == 0 else ("⚠️" if abs(diff) < 500 else "❌")
        if abs(diff) < 500:
            ok += 1
        mode = r.get("mode", "full")
        mode_txt = "full" if mode == "full" else ("treeless (commits only)" if mode == "treeless" else mode)
        L.append(f"| {r['app']} | `{r['commit']}` | {r['date']} | {r['commits']} | "
                 f"{r['paper_commits']} | {diff:+d} {flag} | {mode_txt} {size} |")
    L.append("")
    L.append(f"Obtained {len(rows)} / 6 repositories, of which {ok} match the paper's commit count.")
    L.append("")

    # ---- exact cut-off pinning (00_pin_exact.sh) ----
    pin = LOG_DIR / "pin_exact.tsv"
    if pin.exists():
        with pin.open(encoding="utf-8") as fh:
            prow = list(csv.DictReader(fh, delimiter="\t"))
        if prow:
            L += ["### How the cut-off was aligned exactly with the paper", "",
                  "`--before=DATE` is half-open: `--before=2018-05-21` counts 'through the end of 5-20', "
                  "while `--before=2018-05-22` includes all of 5-21. The paper's values sit between the two, "
                  "meaning the authors sampled at some moment during 2018-05-21.", "",
                  "So `scripts/00_pin_exact.sh` walks first-parent backwards from the 5-21 upper bound, "
                  "recomputing `rev-list --count` step by step until it lands on the commit whose count equals the paper's:", "",
                  "| Project | 5-21 upper bound | Count before walk | Exact commit | Count | Paper | Kind |",
                  "|---|---|---|---|---|---|---|"]
            for p in prow:
                kind = {"exact": "exact hit", "near": "closest", "underflow": "upper bound already low"}.get(
                    p.get("kind", ""), p.get("kind", ""))
                L.append(f"| {p['app']} | `{p['cut_commit']}` | {p['cut_count']} | "
                         f"`{p['exact_commit']}` | {p['exact_count']} | {p['paper']} | {kind} |")
            L.append("")

    # ---- repositories not obtained ----
    EXPECTED = {
        "boltdb": 816, "etcd": 14101, "grpc-go": 2528,
        "docker": 35149, "cockroachdb": 29485, "kubernetes": 65684,
    }
    got = {r["app"] for r in rows}
    missing = {k: v for k, v in EXPECTED.items() if k not in got}
    if missing:
        L += ["### Repositories not obtained", "",
              "The following repositories could not be cloned for network reasons, which **does not affect the other P0 conclusions**; re-running is enough when needed:", "",
              "| Project | Paper commit count | Retry command |", "|---|---|---|"]
        for app, pc in missing.items():
            L.append(f"| {app} | {pc} | `bash scripts/00_setup_repos.sh {app}` |")
        L.append("")
        L.append("> `00_setup_repos.sh` skips cloning for repositories that already exist, so any single one can be filled in later.")
        L.append("")

    # ---- static statistics (optional) ----
    if args.static:
        L += ["## First round of static statistics (goast, for P2 calibration)", "",
              "| Project | .go files | Raw lines | goroutine creation sites | Total primitives | shared% | message% |",
              "|---|---|---|---|---|---|---|"]
        for r in rows:
            d = Path(r.get("path") or (REPO_ROOT / r["app"]))
            if not d.exists():
                continue
            s = run_static(d)
            if not s:
                continue
            sm = sum(s[k] for k in ("mutex", "atomic", "once", "waitgroup", "cond"))
            ch = s["chan_make"] + s["chan_send"] + s["chan_recv"]
            mp = ch + s["misc"]
            tot = sm + mp
            L.append(f"| {r['app']} | {s['files']} | {s['lines']} | "
                     f"{s['go_stmt_normal']+s['go_stmt_anonymous']} | {tot} | "
                     f"{100*sm/tot:.1f}% | {100*mp/tot:.1f}% |" if tot else
                     f"| {r['app']} | {s['files']} | {s['lines']} | 0 | 0 | - | - |")
        L.append("")
        L.append("> Note: goast excludes `_test.go` by default, whereas the paper's LOC figures appear to include test code "
                 "(BoltDB 9060 lines in the paper vs 6305 here), so P2 needs a unified rule before comparing.")
        L.append("")

    # ---- artifact ----
    if master:
        L += ["## artifact data tables", ""]
        L.append(f"- `bugs_master.csv`: {len(master)} bugs (blocking {sum(1 for m in master if m['behavior']=='blocking')} / "
                 f"non-blocking {sum(1 for m in master if m['behavior']=='non-blocking')})")
        L.append(f"- with a standalone patch: {sum(1 for m in master if m['has_patch']=='1')}")
        rep1 = sum(1 for m in master if m['reproduced'] == '1')
        L.append(f"- marked reproduced by the authors (Reproduced?=1): {rep1}")
        L.append("")

    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text("\n".join(L), encoding="utf-8")
    print(f"[ok] {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
