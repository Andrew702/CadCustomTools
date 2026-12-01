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
    # ---------------- phase 2: TEXT, MTEXT, INSERT ----------------
    {
        "id": "text_left",
        "doc": "TEXT Left: style, height, width factor, oblique, 30 deg rotation; content typed",
        "setup": ["(entmake '((0 . \"TEXT\") (8 . \"ZWT_A\") (62 . 3) (7 . \"Standard\") "
                  "(10 0.0 0.0 0.0) (40 . 2.5) (1 . \"SRC\") (50 . 0.523599) (41 . 0.8) (51 . 0.2)))"],
        # ZWCAD's entsel misses text between glyph strokes, so this case
        # preselects the source (also covers CS's single-pickfirst path)
        "input": "(sssetfirst nil (ssadd *zwt-src*))\nCS\n20,20\nNEW\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "TEXT",
                   "same_as_source": ["8", "62", "7", "40", "41", "50", "51", "72", "73"],
                   "new_groups": {"1": "NEW"}},
    },
    {
        "id": "text_middle_center",
        "doc": "TEXT justified MC keeps its justification",
        "setup": ["(entmake '((0 . \"TEXT\") (8 . \"ZWT_B\") (62 . 5) (10 5.0 5.0 0.0) "
                  "(11 5.0 5.0 0.0) (40 . 2.0) (1 . \"MID\") (72 . 1) (73 . 2)))"],
        "input": "CS\n5,5\n20,20\nMC\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "TEXT",
                   "same_as_source": ["8", "62", "7", "40", "50", "72", "73"]},
    },
    {
        "id": "text_left_after_mc",
        "doc": "Left TEXT right after an MC run stays Left (TEXT may remember justification)",
        "setup": ["(entmake '((0 . \"TEXT\") (8 . \"ZWT_A\") (62 . 2) (10 0.0 0.0 0.0) "
                  "(40 . 2.0) (1 . \"LEFT\")))"],
        "input": "(sssetfirst nil (ssadd *zwt-src*))\nCS\n20,20\nL2\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "TEXT",
                   "same_as_source": ["8", "62", "7", "40", "72", "73"],
                   "new_groups": {"1": "L2"}},
    },
    {
        "id": "text_aligned",
        "doc": "TEXT Aligned keeps its justification; the two picked points set size/angle",
        "setup": ["(entmake '((0 . \"TEXT\") (8 . \"ZWT_A\") (62 . 1) (10 0.0 0.0 0.0) "
                  "(11 10.0 0.0 0.0) (40 . 2.0) (1 . \"ALIGN\") (72 . 3) (73 . 0)))"],
        "input": "CS\n5,1\n20,0\n30,0\nAL\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "TEXT",
                   "same_as_source": ["8", "62", "7", "72", "73"]},
    },
    {
        "id": "mtext",
        "doc": "MTEXT: user draws the box; style, height, attachment, line spacing copied",
        "setup": ["(entmake '((0 . \"MTEXT\") (100 . \"AcDbEntity\") (8 . \"ZWT_B\") (62 . 1) "
                  "(100 . \"AcDbMText\") (10 0.0 0.0 0.0) (40 . 3.0) (41 . 20.0) (71 . 5) "
                  "(1 . \"SRC\") (7 . \"Standard\") (44 . 1.5)))"],
        "input": "CS\n0,0\n30,30\n50,20\nM1\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "MTEXT",
                   "same_as_source": ["8", "62", "7", "40", "71", "44"]},
        "timeout": 20,
    },
]

BLOCK_DEF = (
    "(if (not (tblsearch \"BLOCK\" \"ZWT_BLK\")) (progn "
    "(entmake '((0 . \"BLOCK\") (2 . \"ZWT_BLK\") (70 . 2) (10 0.0 0.0 0.0))) "
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 0.0 0.0) (11 2.0 0.0 0.0))) "
    "(entmake '((0 . \"ATTDEF\") (100 . \"AcDbEntity\") (8 . \"0\") (100 . \"AcDbText\") "
    "(10 0.0 1.0 0.0) (40 . 0.5) (1 . \"D\") (100 . \"AcDbAttributeDefinition\") "
    "(3 . \"Tag1?\") (2 . \"TAG1\") (70 . 0))) "
    "(entmake '((0 . \"ENDBLK\")))))"
)


def insert_case(case_id, doc, xscale, pick, yscale="3.0", block="ZWT_BLK", extra=None):
    return {
        "id": case_id,
        "doc": doc,
        "setup": [
            BLOCK_DEF.replace("ZWT_BLK", block),
        ] + (extra or []) + [
            "(entmake '((0 . \"INSERT\") (100 . \"AcDbEntity\") (8 . \"ZWT_A\") (62 . 4) "
            "(100 . \"AcDbBlockReference\") (66 . 1) (2 . \"%s\") (10 0.0 0.0 0.0) "
            "(41 . %s) (42 . %s) (43 . %s) (50 . 0.5)))" % (block, xscale, yscale,
                                                            "1.0" if block == "ZWT_BLK" else xscale),
            # source attribute differs from the definition: layer, color, height
            "(entmake '((0 . \"ATTRIB\") (100 . \"AcDbEntity\") (8 . \"ZWT_B\") (62 . 1) "
            "(100 . \"AcDbText\") (10 0.0 3.0 0.0) (40 . 1.0) (1 . \"A\") "
            "(100 . \"AcDbAttribute\") (2 . \"TAG1\") (70 . 0)))",
            "(entmake '((0 . \"SEQEND\")))",
        ],
        # pick the block's line (local x 0..2, scaled by X, rotated 0.5 rad)
        "input": "CS\n%s\n40,40\nNEWVAL\n" % pick + ESC,
        "expect": {"new_count": 1, "new_type": "INSERT",
                   "same_as_source": ["2", "8", "62", "41", "42", "43", "50"],
                   "attribs_same_as_source": ["8", "62", "40"]},
    }


CASES += [
    insert_case("insert_attrib", "Block: X/Y scale 2/3, rotation 0.5 rad, attribute look by tag",
                "2.0", "1.7552,0.9589"),
    insert_case("insert_mirrored", "Mirrored block (X scale -2) keeps the negative scale",
                "-2.0", "-1.7552,-0.9589"),
    insert_case("insert_uniform", "Uniform-scale block: -INSERT asks one scale factor",
                "2.0", "1.7552,0.9589", yscale="2.0", block="ZWT_UBLK",
                extra=['(zwt-block-uniform "ZWT_UBLK")']),
    {
        "id": "region_copy",
        "doc": "REGION has no draw command: COPY fallback (reason unsupported)",
        "setup": ["(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (40 . 5.0)))",
                  '(command "_.REGION" (entlast) "")'],
        "input": "CS\n5,0\n0,0\n0,20\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "REGION", "same_as_source": ["8"]},
        "log": {"fallback_reason": "unsupported"},
    },
]

# ---------------- phase 3: dimensions, LEADER, MULTILEADER ----------------
# Sources are drawn with dim style ZWT_DS (arrow 3.0) plus a DIMCLRD override,
# then Standard is made current again, so CS must apply style + override.
PRE = "(sssetfirst nil (ssadd *zwt-src*))\n"
DS_ON = [
    '(if (not (tblsearch "DIMSTYLE" "ZWT_DS")) '
    '(progn (setvar "DIMASZ" 3.0) (command "_.-DIMSTYLE" "_S" "ZWT_DS")))',
    '(command "_.-DIMSTYLE" "_R" "ZWT_DS")',
    '(setvar "DIMCLRD" 1)',
]
DS_OFF = ['(command "_.-DIMSTYLE" "_R" "Standard")']
# Two closed 10x10 rectangles: hatch source in the first, CS fills the second.
RECTS = ["(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"ZWT_A\") "
         "(100 . \"AcDbPolyline\") (90 . 4) (70 . 1) (10 0.0 0.0) (10 10.0 0.0) (10 10.0 10.0) (10 0.0 10.0)))",
         "(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"ZWT_A\") "
         "(100 . \"AcDbPolyline\") (90 . 4) (70 . 1) (10 20.0 0.0) (10 30.0 0.0) (10 30.0 10.0) (10 20.0 10.0)))"]
DIM_SAME = ["3", "8", "vla_StyleName", "vla_ArrowheadSize", "vla_DimensionLineColor", "xd_ACAD"]


def dim_case(case_id, doc, make, user_input, extra_setup=None, expect_more=None):
    exp = {"new_count": 1, "same_as_source": DIM_SAME, "xdata_apps": ["ACAD"],
           "result_types": ["DIMENSION", "ARC_DIMENSION", "LARGE_RADIAL_DIMENSION"]}
    exp.update(expect_more or {})
    return {"id": case_id, "doc": doc,
            "setup": (extra_setup or []) + DS_ON + [make] + DS_OFF,
            "input": PRE + "CS\n" + user_input + ESC, "expect": exp}


CASES += [
    dim_case("dim_linear", "DIMLINEAR: style ZWT_DS + DIMCLRD override copied; text override EQ not copied",
             '(progn (command "_.DIMLINEAR" "0,0" "10,0" "5,3") (zwt-set 1 "EQ"))',
             "20,0\n30,0\n25,3\n", expect_more={"new_groups": {"1": [None, ""]}}),
    dim_case("dim_aligned", "DIMALIGNED with style + override",
             '(command "_.DIMALIGNED" "0,0" "10,5" "2,7")', "20,0\n30,5\n22,7\n"),
    dim_case("dim_radius", "DIMRADIUS on a second circle",
             '(command "_.DIMRADIUS" "5,0" "8,3")', "35,0\n38,3\n",
             # ZWCAD itself adds this app to every radial dimension (source has it too)
             expect_more={"xdata_apps": ["ACAD", "ACAD_DSTYLE_DIMRADIAL_EXTENSION"]},
             extra_setup=["(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 30.0 0.0 0.0) (40 . 5.0)))",
                          "(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (40 . 5.0)))"]),
    dim_case("dim_ordinate", "DIMORDINATE with style + override",
             '(command "_.DIMORDINATE" "5,5" "8,10")', "20,5\n23,10\n"),
    {
        "id": "leader",
        "doc": "LEADER (annotation None): dim style + override copied",
        "setup": DS_ON + ['(command "_.LEADER" "0,0" "10,5" "" "" "_N")'] + DS_OFF,
        "input": PRE + "CS\n20,0\n30,5\n\n\n_N\n" + ESC,
        "expect": {"new_count": 1, "new_type": "LEADER",
                   "same_as_source": ["3", "8", "vla_StyleName", "vla_ArrowheadSize"],
                   "xdata_apps": ["ACAD"]},
        "timeout": 20,
    },
    {
        "id": "mleader",
        "doc": "MULTILEADER: style + arrowhead size override copied; text typed",
        "setup": ["(zwt-mleader nil)"],
        "input": PRE + "CS\n20,0\n30,5\nM2\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "MULTILEADER",
                   "same_as_source": ["8", "vla_StyleName", "vla_ArrowheadSize"]},
        "timeout": 20,
    },
    {
        "id": "mleader_style",
        "doc": "MULTILEADER on a non-current style: CMLEADERSTYLE preset + StyleName copy",
        "setup": ['(zwt-mleader-style "ZWT_ML")', '(zwt-mleader "ZWT_ML")'],
        "input": PRE + "CS\n20,0\n30,5\nM3\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "MULTILEADER",
                   "same_as_source": ["8", "vla_StyleName", "vla_ArrowheadSize"]},
        # fixture gap: ZWCAD 2024 won't give an AddObject-made style a text style
        "log": {"allowed_failed": ["TextStyleName"]},
        "timeout": 20,
    },
    {
        "id": "leader_mtext",
        "doc": "LEADER with MTEXT annotation: annotation gets general props only",
        "setup": DS_ON + ['(command "_.LEADER" "0,0" "10,5" "" "SRC" "")',
                          '(setq *zwt-src* (ssname (ssget "_X" (quote ((0 . "LEADER")))) 0))'] + DS_OFF,
        "input": PRE + "CS\n20,0\n30,5\n\nNEW\n\n" + ESC,
        "expect": {"new_count": 2, "new_types": {"LEADER": 1, "MTEXT": 1},
                   "same_as_source": ["3", "8", "vla_StyleName", "vla_ArrowheadSize", "xd_ACAD"],
                   "xdata_apps": ["ACAD"], "byproduct_same_as_source": ["8"]},
        "timeout": 20,
    },
    {
        "id": "dim_no_override",
        "doc": "Source without overrides + current DIMCLRD override: override must not leak",
        "setup": ['(if (not (tblsearch "DIMSTYLE" "ZWT_DS")) '
                  '(progn (setvar "DIMASZ" 3.0) (command "_.-DIMSTYLE" "_S" "ZWT_DS")))',
                  '(command "_.-DIMSTYLE" "_R" "ZWT_DS")',
                  '(command "_.DIMLINEAR" "0,0" "10,0" "5,3")',
                  '(command "_.-DIMSTYLE" "_R" "Standard")', '(setvar "DIMCLRD" 3)'],
        "input": PRE + "CS\n20,0\n30,0\n25,3\n" + ESC,
        "expect": {"new_count": 1, "new_type": "DIMENSION", "same_as_source": DIM_SAME},
    },
    dim_case("dim_diameter", "DIMDIAMETER on a second circle",
             '(command "_.DIMDIAMETER" "5,0" "8,3")', "35,0\n38,3\n",
             extra_setup=["(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 30.0 0.0 0.0) (40 . 5.0)))",
                          "(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (40 . 5.0)))"],
             expect_more={"xdata_apps": None}),
    dim_case("dim_angular", "DIMANGULAR between two lines",
             '(command "_.DIMANGULAR" "5,0" "4,3" "6,2")', "45,0\n44,3\n46,2\n",
             extra_setup=["(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (10 40.0 0.0 0.0) (11 50.0 0.0 0.0)))",
                          "(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (10 40.0 0.0 0.0) (11 48.0 6.0 0.0)))",
                          "(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))",
                          "(entmake '((0 . \"LINE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (11 8.0 6.0 0.0)))"],
             expect_more={"xdata_apps": None}),
    dim_case("dim_arc", "DIMARC (arc length) maps to ARC_DIMENSION",
             '(command "_.DIMARC" "3.5355,3.5355" "6,6")', "33.5355,3.5355\n36,6\n",
             extra_setup=["(entmake '((0 . \"ARC\") (8 . \"ZWT_A\") (10 30.0 0.0 0.0) (40 . 5.0) (50 . 0.0) (51 . 1.5708)))",
                          "(entmake '((0 . \"ARC\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (40 . 5.0) (50 . 0.0) (51 . 1.5708)))"],
             expect_more={"xdata_apps": None}),
    dim_case("dim_jogged", "DIMJOGGED maps to LARGE_RADIAL_DIMENSION",
             '(command "_.DIMJOGGED" "5,0" "0,10" "8,3" "7,2")', "35,0\n30,10\n38,3\n37,2\n",
             extra_setup=["(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 30.0 0.0 0.0) (40 . 5.0)))",
                          "(entmake '((0 . \"CIRCLE\") (8 . \"ZWT_A\") (10 0.0 0.0 0.0) (40 . 5.0)))"],
             expect_more={"xdata_apps": None}),
    {
        "id": "pline2d_xdata",
        "doc": "Old-style 2D POLYLINE -> LWPOLYLINE keeps elevation, plinegen and XDATA (mode All)",
        "setup": ['(regapp "ZWT_OTHER")',
                  "(entmake '((0 . \"POLYLINE\") (8 . \"ZWT_A\") (62 . 4) (66 . 1) (10 0.0 0.0 5.0) "
                  "(70 . 128) (-3 (\"ZWT_OTHER\" (1000 . \"x\")))))",
                  "(entmake '((0 . \"VERTEX\") (8 . \"ZWT_A\") (10 0.0 0.0 5.0)))",
                  "(entmake '((0 . \"VERTEX\") (8 . \"ZWT_A\") (10 10.0 0.0 5.0)))",
                  "(entmake '((0 . \"SEQEND\")))",
                  '(setenv "CS_XDATA_MODE" "All")'],
        "input": "CS\n5,0\n0,20\n10,20\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "LWPOLYLINE",
                   "result_types": ["LWPOLYLINE", "POLYLINE"],
                   "same_as_source": ["8", "62"], "xdata_apps": ["ZWT_OTHER"],
                   "new_groups": {"38": "5", "70": "128"}},
    },
    # ---------------- phase 4: HATCH, TABLE, WIPEOUT ----------------
    {
        "id": "hatch_pattern",
        "doc": "ANSI31 hatch, scale 2, angle 0.5 rad: HP* presets, user picks an internal point",
        # source via VLA in the (0,0) rectangle (RECTS reversed: it is made last);
        # the setup -HATCH with ANSI31 made no hatch in ZWCAD 2024 (run 2026-12-01)
        "setup": RECTS[::-1] + ['(zwt-hatch "ANSI31" 2.0 0.5)',
                                '(setvar "HPNAME" "ANSI37")', '(setvar "HPSCALE" 1.0)',
                                '(setvar "HPANG" 0.0)'],
        "input": PRE + "CS\n25,5\n\n" + ESC,
        "expect": {"source_type": "HATCH", "new_count": 1, "new_type": "HATCH",
                   "same_as_source": ["2", "8", "41", "52", "76", "vla_PatternScale",
                                      "vla_PatternAngle"]},
        "timeout": 20,
    },
    {
        "id": "hatch_solid",
        "doc": "SOLID hatch with color 3",
        "setup": RECTS + ['(setvar "HPNAME" "SOLID")', '(command "_.-HATCH" "5,5" "")',
                          "(zwt-set 62 3)", '(setvar "HPNAME" "ANSI37")'],
        "input": PRE + "CS\n25,5\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "HATCH", "same_as_source": ["2", "8", "62"]},
        "timeout": 20,
    },
    {
        "id": "hatch_gradient_skip",
        "doc": "Gradient hatch: CS creates nothing (no COPY) and logs CS_SKIPPED",
        "setup": ["(zwt-gradient)"],
        "input": PRE + "CS\n" + ESC,
        "expect": {"new_count": 0, "new_groups": {}},
        "log": {"outcome": "skipped"},
    },
    {
        "id": "table",
        "doc": "TABLE: style, rows/columns, column widths, row heights, merged cells; empty contents",
        "setup": ["(zwt-table)"],
        "input": PRE + "CS\n40,0\n" + ESC,
        "expect": {"new_count": 1, "new_type": "ACAD_TABLE",
                   "same_as_source": ["8", "vla_StyleName", "vla_Rows", "vla_Columns",
                                      "tbl_widths", "tbl_heights", "tbl_merged"],
                   "new_groups": {"tbl_has_text": "no"}},
    },
    {
        "id": "table_unmerged_title",
        "doc": "Source table whose title row was unmerged: new table must not keep the style's title merge",
        "setup": ["(zwt-table)", "(zwt-table-unmerge-title)"],
        "input": PRE + "CS\n40,0\n" + ESC,
        "expect": {"source_type": "ACAD_TABLE", "new_count": 1, "new_type": "ACAD_TABLE",
                   "same_as_source": ["vla_Rows", "vla_Columns", "tbl_widths", "tbl_heights",
                                      "tbl_merged"]},
    },
    {
        "id": "hatch_user",
        "doc": "User-defined hatch: spacing 2, double, angle 0.3 (HPNAME _USER / SetPattern)",
        "setup": RECTS[::-1] + ["(zwt-hatch-user)", '(setvar "HPNAME" "ANSI37")'],
        "input": PRE + "CS\n25,5\n\n" + ESC,
        "expect": {"source_type": "HATCH", "new_count": 1, "new_type": "HATCH",
                   "same_as_source": ["2", "8", "41", "52", "76", "77"]},
        "timeout": 20,
    },
    {
        "id": "wipeout",
        "doc": "WIPEOUT on layer ZWT_A: user picks the frame points",
        "setup": ['(setvar "CLAYER" "ZWT_A")', '(command "_.WIPEOUT" "0,0" "10,0" "10,10" "")',
                  '(setvar "CLAYER" "0")'],
        "input": PRE + "CS\n20,0\n30,0\n30,10\n\n" + ESC,
        "expect": {"new_count": 1, "new_type": "WIPEOUT", "same_as_source": ["8"]},
        "timeout": 20,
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
        allowed = case.get("log", {}).get("allowed_failed", [])
        bad = [f for f in (a.get("failed") or []) if f not in allowed] if a else []
        if bad:
            fails.append("pass %s: CS_APPLY failed %s" % (c.get("pass"), bad))
    want_outcome = case.get("log", {}).get("outcome")
    if want_outcome and end_d.get("outcome") != want_outcome:
        fails.append("outcome %r != %r" % (end_d.get("outcome"), want_outcome))
    want = case.get("log", {}).get("fallback_reason")
    fb = [e["data"] for e in ev if e.get("event") == "CS_FALLBACK_COPY"]
    if want and (not fb or fb[0].get("reason") != want):
        fails.append("CS_FALLBACK_COPY reason %r != %r" % (fb[0].get("reason") if fb else None, want))
    if not want and fb:
        fails.append("unexpected COPY fallback (%s)" % fb[0].get("reason"))
    return fails
