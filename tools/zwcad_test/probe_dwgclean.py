"""Probe: what can ZWCAD 2024 do for DwgClean? (DwgClean plan, step 1)

Drives the running ZWCAD over COM in a new blank drawing (zwtest.TestDrawing):
loads probe_dwgclean.lsp and runs each probe (layer rename / merge incl. locked,
frozen, paper space and block contents; block rename; insert redirect with
attributes, XDATA and ATTSYNC; EffectiveName; linetype loading; layer
properties and true colour; one undo group + U; speed on N lines; non-ASCII
layer names written to a file). Prints the report; the test drawing is closed
without saving. Ask Andrew before each run.

    python -I tools/zwcad_test/probe_dwgclean.py [--big 50000]
    python -I tools/zwcad_test/probe_dwgclean.py --round 2   (probe_dwgclean2.lsp)
"""

import argparse
import datetime
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import zwtest  # noqa: E402  (TestDrawing, lp, ls, retry)

UNI_NAMES = ["UNI_جدار", "UNI_باب-خشب", "UNI_Façade"]


def round2(zw, extra):
    """Round 2 (probe_dwgclean2.lsp): block rename to a free name, rename onto a
    taken name, undo group in a c: command + U, paper space, \\U+ names."""
    ok, _ = zw.send("(load %s)\n" % zwtest.ls(zwtest.lp(os.path.join(HERE, "probe_dwgclean2.lsp"))))
    if not ok:
        raise RuntimeError("could not load probe_dwgclean2.lsp")
    for n in UNI_NAMES:
        zwtest.retry(lambda n=n: zw.doc.Layers.Add(n))
    for label, text in (("q1", "(zwt-dc-q1)\n"), ("q2", "(zwt-dc-q2)\n"),
                        ("q3 setup", "(zwt-dc-q3-setup)\n"), ("ZWTDCUNDO", "ZWTDCUNDO\n"),
                        ("q3 after cmd", '(zwt-dc-q3-state "q3.after_cmd")\n'), ("U", "_.U\n"),
                        ("q3 after U", '(zwt-dc-q3-state "q3.after_U")\n'),
                        ("q4", "(zwt-dc-q4)\n"), ("q5", "(zwt-dc-q5)\n")):
        ok, secs = zw.send(text)
        print("%-13s %s (%.1fs)" % (label, "done" if ok else "TIMED OUT", secs), flush=True)
    names = []
    for i in range(zwtest.retry(lambda: zw.doc.Layers.Count)):
        nm = zwtest.retry(lambda i=i: zw.doc.Layers.Item(i).Name)
        if nm.startswith("UNI_"):
            names.append(nm)
    extra.append("q5.com_names %r" % (names,))


def round3(zw, extra):
    """Round 2b: undo of a whole command, U sent straight after the command
    (round 2 sent a LISP state query in between, so U undid the query).
    Variants: vla undo marks, UNDO Begin/End, no grouping."""
    ok, _ = zw.send("(load %s)\n" % zwtest.ls(zwtest.lp(os.path.join(HERE, "probe_dwgclean2.lsp"))))
    if not ok:
        raise RuntimeError("could not load probe_dwgclean2.lsp")
    for cmd in ("ZWTDCUNDO", "ZWTDCUNDO2", "ZWTDCUNDO3"):
        # command and U in one send: the driver's done-file expression is an undo step of its own
        for label, text in (("setup", "(zwt-dc-q3-setup)\n"), (cmd + "+U", cmd + "\n_.U\n"),
                            ("state", '(zwt-dc-q3-state "q3.%s_after_U")\n' % cmd),
                            ("clean", "(zwt-dc-q3-clean)\n")):
            ok, secs = zw.send(text)
            print("%-11s %-6s %s (%.1fs)" % (cmd, label, "done" if ok else "TIMED OUT", secs), flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--big", type=int, default=50000, help="lines for the speed probe")
    ap.add_argument("--round", type=int, default=1, help="1: p1-p10, 2: q1-q5")
    args = ap.parse_args()

    zw = zwtest.TestDrawing(60.0)
    print("ZWCAD drawing %s (active before: %s)" % (zw.name, zw.orig_name), flush=True)
    report = os.path.join(zw.tmp, "probe.txt")
    svg = os.path.join(zw.tmp, "big.svg.txt")
    f8 = os.path.join(zw.tmp, "names_utf8.txt")
    fd = os.path.join(zw.tmp, "names_default.txt")
    text = ""
    extra = []
    try:
        ok, _ = zw.send("(load %s)\n" % zwtest.ls(zwtest.lp(os.path.join(HERE, "probe_dwgclean.lsp"))))
        if not ok:
            raise RuntimeError("could not load probe_dwgclean.lsp")
        ok, _ = zw.send("(zwt-dc-setup %s)\n" % zwtest.ls(zwtest.lp(report)))
        if not ok:
            raise RuntimeError("zwt-dc-setup timed out")

        if args.round == 3:
            round3(zw, extra)
        elif args.round == 2:
            round2(zw, extra)
        else:
            for p in ("p1", "p2", "p3", "p4", "p5", "p6", "p7"):
                ok, secs = zw.send("(zwt-dc-%s)\n" % p)
                print("%-4s %s (%.1fs)" % (p, "done" if ok else "TIMED OUT", secs), flush=True)

            ok, secs = zw.send("(zwt-dc-p8a)\n")
            print("p8a  %s (%.1fs)" % ("done" if ok else "TIMED OUT", secs), flush=True)
            ok, secs = zw.send("_.U\n")
            print("U    %s (%.1fs)" % ("done" if ok else "TIMED OUT", secs), flush=True)
            ok, secs = zw.send("(zwt-dc-p8b)\n")
            print("p8b  %s (%.1fs)" % ("done" if ok else "TIMED OUT", secs), flush=True)

            # non-ASCII layer names, added over COM in the test drawing
            for n in UNI_NAMES:
                try:
                    zwtest.retry(lambda n=n: zw.doc.Layers.Add(n))
                    back = zwtest.retry(lambda n=n: zw.doc.Layers.Item(n).Name)
                    extra.append("p10.com_add %r -> %r" % (n, back))
                except Exception as e:  # noqa: BLE001 - a finding
                    extra.append("p10.com_add %r ERROR %r" % (n, e))
            ok, secs = zw.send("(zwt-dc-p10 %s %s)\n" % (zwtest.ls(zwtest.lp(f8)), zwtest.ls(zwtest.lp(fd))))
            print("p10  %s (%.1fs)" % ("done" if ok else "TIMED OUT", secs), flush=True)
            for label, path in (("default", fd), ("utf8", f8)):
                if os.path.exists(path):
                    raw = open(path, "rb").read()
                    extra.append("p10.file_%s bytes %r" % (label, raw[:200]))
                    for enc in ("utf-8", "cp1256", "mbcs"):
                        try:
                            lines = raw.decode(enc).splitlines()
                            extra.append("p10.file_%s as %s: %r match=%s" % (
                                label, enc, lines, [x in UNI_NAMES for x in lines]))
                        except Exception as e:  # noqa: BLE001
                            extra.append("p10.file_%s as %s: ERROR %r" % (label, enc, e))
                else:
                    extra.append("p10.file_%s missing" % label)

            ok, secs = zw.send("(zwt-dc-p9 %d %s)\n" % (args.big, zwtest.ls(zwtest.lp(svg))), 600)
            print("p9   %s (%.1fs)" % ("done" if ok else "TIMED OUT", secs), flush=True)
            if os.path.exists(svg):
                extra.append("p9.svg_bytes %d" % os.path.getsize(svg))
    finally:
        if os.path.exists(report):
            text = open(report, encoding="utf-8", errors="replace").read()
        zw.close()

    body = text + "\n" + "\n".join(extra) + "\n"
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    os.makedirs(zwtest.OUT, exist_ok=True)
    out = os.path.join(zwtest.OUT, "probe_dwgclean-%s.txt" % stamp)
    with open(out, "w", encoding="utf-8") as f:
        f.write(body)
    print("\n--- report ---")
    print(body.encode("ascii", "backslashreplace").decode("ascii"))
    print("saved", out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
