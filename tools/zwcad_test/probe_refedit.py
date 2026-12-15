"""Probe: how does ZWCAD 2024 REFEDIT behave? (XrefLock REFLOCK plan, step 1)

Drives the running ZWCAD over COM in a new blank drawing (zwtest.TestDrawing):
loads probe_refedit.lsp, makes a block insert + a host line, opens the insert
with -REFEDIT one prompt at a time (CMDACTIVE / CMDNAMES / REFEDITNAME read
after each), reports what is selectable and what was created inside REFEDIT,
draws a line, then REFCLOSE Save from LISP (CMDDIA 0 / EXPERT 5, restored)
and reports where everything ended up (Discard if it is still open).
The test drawing is closed without saving. Ask Andrew before each run.

    python -I tools/zwcad_test/probe_refedit.py
"""

import datetime
import os
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import zwtest  # noqa: E402  (TestDrawing, lp, ls, retry)

STEPS = []


def var(zw, name):
    try:
        return zwtest.retry(lambda: zw.doc.GetVariable(name))
    except Exception as e:  # noqa: BLE001 - an unknown sysvar is a finding
        return "ERROR %r" % (e,)


def look(zw, label):
    """Record CMDACTIVE / CMDNAMES / REFEDITNAME / LASTPROMPT without sending."""
    snap = {"step": label, "CMDACTIVE": var(zw, "CMDACTIVE"), "CMDNAMES": var(zw, "CMDNAMES"),
            "REFEDITNAME": var(zw, "REFEDITNAME"), "LASTPROMPT": var(zw, "LASTPROMPT")}
    STEPS.append(snap)
    print("  %-14s %r" % (label, snap), flush=True)
    return snap


def step(zw, label, text, wait=2.0):
    """Send text without a done-file (a command may still be waiting) and
    record CMDACTIVE / CMDNAMES / REFEDITNAME afterwards."""
    state = {"returned": False, "error": None}
    t = threading.Thread(target=zw._worker, args=(text, state), daemon=True)
    t.start()
    t0 = time.time()
    while time.time() - t0 < wait and not state["returned"] and not state["error"]:
        time.sleep(0.1)
    time.sleep(0.4)
    snap = {"step": label, "sent": text, "returned": state["returned"],
            "error": state["error"], "CMDACTIVE": var(zw, "CMDACTIVE"),
            "CMDNAMES": var(zw, "CMDNAMES"), "REFEDITNAME": var(zw, "REFEDITNAME"),
            "LASTPROMPT": var(zw, "LASTPROMPT")}
    STEPS.append(snap)
    print("  %-14s %-12r active=%s names=%r refeditname=%r prompt=%r%s" % (
        label, text, snap["CMDACTIVE"], snap["CMDNAMES"], snap["REFEDITNAME"], snap["LASTPROMPT"],
        " ERROR " + state["error"] if state["error"] else ""), flush=True)
    return snap


def run_steps(zw, label, tokens):
    """Send tokens one by one; stop as soon as no command is active."""
    snap = None
    for i, tok in enumerate(tokens):
        snap = step(zw, "%s.%d" % (label, i), tok)
        if snap["CMDACTIVE"] in (0, "0"):
            break
    return snap


def refedit_open(snap):
    name = snap["REFEDITNAME"] if snap else ""
    return name == "ZWT_RE_B"  # REFEDITNAME keeps the last name, so match ours


def main():
    zw = zwtest.TestDrawing(30.0)
    print("ZWCAD drawing %s (active before: %s)" % (zw.name, zw.orig_name), flush=True)
    report = os.path.join(zw.tmp, "probe.txt")
    text = ""
    try:
        ok, _ = zw.send("(load %s)\n" % zwtest.ls(zwtest.lp(os.path.join(HERE, "probe_refedit.lsp"))))
        if not ok:
            raise RuntimeError("could not load probe_refedit.lsp")
        ok, _ = zw.send("(zwt-re-setup %s)\n" % zwtest.ls(zwtest.lp(report)))
        if not ok:
            raise RuntimeError("zwt-re-setup timed out")

        print("-REFEDIT:", flush=True)
        snap = run_steps(zw, "refedit", ["_-REFEDIT\n", "5,0\n", "O\n", "\n", "\n", "\n"])
        if snap["CMDACTIVE"] not in (0, "0"):
            print("  still in a command: cancelling", flush=True)
            zw.cancel()
            snap = step(zw, "refedit.esc", "")
        if refedit_open(snap):
            ok, _ = zw.send("(zwt-re-inside)\n")
            print("zwt-re-inside", "done" if ok else "TIMED OUT", flush=True)

            print("REFCLOSE Save from LISP (CMDDIA 0, EXPERT 5):", flush=True)
            ok, _ = zw.send('(zwt-re-close "_S")\n')
            print("zwt-re-close _S", "done" if ok else "TIMED OUT", flush=True)
            snap = look(zw, "after_save")
            if snap["CMDACTIVE"] in (0, "0"):
                ok, _ = zw.send('(zwt-re-after-close)\n')
                print("zwt-re-after-close", "done" if ok else "TIMED OUT", flush=True)
                ok, _ = zw.send('(if (zwt-re-layers) (zwt-re-close "_D"))\n')
                print("discard if still open", "done" if ok else "TIMED OUT", flush=True)
            else:
                print("WARNING: REFCLOSE still active in the test drawing", flush=True)
        else:
            print("REFEDIT did not open (REFEDITNAME empty or missing)", flush=True)

    finally:
        if os.path.exists(report):
            text = open(report, encoding="utf-8", errors="replace").read()
        try:
            zw.send("(zwt-re-cleanup)\n", 10)
        except Exception as e:  # noqa: BLE001
            print("cleanup skipped: %r" % (e,))
        zw.close()

    print("\n--- report ---")
    print(text or "no report written")
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    os.makedirs(zwtest.OUT, exist_ok=True)
    out = os.path.join(zwtest.OUT, "probe_refedit-%s.txt" % stamp)
    with open(out, "w", encoding="utf-8") as f:
        for s in STEPS:
            f.write(repr(s) + "\n")
        f.write("\n" + text)
    print("saved", out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
