"""FloorModel (FM) test cases for tools/zwcad_test/zwtest.py.

FloorModel has no pickable command flow to drive, so each case evaluates LISP
directly in the test drawing: `input` calls fm-* functions and records every
mismatch with (zwt-fm-chk name ok), which uses zwt-fail. A failed check shows up
as a "setup: <name>" failure. A case with no recorded error passes.

The harness needs a source entity, so every case's setup makes one dummy LINE
(it is the source; the cases never touch it). The drawing case makes and erases
its own closed LWPOLYLINE inside `input`.
"""

TOOL_DIR = "FloorModel"
ENTRY = "FloorModel.lsp"
ROOT_VAR = "*fm-root-dir*"
LOG_STEM = "floormodel"
ENV_KEYS = []

COMMON_SETUP = [
    "(defun zwt-fm-chk (name ok) (if (not ok) (zwt-fail name)) (princ))",
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 0.0 0.0) (11 1.0 0.0 0.0)))",
]


def sq(a, b):
    """LISP quoted square outline a..b."""
    return "'((%s %s) (%s %s) (%s %s) (%s %s))" % (
        float(a), float(a), float(b), float(a), float(b), float(b), float(a), float(b))


def chk(name, ok_expr):
    return "(zwt-fm-chk %s %s)\n" % ('"%s"' % name, ok_expr)


SQ_A = sq(0, 10)


def overlap(name, b, expected):
    call = "(fm-polys-overlap-p %s (fm-bbox %s) %s (fm-bbox %s) 1.0)" % (SQ_A, SQ_A, b, b)
    return chk(name, call if expected else "(null %s)" % call)


EXT_OUTLINE = "'((0 0) (20000 0) (20000 10000) (0 10000))"
EXT_ARGS = "%s 500.0 (* pi (/ 1.0 180.0)) 1.0)" % EXT_OUTLINE


def ext(name, a, b, expected):
    call = "(fm-exterior-seg-p '(%s %s) '(%s %s) %s" % (a + b + (EXT_ARGS,))
    return chk(name, call if expected else "(null %s)" % call)


CHECK_OK = '"L03" "mm" 3.6 2.8 0.6 8 "roof"'

DRAWING_INPUT = (
    "(progn (entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") "
    "(100 . \"AcDbPolyline\") (90 . 4) (70 . 1) "
    "(10 0.0 0.0) (10 20000.0 0.0) (10 20000.0 10000.0) (10 0.0 10000.0))) "
    "(setq zwt-fm-e (entlast)) (princ))\n"
    "(ct-replace-xdata-app zwt-fm-e (cons \"FMCONFIG_DATA\" "
    "(fm-config-items \"L01\" \"mm\" 3.6 2.8 0.6 2 \"roof\")))\n"
    "(setq zwt-fm-cfg (fm-config-read zwt-fm-e (fm-ini-settings)))\n"
    + chk("config_bad_nil", "(null (fm-get zwt-fm-cfg \"bad\"))")
    + chk("config_factor", "(equal (fm-get zwt-fm-cfg \"factor\") 0.001 1e-9)")
    + "(setq zwt-fm-m (fm-build-floor zwt-fm-cfg (list zwt-fm-cfg) (fm-ini-settings) "
      "(ct-rtypes-load) nil))\n"
    + chk("no_issue_errors", "(null (fm-issue-errors (fm-get zwt-fm-m \"issues\")))")
    + chk("uncovered_area_issue",
          "(vl-some '(lambda (i) (= (fm-get i \"code\") \"uncovered_area\")) "
          "(fm-get zwt-fm-m \"issues\"))")
    + "(if (and zwt-fm-e (entget zwt-fm-e)) (entdel zwt-fm-e))\n"
)

CASES = [
    {
        "id": "loaded",
        "doc": "*fm-loaded* is T after loading FloorModel.lsp",
        "setup": [],
        "input": chk("fm_loaded", "(= *fm-loaded* T)"),
        "expect": {},
    },
    {
        "id": "poly_area",
        "doc": "fm-poly-area of a 10 x 5 rectangle is 50.0",
        "setup": [],
        "input": chk("poly_area_50",
                     "(equal (fm-poly-area '((0 0) (10 0) (10 5) (0 5))) 50.0 1e-9)"),
        "expect": {},
    },
    {
        "id": "overlap",
        "doc": "fm-polys-overlap-p: partial, touching, nested, identical",
        "setup": [],
        "input": (overlap("overlap_partial", sq(5, 15), True)
                  + overlap("overlap_touching", sq(10, 20), False)
                  + overlap("overlap_nested", sq(2, 4), True)
                  + overlap("overlap_same", SQ_A, True)),
        "expect": {},
    },
    {
        "id": "config_check",
        "doc": "fm-config-check-vals: valid -> nil; bad ceiling, typical or units -> string",
        "setup": [],
        "input": (chk("check_valid_nil", "(null (fm-config-check-vals %s))" % CHECK_OK)
                  + chk("check_ceiling_str",
                        "(= (type (fm-config-check-vals \"L03\" \"mm\" 3.6 3.7 0.6 8 \"roof\")) 'STR)")
                  + chk("check_typical_str",
                        "(= (type (fm-config-check-vals \"L03\" \"mm\" 3.6 2.8 0.6 0 \"roof\")) 'STR)")
                  + chk("check_units_str",
                        "(= (type (fm-config-check-vals \"L03\" \"ft\" 3.6 2.8 0.6 8 \"roof\")) 'STR)")),
        "expect": {},
    },
    {
        "id": "json_num",
        "doc": "fm-json-num: 0.5 starts with 0.5, tiny negative is 0",
        "setup": [],
        "input": (chk("json_num_half", "(wcmatch (fm-json-num 0.5) \"0.5*\")")
                  + chk("json_num_zero", "(= (fm-json-num -0.00001) \"0\")")),
        "expect": {},
    },
    {
        "id": "strip_xref",
        "doc": "fm-strip-xref drops the xref prefix, leaves plain names",
        "setup": [],
        "input": (chk("strip_xref_prefixed", "(= (fm-strip-xref \"Arch_L03|A-WALL\") \"A-WALL\")")
                  + chk("strip_xref_plain", "(= (fm-strip-xref \"A-WALL\") \"A-WALL\")")),
        "expect": {},
    },
    {
        "id": "exterior_seg",
        "doc": "fm-exterior-seg-p: on the outline, 2000 inside, parallel to the left edge",
        "setup": [],
        "input": (ext("ext_bottom_edge", (0, 100), (20000, 100), True)
                  + ext("ext_inside", (0, 2000), (20000, 2000), False)
                  + ext("ext_left_parallel", (100, 100), (100, 9000), True)),
        "expect": {},
    },
    {
        "id": "build_floor",
        "doc": "config on a closed 20000 x 10000 polyline: no errors, uncovered_area issue",
        "setup": [],
        "input": DRAWING_INPUT,
        "expect": {},
    },
]
