"""CreateSimilar (CS) test cases for tools/zwcad_test/zwtest.py.

Each case: setup LISP lines build ONE source object (the last entity made is the
source), then `input` is typed at the command line. CS picks the source by a
typed point, draws new objects, and ESC ends CS's repeat loop.

expect keys (see zwtest.check_expect): new_count, new_type, same_as_source
(DXF groups that must equal the source's), new_groups ({group: allowed values},
None = group absent), xdata_apps, layers_locked, sysvars_restored (default True).
"""

TOOL_DIR = "CreateSimilar"
ENTRY = "CreateSimilar.lsp"
ROOT_VAR = "*cs-root-dir*"
LOG_STEM = "createsimilar"
ENV_KEYS = ["CS_XDATA_MODE"]
ENV_DEFAULTS = {"CS_XDATA_MODE": "None"}

ESC = "\x1b"
GENERAL = ["8", "62", "420", "6", "48", "370", "440"]

COMMON_SETUP = [
    "(zwt-ltype-dash)",
    '(zwt-layer "ZWT_A" 1 nil)',
    '(zwt-layer "ZWT_B" 3 nil)',
    '(setenv "CS_XDATA_MODE" "None")',
]

# Transparency 60 %: alpha = 255 * 0.4 = 102 exactly, so % <-> alpha round-trips.
LINE_FULL = ("(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (62 . 3) (420 . 16744448) "
             "(6 . \"ZWT_DASH\") (48 . 2.0) (370 . 50) (440 . 33554534) "
             "(10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))")

LINE_XDATA = ("(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (62 . 2) "
              "(10 0.0 0.0 0.0) (11 10.0 0.0 0.0) "
              "(-3 (\"ROOMTAG_DATA\" (1000 . \"room\")) (\"ZWT_OTHER\" (1000 . \"x\")))))")
XDATA_SETUP = ['(regapp "ROOMTAG_DATA")', '(regapp "ZWT_OTHER")', LINE_XDATA]

DRAW_LINE = "CS\n5,0\n0,20\n10,20\n\n" + ESC
# ZWCAD's entsel misses a typed point that falls in a linetype gap, so dashed
# sources are picked on a dash: ZWT_DASH = 0.5 dash / 0.5 gap (x ltscale).
DRAW_LINE_DASHED = "CS\n4.5,0\n0,20\n10,20\n\n" + ESC  # ltscale 2: dash on [4,5)


def xdata_case(mode, apps):
    return {
        "id": "xdata_" + mode.lower(),
        "doc": "XDATA mode %s copies %s" % (mode, apps or "nothing"),
        "setup": XDATA_SETUP + ['(setenv "CS_XDATA_MODE" "%s")' % mode],
        "input": DRAW_LINE,
        "expect": {"new_count": 1, "new_type": "LINE", "same_as_source": ["8", "62"],
                   "xdata_apps": apps},
    }


CASES = [
    {
        "id": "line_general",
        "doc": "LINE: layer, ACI + true color, linetype, ltscale, lineweight, transparency",
        "setup": [LINE_FULL],
        "input": DRAW_LINE_DASHED,
        "expect": {"new_count": 1, "new_type": "LINE", "same_as_source": GENERAL},
    },
    {
        "id": "lwpoly_width",
        "doc": "LWPOLYLINE: constant width 0.5 + linetype generation (70 bit 128)",
        "setup": ["(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"ZWT_B\") "
                  "(62 . 4) (100 . \"AcDbPolyline\") (90 . 2) (70 . 128) (43 . 0.5) "
                  "(10 0.0 0.0) (10 10.0 0.0)))"],
        "input": "CS\n5,0\n0,20\n10,20\n20,30\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "LWPOLYLINE",
                   "same_as_source": ["8", "62", "43", "70"]},
    },
    {
        "id": "circle_thickness",
        "doc": "CIRCLE: thickness 2.0",
        "setup": ["(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (62 . 5) (39 . 2.0) "
                  "(10 10.0 10.0 0.0) (40 . 5.0)))"],
        "input": "CS\n15,10\n40,40\n3\n" + ESC,
        "expect": {"new_count": 1, "new_type": "CIRCLE", "same_as_source": ["8", "62", "39"]},
    },
    {
        "id": "arc_linetype",
        "doc": "ARC: color + linetype",
        "setup": ["(entmake '((0 . \"ARC\") (8 . \"ZWT_B\") (62 . 6) (6 . \"ZWT_DASH\") "
                  "(10 0.0 0.0 0.0) (40 . 5.0) (50 . 0.0) (51 . 1.5708)))"],
        # pick 0.25 along the arc (angle 0.05 rad), inside the first dash
        "input": "CS\n4.99375,0.2499\n20,0\n25,5\n30,0\n" + ESC,
        "expect": {"new_count": 1, "new_type": "ARC", "same_as_source": ["8", "62", "6"]},
    },
    {
        "id": "ellipse",
        "doc": "ELLIPSE made with the ELLIPSE command on ZWT_A, color 2",
        "setup": ['(setvar "CLAYER" "ZWT_A")', '(command "_.ELLIPSE" "0,0" "10,0" "3")',
                  "(zwt-set 62 2)", '(setvar "CLAYER" "0")'],
        "input": "CS\n10,0\n30,0\n40,0\n3\n" + ESC,
        "expect": {"new_count": 1, "new_type": "ELLIPSE", "same_as_source": ["8", "62"]},
    },
    {
        "id": "bylayer",
        "doc": "ByLayer source stays ByLayer although CECOLOR/CELTYPE are explicit",
        "setup": ["(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))",
                  '(setvar "CECOLOR" "1")', '(setvar "CELTYPE" "ZWT_DASH")'],
        "input": DRAW_LINE,
        "expect": {"new_count": 1, "new_type": "LINE", "same_as_source": ["8"],
                   "new_groups": {"62": [None, "256"], "6": [None, "BYLAYER"]}},
    },
    {
        "id": "byblock",
        "doc": "ByBlock color + linetype are kept",
        "setup": ["(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (62 . 0) (6 . \"BYBLOCK\") "
                  "(10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))"],
        "input": DRAW_LINE,
        "expect": {"new_count": 1, "new_type": "LINE", "same_as_source": ["8", "62", "6"]},
    },
    {
        "id": "locked_layer",
        "doc": "Source on a locked layer: new object on it, layer locked again after",
        "setup": ['(zwt-layer "ZWT_LOCK" 2 T)',
                  "(entmake '((0 . \"LINE\") (8 . \"ZWT_LOCK\") (62 . 1) "
                  "(10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))"],
        "input": DRAW_LINE,
        "expect": {"new_count": 1, "new_type": "LINE", "same_as_source": ["8", "62"],
                   "layers_locked": {"ZWT_LOCK": True}},
    },
    xdata_case("None", []),
    xdata_case("ThirdParty", ["ZWT_OTHER"]),
    xdata_case("All", ["ROOMTAG_DATA", "ZWT_OTHER"]),
    {
        "id": "dimension_copy",
        "doc": "DIMENSION (planned for phase 3) falls back to COPY",
        "setup": ['(command "_.DIMLINEAR" "0,0" "10,0" "5,3")'],
        "input": "CS\n5,3\n0,0\n0,20\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "DIMENSION", "same_as_source": ["8"]},
        "log": {"fallback_reason": "planned"},
    },
]


def check_log(case, events):
    """CreateSimilar log invariants (see .claude/skills/create-similar/SKILL.md)."""
    fails = []
    starts = [e for e in events if e.get("event") == "RUN_START"
              and e.get("cmd") in ("CS", "CREATESIMILAR")]
    if not events:
        return ["no new log lines (logging off, or log fell back to TEMPPREFIX?)"]
    if len(starts) != 1:
        return ["expected 1 CS run, found %d" % len(starts)]
    rid = starts[0]["run_id"]
    ev = [e for e in events if e.get("run_id") == rid]
    fails += ["%s %s" % (e.get("event"), e.get("data")) for e in ev if e.get("level") == "ERROR"]
    ends = [e for e in ev if e.get("event") == "RUN_END"]
    if len(ends) != 1:
        return fails + ["RUN_END count %d" % len(ends)]
    start_d, end_d = starts[0].get("data", {}), ends[0].get("data", {})
    if end_d.get("clayer_after") != start_d.get("clayer"):
        fails.append("clayer_after %r != clayer %r" % (end_d.get("clayer_after"), start_d.get("clayer")))
    creates = [e["data"] for e in ev if e.get("event") == "CS_CREATE"]
    applies = {e["data"].get("pass"): e["data"] for e in ev if e.get("event") == "CS_APPLY"}
    if end_d.get("passes") != len(creates):
        fails.append("passes %r != CS_CREATE events %d" % (end_d.get("passes"), len(creates)))
    if end_d.get("created_count") != sum(c.get("count", 0) for c in creates):
        fails.append("created_count %r != sum of CS_CREATE.count" % end_d.get("created_count"))
    for c in creates:
        if c.get("count") != len(c.get("handles") or []):
            fails.append("pass %s: count != len(handles)" % c.get("pass"))
        a = applies.get(c.get("pass"))
        if c.get("count") and (a is None or a.get("count") != c.get("count")):
            fails.append("pass %s: CS_APPLY.count != CS_CREATE.count" % c.get("pass"))
        if a and a.get("failed"):
            fails.append("pass %s: CS_APPLY failed %s" % (c.get("pass"), a.get("failed")))
    want = case.get("log", {}).get("fallback_reason")
    fb = [e["data"] for e in ev if e.get("event") == "CS_FALLBACK_COPY"]
    if want and (not fb or fb[0].get("reason") != want):
        fails.append("CS_FALLBACK_COPY reason %r != %r" % (fb[0].get("reason") if fb else None, want))
    if not want and fb:
        fails.append("unexpected COPY fallback (%s)" % fb[0].get("reason"))
    return fails
