#!/usr/bin/env python3
"""count_primitives.py -- count concurrency primitive use sites in gRPC-C (the C/C++ implementation).

The paper's §3.2 control experiment:
    "gRPC-C only uses lock, and it is used in 746 places (5.3 primitive usages
     per KLOC). gRPC-Go uses eight different types of primitives in 786 places
     (14.8 primitive usages per KLOC)."

The paper gives only 746, the 140K figure, and the 5.3 density, with no counting rule. This script writes the rule down so it can be checked:

    Scope   src/core/ + include/            (the C core only; php/ruby and other language bindings excluded)
    Exclude third_party/, *.py, *.rb and other non-C/C++ files
    Count   each **call site** of the three kinds below once; function declarations/definitions do not count:
              gpr_mu_lock()  gpr_mu_unlock()  gpr_mu_trylock()
            — the same rule as goast's lock_calls on the Go side: both .Lock and .Unlock count,
              because the paper's Table 4 Mutex column also counts call sites (verified in P2).

    Extra counts (not part of 746): gpr_mu_init/destroy (object lifecycle, not use sites),
    gpr_cv_* (condition variables; the paper explicitly says gRPC-C "only uses lock", so they are excluded from the type count).

Usage:
    python count_primitives.py --root /path/to/grpc --json out.json
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
from pathlib import Path

C_EXTS = (".c", ".cc", ".cpp", ".h", ".hpp")
SKIP_DIRS = {"third_party", ".git", "node_modules"}

# A call site is the function name followed by optional whitespace and an opening parenthesis; not preceded by an identifier character
CALL = {
    "mu_lock": re.compile(r"(?<![A-Za-z0-9_])gpr_mu_lock\s*\("),
    "mu_unlock": re.compile(r"(?<![A-Za-z0-9_])gpr_mu_unlock\s*\("),
    "mu_trylock": re.compile(r"(?<![A-Za-z0-9_])gpr_mu_trylock\s*\("),
    "mu_init": re.compile(r"(?<![A-Za-z0-9_])gpr_mu_init\s*\("),
    "mu_destroy": re.compile(r"(?<![A-Za-z0-9_])gpr_mu_destroy\s*\("),
    "rwlock_rdlock": re.compile(r"(?<![A-Za-z0-9_])gpr_rwlock_rdlock\s*\("),
    "rwlock_wrlock": re.compile(r"(?<![A-Za-z0-9_])gpr_rwlock_wrlock\s*\("),
    "rwlock_unlock": re.compile(r"(?<![A-Za-z0-9_])gpr_rwlock_unlock\s*\("),
    "cv_wait": re.compile(r"(?<![A-Za-z0-9_])gpr_cv_wait\s*\("),
    "cv_signal": re.compile(r"(?<![A-Za-z0-9_])gpr_cv_signal\s*\("),
    "cv_broadcast": re.compile(r"(?<![A-Za-z0-9_])gpr_cv_broadcast\s*\("),
}

# Function definition/declaration lines look like `void gpr_mu_lock(gpr_mu* mu) {` or `GPRAPI void gpr_mu_lock(...)`
DECL = re.compile(r"^\s*(?:[A-Za-z_][A-Za-z0-9_]*\s+)+[*\s]*gpr_mu_(?:lock|unlock|trylock)\s*\(")


def code_lines(text: str) -> tuple[int, int]:
    """Returns (code lines, raw lines). Comments and blank lines are excluded, same rule as 02_static_metrics.py."""
    code, raw, in_block = 0, 0, False
    for line in text.splitlines():
        raw += 1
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
    return code, raw


def count_file(path: Path) -> tuple[dict, int, int]:
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return {}, 0, 0
    hits = {}
    for name, rx in CALL.items():
        n = len(rx.findall(text))
        if n:
            hits[name] = n
    # function declarations in headers are not call sites: e.g. `GPRAPI void gpr_mu_lock(gpr_mu* mu);`
    if path.suffix in (".h", ".hpp"):
        decl = sum(1 for line in text.splitlines()
                   if DECL.match(line) and line.rstrip().endswith(";"))
        if decl:
            hits["_decl_skipped"] = decl
    code, raw = code_lines(text)
    return hits, code, raw


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--subdirs", nargs="*", default=["src/core", "include"])
    ap.add_argument("--json", default="")
    args = ap.parse_args()

    root = Path(args.root).expanduser().resolve()
    total = {k: 0 for k in CALL}
    code_total = raw_total = files = 0
    per_dir: dict[str, int] = {}

    for sub in args.subdirs:
        base = root / sub
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            for fn in filenames:
                if not fn.endswith(C_EXTS):
                    continue
                p = Path(dirpath) / fn
                hits, code, raw = count_file(p)
                if not hits and not code:
                    continue
                files += 1
                code_total += code
                raw_total += raw
                for k, v in hits.items():
                    if k in total:
                        total[k] += v
                per_dir[sub] = per_dir.get(sub, 0) + sum(
                    v for k, v in hits.items() if k in total)

    decl_skipped = 0
    for sub in args.subdirs:
        for p in (root / sub).rglob("*.h"):
            try:
                text = p.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            decl_skipped += sum(1 for line in text.splitlines()
                                if DECL.match(line) and line.rstrip().endswith(";"))

    usage = total["mu_lock"] + total["mu_unlock"] + total["mu_trylock"]
    locks_all = usage + total["rwlock_rdlock"] + total["rwlock_wrlock"] + total["rwlock_unlock"]
    version = ""
    try:
        version = subprocess.run(["git", "-C", str(root), "describe", "--tags", "--always"],
                                 capture_output=True, text=True).stdout.strip()
    except OSError:
        pass

    out = {
        "root": str(root),
        "version": version,
        "subdirs": args.subdirs,
        "files": files,
        "code_lines": code_total,
        "raw_lines": raw_total,
        "kloc_code": round(code_total / 1000.0, 1),
        "kloc_raw": round(raw_total / 1000.0, 1),
        "counts": total,
        "lock_usage": usage,          # what corresponds to the paper's 746
        "lock_usage_all": locks_all,  # rwlock included
        "per_kloc_code": round(usage / (code_total / 1000.0), 2) if code_total else None,
        "per_kloc_raw": round(usage / (raw_total / 1000.0), 2) if raw_total else None,
        "header_decls_skipped": decl_skipped,
        "per_dir_usage": per_dir,
    }
    text = json.dumps(out, ensure_ascii=False, indent=2)
    if args.json:
        Path(args.json).write_text(text, encoding="utf-8")
    print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
