#!/usr/bin/env python3
"""P0 stage: parse the paper artifact and assemble the three input kinds into usable data tables.

Inputs (--artifact points at the extracted go-concurrency-bugs-master):
    blocking-bugs/{app}/*.txt       83 fix patches
    non-blocking-bugs/{app}/*.txt   86 fix patches
    bug table.xlsx                  3 worksheets: application / blocking / non-blocking

Outputs (--outdir, default repro/data):
    bug_table_application.csv       raw data of the paper's Table 1 (6 projects)
    bug_table_blocking.csv          85 blocking-bug annotations
    bug_table_non_blocking.csv      86 non-blocking-bug annotations
    bugs_master.csv                 171-row master table (the single entry point for P1/P4)
    artifact_manifest.csv           manifest of 169 patches (patch <-> bug linkage)
    p0_artifact_checks.md           consistency check report

Three pitfalls of the xlsx (all handled here):
  1. both sheets end in a block "per-project summary + sum:" which is not data;
  2. in the rows boltdb#392 / boltdb#240 the BugID was put into the commit-hash column (these two bugs have no fix commit);
  3. the header has duplicate column names (two "Misc"), so suffixes are added automatically.

No openpyxl dependency: an xlsx is just zip + XML, parsed with the standard library.
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import re
import zipfile
from collections import Counter
from pathlib import Path
from xml.etree import ElementTree as ET

NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
RELNS = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"
PKGRELNS = "{http://schemas.openxmlformats.org/package/2006/relationships}"

BUGID_RE = re.compile(r"^[A-Za-z][\w.-]*#\d+$")
SHA_RE = re.compile(r"^[0-9a-f]{40}$")

# the upstream blocking / non-blocking worksheets misspell one application name;
# BugID "kbernetes#49404" must be read as "kubernetes#49404" everywhere downstream
BUGID_TYPOS = {"kbernetes": "kubernetes"}

APP_ALIAS = {
    "docker": "docker", "moby": "docker",
    "kubernetes": "kubernetes",
    "etcd": "etcd",
    "cockroachdb": "cockroachdb", "cockroach": "cockroachdb",
    "grpc": "grpc-go", "grpc-go": "grpc-go",
    "boltdb": "boltdb", "bolt": "boltdb",
}


def pkg_name(v: str) -> str:
    v = (v or "").strip().lower()
    return APP_ALIAS.get(v, v)


# ---------------- xlsx parsing ----------------

def read_xlsx(path: Path) -> dict[str, list[dict[str, str]]]:
    """Returns {sheet name: [ {column letter: value}, ... ]}, with row 1 as the header."""
    z = zipfile.ZipFile(path)
    shared: list[str] = []
    if "xl/sharedStrings.xml" in z.namelist():
        root = ET.fromstring(z.read("xl/sharedStrings.xml"))
        shared = ["".join(t.text or "" for t in si.iter(NS + "t")) for si in root.findall(NS + "si")]

    rels: dict[str, str] = {}
    if "xl/_rels/workbook.xml.rels" in z.namelist():
        for rel in ET.fromstring(z.read("xl/_rels/workbook.xml.rels")).findall(PKGRELNS + "Relationship"):
            target = rel.get("Target", "")
            if not target.startswith("/"):
                target = "xl/" + target.lstrip("./")
            rels[rel.get("Id", "")] = target

    out: dict[str, list[dict[str, str]]] = {}
    for sh in ET.fromstring(z.read("xl/workbook.xml")).iter(NS + "sheet"):
        target = rels.get(sh.get(RELNS + "id") or "")
        if not target or target not in z.namelist():
            continue
        rows: list[dict[str, str]] = []
        for r in ET.fromstring(z.read(target)).iter(NS + "row"):
            cells: dict[str, str] = {}
            for c in r.iter(NS + "c"):
                m = re.match(r"[A-Z]+", c.get("r") or "")
                if not m:
                    continue
                if c.get("t") == "inlineStr":
                    val = "".join(t.text or "" for t in c.iter(NS + "t"))
                else:
                    v = c.find(NS + "v")
                    if v is None or v.text is None:
                        continue
                    val = shared[int(v.text)] if c.get("t") == "s" else v.text
                cells[m.group()] = val.strip()
            if cells:
                rows.append(cells)
        out[sh.get("name") or ""] = rows
    return out


def col_index(col: str) -> int:
    n = 0
    for ch in col:
        n = n * 26 + (ord(ch) - 64)
    return n


def to_dicts(rows: list[dict[str, str]], header_idx: int = 0,
             sub_idx: int | None = None) -> tuple[list[str], list[dict[str, str]]]:
    """Maps the header to unique field names; drops all-empty rows.

    Some sheets have multi-row headers (application's A1 is the title "table 1", the real header is row 2,
    and row 3 is the sub-header "# deadlock / #non-deadlock"), hence the optional header_idx / sub_idx.
    """
    if len(rows) <= header_idx:
        return [], []
    hdr = rows[header_idx]
    sub = rows[sub_idx] if sub_idx is not None and len(rows) > sub_idx else {}
    all_cols = {c for r in rows for c in r}
    fields: list[str] = []
    mapping: dict[str, str] = {}
    for c in sorted(all_cols, key=col_index):
        base = (hdr.get(c) or sub.get(c) or f"col{c}").strip()
        name, k = base, 2
        while name in fields:
            name = f"{base}_{k}"
            k += 1
        fields.append(name)
        mapping[c] = name
    start = (sub_idx if sub_idx is not None else header_idx) + 1
    out = []
    for r in rows[start:]:
        d = {mapping[c]: v for c, v in r.items() if c in mapping}
        if any(v for v in d.values()):
            out.append(d)
    return fields, out


def excel_serial_to_date(v: str) -> str:
    try:
        n = int(float(v))
    except (TypeError, ValueError):
        return v
    if 20000 < n < 60000:
        return (dt.date(1899, 12, 30) + dt.timedelta(days=n)).isoformat()
    return v


# ---------------- patch parsing ----------------

def parse_patch(path: Path) -> dict:
    text = path.read_text(encoding="utf-8", errors="replace")
    m = re.search(r"^commit ([0-9a-f]{40})\s*$", text, re.M)
    sha = m.group(1) if m else path.stem

    lines = text.split("\n")
    subject = ""
    for i, line in enumerate(lines):
        if line.startswith("commit "):
            for nxt in lines[i + 1:]:
                if nxt.startswith("diff --git"):
                    break
                if nxt.startswith("    ") and nxt.strip():
                    subject = nxt.strip()
                    break
            break

    files = re.findall(r"^diff --git a/(.+?) b/", text, re.M)
    ins = sum(1 for l in lines if l.startswith("+") and not l.startswith("+++"))
    dele = sum(1 for l in lines if l.startswith("-") and not l.startswith("---"))
    return {
        "subject": subject,
        "changed_files": ";".join(files),
        "n_files": len(files),
        "insertions": ins,
        "deletions": dele,
    }


# ---------------- main flow ----------------

def main() -> int:
    here = Path(__file__).resolve()
    team = here.parents[2]
    ap = argparse.ArgumentParser()
    ap.add_argument("--artifact", default=str(team / "go-concurrency-bugs-master"))
    ap.add_argument("--outdir", default=str(here.parents[1] / "data"))
    args = ap.parse_args()

    art = Path(args.artifact)
    outdir = Path(args.outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    if not (art / "bug table.xlsx").exists():
        raise SystemExit(f"[x] artifact not found: {art}")

    sheets = read_xlsx(art / "bug table.xlsx")
    print("[.] worksheets:", list(sheets))

    def dump(name: str, fields: list[str], rows: list[dict]) -> Path:
        fn = outdir / name
        with fn.open("w", newline="", encoding="utf-8-sig") as fh:
            w = csv.DictWriter(fh, fieldnames=fields, extrasaction="ignore")
            w.writeheader()
            w.writerows(rows)
        return fn

    # ---- 1) application (Table 1) ----
    a_fields, a_rows = to_dicts(sheets.get("application", []), header_idx=1, sub_idx=2)
    a_rows = [r for r in a_rows
              if (r.get("app.") or "").strip() and (r.get("Stars") or "").strip().isdigit()]
    date_fields = [f for f in a_fields if f in ("Start", "Date")]
    for r in a_rows:
        for f in date_fields:
            r[f] = excel_serial_to_date(r.get(f, ""))
    dump("bug_table_application.csv", a_fields, a_rows)
    print(f"    application: {len(a_rows)} projects")

    # ---- 2) blocking / non-blocking annotations ----
    tables: dict[str, list[dict]] = {}
    for sheet, behavior in (("blocking", "blocking"), ("non-blocking", "non-blocking")):
        fields, rows = to_dicts(sheets.get(sheet, []))
        clean = []
        for r in rows:
            b = (r.get("commit hash") or "").strip()
            c = (r.get("BugID") or "").strip()
            if c.lower() == "none":
                c = ""
            for bad, good in BUGID_TYPOS.items():
                if c.startswith(bad + "#"):
                    c = good + c[len(bad):]
                    r["BugID"] = c
            # pitfall 2: the BugID was put into the commit-hash column (these two bugs have no fix commit)
            if BUGID_RE.match(b) and not BUGID_RE.match(c):
                b, c = "", b
                r["BugID"] = c
                r["commit hash"] = ""
            # data-row test: a 40-char commit hash, or a BugID (the trailing summary rows have neither)
            is_sha = bool(SHA_RE.match(b.lower()))
            if not is_sha and not BUGID_RE.match(c):
                continue
            r["_sha"] = b.lower() if is_sha else ""
            r["_behavior"] = behavior
            r["uid"] = c or f"{pkg_name(r.get('application',''))}@{r['_sha'][:8]}"
            clean.append(r)
        tables[behavior] = clean
        dump(f"bug_table_{sheet.replace('-', '_')}.csv", fields + ["_sha", "_behavior", "uid"], clean)
        print(f"    {sheet}: {len(clean)} rows"
              f" (no commit hash {sum(1 for r in clean if not r['_sha'])},"
              f" no BugID {sum(1 for r in clean if not r.get('BugID'))})")

    # ---- 3) patches ----
    patches = []
    for behavior, sub in (("blocking", "blocking-bugs"), ("non-blocking", "non-blocking-bugs")):
        for p in sorted((art / sub).rglob("*.txt")):
            rec = parse_patch(p)
            rec.update({
                "behavior": behavior,
                "app": p.parent.name,
                "fix_commit": p.stem,
                "patch_file": p.relative_to(art).as_posix(),
            })
            patches.append(rec)
    nb = sum(1 for p in patches if p["behavior"] == "blocking")
    print(f"[.] patches: {len(patches)} (blocking {nb} / non-blocking {len(patches)-nb})")

    # ---- 4) linkage: patch <-> bug ----
    bug_by_sha12 = {}
    for r in tables["blocking"] + tables["non-blocking"]:
        if r["_sha"]:
            bug_by_sha12.setdefault(r["_sha"][:12], r)

    manifest = []
    for p in patches:
        t = bug_by_sha12.get(p["fix_commit"].lower()[:12], {})
        manifest.append({
            "bug_id": t.get("BugID", ""),
            "app": p["app"],
            "behavior": p["behavior"],
            "reproduced": t.get("Reproduced?", ""),
            "fix_commit": p["fix_commit"],
            "subject": p["subject"],
            "n_files": p["n_files"],
            "insertions": p["insertions"],
            "deletions": p["deletions"],
            "patch_size": t.get("patch size") or t.get("patch-size") or "",
            "matched": "1" if t else "0",
            "patch_file": p["patch_file"],
        })
    dump("artifact_manifest.csv", list(manifest[0].keys()), manifest)
    unmatched = [m["fix_commit"] for m in manifest if m["matched"] == "0"]
    print(f"[ok] artifact_manifest.csv: {len(manifest)} rows ({len(unmatched)} unmatched)")

    # ---- 5) 171-row master table ----
    patch_by_sha32 = {p["fix_commit"].lower(): p for p in patches}
    master = []
    for r in tables["blocking"] + tables["non-blocking"]:
        sha = r["_sha"].lower()
        p = patch_by_sha32.get(sha)
        master.append({
            "uid": r.get("uid", ""),
            "bug_id": r.get("BugID", ""),
            "app": pkg_name(r.get("application", "")),
            "behavior": r["_behavior"],
            "reproduced": r.get("Reproduced?", ""),
            "fix_commit": sha,
            "has_patch": "1" if p else "0",
            "patch_file": p["patch_file"] if p else "",
            "patch_size": r.get("patch size") or r.get("patch-size") or "",
            "cause_group": ("message_passing" if (r.get("message") or "").strip() == "1"
                            else "shared_memory" if (r.get("shared") or "").strip() == "1" else ""),
            "fix_strategy": "",
            "notes": "",
        })
    dump("bugs_master.csv", list(master[0].keys()), master)
    print(f"[ok] bugs_master.csv: {len(master)} rows (with patch {sum(1 for m in master if m['has_patch']=='1')})")

    # ---- 5b) P4 reproduction targets: bugs the authors marked Reproduced?=1 ----
    targets = [m for m in master if m["reproduced"] == "1"]
    dump("repro_targets.csv",
         ["uid", "bug_id", "app", "behavior", "fix_commit", "has_patch", "patch_file", "cause_group"],
         targets)
    nb_t = sum(1 for m in targets if m["behavior"] == "blocking")
    print(f"[ok] repro_targets.csv: {len(targets)} rows (blocking {nb_t} / non-blocking {len(targets)-nb_t})")

    # ---- 6) check report ----
    def counts(rows, col):
        return Counter((r.get(col) or "").strip() for r in rows)

    lines = ["# P0 artifact consistency check", "",
             f"- artifact: `{art}`",
             f"- generated at: {dt.datetime.now():%Y-%m-%d %H:%M}", "",
             "## Count reconciliation", "", "| Item | Parsed here | Paper | Delta |", "|---|---|---|---|"]
    bl, nbl = tables["blocking"], tables["non-blocking"]
    lines.append(f"| blocking bug rows | {len(bl)} | 85 | {len(bl)-85:+d} |")
    lines.append(f"| non-blocking bug rows | {len(nbl)} | 86 | {len(nbl)-86:+d} |")
    lines.append(f"| total | {len(bl)+len(nbl)} | 171 | {len(bl)+len(nbl)-171:+d} |")
    lines.append(f"| patch files | {len(patches)} | — | — |")
    lines.append(f"| bugs without a patch | {sum(1 for m in master if m['has_patch']=='0')} | — | — |")
    lines.append(f"| unique uid | {len({m['uid'] for m in master})} | 171 | {len({m['uid'] for m in master})-171:+d} |")
    lines.append(f"| rows with a BugID | {sum(1 for m in master if m['bug_id'])} | — | — |")
    lines.append("")

    lines += ["## Reproduced? distribution (P4's ground truth)", "",
              "| Group | Marked 1 | Marked 0 | Blank | Paper |", "|---|---|---|---|---|"]
    for name, rows, paper in (("blocking", bl, 21), ("non-blocking", nbl, 20)):
        c = counts(rows, "Reproduced?")
        lines.append(f"| {name} | {c.get('1',0)} | {c.get('0',0)} | {c.get('',0)} | {paper} |")
    lines.append("")

    lines += ["## Self-check of the cause dimension (the paper's core conclusion)", "",
              "Rule: when a row marks both shared and message, it counts as message (as the paper does; 1 such row: kubernetes#11298).",
              "", "| Group | shared_memory | message_passing | Total | Paper |", "|---|---|---|---|---|"]
    for name, rows in (("blocking", bl), ("non-blocking", nbl)):
        ms = sum(1 for r in rows if (r.get("message") or "").strip() == "1")
        sh = sum(1 for r in rows if (r.get("message") or "").strip() != "1"
                and (r.get("shared") or "").strip() == "1")
        both = sum(1 for r in rows if (r.get("message") or "").strip() == "1"
                   and (r.get("shared") or "").strip() == "1")
        paper = "36 / 49" if name == "blocking" else "69 / 17"
        lines.append(f"| {name} | {sh} | {ms} | {sh+ms} | {paper} |")
        if both:
            pct = 100.0 * ms / (sh + ms)
            lines.append(f"| (of which {both} mixed rows, message share {pct:.1f}%) | | | | |")
    lines.append("")

    lines += ["## Where our rules differ from the paper (must be disclosed in the report)", ""]
    nopatch = [m for m in master if m["has_patch"] == "0"]
    lines.append(
        f"1. **169 patches vs 171 bugs**: {len(nopatch)} BoltDB blocking bugs have no commit hash in the table"
        " (the authors put the BugID straight into the commit-hash column), so there is no standalone patch."
        " These two happen to be exactly the only two bugs the paper's built-in deadlock detector could catch."
    )
    dup_uid = Counter(m["uid"] for m in master)
    dups = {k: v for k, v in dup_uid.items() if v > 1}
    lines.append(
        f"2. **171 rows correspond to {len(dup_uid)} unique uids**: {sum(dups.values())-len(dups)} rows are several fixes of the same bug"
        f" ({', '.join(f'{k}×{v}' for k, v in dups.items())}), so counting 'number of bugs' must deduplicate by uid."
    )
    nb_hit = sum(1 for m in master if m["behavior"] == "non-blocking" and m["reproduced"] == "1")
    lines.append(
        f"3. **Reproduced?=1 covers {sum(1 for m in master if m['reproduced']=='1')} rows** (blocking 21 + non-blocking {nb_hit}),"
        " while the paper's 41 = 21 + 20, so non-blocking has 3 extra; the guess is that the paper's 20 is the subset"
        " 'entered into detector evaluation'. P4 follows `repro_targets.csv`, and P5 filters again by the paper's rule."
    )
    lines.append("")


    if nopatch:
        lines += [f"## Bugs without a standalone patch ({len(nopatch)} rows)", "",
                  "| BugID | app | behavior | Reproduced |", "|---|---|---|---|"]
        for m in nopatch:
            lines.append(f"| {m['bug_id']} | {m['app']} | {m['behavior']} | {m['reproduced'] or '(blank)'} |")
        lines.append("")

    if unmatched:
        lines += [f"## Patches with no matching annotation row ({len(unmatched)})", ""]
        lines += [f"- `{s}`" for s in unmatched]
        lines.append("")

    (outdir / "p0_artifact_checks.md").write_text("\n".join(lines), encoding="utf-8")
    print("[ok] p0_artifact_checks.md")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
