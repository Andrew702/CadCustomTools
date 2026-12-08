"""Write the BTU meter box blocks: ChwNet/blocks/BTU-BOX-<size>-A.dwg / -B.dwg.

Reads ChwNet/blocks/box_sizes.csv (size,length,width,spacing,gap). Drives the
running ZWCAD over COM in a new blank drawing (zwtest.TestDrawing), loads
ChwNet (for cn-ensure-block / cn-block-ext) and make_btu_boxes.lsp, builds each
block and writes it with -WBLOCK, then closes the drawing without saving.
A = supply on +Y, B = supply on -Y (used for Flip, so labels never mirror).
Layout: docs/plans/chwnet-btu-box-guide-plan.md. Ask Andrew before each run.

    python -I tools/zwcad_test/make_btu_boxes.py
"""

import csv
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import zwtest  # noqa: E402  (TestDrawing, lp, ls)

REPO = zwtest.REPO
BLOCKS = os.path.join(REPO, "ChwNet", "blocks")


def read_sizes():
    with open(os.path.join(BLOCKS, "box_sizes.csv"), encoding="utf-8") as f:
        rows = [r for r in csv.DictReader(f) if r.get("size")]
    for r in rows:
        for k in ("length", "width", "spacing", "gap"):
            r[k] = float(r[k])
        if r["length"] - 3 * r["gap"] <= 0:
            sys.exit("%s: length %.0f too short for 3 gaps of %.1f" % (r["size"], r["length"], r["gap"]))
        if r["spacing"] >= r["width"]:
            sys.exit("%s: pipe spacing %.0f must be less than the width %.0f" % (r["size"], r["spacing"], r["width"]))
    return rows


def main():
    sizes = read_sizes()
    zw = zwtest.TestDrawing(60.0)
    print("ZWCAD drawing %s (active before: %s)" % (zw.name, zw.orig_name), flush=True)
    made, failed = [], []
    report = os.path.join(zw.tmp, "report.csv")
    try:
        root = zwtest.lp(os.path.join(REPO, "ChwNet")) + "/"
        ok, _ = zw.send("(setq *cn-root-dir* %s)\n(load %s)\n(load %s)\n" % (
            zwtest.ls(root), zwtest.ls(zwtest.lp(os.path.join(REPO, "ChwNet", "ChwNet.lsp"))),
            zwtest.ls(zwtest.lp(os.path.join(HERE, "make_btu_boxes.lsp")))), 60)
        if not ok:
            raise RuntimeError("could not load ChwNet / make_btu_boxes.lsp")
        for r in sizes:
            for suffix, side in (("A", 1), ("B", -1)):
                name = "BTU-BOX-%s-%s" % (r["size"], suffix)
                path = os.path.join(BLOCKS, name + ".dwg")
                if os.path.exists(path):
                    os.remove(path)
                ok, _ = zw.send("(zwt-btu-box %s %r %r %r %r %d %s %s)\n" % (
                    zwtest.ls(name), r["length"], r["width"], r["spacing"], r["gap"], side,
                    zwtest.ls(zwtest.lp(path)), zwtest.ls(zwtest.lp(report))))
                (made if ok and os.path.exists(path) else failed).append(name)
        if os.path.exists(report):
            print("block, valve length, valve half-thickness, label outer edge, box half width:")
            for line in open(report, encoding="utf-8", errors="replace"):
                parts = line.strip().split(",")
                fits = len(parts) == 5 and float(parts[3]) <= float(parts[4])
                print("  %s%s" % (line.strip(), "" if fits else "   <- labels outside the box"))
    finally:
        zw.close()
    for n in made:
        print("wrote  blocks/%s.dwg" % n)
    for n in failed:
        print("FAILED blocks/%s.dwg" % n)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
