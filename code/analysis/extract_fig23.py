#!/usr/bin/env python3
"""extract_fig23.py -- reverse-engineer the curve values of the paper's Figure 2 / Figure 3 from the PDF.

The paper gives no data table for Fig 2/3, only the figures. To judge "are our curves like the paper's",
the polylines have to be turned back into numbers. The approach matches the one used for Fig 4 (pull vector paths with get_drawings):

    1. calibrate by least squares against the y-axis tick labels (0, 0.2, ... 1) and x-axis tick labels (15−02 ... 18−05),
       establishing a linear "pixel -> data value" mapping;
    2. take stroked paths inside the panel with items >= 10 and map each point to (quarter index, proportion);
    3. map colour -> application from the legend swatch positions.

Two things cannot be resolved:
    * Docker and etcd are both solid black (0,0,0) in the legend, so the two black lines cannot be told apart by colour alone;
    * BoltDB's green line is drawn only for one stretch in Fig 2 (x 158->214); elsewhere it is covered by other lines and
      pymupdf still returns only the visible segment.
So this script outputs approximations of the "identifiable curves", accurate to about ±0.02 (roughly 1.5 px).

Usage:
    python extract_fig23.py --pdf ../../go-study.pdf --panel 2 --out fig2_paper.csv
"""
from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path

import pymupdf

# horizontal extents of the two panels (measured from the legend swatches and polyline rects)
PANELS = {
    "2": {"x0": 88.0, "x1": 220.0, "y0": 80.0, "y1": 158.0, "lab_x": 70.0, "lab_xmax": 82.0},
    "3": {"x0": 255.0, "x1": 386.0, "y0": 80.0, "y1": 152.0, "lab_x": 239.0, "lab_xmax": 252.0},
}

YLAB = re.compile(r"^(0|1|0\.\d)$")
XLAB = re.compile(r"^1[5-8][−-]\d\d$")


def fit(pairs):
    """Least squares y = a + b*x, returns (a, b, rms)."""
    n = len(pairs)
    sx = sum(p[0] for p in pairs)
    sy = sum(p[1] for p in pairs)
    sxx = sum(p[0] * p[0] for p in pairs)
    sxy = sum(p[0] * p[1] for p in pairs)
    den = n * sxx - sx * sx
    b = (n * sxy - sx * sy) / den
    a = (sy - b * sx) / n
    rms = (sum((a + b * p[0] - p[1]) ** 2 for p in pairs) / n) ** 0.5
    return a, b, rms


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pdf", required=True)
    ap.add_argument("--page", type=int, default=5, help="1-based page number")
    ap.add_argument("--panel", choices=["2", "3"], required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    doc = pymupdf.open(args.pdf)
    page = doc[args.page - 1]
    box = PANELS[args.panel]

    # ---- calibration: y axis from tick label centres, x axis from tick label centres
    y_pairs, x_pairs = [], []
    for block in page.get_text("dict")["blocks"]:
        for line in block.get("lines", []):
            for span in line["spans"]:
                t = span["text"].strip()
                x0, y0, x1, y1 = span["bbox"]
                cy = (y0 + y1) / 2
                if (YLAB.match(t) and box["lab_x"] <= x0 <= box["lab_xmax"]
                        and box["y0"] <= cy <= box["y1"]):
                    y_pairs.append((float(t), cy))
                if XLAB.match(t):
                    cx = (x0 + x1) / 2
                    if box["x0"] - 10 <= cx <= box["x1"] + 10:
                        x_pairs.append((cx, t))

    y_pairs.sort(key=lambda p: p[1], reverse=True)   # larger value on top (smaller y)
    if len(y_pairs) < 5 or len(x_pairs) < 10:
        print(f"[x] too few calibration points: y={len(y_pairs)} x={len(x_pairs)}")
        return 1
    a0, b0, rms0 = fit([(v, y) for v, y in y_pairs])
    # y = a0 + b0*v  ->  v = (y - a0)/b0
    print(f"[calib] y axis: y = {a0:.2f} + {b0:.2f}*v  rms={rms0:.2f}px  n={len(y_pairs)}")
    print("[calib] v=1 at pixel y=%.2f, v=0 at pixel y=%.2f" % (a0 + b0, a0))

    x_pairs.sort()
    idx = list(range(len(x_pairs)))
    ax_, bx_, rmsx = fit(list(zip(idx, [p[0] for p in x_pairs])))
    print(f"[calib] x axis: x = {ax_:.2f} + {bx_:.2f}*i  rms={rmsx:.2f}px  n={len(x_pairs)}")

    def to_v(y: float) -> float:
        return (y - a0) / b0

    def to_i(x: float) -> float:
        return (x - ax_) / bx_

    rows = []
    for d in page.get_drawings():
        r = d["rect"]
        if not (box["x0"] <= r.x0 and r.x1 <= box["x1"] and box["y0"] <= r.y0 and r.y1 <= box["y1"]):
            continue
        if len(d["items"]) < 10 or d["type"] != "s":
            continue
        col = tuple(round(c, 2) for c in d["color"]) if d.get("color") else None
        pts = []
        for it in d["items"]:
            if it[0] == "l":
                p1, p2 = it[1], it[2]
                if not pts:
                    pts.append(p1)
                pts.append(p2)
        if len(pts) < 8:
            continue
        vals = [(round(to_i(p.x), 2), round(to_v(p.y), 3)) for p in pts]
        rows.append({"panel": args.panel, "color": col, "n": len(vals),
                     "points": ";".join(f"{i:.1f}:{v:.3f}" for i, v in vals)})
        print(f"  color={col} n={len(vals)} v_first={vals[0][1]:.3f} v_last={vals[-1][1]:.3f}")

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with open(out, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["panel", "color", "n", "points"])
        w.writeheader()
        w.writerows(rows)
    print(f"[done] {len(rows)} curves -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
