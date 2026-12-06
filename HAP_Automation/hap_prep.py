"""Combine a per-floor room workbook into one HAP-ready sheet.

Usage:  python hap_prep.py [path\\to\\hap_config.ini]

Reads [Settings] SourceWorkbook (one sheet per floor, as exported from ZWCAD
Rooms ROOMSEXPORT), and writes [Settings] OutputWorkbook with two sheets:
  HAP_Input  one row per space, in [Floors] order, read by HAP_Fill.ahk
  Report     checks: totals vs TOTAL rows, renamed names, zero-wall rooms,
             missing heights, duplicates, identical sheets, skipped sheets.
Exit code 1 when an error (e.g. duplicate or over-long name) blocks the HAP run.
"""
import configparser
import math
import os
import sys

try:
    import openpyxl
    from openpyxl.styles import Font, PatternFill
except ImportError:
    sys.exit("openpyxl is missing: run  python -m pip install openpyxl")

ORIENTS = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
TOL = 0.05  # m2 tolerance when comparing sums with TOTAL rows


def load_config(path):
    cp = configparser.ConfigParser(delimiters=("=",), inline_comment_prefixes=None,
                                   interpolation=None)
    cp.optionxform = str  # keep key case (sheet names, abbreviations)
    with open(path, encoding="utf-8") as fh:
        cp.read_file(fh)
    return cp


def num(v):
    """Cell value -> float, or None when blank / not numeric."""
    if v is None or v == "":
        return None
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def find_columns(header):
    """Map logical fields to 0-based column indexes by header text."""
    cols = {}
    for i, h in enumerate(header):
        t = str(h).strip().lower() if h is not None else ""
        if t == "room name":
            cols["name"] = i
        elif t.startswith("area"):
            cols.setdefault("area", i)
        elif "height" in t:
            cols["height"] = i
        else:
            for o in ORIENTS:
                if t == f"{o.lower()} wall (m2)":
                    cols[o] = i
    cols.setdefault("name", 0)  # Roof sheet has a blank A1
    return cols


def shorten(name, max_len, abbrevs, prefix):
    """Fit prefix+name into max_len. Returns (short_name, how) or (name, None)."""
    full = prefix + name
    if len(full) <= max_len:
        return full, None
    short = name
    for long_txt, short_txt in abbrevs:
        if len(prefix + short) <= max_len:
            break
        short = short.replace(long_txt, short_txt)
    if len(prefix + short) <= max_len:
        return prefix + short, "abbreviated"
    base, sep, idx = short.rpartition("#")
    if not sep:
        base, idx = short, ""
    keep = max_len - len(prefix) - (len(idx) + 1 if sep else 0)
    if keep < 1:
        return prefix + short, "TOO LONG"
    return prefix + base[:keep] + (sep + idx if sep else ""), "cut"


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    cfg_path = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(here, "hap_config.ini")
    cfg_dir = os.path.dirname(cfg_path)
    cfg = load_config(cfg_path)
    st = cfg["Settings"]
    src = os.path.join(cfg_dir, st.get("SourceWorkbook", "All.xlsx"))
    out = os.path.join(cfg_dir, st.get("OutputWorkbook", "HAP_Input.xlsx"))
    max_len = st.getint("MaxNameLen", 24)
    sep = st.get("Separator", "-")
    floors = list(cfg["Floors"].items())
    abbrevs = list(cfg["Abbreviations"].items()) if cfg.has_section("Abbreviations") else []

    wb = openpyxl.load_workbook(src, data_only=True, read_only=True)
    rows, report, errors = [], [], []
    seen = {}
    fingerprints = {}

    def rep(kind, floor, item, detail=""):
        report.append((kind, floor, item, detail))

    for sheet in wb.sheetnames:
        if sheet not in dict(floors):
            rep("WARN", "", sheet, "Sheet not in [Floors], skipped")

    for sheet, code in floors:
        if sheet not in wb.sheetnames:
            rep("WARN", code, sheet, "Sheet listed in [Floors] but missing from workbook")
            continue
        data = list(wb[sheet].iter_rows(values_only=True))
        if not data:
            continue
        cols = find_columns(data[0])
        if "area" not in cols:
            errors.append(f"{sheet}: no 'Area' column")
            continue
        missing = [o for o in ORIENTS if o not in cols]
        if missing:
            rep("WARN", code, sheet, "No wall column for " + ",".join(missing) + " (taken as 0)")
        sums = {"area": 0.0, **{o: 0.0 for o in ORIENTS}}
        total_row = None
        n_rooms = n_zero = 0
        heights = set()
        fp = []
        for r in data[1:]:
            name = r[cols["name"]] if cols["name"] < len(r) else None
            if name is None or str(name).strip() == "":
                continue
            name = str(name).strip()
            if name.upper() == "TOTAL":
                total_row = r
                continue
            area = num(r[cols["area"]])
            height = num(r[cols["height"]]) if "height" in cols else None
            walls = {o: (num(r[cols[o]]) or 0.0) if o in cols else 0.0 for o in ORIENTS}
            space, how = shorten(name, max_len, abbrevs, code + sep)
            notes = []
            if how:
                rep("RENAME" if how != "TOO LONG" else "ERROR", code, name, f"{how} -> {space} ({len(space)} chars)")
                if how == "TOO LONG":
                    errors.append(f"{code} {name}: cannot fit {max_len} chars")
                notes.append(how)
            if not area or area <= 0:
                rep("ERROR", code, name, "Floor area missing or 0")
                errors.append(f"{code} {name}: no floor area")
            if not height or height <= 0:
                rep("WARN", code, name, "No ceiling height: template value kept")
                notes.append("no height")
            else:
                heights.add(height)
            if all(v == 0 for v in walls.values()):
                n_zero += 1
                notes.append("no ext walls")
            for o, v in walls.items():
                if v < 0:
                    errors.append(f"{code} {name}: negative {o} wall")
                elif 0 < v < 1 and st.get("WindowQtyMode", "floor") == "floor":
                    rep("WARN", code, name, f"{o} wall {v} m2 < 1 m2: Window 1 qty = 0")
            if space in seen:
                rep("ERROR", code, name, f"Duplicate space name {space} (also {seen[space]})")
                errors.append(f"duplicate {space}")
            seen[space] = f"{code} {name}"
            sums["area"] += area or 0
            for o in ORIENTS:
                sums[o] += walls[o]
            n_rooms += 1
            fp.append((name, area, tuple(walls.values())))
            rows.append([len(rows) + 1, code, space, name, area, height,
                         *[round(walls[o], 2) for o in ORIENTS], ", ".join(notes)])

        # Compare with the sheet's TOTAL row
        if total_row is not None:
            checks = [("area", "Area")] + [(o, o + " wall") for o in ORIENTS]
            bad = []
            for key, label in checks:
                if key in cols and cols[key] < len(total_row):
                    t = num(total_row[cols[key]])
                    if t is not None and abs(t - sums[key]) > TOL:
                        bad.append(f"{label}: rows {sums[key]:.2f} vs TOTAL {t:.2f}")
            rep("WARN" if bad else "OK", code, "TOTAL check", "; ".join(bad) or f"area {sums['area']:.2f} m2 matches")
        else:
            rep("INFO", code, "TOTAL check", "No TOTAL row in sheet")
        rep("INFO", code, f"{n_rooms} rooms",
            f"area {sums['area']:.2f} m2, {n_zero} without exterior walls, heights {sorted(heights) or '-'}")
        key = tuple(fp)
        if key and key in fingerprints:
            rep("WARN", code, sheet, f"Same rooms/areas/walls as sheet {fingerprints[key]}")
        fingerprints.setdefault(key, sheet)

    wb.close()

    # ---- write output ----
    owb = openpyxl.Workbook()
    ws = owb.active
    ws.title = "HAP_Input"
    ws.append(["Row", "Floor", "SpaceName", "SourceName", "Area_m2", "Height_m", *ORIENTS, "Note"])
    for r in rows:
        ws.append(r)
    bold = Font(bold=True)
    for c in ws[1]:
        c.font = bold
    ws.freeze_panes = "A2"
    for col, w in zip("ABCDEFGHIJKLMNO", [6, 6, 26, 24, 9, 9] + [7] * 8 + [24]):
        ws.column_dimensions[col].width = w

    rs = owb.create_sheet("Report")
    rs.append(["Kind", "Floor", "Item", "Detail"])
    for c in rs[1]:
        c.font = bold
    fills = {"ERROR": "FFC7CE", "WARN": "FFEB9C", "RENAME": "DDEBF7", "OK": "C6EFCE"}
    for r in report:
        rs.append(list(r))
        if r[0] in fills:
            rs.cell(rs.max_row, 1).fill = PatternFill("solid", fgColor=fills[r[0]])
    rs.append([])
    rs.append(["SUMMARY", "", f"{len(rows)} spaces", f"{len(errors)} errors"])
    for col, w in zip("ABCD", [9, 6, 26, 80]):
        rs.column_dimensions[col].width = w
    try:
        owb.save(out)
    except PermissionError:
        sys.exit(f"Cannot write {out}: close it in Excel and run again.")

    print(f"Wrote {out}: {len(rows)} spaces")
    for kind in ("ERROR", "RENAME", "WARN"):
        n = sum(1 for r in report if r[0] == kind)
        if n:
            print(f"  {kind}: {n} (see Report sheet)")
    for e in errors:
        print("  ERROR:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
