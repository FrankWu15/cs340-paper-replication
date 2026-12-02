#!/usr/bin/env python3
"""P2 wrap-up: compare the static_*.json results cell by cell against the paper's Table 2 / Table 4.

Paper numbers come from go-study.pdf page 4 (the ASPLOS'19 original).
The column order was verified with pypdf's visitor_text, taking each cell's (x, y) coordinates:
  Table 2: Application | Normal F. | Anonymous F. | Total | Per KLOC
  Table 4: Application | Mutex | atomic | Once | WaitGroup | Cond | chan | Misc. | Total
Note that Table 4's header and data columns align one-for-one in x (363.9/387.3/412.1/431.4/469.7/491.7/512.1),
so an atomic/Once misalignment is not possible.

Usage:
    python scripts/03_compare_paper.py --static-dir out \
        --out out/table2_table4_compare.md
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPRO = HERE.parent

# ---- the paper's tables (go-study.pdf p.4) ----
# Key order is the column order; do not change it.
PAPER_T2 = {
    "docker": {"normal": 33, "anon": 112, "total": 145, "per_kloc": 0.18},
    "kubernetes": {"normal": 301, "anon": 233, "total": 534, "per_kloc": 0.23},
    "etcd": {"normal": 86, "anon": 211, "total": 297, "per_kloc": 0.67},
    "cockroachdb": {"normal": 27, "anon": 125, "total": 152, "per_kloc": 0.29},
    "grpc-go": {"normal": 14, "anon": 30, "total": 44, "per_kloc": 0.83},
    "boltdb": {"normal": 2, "anon": 0, "total": 2, "per_kloc": 0.22},
}

# Percentages plus total absolute count; absolute = round(pct * total)
PAPER_T4 = {
    "docker": {
        "pct": [62.62, 1.06, 4.75, 1.70, 0.99, 27.87, 0.99],
        "total": 1410,
    },
    "kubernetes": {
        "pct": [70.34, 1.21, 6.13, 2.68, 0.96, 18.48, 0.20],
        "total": 3951,
    },
    "etcd": {
        "pct": [45.01, 0.63, 7.18, 3.95, 0.24, 42.99, 0.0],
        "total": 2075,
    },
    "cockroachdb": {
        "pct": [55.90, 0.49, 3.76, 8.57, 1.48, 28.23, 1.57],
        "total": 3245,
    },
    "grpc-go": {
        "pct": [61.20, 1.15, 4.20, 7.00, 1.65, 23.03, 1.78],
        "total": 786,
    },
    "boltdb": {
        "pct": [70.21, 2.13, 0.0, 0.0, 0.0, 23.40, 4.26],
        "total": 47,
    },
}

COLS = ["Mutex", "atomic", "Once", "WaitGroup", "Cond", "chan", "Misc."]
ORDER = ["docker", "kubernetes", "etcd", "cockroachdb", "grpc-go", "boltdb"]
LABEL = {
    "docker": "Docker",
    "kubernetes": "Kubernetes",
    "etcd": "etcd",
    "cockroachdb": "CockroachDB",
    "grpc-go": "gRPC-Go",
    "boltdb": "BoltDB",
}


def our_row(d: dict) -> list[int]:
    """Our absolute counts in Table 4's column order."""
    r = d["raw_counts"]
    return [
        r["lock_calls"],
        r["atomic"],
        r["once"],
        r["waitgroup"],
        r["cond"],
        r["chan_send"] + r["chan_recv"],
        r.get("misc_pool", 0),
    ]


def dev(paper: float, ours: float) -> str:
    if paper == 0:
        return "0=0" if ours == 0 else f"0→{ours}"
    if ours == 0:
        return f"{paper}→0"
    return f"{(ours - paper) / paper * 100:+.1f}%"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--static-dir", default=str(REPRO / "out"))
    ap.add_argument("--out", default=str(REPRO / "out" / "table2_table4_compare.md"))
    args = ap.parse_args()

    sdir = Path(args.static_dir)
    data = {}
    for app in ORDER:
        p = sdir / f"static_{app}.json"
        if not p.exists():
            print(f"[!] missing {p}, skipping {app}")
            continue
        data[app] = json.loads(p.read_text(encoding="utf-8"))

    L: list[str] = []
    L.append("# P2 cell-by-cell comparison with the paper's Table 2 / Table 4\n")
    L.append("Paper numbers come from the original text of `go-study.pdf` page 4. The column order was verified from PDF text coordinates")
    L.append("(Table 4 header x coordinates 363.9 / 387.3 / 412.1 / 431.4 / 469.7 / 491.7 / 512.1")
    L.append("correspond one-for-one to the data columns), so no column is misaligned.\n")

    # ---------- Table 2 ----------
    L.append("## 1. Table 2: goroutine creation sites\n")
    L.append("| Project | Normal paper/ours | Anonymous paper/ours | Total paper/ours | Delta | Per KLOC paper/ours | Delta |")
    L.append("|---|---|---|---|---|---|---|")
    t2_tot_dev = []
    for app in ORDER:
        if app not in data:
            continue
        d = data[app]
        r = d["raw_counts"]
        p = PAPER_T2[app]
        ours_n = r["go_stmt_normal"]
        ours_a = r["go_stmt_anonymous"]
        ours_t = d["goroutine_sites_total"]
        ours_k = d["goroutine_sites_per_kloc"]
        t2_tot_dev.append(abs(ours_t - p["total"]) / p["total"])
        L.append(
            f"| {LABEL[app]} | {p['normal']} / {ours_n} | {p['anon']} / {ours_a} "
            f"| {p['total']} / {ours_t} | {dev(p['total'], ours_t)} "
            f"| {p['per_kloc']:.2f} / {ours_k:.3f} | {dev(p['per_kloc'], ours_k)} |"
        )
    L.append("")
    L.append(f"Average absolute deviation of the Total column: **{sum(t2_tot_dev)/len(t2_tot_dev)*100:.1f}%**.\n")

    # ---------- Table 4 ----------
    L.append("## 2. Table 4: concurrency primitive usage\n")
    L.append("The table below gives **absolute counts** (paper values recovered as `percentage × Total`, rounded, so per-row sums may be off by 1).\n")
    for app in ORDER:
        if app not in data:
            continue
        d = data[app]
        p = PAPER_T4[app]
        paper_abs = [round(x * p["total"] / 100) for x in p["pct"]]
        ours = our_row(d)
        L.append(f"### {LABEL[app]}\n")
        L.append("| | " + " | ".join(COLS) + " | Total |")
        L.append("|---" * (len(COLS) + 2) + "|")
        L.append("| paper | " + " | ".join(str(v) for v in paper_abs) + f" | {p['total']} |")
        L.append("| ours | " + " | ".join(str(v) for v in ours) + f" | {d['primitives_total']} |")
        L.append(
            "| delta | "
            + " | ".join(dev(a, b) for a, b in zip(paper_abs, ours))
            + f" | {dev(p['total'], d['primitives_total'])} |"
        )
        L.append("")

    # ---------- column-level summary ----------
    L.append("### Column-level delta summary\n")
    L.append("Average of per-repository relative deviations (repositories with a paper value <5 are skipped, to avoid small numbers amplifying noise).\n")
    L.append("| Column | Paper total | Our total | Total delta | Per-repo average absolute delta | Comparability |")
    L.append("|---|---|---|---|---|---|")
    col_stats = []
    for i, col in enumerate(COLS):
        p_sum = o_sum = 0
        devs = []
        for app in ORDER:
            if app not in data:
                continue
            p_abs = round(PAPER_T4[app]["pct"][i] * PAPER_T4[app]["total"] / 100)
            o_abs = our_row(data[app])[i]
            p_sum += p_abs
            o_sum += o_abs
            if p_abs >= 5:
                devs.append(abs(o_abs - p_abs) / p_abs)
        avg = sum(devs) / len(devs) if devs else 0.0
        verdict = "reproducible" if avg < 0.15 else ("partial" if avg < 0.35 else "not comparable")
        L.append(
            f"| {col} | {p_sum} | {o_sum} | {dev(p_sum, o_sum)} "
            f"| {avg*100:.1f}% | {verdict} |"
        )
        col_stats.append((col, avg))
    L.append("")

    # observation: the Once / atomic anomaly
    L.append("### About the Once and atomic columns\n")
    L.append("The deviations in these two columns are not random but **systematically mirrored**: the paper's `atomic` column is\n"
             "close to our `sync.Once` usage count on 6/6 repositories (Docker 15↔14, K8s 48↔45, etcd 13↔11,\n"
             "CRDB 16↔13, gRPC 9↔9, BoltDB 1↔1, average deviation about 8%), while the paper's `Once` column is 5–10 times\n"
             "our `sync.Once` count.\n")
    L.append("**Typesetting misalignment can be excluded**: pypdf gives Table 4's header word x coordinates as")
    L.append("363.9 / 387.3 / 412.1 / 431.4 / 469.7 / 491.7 / 512.1, aligning one-for-one with the data columns of all six rows")
    L.append("(e.g. the Docker row at 364.5 / 390.3 / 412.3 / 441.1 / 470.3 / 489.9 / 512.4).")
    L.append("So it can only be that **the authors' counting script classifies things differently from the usual understanding** (for example")
    L.append("putting `sync.Once` in the atomic column, and some other primitive class in the Once column). We do not have the authors' script and cannot")
    L.append("determine the exact rule, so the `Once` and `atomic` columns are marked \"not comparable\" and excluded from the reproduction conclusions.")
    L.append("`WaitGroup` and `Cond` likewise differ by a factor of 1.5–3 and are marked not comparable as well.\n")
    L.append("**Total remains comparable**: the positive and negative deviations of the columns cancel when summed, so Total's deviation (mostly within ±9%)")
    L.append("is actually smaller than most single columns'.\n")

    # ---------- summary ----------
    L.append("## 3. Summary\n")
    L.append("| Project | Paper total | Our total | Delta | Paper LOC (back-solved) | Our code lines | Delta |")
    L.append("|---|---|---|---|---|---|---|")
    tot_dev = []
    loc_dev = []
    for app in ORDER:
        if app not in data:
            continue
        d = data[app]
        p = PAPER_T4[app]
        implied_loc = p["total"] and PAPER_T2[app]["total"] / PAPER_T2[app]["per_kloc"]
        tot_dev.append(abs(d["primitives_total"] - p["total"]) / p["total"])
        loc_dev.append(abs(d["kloc"] - implied_loc) / implied_loc)
        L.append(
            f"| {LABEL[app]} | {p['total']} | {d['primitives_total']} "
            f"| {dev(p['total'], d['primitives_total'])} "
            f"| {implied_loc:.0f}K | {d['kloc']:.1f}K | {dev(implied_loc, d['kloc'])} |"
        )
    L.append("")
    L.append(
        f"- Table 4 Total average absolute deviation **{sum(tot_dev)/len(tot_dev)*100:.1f}%**; "
        f"LOC average absolute deviation **{sum(loc_dev)/len(loc_dev)*100:.1f}%**."
    )
    L.append("- LOC is back-solved from Table 2's \"creation sites ÷ per-KLOC\", which is comparable to our \"whole-repository code lines\" rule.\n")

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(L), encoding="utf-8")
    print(f"[ok] -> {out}")

    # stdout summary
    print(f"    Table2 Total average deviation {sum(t2_tot_dev)/len(t2_tot_dev)*100:.1f}%")
    print(f"    Table4 Total average deviation {sum(tot_dev)/len(tot_dev)*100:.1f}%")
    print(f"    LOC average deviation {sum(loc_dev)/len(loc_dev)*100:.1f}%")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
