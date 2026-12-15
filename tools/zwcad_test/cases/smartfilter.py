"""SmartFilter SSA (Select Similar in Area) test cases for tools/zwcad_test/zwtest.py.

Function cases call the sf-ssa-* functions and fail through (zwt-sf-chk name ok),
which uses zwt-fail: a failed check shows up as "setup: <name>".

Command cases type SSA at the command line: the reference is picked with a typed
point, then the area is two typed corners (window / crossing) or B + a typed
point on the boundary. SSA leaves its result as the pickfirst set, which the
dump doesn't see, so check_log compares the SSA_AREA / SSA_APPLIED events with
case["log"]. SSASET opens a dialog and is not driven.

Fixture FIX (case setup, so each case builds it fresh):
  ZWT_A lines L1 (0,0)-(20,0) and L2 (0,50)-(20,50), ZWT_B line L3 (0,100)-(20,100),
  ZWT_A circle at (40,50) r5, ZWT_A line far away (500,0)-(520,0),
  layer-0 closed square LWPOLYLINE (-10,-10)-(60,110) as the boundary.
"""

TOOL_DIR = "SmartFilter"
ENTRY = "SmartFilter.lsp"
ROOT_VAR = "*sf-root-dir*"
LOG_STEM = "smartfilter"
ENV_KEYS = ["SF_SSA_MATCH"]
ENV_DEFAULTS = {"SF_SSA_MATCH": "11000"}


def blockdef(name):
    return (
        '(if (not (tblsearch "BLOCK" "%s")) (progn '
        "(entmake '((0 . \"BLOCK\") (2 . \"%s\") (70 . 0) (10 0.0 0.0 0.0))) "
        "(entmake '((0 . \"LINE\") (8 . \"0\") (10 -5.0 0.0 0.0) (11 5.0 0.0 0.0))) "
        "(entmake '((0 . \"ENDBLK\")))))" % (name, name)
    )


COMMON_SETUP = [
    '(zwt-layer "ZWT_A" 1 nil)',
    '(zwt-layer "ZWT_B" 3 nil)',
    '(setenv "SF_SSA_MATCH" "11000")',
    "(sssetfirst nil nil)",
    "(defun zwt-sf-chk (name ok) (if (not ok) (zwt-fail name)) (princ))",
    "(defun zwt-sf-line (lay a b) (entmake (list '(0 . \"LINE\") (cons 8 lay) "
    "(cons 10 a) (cons 11 b))) (entlast))",
    "(defun zwt-sf-ss (lst / s) (setq s (ssadd)) (foreach e lst (ssadd e s)) s)",
    "(defun zwt-sf-has (ss lst) (and ss (= (sslength ss) (length lst)) "
    "(apply 'and (mapcar '(lambda (e) (if (ssmemb e ss) T nil)) lst))))",
    "(defun zwt-sf-sq (x1 y1 x2 y2 lay) (entmake (list '(0 . \"LWPOLYLINE\") '(100 . \"AcDbEntity\") "
    "(cons 8 lay) '(100 . \"AcDbPolyline\") '(90 . 4) '(70 . 1) (list 10 x1 y1) (list 10 x2 y1) "
    "(list 10 x2 y2) (list 10 x1 y2))) (entlast))",
    blockdef("ZWT_SFB1"),
    blockdef("ZWT_SFB2"),
]

FIX = [
    "(setq zwt-l1 (zwt-sf-line \"ZWT_A\" '(0.0 0.0 0.0) '(20.0 0.0 0.0)) "
    "zwt-l2 (zwt-sf-line \"ZWT_A\" '(0.0 50.0 0.0) '(20.0 50.0 0.0)) "
    "zwt-l3 (zwt-sf-line \"ZWT_B\" '(0.0 100.0 0.0) '(20.0 100.0 0.0)))",
    "(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 40.0 50.0 0.0) (40 . 5.0)))",
    "(setq zwt-c1 (entlast))",
    "(setq zwt-far (zwt-sf-line \"ZWT_A\" '(500.0 0.0 0.0) '(520.0 0.0 0.0)))",
    # last: the boundary (harness source)
    '(setq zwt-bnd (zwt-sf-sq -10.0 -10.0 60.0 110.0 "0"))',
]


def chk(name, ok_expr):
    return "(zwt-sf-chk %s %s)\n" % ('"%s"' % name, ok_expr)


def keys(refs, props):
    return "(car (sf-ssa-ref-keys (zwt-sf-ss (list %s)) '(%s) nil))" % (
        refs, " ".join('"%s"' % p for p in props))


def filt(refs, props, pool):
    return "(sf-ssa-filter (zwt-sf-ss (list %s)) %s '(%s))" % (
        pool, keys(refs, props), " ".join('"%s"' % p for p in props))


ALL = "zwt-l1 zwt-l2 zwt-l3 zwt-c1 zwt-far zwt-bnd"

CASES = [
    {
        "id": "loaded",
        "doc": "*sf-loaded* is T and SSA / SSASET are defined",
        "setup": FIX,
        "input": chk("sf_loaded", "(= *sf-loaded* T)") + chk("ssa_defined", "(and c:SSA c:SSASET)"),
        "expect": {},
    },
    {
        "id": "match_settings",
        "doc": "SF_SSA_MATCH: default type+layer, set color only, refuse empty, bad value -> default",
        "setup": FIX,
        "input": (chk("default", "(equal (sf-ssa-get-match) '(\"type\" \"layer\"))")
                  + chk("set_color", "(sf-ssa-set-match '(\"color\"))")
                  + chk("env_00100", "(= (getenv \"SF_SSA_MATCH\") \"00100\")")
                  + chk("get_color", "(equal (sf-ssa-get-match) '(\"color\"))")
                  + chk("refuse_empty", "(null (sf-ssa-set-match nil))")
                  + chk("env_kept", "(= (getenv \"SF_SSA_MATCH\") \"00100\")")
                  + "(setenv \"SF_SSA_MATCH\" \"00000\")\n"
                  + chk("all_zero_default", "(equal (sf-ssa-get-match) '(\"type\" \"layer\"))")
                  + "(setenv \"SF_SSA_MATCH\" \"1x\")\n"
                  + chk("bad_default", "(equal (sf-ssa-get-match) '(\"type\" \"layer\"))")),
        "expect": {},
    },
    {
        "id": "filter_rules",
        "doc": "type+layer keeps ZWT_A lines; type only adds ZWT_B; layer only adds the circle; "
               "color tells ByLayer from ACI 1; two refs union",
        "setup": ["(setq zwt-red (zwt-sf-line \"ZWT_A\" '(0.0 20.0 0.0) '(20.0 20.0 0.0)))",
                  "(zwt-set 62 1)"] + FIX,  # zwt-set edits the last entity: zwt-red is ACI 1
        "input": (chk("type_layer", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-l1", ["type", "layer"], ALL + " zwt-red"), "zwt-l1 zwt-l2 zwt-far zwt-red"))
                  + chk("type_only", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-l1", ["type"], ALL), "zwt-l1 zwt-l2 zwt-l3 zwt-far"))
                  + chk("layer_only", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-l1", ["layer"], ALL), "zwt-l1 zwt-l2 zwt-c1 zwt-far"))
                  + chk("color_bylayer", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-l1", ["type", "color"], ALL + " zwt-red"), "zwt-l1 zwt-l2 zwt-l3 zwt-far"))
                  + chk("color_red", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-red", ["type", "color"], ALL + " zwt-red"), "zwt-red"))
                  + chk("two_refs", "(zwt-sf-has %s '(%s))" % (
                      filt("zwt-l3 zwt-c1", ["type", "layer"], ALL), "zwt-l3 zwt-c1"))
                  + chk("no_match_nil", "(null %s)" % filt("zwt-c1", ["type", "layer"], "zwt-l1 zwt-l3"))),
        "expect": {},
    },
    {
        "id": "filter_blocks",
        "doc": "Type matches blocks by name: two ZWT_SFB1 inserts kept, ZWT_SFB2 left",
        "setup": ["(entmake '((0 . \"INSERT\") (2 . \"ZWT_SFB1\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0)))",
                  "(setq zwt-b1 (entlast))",
                  "(entmake '((0 . \"INSERT\") (2 . \"ZWT_SFB1\") (8 . \"ZWT_A\") (10 30.0 0.0 0.0)))",
                  "(setq zwt-b2 (entlast))",
                  "(entmake '((0 . \"INSERT\") (2 . \"ZWT_SFB2\") (8 . \"ZWT_A\") (10 60.0 0.0 0.0)))",
                  "(setq zwt-b3 (entlast))"],
        "input": (chk("block_name", "(zwt-sf-has %s '(zwt-b1 zwt-b2))" % filt(
                      "zwt-b1", ["type", "layer"], "zwt-b1 zwt-b2 zwt-b3"))
                  + chk("block_key", "(equal (car (sf-ssa-key zwt-b3 '(\"type\") nil)) "
                        "'((\"Block Reference\" \"ZWT_SFB2\")))")),
        "expect": {},
    },
    {
        "id": "boundary_pts",
        "doc": "closed LWPOLYLINE -> 4 pts; open -> nil; last = first -> closed 3 pts; "
               "closed 2D POLYLINE -> 4 pts; LINE -> nil",
        "setup": FIX + [
            "(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") (100 . \"AcDbPolyline\") "
            "(90 . 3) (70 . 0) (10 0.0 200.0) (10 10.0 200.0) (10 10.0 210.0)))",
            "(setq zwt-open (entlast))",
            "(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") (100 . \"AcDbPolyline\") "
            "(90 . 4) (70 . 0) (10 0.0 300.0) (10 10.0 300.0) (10 10.0 310.0) (10 0.0 300.0)))",
            "(setq zwt-shut (entlast))",
            "(entmake '((0 . \"POLYLINE\") (8 . \"0\") (66 . 1) (70 . 1) (10 0.0 0.0 0.0)))",
            "(entmake '((0 . \"VERTEX\") (8 . \"0\") (10 0.0 400.0 0.0)))",
            "(entmake '((0 . \"VERTEX\") (8 . \"0\") (10 10.0 400.0 0.0)))",
            "(entmake '((0 . \"VERTEX\") (8 . \"0\") (10 10.0 410.0 0.0)))",
            "(entmake '((0 . \"VERTEX\") (8 . \"0\") (10 0.0 410.0 0.0)))",
            "(entmake '((0 . \"SEQEND\") (8 . \"0\")))",
            "(setq zwt-heavy (entlast))",
            # last: an untouched LINE as the harness source
            "(zwt-sf-line \"0\" '(0.0 -500.0 0.0) '(1.0 -500.0 0.0))",
        ],
        "input": (chk("closed_lw", "(= (length (sf-ssa-boundary-pts zwt-bnd)) 4)")
                  + chk("open_nil", "(null (sf-ssa-boundary-pts zwt-open))")
                  + chk("shut_3", "(= (length (sf-ssa-boundary-pts zwt-shut)) 3)")
                  + chk("heavy_4", "(= (length (sf-ssa-boundary-pts zwt-heavy)) 4)")
                  + chk("line_nil", "(null (sf-ssa-boundary-pts zwt-l1))")),
        "expect": {},
    },
    {
        "id": "select_in_boundary",
        "doc": "WP in the square: L1 L2 L3 circle, not the far line nor the boundary; a line crossing "
               "the edge is out; view restored",
        "setup": ["(setq zwt-cross (zwt-sf-line \"ZWT_A\" '(50.0 0.0 0.0) '(80.0 0.0 0.0)))"] + FIX,
        "input": ("(setq zwt-vc (getvar \"VIEWCTR\") zwt-vs (getvar \"VIEWSIZE\"))\n"
                  "(setq zwt-in (sf-ssa-select-in-boundary zwt-bnd (sf-ssa-boundary-pts zwt-bnd)))\n"
                  + chk("inside_4", "(zwt-sf-has zwt-in '(zwt-l1 zwt-l2 zwt-l3 zwt-c1))")
                  + chk("view_ctr", "(equal (getvar \"VIEWCTR\") zwt-vc 1e-6)")
                  + chk("view_size", "(equal (getvar \"VIEWSIZE\") zwt-vs 1e-6)")
                  + chk("zoom_flag_off", "(null *sf-ssa-zoomed*)")),
        "expect": {},
    },
    {
        "id": "cmd_window",
        "doc": "SSA: pick L1, window round the fixture -> 2 of 5 (L1 L2; far line outside)",
        "setup": FIX,
        "input": "SSA\n10,0\n\n-50,-50\n300,300\n",
        "expect": {},
        "log": {"mode": "window", "area_count": 5, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_crossing",
        "doc": "SSA: second corner left of the first is a crossing; same counts",
        "setup": FIX,
        "input": "SSA\n10,0\n\n300,300\n-50,-50\n",
        "expect": {},
        "log": {"mode": "crossing", "area_count": 5, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_boundary",
        "doc": "SSA: pick L1, Boundary = the square (picked on its right edge) -> 2 of 4",
        "setup": FIX,
        "input": "SSA\n10,0\n\nB\n60,80\n",
        "expect": {},
        "log": {"mode": "boundary", "area_count": 4, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_polygon",
        "doc": "SSA: Polygon clicked round L1 L2 L3 circle, a wrong corner undone -> 2 of 4",
        "setup": FIX,
        "input": "SSA\n10,0\n\nP\n-5,-5\n55,-5\n400,400\nU\n55,105\n-5,105\n\n",
        "expect": {},
        "log": {"mode": "polygon", "area_count": 4, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_polygon_close_kw",
        "doc": "SSA: Polygon closed with the Close keyword -> 2 of 4",
        "setup": FIX,
        "input": "SSA\n10,0\n\nP\n-5,-5\n55,-5\n55,105\n-5,105\nC\n",
        "expect": {},
        "log": {"mode": "polygon", "area_count": 4, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_polygon_click_first",
        "doc": "SSA: Polygon closed by clicking the first corner again -> 2 of 4",
        "setup": FIX,
        "input": "SSA\n10,0\n\nP\n-5,-5\n55,-5\n55,105\n-5,105\n-5,-5\n",
        "expect": {},
        "log": {"mode": "polygon", "area_count": 4, "selected_count": 2, "outcome": "applied"},
    },
    {
        "id": "cmd_polygon_short",
        "doc": "SSA: Polygon closed after 2 corners -> cancelled, no SSA_APPLIED",
        "setup": FIX,
        "input": "SSA\n10,0\n\nP\n-5,-5\n55,-5\n\n",
        "expect": {},
        "log": {"mode": "cancelled", "area_count": 0, "outcome": "cancelled"},
    },
    {
        "id": "cmd_pickfirst",
        "doc": "SSA with L3 pre-selected (ZWT_B): window -> 1 of 5",
        "setup": FIX,
        # sssetfirst right before SSA: the harness's ZOOM after setup could drop grips
        "input": "(sssetfirst nil (zwt-sf-ss (list zwt-l3)))\nSSA\n-50,-50\n300,300\n",
        "expect": {},
        "log": {"mode": "window", "area_count": 5, "selected_count": 1, "outcome": "applied",
                "source": "pickfirst"},
    },
    {
        "id": "cmd_empty_area",
        "doc": "SSA: window with nothing in it -> empty_area",
        "setup": FIX,
        "input": "SSA\n10,0\n\n200,200\n300,300\n",
        "expect": {},
        "log": {"mode": "window", "area_count": 0, "outcome": "empty_area"},
    },
]


def check_log(case, events):
    """SSA log invariants (see .claude/skills/smart-filter/SKILL.md)."""
    exp = case.get("log")
    if exp is None:
        return ["%s %s" % (e.get("event"), e.get("data")) for e in events if e.get("level") == "ERROR"]
    if not events:
        return ["no new log lines (logging off, or log fell back to TEMPPREFIX?)"]
    starts = [e for e in events if e.get("event") == "RUN_START" and e.get("cmd") == "SSA"]
    if len(starts) != 1:
        return ["expected 1 SSA run, found %d" % len(starts)]
    rid = starts[0]["run_id"]
    ev = [e for e in events if e.get("run_id") == rid]
    fails = ["%s %s" % (e.get("event"), e.get("data")) for e in ev if e.get("level") == "ERROR"]
    ends = [e for e in ev if e.get("event") == "RUN_END"]
    if len(ends) != 1:
        return fails + ["RUN_END count %d" % len(ends)]
    end_d = ends[0].get("data", {})
    if end_d.get("outcome") != exp["outcome"]:
        fails.append("outcome %r != %r" % (end_d.get("outcome"), exp["outcome"]))
    refs = [e.get("data", {}) for e in ev if e.get("event") == "SSA_REFS"]
    if "source" in exp and (not refs or refs[0].get("source") != exp["source"]):
        fails.append("SSA_REFS source %r != %r" % (refs and refs[0].get("source"), exp["source"]))
    for r in refs:
        if not 1 <= r.get("key_count", 0) <= r.get("ref_count", 0):
            fails.append("SSA_REFS key_count %r / ref_count %r" % (r.get("key_count"), r.get("ref_count")))
    area = [e.get("data", {}) for e in ev if e.get("event") == "SSA_AREA"]
    if len(area) != 1:
        return fails + ["SSA_AREA x%d" % len(area)]
    for k in ("mode", "area_count"):
        if area[0].get(k) != exp[k]:
            fails.append("SSA_AREA %s %r != %r" % (k, area[0].get(k), exp[k]))
    if (area[0].get("boundary") != "") != (exp["mode"] == "boundary"):
        fails.append("SSA_AREA boundary %r with mode %r" % (area[0].get("boundary"), exp["mode"]))
    applied = [e.get("data", {}) for e in ev if e.get("event") == "SSA_APPLIED"]
    if "selected_count" in exp:
        if len(applied) != 1:
            return fails + ["SSA_APPLIED x%d" % len(applied)]
        a = applied[0]
        if a.get("selected_count") != exp["selected_count"]:
            fails.append("selected_count %r != %r" % (a.get("selected_count"), exp["selected_count"]))
        if not 0 <= a.get("selected_count", -1) <= a.get("area_count", -1):
            fails.append("selected_count out of range")
        if end_d.get("selected_count") != a.get("selected_count"):
            fails.append("RUN_END selected_count %r != SSA_APPLIED" % end_d.get("selected_count"))
    elif applied:
        fails.append("unexpected SSA_APPLIED")
    return fails
