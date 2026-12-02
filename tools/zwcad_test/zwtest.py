#!/usr/bin/env python3
"""ZWCAD test harness: drives the running ZWCAD 2024 over COM.

    python tools/zwcad_test/zwtest.py <suite> [--case ID ...] [--list] [--timeout S]

For a suite in cases/<suite>.py it:
  1. attaches to the running ZWCAD and opens a NEW blank drawing (others untouched),
  2. loads zwt.lsp (test helpers) and the tool's entry .lsp into that drawing,
  3. per case: reset the drawing, build fixtures, run the command with scripted
     input, dump source/new entities + sysvars to JSON, compare, check the
     tool's JSONL log,
  4. restores the getenv settings it touched, closes the test drawing WITHOUT
     saving and reactivates the drawing that was active before.

Commands go through SendCommand on a worker thread (SendCommand blocks while a
command waits for input); the main thread waits for a done-file and sends ESC
from its own COM connection on timeout, so a case can't hang the driver.

Report: terminal table + out/<suite>-<timestamp>.json. Exit code 1 if any case
fails or errors. CPython 3 + pywin32, Windows only.
"""
import argparse
import datetime
import glob
import importlib.util
import json
import os
import shutil
import sys
import tempfile
import threading
import time

import pythoncom
import win32com.client as win32

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(HERE, "out")
BUSY = (-2147418111, -2147417846)  # RPC_E_CALL_REJECTED, RPC_E_SERVERCALL_RETRYLATER
ESC = "\x1b"


def lp(path):
    """Path for a LISP string (forward slashes)."""
    return path.replace("\\", "/")


def ls(text):
    """Python str -> LISP string literal."""
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def retry(fn, tries=100):
    for _ in range(tries):
        try:
            return fn()
        except pythoncom.com_error as e:
            if e.hresult in BUSY:
                time.sleep(0.2)
                continue
            raise
    raise RuntimeError("ZWCAD stayed busy")


# --------------------------------------------------------------------------
# ZWCAD session (one blank test drawing)
# --------------------------------------------------------------------------

class TestDrawing:
    def __init__(self, timeout):
        self.timeout = timeout
        self.app = win32.GetActiveObject("ZWCAD.Application")
        self.orig = retry(lambda: self.app.ActiveDocument)
        self.orig_name = self.orig.Name
        self.names_before = self.doc_names()
        self.doc = retry(lambda: self.app.Documents.Add())
        self.name = self.doc.Name
        retry(lambda: self.doc.Activate())
        self.tmp = tempfile.mkdtemp(prefix="zwt_")
        self.n = 0

    def doc_names(self):
        return [self.app.Documents.Item(i).Name for i in range(self.app.Documents.Count)]

    def _worker(self, text, state):
        pythoncom.CoInitialize()
        try:
            app = win32.GetActiveObject("ZWCAD.Application")
            doc = None
            for i in range(app.Documents.Count):
                if app.Documents.Item(i).Name == self.name:
                    doc = app.Documents.Item(i)
            if doc is None:
                state["error"] = "test drawing not found"
                return
            retry(lambda: doc.SendCommand(text))
            state["returned"] = True
        except Exception as e:  # noqa: BLE001 - reported to the caller
            state["error"] = repr(e)
        finally:
            pythoncom.CoUninitialize()

    def send(self, text, timeout=None):
        """Queue text (+ a done-file write) on a worker thread and wait.
        Returns (ok, seconds). On timeout cancels with ESC."""
        if retry(lambda: self.app.ActiveDocument.Name) != self.name:
            raise RuntimeError("test drawing is no longer active; stopping")
        self.n += 1
        done = os.path.join(self.tmp, "done_%d.txt" % self.n)
        text += ('(progn (setq zwt-f (open %s "w")) (write-line "ok" zwt-f) '
                 '(close zwt-f) (princ))\n' % ls(lp(done)))
        state = {"returned": False, "error": None}
        t = threading.Thread(target=self._worker, args=(text, state), daemon=True)
        t0 = time.time()
        t.start()
        limit = timeout or self.timeout
        while time.time() - t0 < limit:
            if os.path.exists(done):
                time.sleep(0.1)
                t.join(5)
                return True, round(time.time() - t0, 2)
            if state["error"]:
                break
            time.sleep(0.1)
        self.cancel()
        t.join(5)
        return False, round(time.time() - t0, 2)

    def cancel(self):
        for _ in range(3):
            try:
                if retry(lambda: self.doc.GetVariable("CMDACTIVE")):
                    retry(lambda: self.doc.SendCommand(ESC))
                    time.sleep(0.3)
            except Exception:  # noqa: BLE001
                pass

    def close(self):
        self.cancel()
        if self.doc.Name == self.name and self.doc.FullName == "":
            retry(lambda: self.doc.Close(False))
        else:
            print("WARNING: test drawing changed identity; not closing it", file=sys.stderr)
        try:
            retry(lambda: self.orig.Activate())
        except Exception as e:  # noqa: BLE001
            print("WARNING: could not reactivate %s: %s" % (self.orig_name, e), file=sys.stderr)
        shutil.rmtree(self.tmp, ignore_errors=True)
        after = self.doc_names()
        if after != self.names_before:
            print("WARNING: open drawings changed: %s -> %s" % (self.names_before, after),
                  file=sys.stderr)


# --------------------------------------------------------------------------
# Comparison
# --------------------------------------------------------------------------

def same(a, b):
    if a == b:
        return True
    if a is None or b is None:
        return False
    try:
        fa = [float(x) for x in a.split()]
        fb = [float(x) for x in b.split()]
        return len(fa) == len(fb) and all(abs(x - y) < 1e-6 for x, y in zip(fa, fb))
    except ValueError:
        return a.upper() == b.upper()


def check_expect(case, d):
    exp = case.get("expect", {})
    fails = []
    src, new = d.get("source"), d.get("new", [])
    fails += ["setup: " + e for e in d.get("errors", [])]
    if src is None:
        return ["source fixture missing (setup failed?)"]
    if "source_type" in exp and src.get("type") != exp["source_type"]:
        return fails + ["setup: source is %s, expected %s (fixture not created)"
                        % (src.get("type"), exp["source_type"])]
    if "new_count" in exp and len(new) != exp["new_count"]:
        fails.append("new_count %d != %d" % (len(new), exp["new_count"]))
    if "new_type" in exp:
        bad = [e["type"] for e in new if e["type"] != exp["new_type"]]
        if bad:
            fails.append("new types %s != %s" % (bad, exp["new_type"]))
    if "new_types" in exp:
        got = {}
        for e in new:
            got[e["type"]] = got.get(e["type"], 0) + 1
        if got != exp["new_types"]:
            fails.append("new types %s != %s" % (got, exp["new_types"]))
    result_types = exp.get("result_types") or [src["type"]]
    for e in new:
        h = e.get("handle")
        if e["type"] not in result_types:
            # by-product (e.g. a LEADER's MTEXT): only these checks apply
            for g in exp.get("byproduct_same_as_source", []):
                if not same(e.get(g), src.get(g)):
                    fails.append("[%s %s] group %s: %r != source %r"
                                 % (h, e["type"], g, e.get(g), src.get(g)))
            continue
        for g in exp.get("same_as_source", []):
            if not same(e.get(g), src.get(g)):
                fails.append("[%s] group %s: %r != source %r" % (h, g, e.get(g), src.get(g)))
        for g, allowed in exp.get("new_groups", {}).items():
            allowed = allowed if isinstance(allowed, list) else [allowed]
            if not any(same(e.get(g), v) for v in allowed):
                fails.append("[%s] group %s: %r not in %r" % (h, g, e.get(g), allowed))
        if "attribs_same_as_source" in exp:
            src_att = {a.get("2"): a for a in src.get("attribs", [])}
            new_att = e.get("attribs", [])
            if len(new_att) != len(src_att):
                fails.append("[%s] %d attribs, source has %d" % (h, len(new_att), len(src_att)))
            for a in new_att:
                s = src_att.get(a.get("2"))
                for g in exp["attribs_same_as_source"]:
                    if s is not None and not same(a.get(g), s.get(g)):
                        fails.append("[%s] attrib %s group %s: %r != source %r"
                                     % (h, a.get("2"), g, a.get(g), s.get(g)))
        if exp.get("xdata_apps") is not None \
                and sorted(e["xdata_apps"]) != sorted(exp["xdata_apps"]):
            fails.append("[%s] xdata_apps %s != %s" % (h, e["xdata_apps"], exp["xdata_apps"]))
    for lay, locked in exp.get("layers_locked", {}).items():
        if d.get("layers_locked", {}).get(lay) != locked:
            fails.append("layer %s locked=%r, expected %r"
                         % (lay, d.get("layers_locked", {}).get(lay), locked))
    if exp.get("sysvars_restored", True):
        before, after = d.get("sysvars_before") or {}, d.get("sysvars_after") or {}
        for k, v in before.items():
            if not same(after.get(k), v):
                fails.append("sysvar %s not restored: %r -> %r" % (k, v, after.get(k)))
    if d.get("cmdactive") not in ("0", None):
        fails.append("a command was still active after the case (CMDACTIVE %s)" % d["cmdactive"])
    return fails


# --------------------------------------------------------------------------
# Tool JSONL log
# --------------------------------------------------------------------------

class LogTail:
    """Reads events appended to <Tool>/logs/<stem>_*.jsonl since the last mark."""

    def __init__(self, tool_dir, stem):
        self.pattern = os.path.join(REPO, tool_dir, "logs", stem + "_*.jsonl")
        self.sizes = {}

    def mark(self):
        self.sizes = {p: os.path.getsize(p) for p in glob.glob(self.pattern)}

    def new_events(self):
        events = []
        for p in sorted(glob.glob(self.pattern)):
            with open(p, "rb") as f:
                f.seek(self.sizes.get(p, 0))
                for line in f.read().decode("utf-8", "replace").splitlines():
                    if line.strip():
                        try:
                            events.append(json.loads(line))
                        except ValueError:
                            events.append({"event": "INVALID_JSON", "level": "ERROR", "raw": line})
        return events


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

def load_suite(name):
    path = os.path.join(HERE, "cases", name + ".py")
    if not os.path.exists(path):
        sys.exit("no suite %s (looked for %s)" % (name, path))
    spec = importlib.util.spec_from_file_location("zwt_suite_" + name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("suite", help="cases/<suite>.py, e.g. createsimilar")
    ap.add_argument("--case", action="append", help="run only these case ids")
    ap.add_argument("--list", action="store_true", help="list case ids and exit")
    ap.add_argument("--timeout", type=float, default=30.0, help="seconds per case")
    args = ap.parse_args()

    suite = load_suite(args.suite)
    cases = [c for c in suite.CASES if not args.case or c["id"] in args.case]
    if args.list:
        for c in suite.CASES:
            print("%-22s %s" % (c["id"], c.get("doc", "")))
        return 0
    if not cases:
        sys.exit("no matching cases")

    os.makedirs(OUT, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    env_keys = list(getattr(suite, "ENV_KEYS", []))
    env_list = "'(" + " ".join(ls(k) for k in env_keys) + ")"
    log = LogTail(suite.TOOL_DIR, suite.LOG_STEM)
    results = []
    env_orig = {}

    zw = TestDrawing(args.timeout)
    print("ZWCAD test drawing %s (active before: %s)" % (zw.name, zw.orig_name), flush=True)
    try:
        ok, _ = zw.send("(load %s)\n(setq *zwt-test-dwg* %s)\n"
                        % (ls(lp(os.path.join(HERE, "zwt.lsp"))), ls(zw.name)))
        if not ok:
            raise RuntimeError("could not load zwt.lsp")
        envf = os.path.join(zw.tmp, "env.json")
        ok, _ = zw.send("(zwt-env-write %s %s)\n" % (ls(lp(envf)), env_list))
        if ok:
            env_orig = json.load(open(envf, encoding="utf-8", errors="replace"))
        tool_root = lp(os.path.join(REPO, suite.TOOL_DIR)) + "/"
        entry = lp(os.path.join(REPO, suite.TOOL_DIR, suite.ENTRY))
        ok, _ = zw.send("(setq %s %s)\n(load %s)\n" % (suite.ROOT_VAR, ls(tool_root), ls(entry)), 60)
        if not ok:
            raise RuntimeError("could not load %s" % entry)

        for case in cases:
            dump = os.path.join(zw.tmp, case["id"] + ".json")
            text = "(zwt-reset)\n"
            text += "".join(line + "\n" for line in suite.COMMON_SETUP + case.get("setup", []))
            text += "(zwt-src-last)\n(zwt-zoom)\n(zwt-snap)\n(zwt-mark)\n"
            text += case["input"]
            text += "(zwt-dump %s %s)\n" % (ls(lp(dump)), env_list)
            log.mark()
            ok, secs = zw.send(text, case.get("timeout"))
            if not ok and not os.path.exists(dump):
                zw.send("(zwt-dump %s %s)\n" % (ls(lp(dump)), env_list), 10)
            time.sleep(0.2)  # let the tool's log flush
            data = None
            if os.path.exists(dump):
                data = json.load(open(dump, encoding="utf-8", errors="replace"))
            fails = [] if ok else ["timed out after %ss (cancelled with ESC)" % secs]
            if data is None:
                fails.append("no dump written")
            else:
                fails += check_expect(case, data)
                if hasattr(suite, "check_dump"):
                    fails += suite.check_dump(case, data)
            events = log.new_events()
            log_fails = suite.check_log(case, events) if hasattr(suite, "check_log") else []
            fails += ["log: " + f for f in log_fails]
            status = "PASS" if not fails else ("ERROR" if not ok or data is None else "FAIL")
            results.append({"id": case["id"], "status": status, "seconds": secs,
                            "failures": fails, "dump": data,
                            "log_events": [e.get("event") for e in events]})
            print("%-5s %-22s %5.1fs %s" % (status, case["id"], secs,
                                            ("; ".join(fails))[:160]), flush=True)
    finally:
        restore = ""
        for k in env_keys:
            v = env_orig.get(k)
            if v is None:
                v = getattr(suite, "ENV_DEFAULTS", {}).get(k)
            if v is not None and not v.isascii():
                print("WARNING: not restoring non-ASCII %s=%r; check it by hand" % (k, v),
                      file=sys.stderr)
                continue
            if v is not None:
                restore += "(setenv %s %s)\n" % (ls(k), ls(v))
        if restore:
            zw.send(restore, 10)
        zw.close()

    report = os.path.join(OUT, "%s-%s.json" % (args.suite, stamp))
    with open(report, "w", encoding="utf-8") as f:
        json.dump({"suite": args.suite, "stamp": stamp, "env_restored": env_orig,
                   "results": results}, f, indent=2)
    n_pass = sum(r["status"] == "PASS" for r in results)
    print("\n%d/%d passed. Report: %s" % (n_pass, len(results), os.path.relpath(report, REPO)))
    return 0 if n_pass == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
