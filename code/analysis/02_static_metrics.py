#!/usr/bin/env python3
"""P2 stage: call tools/goast to count a repository's goroutine creation sites and concurrency primitive usage,
normalise by KLOC, and emit a result usable as one row of the paper's Table 2 / Table 4.

Usage:
    python scripts/02_static_metrics.py --repo vendor/etcd --app etcd \
        --out out/static_etcd.json

Prerequisite: a Go toolchain (go run), or first `cd tools/goast && go build -o ../../bin/goast`
              and point --goast-cmd at the built binary, avoiding a rebuild per repository.
"""
from __future__ import annotations

import argparse
import json
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPRO = HERE.parent
# Run from code/tools/goast so its own go.mod applies (goast uses the standard library only)
DEFAULT_GOAST = "go run ./tools/goast"


def run_goast(cmd: str, repo: Path, include_tests: bool, skips: list[str],
              include_vendor: bool = False) -> dict:
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tf:
        tmp = Path(tf.name)
    args = shlex.split(cmd) + ["-root", str(repo), "-json", str(tmp)]
    if include_tests:
        args.append("-include-tests")
    if include_vendor:
        args.append("-include-vendor")
    for s in skips:
        args += ["-skip", s]

    proc = subprocess.run(args, capture_output=True, text=True, cwd=str(REPRO))
    if proc.returncode != 0:
        tmp.unlink(missing_ok=True)
        raise RuntimeError(f"goast failed:\n{proc.stderr.strip()}")
    data = json.loads(tmp.read_text(encoding="utf-8"))
    tmp.unlink(missing_ok=True)
    return data


def count_code_lines(path: Path) -> int:
    """Approximates cloc's "code lines": skip blank lines, pure comments, and multi-line block comments."""
    code = 0
    in_block = False
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return 0
    for line in text.splitlines():
        s = line.strip()
        if not s:
            continue
        if in_block:
            if "*/" in s:
                in_block = False
                rest = s.split("*/", 1)[1].strip()
                if rest and not rest.startswith("//"):
                    code += 1
            continue
        if s.startswith("/*"):
            if "*/" not in s:
                in_block = True
            else:
                rest = s.split("*/", 1)[1].strip()
                if rest and not rest.startswith("//"):
                    code += 1
            continue
        if s.startswith("//"):
            continue
        code += 1
    return code


def count_kloc(repo: Path) -> tuple[float, float]:
    """Computes LOC under two rules; per-KLOC uses the first.

    Back-solving Table 2 shows the paper's denominator is **whole-repository code lines** (vendor included,
    tests included, comments and blanks removed):
    from "creation sites / per-KLOC" one gets Docker≈806K, etcd≈443K, K8s≈2322K;
    the ratio to this repository's whole-tree raw line count stays at 0.73–0.80, exactly cloc's code-to-raw ratio.
    Counting only non-vendor non-test raw lines differs by a factor of 2–6 (see out/table2_table4_compare.md).

    Returns (code lines incl. vendor, raw lines excl. vendor). The first aligns with the paper; the second is the old rule.
    """
    if shutil.which("cloc"):
        proc = subprocess.run(
            ["cloc", "--json", "--quiet", "--include-lang=Go", str(repo)],
            capture_output=True,
            text=True,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            try:
                info = json.loads(proc.stdout)
                code = info.get("Go", {}).get("code", 0)
                if code:
                    return code / 1000.0, code / 1000.0
            except json.JSONDecodeError:
                pass

    code_all = 0
    raw_novendor = 0
    for p in repo.rglob("*.go"):
        if ".git" in p.parts:
            continue
        code_all += count_code_lines(p)
        if "vendor" not in p.parts and not p.name.endswith("_test.go"):
            try:
                raw_novendor += p.read_bytes().count(b"\n") + 1
            except OSError:
                pass
    return code_all / 1000.0, raw_novendor / 1000.0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--app", required=True)
    ap.add_argument("--out", required=True, help="output JSON")
    ap.add_argument("--goast-cmd", default=DEFAULT_GOAST)
    ap.add_argument("--include-tests", action="store_true")
    ap.add_argument("--include-vendor", action="store_true",
                    help="whether creation-site/primitive counts include vendor (the paper's LOC denominator does; whether its numerator does needs checking)")
    ap.add_argument("--skip", action="append", default=[], help="extra directory to skip, repeatable")
    args = ap.parse_args()

    repo = Path(args.repo).expanduser().resolve()
    if not repo.is_dir():
        print(f"[x] directory does not exist: {repo}", file=sys.stderr)
        return 2

    print(f"[..] counting {args.app} ({repo})")
    counts = run_goast(args.goast_cmd, repo, args.include_tests, args.skip,
                       args.include_vendor)

    kloc, kloc_novendor = count_kloc(repo)
    kloc_src = "code_lines_incl_vendor"

    # Locks use the mechanical rule lock_calls: every .Lock/.Unlock/.RLock/.RUnlock call site counts,
    # independent of type inference, so it can be rechecked per repository with grep. counts["mutex"] is the strict rule,
    # which only recognises calls with a resolvable receiver and undercounts wrapper types (e.g. CRDB's syncutil.Mutex)
    # and embedded mutexes.
    locks = counts.get("lock_calls") or counts["mutex"]
    sm = locks + counts["atomic"] + counts["once"] + counts["waitgroup"] + counts["cond"]
    chan_all = counts["chan_make"] + counts["chan_send"] + counts["chan_recv"]
    # The paper's Table 4 chan column counts **send/recv** only, without make:
    # back-solving the paper's absolute values, send+recv equals exactly 11 on boltdb, 176 vs 181 on gRPC,
    # 698 vs 730 on K8s, 416 vs 393 on Docker, 863 vs 892 on etcd — five repositories agree;
    # including make overshoots systematically by 25%. make is kept for diagnostics only.
    chan = counts["chan_send"] + counts["chan_recv"]
    # The paper's Table 4 Misc column = sync.Pool (see the tools/goast comments and out/table2_table4_compare.md).
    # context.* is far too numerous and etcd's column is 0, so that cannot be the paper's rule; kept for diagnostics only.
    misc = counts.get("misc_pool", 0)
    mp = chan + misc
    total = sm + mp
    gsites = counts["go_stmt_normal"] + counts["go_stmt_anonymous"]

    def pct(v: int) -> float:
        return round(100.0 * v / total, 2) if total else 0.0

    result = {
        "app": args.app,
        "repo": str(repo),
        "kloc": round(kloc, 1),
        "kloc_raw_novendor": round(kloc_novendor, 1),
        "kloc_source": kloc_src,
        "raw_counts": counts,
        # Table 2
        "goroutine_sites_total": gsites,
        "goroutine_sites_normal": counts["go_stmt_normal"],
        "goroutine_sites_anonymous": counts["go_stmt_anonymous"],
        "goroutine_sites_per_kloc": round(gsites / kloc, 3) if kloc else None,
        # Table 4
        "primitives_total": total,
        "shared_memory_pct": pct(sm),
        "message_passing_pct": pct(mp),
        "pct": {
            "lock_calls": pct(locks),
            "mutex_strict": pct(counts["mutex"]),
            "atomic": pct(counts["atomic"]),
            "once": pct(counts["once"]),
            "waitgroup": pct(counts["waitgroup"]),
            "cond": pct(counts["cond"]),
            "chan": pct(chan),
            "chan_make_diagnostic": counts.get("chan_make", 0),
            "misc": pct(misc),
            "misc_context_diagnostic": counts.get("misc_context", 0),
        },
        "primitives_per_kloc": round(total / kloc, 2) if kloc else None,
    }

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")

    print(
        f"[ok] {args.app}: KLOC={result['kloc']}({kloc_src}) "
        f"goroutine creation sites={gsites} ({result['goroutine_sites_per_kloc']}/KLOC) "
        f"primitives={total} shared-memory={result['shared_memory_pct']}% message-passing={result['message_passing_pct']}%"
    )
    print(f"     -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
