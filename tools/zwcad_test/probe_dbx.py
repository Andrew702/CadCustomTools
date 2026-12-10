"""Probe: can ZWCAD LISP read another DWG (ObjectDBX / block insert), and which GUID source works?

Step 1 of docs/plans/rooms-sync-plan.md. Lists the AxDbDocument ProgIDs
registered on this machine (read-only registry scan), then drives the running
ZWCAD over COM in a new blank drawing (zwtest.TestDrawing): loads
probe_dbx.lsp, which writes a tiny master DWG to a temp folder and tries each
way to read it. Prints the report; the test drawing is closed without saving.
Ask Andrew before each run.

    python -I tools/zwcad_test/probe_dbx.py
"""

import os
import sys
import winreg

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import zwtest  # noqa: E402  (TestDrawing, lp, ls)


def registered_progids():
    found = []
    with winreg.OpenKey(winreg.HKEY_CLASSES_ROOT, "") as root:
        i = 0
        while True:
            try:
                name = winreg.EnumKey(root, i)
            except OSError:
                break
            if "axdbdocument" in name.lower():
                found.append(name)
            i += 1
    return found


def main():
    progids = registered_progids()
    print("Registered AxDbDocument ProgIDs:", progids or "none")
    tries = progids + [p for p in ("ZwCAD.AxDbDocument", "ZwCAD.AxDbDocument.2024",
                                   "ZWCAD.AxDbDocument.24") if p not in progids]
    zw = zwtest.TestDrawing(60.0)
    print("ZWCAD drawing %s (active before: %s)" % (zw.name, zw.orig_name), flush=True)
    report = os.path.join(zw.tmp, "probe.txt")
    master = os.path.join(zw.tmp, "zwt_master.dwg")
    try:
        ok, _ = zw.send("(load %s)\n" % zwtest.ls(zwtest.lp(os.path.join(HERE, "probe_dbx.lsp"))))
        if not ok:
            raise RuntimeError("could not load probe_dbx.lsp")
        ok, secs = zw.send("(zwt-probe %s %s '(%s))\n" % (
            zwtest.ls(zwtest.lp(master)), zwtest.ls(zwtest.lp(report)),
            " ".join(zwtest.ls(p) for p in tries)), 90)
        print("probe finished" if ok else "probe TIMED OUT", "(%.1fs)" % secs)
        if os.path.exists(report):
            print(open(report, encoding="utf-8", errors="replace").read())
        else:
            print("no report written")
    finally:
        zw.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
