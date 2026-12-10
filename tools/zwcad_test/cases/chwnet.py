"""ChwNet test cases for tools/zwcad_test/zwtest.py.

CHWNET opens a DCL dialog, which SendCommand can't drive. Each case therefore:
  1. builds a small single-line network on layer ZWT_S (mm units) and, where
     needed, Rooms rooms (a boundary with ROOM_DATA plus an HVAC view MTEXT,
     built with the common/ct_room.lsp format) or an old HvacRoom tag
     (ROOMTAG_DATA, which ChwNet no longer reads);
  2. stores terminals and settings the way the dialog would (cn-set-terminals,
     *cn-* globals);
  3. runs the same core as CHWNET's "Size + Tag" (cn-size-network) inside a
     normal CHWNET log run (cn-log-begin / cn-log-end).

Checks: the new MTEXT size tags (check_dump: size and gpm per tag) and the
JSONL log (check_log: NET_READ / NET_TREE counters, RUN_SIZED sizes against
the EDRC table, and the NET_TREE invariants from the chwnet skill).

Root is always (0,0), the left end of the header.
"""
import os
import re

TOOL_DIR = "ChwNet"
ENTRY = "ChwNet.lsp"
ROOT_VAR = "*cn-root-dir*"
LOG_STEM = "chwnet"
ENV_KEYS = []

# EDRC-STD-H-PD-001 (common/ct_pipe.lsp): (maxGpm, mm)
EDRC = [(2.0, 15), (4.0, 20), (7.0, 25), (15.0, 32), (23.0, 40), (45.0, 50), (73.0, 65),
        (130.0, 80), (268.0, 100), (499.0, 125), (721.0, 150), (1248.0, 200), (1967.0, 250),
        (2818.0, 300), (3436.0, 350), (4552.0, 400), (5824.0, 450), (7253.0, 500),
        (10593.0, 600), (14533.0, 700), (16745.0, 750)]


def edrc_mm(gpm):
    for mx, mm in EDRC:
        if gpm <= mx:
            return "%dmm" % mm
    return ">750mm"


COMMON_SETUP = [
    '(zwt-layer "ZWT_S" 4 nil)',
    '(zwt-layer "ZWT_TAG" 2 nil)',
    '(foreach a (quote ("ROOM_DATA" "ROOMVIEW_DATA" "TAGBNDRY_DATA" "BNDRYTAGS_DATA" "ROOMTAG_DATA")) (regapp a))',
    "(setq *cn-gap-tol* 100.0 *cn-match-rad* 1000.0 *cn-height* 100.0 *cn-prec* 1"
    ' *cn-pipe-unit* "mm" *cn-pipe-min-idx* 0 *cn-tag-layer* "ZWT_TAG" *cn-tag-tiein* "1"'
    ' *cn-mark-on* "0" *cn-mark-layer* "ZWT_MARK")',
    "(cn-set-terminals nil)",
    # Twostep is sticky for the session: every case starts with it off
    "(setq *cn-twostep* nil)",
    "(defun zwt-idx (n / i out) (setq i n) (while (> i 0) (setq i (1- i) out (cons i out))) out)",
]


def line(x1, y1, x2, y2):
    return ("(entmake '((0 . \"LINE\") (8 . \"ZWT_S\") (10 %s %s 0.0) (11 %s %s 0.0)))"
            % (float(x1), float(y1), float(x2), float(y2)))


def pline(*pts):
    verts = " ".join("(10 %s %s)" % (float(x), float(y)) for x, y in pts)
    return ("(entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"ZWT_S\") "
            "(100 . \"AcDbPolyline\") (90 . %d) (70 . 0) %s))" % (len(pts), verts))


def terminals(*terms):
    """terms: (x, y, gpm) typed flows."""
    body = " ".join("(%s %s \"\" %s)" % (float(x), float(y), float(g)) for x, y, g in terms)
    return "(cn-set-terminals '(%s))" % body


def room(var, x, y, gpm):
    """Rooms room Room#1: a 2000 x 2000 boundary centred on (x, y) with ROOM_DATA
    (HVAC section, CHW on, gpm marked manual so no calculation is needed) and an
    HVAC view MTEXT at (x, y) linked to it. The view's handle goes into var, the
    boundary's into var + "b"."""
    return ("(progn (entmake (list '(0 . \"LWPOLYLINE\") '(100 . \"AcDbEntity\") '(8 . \"0\") "
            "'(100 . \"AcDbPolyline\") '(90 . 4) '(70 . 1) "
            "'(10 %(x0)s %(y0)s) '(10 %(x1)s %(y0)s) '(10 %(x1)s %(y1)s) '(10 %(x0)s %(y1)s))) "
            "(setq zwt-rb (entlast)) "
            "(ct-room-write zwt-rb (list (cons \"name\" \"Room#1\") (cons \"type\" \"Room\") "
            "(cons \"raw_area\" 4e6) (cons \"area\" 4.0) "
            "(cons \"hvac\" (list (cons \"chw_en\" T) (cons \"ton_factor\" 15.0) (cons \"gpm\" %(g)s) "
            "(cons \"gpm_manual\" T) (cons \"pipe_en\" nil) (cons \"pipe_unit\" \"mm\") "
            "(cons \"pipe_min_idx\" 0) (cons \"pipe_size\" \"\") (cons \"walls\" nil))) "
            "(cons \"ff\" nil))) "
            "(entmake (list '(0 . \"MTEXT\") '(100 . \"AcDbEntity\") '(8 . \"0\") '(100 . \"AcDbMText\") "
            "'(10 %(x)s %(y)s 0.0) '(40 . 100.0) '(1 . \"Room#1\") "
            "(list -3 (ct-view-xdata \"HVAC\" nil \"\" T nil)))) "
            "(ct-bndry-link (entlast) zwt-rb) "
            "(setq %(v)s (cdr (assoc 5 (entget (entlast)))) %(v)sb (cdr (assoc 5 (entget zwt-rb)))))"
            % {"x0": float(x - 1000), "y0": float(y - 1000), "x1": float(x + 1000), "y1": float(y + 1000),
               "x": float(x), "y": float(y), "g": float(gpm), "v": var})


def oldtag(var, x, y, gpm):
    """Old HvacRoom tag (ROOMTAG_DATA v2: chwEn 1, gpm), which ChwNet no longer
    reads; its handle goes into var."""
    return ("(progn (entmake '((0 . \"MTEXT\") (100 . \"AcDbEntity\") (8 . \"0\") "
            "(100 . \"AcDbMText\") (10 %s %s 0.0) (40 . 100.0) (1 . \"ROOM\") "
            "(-3 (\"ROOMTAG_DATA\" (1000 . \"Old#1\") (1000 . \"Room\") (1040 . 20.0) "
            "(1070 . 1) (1040 . %s) (1040 . 15.0) (1070 . 1) (1000 . \"\"))))) "
            "(setq %s (cdr (assoc 5 (entget (entlast))))))"
            % (float(x), float(y), float(gpm), var))


RUN = ('(progn (cn-log-begin "CHWNET" nil) '
       '(cn-size-network "S" "ZWT_S" (list 0.0 0.0) '
       '(car (cn-terminal-flows (cn-get-terminals))) T) '
       '(cn-log-end "done" nil) (princ))\n')

# Header (0,0)-(7000,0); branch tee at x=3000 (10 gpm), branch at the header end (20 gpm).
#   root..3000: 30 gpm -> 50mm; 3000..7000 + end branch: 20 -> 40mm; tee branch: 10 -> 32mm
BASIC_TERMS = terminals((3000, 2100, 10), (7000, 2100, 20))
BASIC_TAGS = [("50mm", 30.0), ("40mm", 20.0), ("32mm", 10.0)]
BASIC_TREE = {"root_gpm": 30.0, "runs": 3, "loop_edges": 0, "terminals_unmatched": 0,
              "leaves_loaded": 2}

CASES = [
    {
        "id": "erase_other_tags",
        "doc": "cn-erase-tags: CHWNET erases the untagged service's old size tags",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(0, 0, 7000, 0)],
        "input": RUN + '(progn (setq zwt-er (cn-erase-tags "S")) (princ))\n',
        "expect": {"new_count": 0},
        "log": {"tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "markers",
        "doc": "persistent markers (LINE X + TEXT label) on the no-plot marker layer, replaced on re-run",
        # terminals 10 + 20 gpm on branches, a stray 5 gpm terminal (unconnected), and an
        # unloaded branch at 5000 (open end): 3 T marks (X + label), 1 U X, 1 O X
        "setup": [terminals((3000, 2100, 10), (7000, 2100, 20), (20000, 20000, 5)),
                  line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000), line(5000, 0, 5000, 1500),
                  line(0, 0, 7000, 0), '(setq *cn-mark-on* "1")'],
        "input": (RUN + "(cn-mark-terminals (cn-get-terminals))\n") * 2,
        "expect": {"new_types": {"MTEXT": 4, "LINE": 10, "TEXT": 3}},
        "tags": [("50mm", 30.0), ("40mm", 20.0), ("40mm", 20.0), ("32mm", 10.0)],
        "marks": {"layer": "ZWT_MARK", "typed": [5.0, 10.0, 20.0]},
        "log": {"runs": 2,
                "tree": {"root_gpm": 30.0, "runs": 5, "unloaded_runs": 1, "terminals": 3,
                         "terminals_unmatched": 1, "leaves_loaded": 2, "tags_updated": 4}},
    },
    {
        "id": "tree_basic",
        "doc": "tee mid-header + branch at header end: flows summed, EDRC sizes, 3 tags",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"tees": 1, "bridged_pairs": 0, "bridged_tees": 0, "duplicates": 0},
                "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "polyline_header",
        "doc": "header as one LWPOLYLINE with a vertex at the tee",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  pline((0, 0), (3000, 0), (7000, 0))],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"tees": 0}, "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "gap_pair",
        "doc": "header broken by a 72 mm symbol gap is bridged (facing ends)",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(2072, 0, 7000, 0), line(0, 0, 2000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"bridged_pairs": 1, "bridged_tees": 0},
                "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "gap_tee",
        "doc": "branch stopping 72 mm short of the header is tied in",
        "setup": [BASIC_TERMS, line(3000, 72, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"bridged_tees": 1, "tees": 0},
                "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "cross_tee",
        "doc": "two branches meeting the header from both sides at one point",
        "setup": [terminals((3000, 2100, 10), (3000, -2100, 5), (7000, 2100, 20)),
                  line(3000, 0, 3000, 2000), line(3000, 0, 3000, -2000),
                  line(7000, 0, 7000, 2000), line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 4, "new_type": "MTEXT"},
        "tags": [("50mm", 35.0), ("40mm", 20.0), ("32mm", 10.0), ("25mm", 5.0)],
        "log": {"read": {"tees": 1},
                "tree": {"root_gpm": 35.0, "runs": 4, "loop_edges": 0, "leaves_loaded": 3,
                         "terminals_unmatched": 0, "tags_placed": 4}},
    },
    {
        "id": "end_stub",
        "doc": "60 mm end stub (shorter than the gap tolerance) stays a loaded leaf",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 1940),
                  line(7000, 1940, 7060, 1940), line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"bridged_pairs": 0, "bridged_tees": 0},
                "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "duplicate_pipe",
        "doc": "a branch drawn twice counts once (no fake loop)",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(3000, 0, 3000, 2000),
                  line(7000, 0, 7000, 2000), line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"read": {"duplicates": 1}, "tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "room_shared",
        "doc": "two terminals of one 30 gpm room share it (15 + 15), one picked on its HVAC tag, "
               "the other on its boundary",
        "setup": [room("zwt-h1", 5000, 3000, 30),
                  '(cn-set-terminals (list (list 3000.0 2100.0 zwt-h1 -1.0) '
                  '(list 7000.0 2100.0 zwt-h1b -1.0)))',
                  line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000), line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": [("50mm", 30.0), ("32mm", 15.0), ("32mm", 15.0)],
        "log": {"tree": dict(BASIC_TREE, tags_placed=3)},
    },
    {
        "id": "room_stale",
        "doc": "a room's 2nd terminal reaches no pipe (erased branch): the connected one takes all 30 gpm",
        "setup": [room("zwt-h1", 5000, 3000, 30),
                  '(cn-set-terminals (list (list 3000.0 2100.0 zwt-h1 -1.0) '
                  '(list 20000.0 20000.0 zwt-h1 -1.0)))',
                  line(3000, 0, 3000, 2000), line(0, 0, 3000, 0)],
        "input": RUN,
        "expect": {"new_count": 1, "new_type": "MTEXT"},
        "tags": [("50mm", 30.0)],
        "log": {"tree": {"root_gpm": 30.0, "runs": 1, "terminals": 2,
                         "terminals_unmatched": 1, "leaves_loaded": 1, "tags_placed": 1}},
    },
    {
        "id": "old_tag_missing",
        "doc": "a terminal on an old HvacRoom tag (ROOMTAG_DATA) is not read: missing, 0 gpm; the room "
               "terminal's 30 gpm sizes the header",
        "setup": [room("zwt-h1", 5000, 3000, 30), oldtag("zwt-o1", 9000, 9000, 40),
                  '(cn-set-terminals (list (list 3000.0 2100.0 zwt-h1 -1.0) '
                  '(list 20000.0 20000.0 zwt-o1 -1.0)))',
                  line(3000, 0, 3000, 2000), line(0, 0, 3000, 0)],
        "input": (RUN + '(progn (setq zwt-tf (cn-terminal-flows (cn-get-terminals))) '
                  '(if (not (and (= (cadr zwt-tf) 1) (equal (cadr (cadr (car zwt-tf))) 0.0 1e-9))) '
                  '(zwt-fail "old tag terminal not counted as missing with 0 gpm")) (princ))\n'),
        "expect": {"new_count": 1, "new_type": "MTEXT"},
        "tags": [("50mm", 30.0)],
        "log": {"tree": {"root_gpm": 30.0, "runs": 1, "terminals": 2,
                         "terminals_unmatched": 1, "leaves_loaded": 1, "tags_placed": 1}},
    },
    {
        "id": "tiein_untagged",
        "doc": "Tag tie-ins off: runs from a unit back to the first tee are sized but not tagged",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(0, 0, 7000, 0), '(setq *cn-tag-tiein* "0")'],
        "input": RUN,
        "expect": {"new_count": 1, "new_type": "MTEXT"},
        "tags": [("50mm", 30.0)],
        "log": {"tree": dict(BASIC_TREE, tags_placed=1, tiein_runs=2)},
    },
    {
        "id": "loop_warn",
        "doc": "looped branches: loop edge reported, unloaded runs not tagged",
        "setup": [line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(3000, 2000, 7000, 2000), line(0, 0, 7000, 0)],
        "input": RUN,
        "expect": {"new_count": 0},
        "tags": [],
        "log": {"tree": {"loop_edges": 1, "root_gpm": 0.0, "tags_placed": 0},
                "tree_level": "WARN"},
    },
    {
        "id": "rerun_update",
        "doc": "second run updates the 3 tags in place (none placed, none erased)",
        "setup": [BASIC_TERMS, line(3000, 0, 3000, 2000), line(7000, 0, 7000, 2000),
                  line(0, 0, 7000, 0)],
        "input": RUN + RUN,
        "expect": {"new_count": 3, "new_type": "MTEXT"},
        "tags": BASIC_TAGS,
        "log": {"runs": 2,
                "tree": dict(BASIC_TREE, tags_placed=0, tags_updated=3, tags_erased=0)},
    },
]

# --------------------------------------------------------------------------
# Branches... (CHWNET dialog button): the dialog can't be driven, so the
# branch loop (cn-branch-loop) runs inside a CHWNET log run, started by the
# test command ZWTCNBR.
# Headers: supply (0,0)-(10000,0) on ZWT_S, return (0,-480)-(10000,-480) on ZWT_R.
# Box size 600x400 (blocks/box_sizes.csv): pipe spacing (return offset) 200.
# Flow arrows (blocks.csv): CHW-FLOW-ARROW x [-189.5, 189.6], length_mm 200 ->
#   scale 200 / 379.1; supply x-end-rev (base 189.5*s back from the unit end,
#   rot angEnd + pi), return x-end (base 189.6*s back, rot angEnd).
# BTU meter box (cn-box-plan), unit at (x, 2000) above both headers:
#   no guide: centre between the pipes, near edge 300 from the nearer header
#     (supply, y 0) -> centre (x + 100, 600), X along +Y (pi/2), variant A
#     (supply on the block's +Y = world -X side); Flip -> (x - 100, 600), B.
#   guide y 1000 (between the supply header and the unit): straight, centre
#     (x + 100, 1000), A.
#   guide y -1500 (behind both headers): nested U's, U width 600: return box
#     leg at x + 800, supply box leg at x + 1000, U turns at y -2100 (return)
#     and -2400 (supply); centre (x + 900, -1500), X along -Y (3pi/2), A.
# --------------------------------------------------------------------------
HEADERS = [line(0, 0, 10000, 0), line(0, -480, 10000, -480).replace('"ZWT_S"', '"ZWT_R"')]
# each header: one pick, then Enter ends "Select more ... header pieces"
# ZWTCNBR: test-only command (defined in COMMON_SETUP) so prompts read the
# queued input the same way a real command does
BRANCHES = "ZWTCNBR\n"
PICK_HEADERS = BRANCHES + "5000,0\n\n5000,-480\n\n"
RUN_R = RUN.replace('"S" "ZWT_S" (list 0.0 0.0)', '"R" "ZWT_R" (list 0.0 -480.0)')
R_LONG = line(0, -480, 15000, -480).replace('"ZWT_S"', '"ZWT_R"')
HALF_PI = 1.5707963268
PI = 3.1415926536
THREE_HALF_PI = 4.7123889804
SA = 200.0 / 379.1
ARROW_S, ARROW_R = 189.5 * SA, 189.6 * SA   # base back from the unit end
SP = 200.0                                  # 600x400 pipe spacing


def guide(y):
    """A guide LINE on layer 0 at height y, and its pick point."""
    return (line(0, y, 10000, y).replace('"ZWT_S"', '"0"'), "Guide\n5000,%d\n" % y)


def branch(x, y, gpm, flip=False):
    """Terminal point, preview (Flip?) then Accept, Value, gpm."""
    return "%d,%d\n%s\n\n%s\n" % (x, y, "Flip\n" if flip else "", gpm)


def arrows(xs, xr, s_arrow=None, y=2000):
    """Expected flow arrows: supply drop at xs, return drop at xr, units at height y.
    s_arrow overrides the supply arrow (x, y, rot) for L-bend paths."""
    return [("CHW-FLOW-ARROW", "ZWT_S") + (s_arrow or (xs, y - ARROW_S, THREE_HALF_PI)),
            ("CHW-FLOW-ARROW", "ZWT_R", xr, y - ARROW_R, HALF_PI)]


def box(x, y, rot, variant="A"):
    """Expected BTU meter box insert (600x400) on the box layer."""
    return ("BTU-BOX-600x400-" + variant, "ZWT_VTAG", x, y, rot)


ONE_BRANCH = {"LWPOLYLINE": 2, "INSERT": 3}

CASES += [
    {
        "id": "branch_basic",
        "doc": "Branches, no guide: perpendicular S/R branches 200 apart, flow arrows, BTU box 600x400 "
               "300 from the nearer header, centred between the pipes",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3200, 2000)],
        "inserts": arrows(3000, 3200) + [box(3100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "s_fittings": 1, "r_fittings": 1, "s_vertices": 2,
                           "route": "no_guide", "box_size": "600x400", "box_variant": "A"}},
    },
    {
        "id": "branch_flip",
        "doc": "Flip: return on the other side, box variant B (labels not mirrored)",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10, flip=True) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 2800, 2000)],
        "inserts": arrows(3000, 2800) + [box(2900, 600, HALF_PI, "B")],
        "log": {"branch": {"added": 1, "side": -1, "box_variant": "B"}},
    },
    {
        "id": "branch_guide_straight",
        "doc": "guide at y 1000, between the supply header and the unit: straight branches, box centred on the guide",
        "setup": HEADERS + [guide(1000)[0]],
        "input": PICK_HEADERS + guide(1000)[1] + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3200, 2000)],
        "inserts": arrows(3000, 3200) + [box(3100, 1000, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "straight", "box_variant": "A"}},
    },
    {
        "id": "branch_guide_u",
        "doc": "guide at y -1500, behind both headers: nested U's (U width 600), box on the guide between "
               "the box legs, 4-vertex polylines that never cross",
        "setup": HEADERS + [guide(-1500)[0]],
        "input": (PICK_HEADERS + guide(-1500)[1] + branch(3000, 2000, 10) + "\n"
                  # vertices of both polylines: supply P, (3000,-2400), (4000,-2400), (4000,0);
                  # return (3200,2000), (3200,-2100), (3800,-2100), (3800,-480)
                  + '(progn (foreach zwt-c (list (list "ZWT_S" (list (list 3000.0 2000.0) (list 3000.0 -2400.0) '
                    '(list 4000.0 -2400.0) (list 4000.0 0.0))) (list "ZWT_R" (list (list 3200.0 2000.0) '
                    '(list 3200.0 -2100.0) (list 3800.0 -2100.0) (list 3800.0 -480.0)))) '
                    '(setq zwt-ss (ssget "_X" (list (quote (0 . "LWPOLYLINE")) (cons 8 (car zwt-c))))) '
                    '(if (not (and zwt-ss (= (sslength zwt-ss) 1) (equal (mapcar (quote cdr) '
                    '(vl-remove-if-not (quote (lambda (g) (= (car g) 10))) (entget (ssname zwt-ss 0)))) '
                    '(cadr zwt-c) 0.5))) (zwt-fail (strcat (car zwt-c) " U polyline vertices are off")))) (princ))\n'),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 4, 3000, 2000), ("ZWT_R", 4, 3200, 2000)],
        "inserts": arrows(3000, 3200) + [box(3900, -1500, THREE_HALF_PI)],
        "log": {"branch": {"added": 1, "route": "u", "s_vertices": 4, "r_vertices": 4, "box_variant": "A"}},
    },
    {
        "id": "branch_guide_fallback",
        "doc": "guide at y -200, between the headers: no room for the box there, so the no-guide position and a note",
        "setup": HEADERS + [guide(-200)[0]],
        "input": PICK_HEADERS + guide(-200)[1] + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "inserts": arrows(3000, 3200) + [box(3100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "no_guide", "note": "too close"}},
    },
    # Unit past the header ends (cn-end-plan, Andrew 2026-12-09): both pipes run
    # straight out of their header ends and turn up into the unit; the return
    # (header farther from the unit) is on the +X side whatever Flip says.
    {
        "id": "branch_end_ext",
        "doc": "past the ends, headers 200 apart: both pipes extend out of their ends and turn up; "
               "box on the extensions, near edge 300 past the ends, X along +X",
        "setup": [HEADERS[0], line(0, -200, 10000, -200).replace('"ZWT_S"', '"ZWT_R"')],
        "input": PICK_HEADERS.replace("5000,-480", "5000,-200") + branch(14000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        # supply (14000,2000) (14000,0) (10000,0); return (14200,2000) (14200,-200) (10000,-200)
        "plines": [("ZWT_S", 3, 14000, 2000), ("ZWT_R", 3, 14200, 2000)],
        "inserts": arrows(14000, 14200) + [box(10600, -100, 0.0)],
        "log": {"branch": {"added": 1, "route": "ext", "s_vertices": 3, "r_vertices": 3, "box_variant": "A"}},
    },
    {
        "id": "branch_end_legs",
        "doc": "past the ends, headers 480 apart (not one spacing): box on the legs into the unit, "
               "300 from the supply header line",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(12000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 3, 12200, 2000)],
        "inserts": arrows(12000, 12200) + [box(12100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "ext_legs", "note": "one return offset", "box_variant": "A"}},
    },
    {
        "id": "branch_end_flip_ignored",
        "doc": "past the ends + Flip: the tool keeps the non-crossing side, same branch as branch_end_legs",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(12000, 2000, 10, flip=True) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 3, 12200, 2000)],
        "inserts": arrows(12000, 12200) + [box(12100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "ext_legs", "note": "Flip has no effect"}},
    },
    {
        "id": "branch_end_guide",
        "doc": "past the ends, guide at y 1000 reaching past the unit: box where the legs into the unit cross it",
        "setup": HEADERS + [line(0, 1000, 15000, 1000).replace('"ZWT_S"', '"0"')],
        "input": PICK_HEADERS + "Guide\n5000,1000\n" + branch(12000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 3, 12200, 2000)],
        "inserts": arrows(12000, 12200) + [box(12100, 1000, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "ext_guide", "box_variant": "A"}},
    },
    {
        "id": "branch_end_ll_guide",
        "doc": "past the ends, guide at y 1000 ending at x 11000 (before the unit): '90 into 90', drops at "
               "the supply end and 200 past it, box on the guide, runs over to the unit",
        "setup": HEADERS + [line(0, 1000, 11000, 1000).replace('"ZWT_S"', '"0"')],
        "input": PICK_HEADERS + "Guide\n5000,1000\n" + branch(12000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        # supply (12000,2000) (10000,2000) (10000,0); return (12200,2000) (12200,1800) (10200,1800)
        # (10200,-480) (10000,-480)
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 5, 12200, 2000)],
        # supply unit-end leg runs along +X (12000 <- 10000): arrow at 12000 - 189.5*s, rot pi;
        # the return unit-end leg is the 200 mm step down, which the arrow fills
        "inserts": arrows(10000, 12200, s_arrow=(12000 - ARROW_S, 2000.0, PI)) + [box(10100, 1000, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "ll_guide", "s_vertices": 3, "r_vertices": 5,
                           "box_variant": "A"}},
    },
    {
        "id": "branch_end_refused",
        "doc": "past the supply end, but the return header runs on under the unit: refused "
               "(Skip, draw it by hand); Enter on the refused preview does nothing",
        "setup": [HEADERS[0], R_LONG],
        "input": PICK_HEADERS.replace("5000,-480", "12000,-480") + "12000,2000\n\nSkip\n\n",
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 0}},
    },
    {
        "id": "branch_header_pieces",
        "doc": "supply header broken at a valve, both pieces picked: straight drop onto the 2nd piece",
        "setup": [line(4072, 0, 10000, 0), line(0, 0, 4000, 0), HEADERS[1]],
        "input": BRANCHES + "2000,0\n7000,0\n\n5000,-480\n\n" + branch(6000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 6000, 2000), ("ZWT_R", 2, 6200, 2000)],
        "inserts": arrows(6000, 6200) + [box(6100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "s_vertices": 2}},
    },
    {
        "id": "return_sized",
        "doc": "units 500 mm apart: each return end takes its own unit's flow (stored return point)",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(3500, 2000, 20) + "\n" + RUN_R,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 6, "MTEXT": 4}},
        "tags": [("50mm", 30.0), ("40mm", 20.0), ("32mm", 10.0), ("40mm", 20.0)],
        "log": {"runs": 2,
                "tree": {"root_gpm": 30.0, "leaves_loaded": 2, "terminals_unmatched": 0,
                         "runs": 5, "unloaded_runs": 1, "tags_placed": 4, "loop_edges": 0}},
    },
    {
        "id": "branch_undo",
        "doc": "Undo removes the last branch, its arrows, its BTU box and its terminal",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "Undo\n\n",
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 1, "undone": 1, "terminals_left": 0}},
    },
    {
        "id": "branch_then_size",
        "doc": "two branches, then sizing: tees found, flows from the stored terminals (the boxes don't break the pipes)",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(7000, 2000, 20) + "\n" + RUN,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 6, "MTEXT": 4}},
        "tags": [("50mm", 30.0), ("40mm", 20.0), ("32mm", 10.0), ("40mm", 20.0)],
        "log": {"runs": 2,
                "read": {"tees": 2},
                "tree": {"root_gpm": 30.0, "leaves_loaded": 2, "terminals_unmatched": 0,
                         "runs": 5, "unloaded_runs": 1, "tags_placed": 4, "loop_edges": 0}},
    },
    {
        "id": "clear_terminals",
        "doc": "Clear terminals...: No keeps them, Yes deletes all (riser points kept)",
        "setup": [BASIC_TERMS, '(cn-set-root "S" (list 1.0 2.0))', line(0, 0, 7000, 0)],
        "input": "ZWTCNCLR\nNo\nZWTCNCLR\nYes\n"
                 '(progn (setq zwt-left (length (cn-get-terminals)) zwt-root (cn-get-root "S"))'
                 ' (if (or (/= zwt-left 0) (null zwt-root)) (zwt-fail "terminals left or root lost")) (princ))\n',
        "expect": {"new_count": 0},
        "log": {"runs": 2, "cleared": [2]},
    },
]

COMMON_SETUP += [
    # header picks need the pick points on screen: fixed view over every case's geometry
    "(vla-ZoomWindow (vlax-get-acad-object) (vlax-3d-point '(-1000.0 -3000.0 0.0))"
    " (vlax-3d-point '(16000.0 4000.0 0.0)))",
    '(defun c:ZWTCNCLR () (cn-log-begin "CHWNET" nil) (cn-clear-terminals) (cn-log-end "done" nil) (princ))',
    '(defun c:ZWTCNBR () (cn-log-begin "CHWNET" nil) (cn-branch-loop) (cn-log-end "done" nil) (princ))',
    '(zwt-layer "ZWT_R" 1 nil)',
    '(zwt-layer "ZWT_VTAG" 3 nil)',
    '(setq *cn-s-layer* "ZWT_S" *cn-r-layer* "ZWT_R" *cn-box-size* "600x400" *cn-ret-offset* 200.0'
    ' *cn-fit-start* 300.0 *cn-u-width* 600.0 *cn-vtag-layer* "ZWT_VTAG" *cn-guide-layer* "<Current>")',
    '(defun c:ZWTCNTERM () (cn-log-begin "CHWNET" nil) (cn-pick-terminals) (cn-log-end "done" nil) (princ))',
]

# --------------------------------------------------------------------------
# Cmd (common ct-run-nested): ZWCAD commands run inside the Branches /
# Terminals... loops, which then carry on at the same prompt. Guide > Draw
# (cn-draw-guide): a PLINE on *cn-guide-layer*, used as the guide at once.
# Inside Cmd, "Command to run <back>:" takes command names; Enter goes back.
# --------------------------------------------------------------------------
DRAW_LINE = "_.LINE\n0,1000\n10000,1000\n\n"   # a guide-like LINE at y 1000, on CLAYER
CASES += [
    {
        "id": "branch_cmd_line",
        "doc": "Cmd at the Branches prompt: draw a LINE, back (headers kept), pick it as the guide, "
               "branch straight with the box on it",
        "setup": HEADERS,
        "input": PICK_HEADERS + "Cmd\n" + DRAW_LINE + "\n" + "Guide\n5000,1000\n" + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": {"LINE": 1, "LWPOLYLINE": 2, "INSERT": 3}},
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3200, 2000)],
        "inserts": arrows(3000, 3200) + [box(3100, 1000, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "straight"},
                "nested": [("_.LINE", "done")]},
    },
    {
        "id": "branch_cmd_esc",
        "doc": "Esc inside a Cmd command ends only that command: the loop carries on and the branch is drawn",
        "setup": HEADERS,
        "input": PICK_HEADERS + "Cmd\n_.LINE\n0,1000\n\x1b\n" + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "inserts": arrows(3000, 3200) + [box(3100, 600, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "no_guide"},
                "nested": [("_.LINE", "cancelled")]},
    },
    {
        "id": "branch_cmd_refused",
        "doc": "Cmd refuses LISP commands (also with a _ prefix) and U; nothing runs, the loop ends normally",
        "setup": HEADERS,
        "input": PICK_HEADERS + "Cmd\nZWTCNBR\n_ZWTCNCLR\nU\n\n\n",
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 0},
                "nested": [("ZWTCNBR", "refused_lisp"), ("_ZWTCNCLR", "refused_lisp"), ("U", "refused")]},
    },
    {
        "id": "branch_guide_draw",
        "doc": "Guide > Draw: PLINE on the Guides layer (created, plottable), CLAYER put back, "
               "used as the guide at once",
        "setup": ['(setq *cn-guide-layer* "ZWT_GUIDE")'] + HEADERS,
        "input": PICK_HEADERS + "Guide\nDraw\n0,1000\n10000,1000\n\n" + branch(3000, 2000, 10) + "\n"
                 '(progn (setq zwt-lo (vl-catch-all-apply (quote vla-Item) '
                 '(list (vla-get-Layers (zwt-doc)) "ZWT_GUIDE"))) '
                 '(if (or (vl-catch-all-error-p zwt-lo) (= (vla-get-Plottable zwt-lo) :vlax-false)) '
                 '(zwt-fail "guide layer ZWT_GUIDE missing or no-plot")) (princ))\n',
        "expect": {"new_types": {"LWPOLYLINE": 3, "INSERT": 3}},
        "plines": [("ZWT_GUIDE", 2, 0, 1000), ("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3200, 2000)],
        "inserts": arrows(3000, 3200) + [box(3100, 1000, HALF_PI)],
        "log": {"branch": {"added": 1, "route": "straight"},
                "guide": {"guide": True, "drawn": True, "layer": "ZWT_GUIDE", "segments": 1}},
    },
    {
        "id": "branch_guide_draw_pipe_layer",
        "doc": "Guide > Draw with the Guides layer on the supply pipe layer: drawn anyway, with a warning",
        "setup": ['(setq *cn-guide-layer* "ZWT_S")'] + HEADERS,
        "input": PICK_HEADERS + "Guide\nDraw\n0,1000\n10000,1000\n\n\n",
        "expect": {"new_types": {"LWPOLYLINE": 1}},
        "plines": [("ZWT_S", 2, 0, 1000)],
        "log": {"branch": {"added": 0},
                "guide": {"guide": True, "drawn": True, "layer": "ZWT_S"},
                "events": ["GUIDE_ON_PIPE_LAYER"]},
    },
    {
        "id": "terminals_cmd",
        "doc": "Cmd at the Terminals... prompt: a LINE is drawn, then Done",
        "setup": [line(0, 0, 7000, 0)],
        "input": "ZWTCNTERM\nCmd\n" + DRAW_LINE + "\n\n",
        "expect": {"new_types": {"LINE": 1}},
        "log": {"nested": [("_.LINE", "done")]},
    },
    {
        "id": "guide_layer_setting",
        "doc": "guide_layer is a per-drawing dialog setting: saved, then loaded back",
        "setup": [line(0, 0, 7000, 0)],
        "input": '(progn (cn-log-begin "CHWNET" nil) (setq *cn-guide-layer* "ZWT_G2") '
                 '(if (not (cn-dlg-settings-save)) (zwt-fail "settings not saved")) '
                 '(setq *cn-guide-layer* "<Current>") (cn-dlg-settings-load) '
                 '(if (/= *cn-guide-layer* "ZWT_G2") (zwt-fail "guide_layer not loaded back")) '
                 '(cn-log-end "done" nil) (princ))\n',
        "expect": {"new_count": 0},
    },
]

# --------------------------------------------------------------------------
# CHWNETEXPORT: the BOQ core (cn-export-boq path rootS rootR) after two branches.
# Supply: header 0..10000 (tees 3000, 7000), branches 2000 long, 10 + 20 gpm:
#   32mm 2.00 (1 run), 40mm 4.00 + 2.00 (2), 50mm 3.00 (1), no flow 7000..10000 3.00 (1)
# Return: branches from y 2000 to -480 (2480 long) at 3200 / 7200 (box 600x400, spacing 200):
#   32mm 2.48 (1), 40mm 4.00 + 2.48 (2), 50mm 3.20 (1), no flow 2.80 (1)
# Fittings: the arrows, plus the valves of the 2 BTU boxes (GV supply, BM + BV
# return) and one "BTU meter box 600x400" row under supply.
# --------------------------------------------------------------------------
BOQ_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "out", "chwnet_boq.csv")
BOQ_LISP = BOQ_PATH.replace("\\", "/")
CASES += [
    {
        "id": "boq_export",
        "doc": "BOQ CSV: drawn length per size and service (+ no flow), arrows, BTU box valves and box rows",
        "setup": ['(setvar "INSUNITS" 4)', '(vl-file-delete "%s")' % BOQ_LISP] + HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(7000, 2000, 20) + "\n"
                 + '(progn (cn-log-begin "CHWNETEXPORT" nil) (setq zwt-boq (cn-export-boq "%s" '
                   "(list 0.0 0.0) (list 0.0 -480.0))) (cn-log-end \"done\" nil) (princ))\n" % BOQ_LISP,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 6}},
        "boq": {
            "pipes": [("Supply", "32mm", 2.00, 1), ("Supply", "40mm", 6.00, 2),
                      ("Supply", "50mm", 3.00, 1), ("Supply", "no flow", 3.00, 1),
                      ("Return", "32mm", 2.48, 1), ("Return", "40mm", 6.48, 2),
                      ("Return", "50mm", 3.20, 1), ("Return", "no flow", 2.80, 1)],
            "totals": {"Supply": "=SUM(C3:C6)", "Return": "=SUM(C8:C11)"},
            "fittings": [("Supply", "CHW-FLOW-ARROW", "", 2), ("Supply", "Gate Valve", "GV", 2),
                         ("Supply", "BTU meter box 600x400", "", 2),
                         ("Return", "CHW-FLOW-ARROW", "", 2), ("Return", "BTU Meter", "BM", 2),
                         ("Return", "Balancing Valve", "BV", 2)],
        },
        "log": {"runs": 2},
    },
]

TAG_RE = re.compile(r"(?<!\d)(\d+)mm - ([0-9.]+) gpm")
PHI_RE = re.compile(r"\\U\+[0-9A-Fa-f]{4}")  # MTEXT \U+03D5 (phi) just before the size digits


def xy(v):
    parts = (v or "").split()
    return (float(parts[0]), float(parts[1])) if len(parts) >= 2 else (None, None)


def check_boq(exp):
    if not os.path.exists(BOQ_PATH):
        return ["BOQ file %s was not written" % BOQ_PATH]
    lines = [l.rstrip("\r\n") for l in open(BOQ_PATH, encoding="utf-8", errors="replace")]
    fails = []
    if not lines or not lines[0].startswith("CHW PIPE BOQ,"):
        fails.append("BOQ title line %r" % (lines[0] if lines else None))
    rows = [l.split(",") for l in lines]
    pipes, totals, fits, section = [], {}, [], "pipes"
    for r in rows[2:]:
        if r == [""]:
            section = "gap"
            continue
        if r[:2] == ["Service", "Block"]:
            section = "fittings"
            continue
        if section == "pipes" and len(r) >= 4:
            if r[1] == "TOTAL":
                totals[r[0]] = r[2]
            else:
                pipes.append((r[0], r[1], float(r[2]), int(r[3])))
                if not re.match(r"^\d+\.\d\d$", r[2]):
                    fails.append("length %r is not written with 2 decimals" % r[2])
        elif section == "fittings" and len(r) >= 4:
            fits.append((r[0], r[1], r[2], int(r[3])))
    want = exp["pipes"]
    if len(pipes) != len(want) or any(a[:2] != b[:2] or abs(a[2] - b[2]) > 0.006 or a[3] != b[3]
                                      for a, b in zip(pipes, want)):
        fails.append("BOQ pipes %s != expected %s" % (pipes, want))
    if totals != exp["totals"]:
        fails.append("BOQ totals %s != expected %s" % (totals, exp["totals"]))
    if sorted(fits) != sorted(exp["fittings"]):
        fails.append("BOQ fittings %s != expected %s" % (fits, exp["fittings"]))
    return fails


def check_dump(case, d):
    fails = []
    new = d.get("new", [])
    if "boq" in case:
        fails += check_boq(case["boq"])
    # size tags: one per expected (size, gpm), any order
    if "tags" in case:
        want = sorted((s, round(g, 3)) for s, g in case["tags"])
        got = []
        for e in new:
            if e.get("type") != "MTEXT" or e.get("8") == "ZWT_VTAG":
                continue
            m = TAG_RE.search(PHI_RE.sub(" ", e.get("1") or ""))
            if not m:
                return ["tag text %r doesn't match '<n>mm - <gpm> gpm'" % e.get("1")]
            got.append(("%smm" % m.group(1), round(float(m.group(2)), 3)))
            if e.get("8") != "ZWT_TAG":
                fails.append("tag on layer %r, expected ZWT_TAG" % e.get("8"))
            if "CHWNET_DATA" not in e.get("xdata_apps", []):
                fails.append("tag %s has no CHWNET_DATA" % e.get("handle"))
        got.sort()
        if got != want:
            fails.append("tags %s != expected %s" % (got, want))
    # persistent markers: all LINE / TEXT on the marker layer, which is no-plot
    if "marks" in case:
        mk = case["marks"]
        for e in new:
            if e.get("type") in ("LINE", "TEXT") and e.get("8") != mk["layer"]:
                fails.append("marker %s %s on layer %r" % (e.get("type"), e.get("handle"), e.get("8")))
            if e.get("type") in ("LINE", "TEXT") and "CHWNET_MARK" not in e.get("xdata_apps", []):
                fails.append("marker %s has no CHWNET_MARK" % e.get("handle"))
        # "<gpm> gpm (typed)"; the number's format follows DIMZIN, so compare values
        got = []
        for e in new:
            if e.get("type") == "TEXT":
                m = re.match(r"^([0-9.]+) gpm \(typed\)$", e.get("1") or "")
                got.append(float(m.group(1)) if m else e.get("1"))
        if sorted(got, key=str) != sorted(mk["typed"], key=str):
            fails.append("marker labels %s != expected typed %s" % (got, mk["typed"]))
    # branch polylines: (layer, vertex count, first vertex x, y)
    if "plines" in case:
        got = sorted((e.get("8"), int(e.get("90") or 0)) + tuple(round(c) for c in xy(e.get("10")))
                     for e in new if e.get("type") == "LWPOLYLINE")
        want = sorted(case["plines"])
        if got != want:
            fails.append("polylines %s != expected %s" % (got, want))
    # fittings: (block, layer, x, y, rotation) within 1 mm / 0.001 rad
    if "inserts" in case:
        ins = [e for e in new if e.get("type") == "INSERT"]
        for name, lay, x, y, rot in case["inserts"]:
            hit = [e for e in ins if e.get("2") == name and e.get("8") == lay
                   and abs(xy(e.get("10"))[0] - x) < 1.0 and abs(xy(e.get("10"))[1] - y) < 1.0
                   and abs(float(e.get("50") or 0) - rot) < 1e-3]
            if not hit:
                fails.append("no %s on %s at (%.1f, %.1f) rot %.3f; inserts: %s" % (
                    name, lay, x, y, rot,
                    [(e.get("2"), e.get("8"), e.get("10"), e.get("50")) for e in ins]))
    return fails


def check_branch_log(exp, events):
    fails = []
    added = [e.get("data", {}) for e in events if e.get("event") == "BRANCH_ADDED"]
    undone = [e for e in events if e.get("event") == "BRANCH_UNDONE"]
    if len(added) != exp.get("added", 0):
        fails.append("BRANCH_ADDED x%d, expected %d" % (len(added), exp.get("added", 0)))
    if len(undone) != exp.get("undone", 0):
        fails.append("BRANCH_UNDONE x%d, expected %d" % (len(undone), exp.get("undone", 0)))
    for a in added:
        want_warn = exp.get("warning", "")
        if want_warn and want_warn not in (a.get("warning") or ""):
            fails.append("BRANCH_ADDED warning %r, expected one with %r" % (a.get("warning"), want_warn))
        elif not want_warn and a.get("warning"):
            fails.append("BRANCH_ADDED warning %r" % a.get("warning"))
        for k in ("route", "box_size", "box_variant", "mode", "elbow"):
            if k in exp and a.get(k) != exp[k]:
                fails.append("BRANCH_ADDED %s = %r, expected %r" % (k, a.get(k), exp[k]))
        if "note" in exp and exp["note"] not in (a.get("note") or ""):
            fails.append("BRANCH_ADDED note %r, expected one with %r" % (a.get("note"), exp["note"]))
        for k in ("s_fittings", "r_fittings", "labels", "s_vertices", "r_vertices", "side"):
            if k in exp and a.get(k) != exp[k]:
                fails.append("BRANCH_ADDED %s = %r, expected %r" % (k, a.get(k), exp[k]))
    ends = [e.get("data", {}) for e in events if e.get("event") == "BRANCHES_DONE"]
    if len(ends) != 1:
        fails.append("BRANCHES_DONE x%d" % len(ends))
    elif ends[0].get("added") != exp.get("added", 0):
        fails.append("BRANCHES_DONE added %r" % ends[0].get("added"))
    if "terminals_left" in exp:
        added_n = sum(1 for e in events if e.get("event") == "TERM_ADDED")
        if added_n - len(undone) != exp["terminals_left"]:
            fails.append("terminals left %d, expected %d" % (added_n - len(undone), exp["terminals_left"]))
    return fails


def check_log(case, events):
    """ChwNet log invariants (see .claude/skills/chwnet/SKILL.md)."""
    if not events:
        return ["no new log lines (logging off, or log fell back to TEMPPREFIX?)"]
    fails = ["%s %s" % (e.get("event"), e.get("data")) for e in events if e.get("level") == "ERROR"]
    exp = case.get("log", {})
    starts = [e for e in events if e.get("event") == "RUN_START"]
    if len(starts) != exp.get("runs", 1):
        return fails + ["expected %d run(s), found %d" % (exp.get("runs", 1), len(starts))]
    for s in starts:
        if len([e for e in events if e.get("run_id") == s["run_id"]
                and e.get("event") == "RUN_END"]) != 1:
            fails.append("run %s has no single RUN_END" % s["run_id"])
    if "branch" in exp:
        fails += check_branch_log(exp["branch"], events)
    # Cmd: (cmd, outcome) per NESTED_CMD, in order (cmd is logged upper case)
    if "nested" in exp:
        got = [(e.get("data", {}).get("cmd"), e.get("data", {}).get("outcome"))
               for e in events if e.get("event") == "NESTED_CMD"]
        want = [(c.upper(), o) for c, o in exp["nested"]]
        if got != want:
            fails.append("NESTED_CMD %s, expected %s" % (got, want))
    if "guide" in exp:
        gs = [e.get("data", {}) for e in events if e.get("event") == "GUIDE_SET"]
        if len(gs) != 1:
            fails.append("GUIDE_SET x%d, expected 1" % len(gs))
        else:
            for k, v in exp["guide"].items():
                if gs[0].get(k) != v:
                    fails.append("GUIDE_SET %s = %r, expected %r" % (k, gs[0].get(k), v))
    for name in exp.get("events", []):
        if not any(e.get("event") == name for e in events):
            fails.append("no %s event" % name)
    if "cleared" in exp:
        got = [e.get("data", {}).get("count") for e in events if e.get("event") == "TERMS_CLEARED"]
        if got != exp["cleared"]:
            fails.append("TERMS_CLEARED counts %s, expected %s" % (got, exp["cleared"]))
    if "tree" not in exp and "read" not in exp:
        return fails
    rid = starts[-1]["run_id"]  # the last run is the sizing run
    ev = [e for e in events if e.get("run_id") == rid]
    reads = [e for e in ev if e.get("event") == "NET_READ"]
    trees = [e for e in ev if e.get("event") == "NET_TREE"]
    if len(reads) != 1 or len(trees) != 1:
        return fails + ["NET_READ x%d / NET_TREE x%d, expected 1 each" % (len(reads), len(trees))]
    rd, tr = reads[0].get("data", {}), trees[0].get("data", {})
    for k, v in exp.get("read", {}).items():
        if rd.get(k) != v:
            fails.append("NET_READ %s = %r, expected %r" % (k, rd.get(k), v))
    for k, v in exp.get("tree", {}).items():
        got = tr.get(k)
        if isinstance(v, float) and isinstance(got, (int, float)):
            if abs(got - v) > 1e-6:
                fails.append("NET_TREE %s = %r, expected %r" % (k, got, v))
        elif got != v:
            fails.append("NET_TREE %s = %r, expected %r" % (k, got, v))
    if exp.get("tree_level") and trees[0].get("level") != exp["tree_level"]:
        fails.append("NET_TREE level %r, expected %r" % (trees[0].get("level"), exp["tree_level"]))
    # invariants
    if abs((tr.get("root_gpm") or 0) - (tr.get("loaded_gpm") or 0)) > 1e-6:
        fails.append("root_gpm %r != loaded_gpm %r" % (tr.get("root_gpm"), tr.get("loaded_gpm")))
    if tr.get("reached_edges") != (tr.get("reached_nodes") or 0) - 1:
        fails.append("reached_edges %r != reached_nodes - 1" % tr.get("reached_edges"))
    if tr.get("leaves_loaded") != (tr.get("terminals") or 0) - (tr.get("terminals_unmatched") or 0):
        fails.append("leaves_loaded != terminals - terminals_unmatched")
    for e in ev:
        if e.get("event") != "RUN_SIZED":
            continue
        r = e.get("data", {})
        if (r.get("gpm") or 0) > 0 and r.get("size") != edrc_mm(r["gpm"]):
            fails.append("RUN_SIZED %r gpm sized %r, EDRC gives %r"
                         % (r.get("gpm"), r.get("size"), edrc_mm(r["gpm"])))
        if r.get("action") in ("placed", "updated") and not r.get("tag_handle"):
            fails.append("RUN_SIZED %s without tag_handle" % r.get("action"))
        if r.get("action") in ("failed", "update_failed"):
            fails.append("RUN_SIZED action %s" % r.get("action"))
    return fails


# --------------------------------------------------------------------------
# Elbows and Twostep (docs/plans/chwnet-twostep-elbow-plan.md, Andrew 2026-12-10)
# L headers: supply (0,10000)-(0,0)-(10000,0); return one spacing (200) outside
# it, (-200,10000)-(-200,-200)-(10000,-200), or inside it, (200,10000)-(200,200)-
# (10000,200). Unit outside the corner at (-2000,-3000).
# --------------------------------------------------------------------------
L_SUPPLY = pline((0, 10000), (0, 0), (10000, 0))
L_RET_OUT = pline((-200, 10000), (-200, -200), (10000, -200)).replace('"ZWT_S"', '"ZWT_R"')
L_RET_IN = pline((200, 10000), (200, 200), (10000, 200)).replace('"ZWT_S"', '"ZWT_R"')


def verts(layer, pts):
    """LISP check: some LWPOLYLINE on layer with len(pts) vertices has exactly these vertices (0.5 mm)."""
    want = " ".join("(list %s %s)" % (float(x), float(y)) for x, y in pts)
    return ('(progn (setq zwt-ss (ssget "_X" (list (quote (0 . "LWPOLYLINE")) (cons 8 "%s") '
            '(cons 90 %d)))) (if (not (and zwt-ss (vl-some (quote (lambda (zwt-i) (equal (mapcar (quote cdr) '
            '(vl-remove-if-not (quote (lambda (g) (= (car g) 10))) (entget (ssname zwt-ss zwt-i)))) '
            '(list %s) 0.5))) (zwt-idx (sslength zwt-ss))))) (zwt-fail "%s polyline vertices are off")) (princ))\n'
            % (layer, len(pts), want, layer))


def twostep(x, y, hx, hy, gpm, flip=False):
    """Twostep branch: terminal point, header-line click, preview (Flip?) Accept, Value, gpm."""
    return "%d,%d\n%d,%d\n%s\n\n%s\n" % (x, y, hx, hy, "Flip\n" if flip else "", gpm)


L_PICK = BRANCHES + "5000,0\n\n5000,-200\n\n"
L_PICK_IN = BRANCHES + "5000,0\n\n5000,200\n\n"

CASES += [
    {
        "id": "branch_elbow_ext",
        "doc": "unit outside the elbow: the vertical leg (shorter drop) is extended through the elbow; the "
               "return comes out of its own elbow side by side; box on the extensions",
        "setup": [L_SUPPLY, L_RET_OUT],
        "input": (L_PICK + branch(-2000, -3000, 10) + "\n"
                  + verts("ZWT_S", [(-2000, -3000), (0, -3000), (0, 0)])
                  + verts("ZWT_R", [(-2000, -2800), (-200, -2800), (-200, -200)])),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, -2000, -3000), ("ZWT_R", 3, -2000, -2800)],
        "log": {"branch": {"added": 1, "route": "ext", "s_vertices": 3, "r_vertices": 3,
                           "elbow": True, "mode": "nearest"}},
    },
    {
        "id": "branch_elbow_flip",
        "doc": "same unit, Flip: the horizontal leg is extended instead; the supply now crosses the return's "
               "vertical leg in plan (allowed, noted)",
        "setup": [L_SUPPLY, L_RET_OUT],
        "input": (L_PICK + branch(-2000, -3000, 10, flip=True) + "\n"
                  + verts("ZWT_S", [(-2000, -3000), (-2000, 0), (0, 0)])
                  + verts("ZWT_R", [(-1800, -3000), (-1800, -200), (-200, -200)])),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, -2000, -3000), ("ZWT_R", 3, -1800, -3000)],
        "log": {"branch": {"added": 1, "elbow": True, "note": "crosses the other header"}},
    },
    {
        "id": "branch_elbow_return_inside",
        "doc": "return L inside the supply L: the return runs out of its own elbow across the supply's "
               "horizontal leg (allowed, noted), on the far side of the supply",
        "setup": [L_SUPPLY, L_RET_IN],
        "input": (L_PICK_IN + branch(-2000, -3000, 10) + "\n"
                  + verts("ZWT_S", [(-2000, -3000), (0, -3000), (0, 0)])
                  + verts("ZWT_R", [(-2000, -3200), (200, -3200), (200, 200)])),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, -2000, -3000), ("ZWT_R", 3, -2000, -3200)],
        "log": {"branch": {"added": 1, "route": "ext", "elbow": True, "note": "crosses the other header"}},
    },
    {
        "id": "branch_twostep_far_line",
        "doc": "Twostep with U headers: the unit is nearer the bottom run, the top run is clicked, so the "
               "branch drops onto the top run; the return uses the return run paired with it",
        "setup": [pline((0, 0), (10000, 0), (10000, 3000), (0, 3000)),
                  pline((0, -200), (10200, -200), (10200, 3200), (0, 3200)).replace('"ZWT_S"', '"ZWT_R"')],
        "input": (L_PICK + "Twostep\n" + twostep(3000, 1000, 5000, 3000, 10) + "\n"
                  + verts("ZWT_S", [(3000, 1000), (3000, 3000)])
                  + verts("ZWT_R", [(2800, 1000), (2800, 3200)])),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 3000, 1000), ("ZWT_R", 2, 2800, 1000)],
        "log": {"branch": {"added": 1, "mode": "twostep", "elbow": False}},
    },
    {
        "id": "branch_twostep_extrapolate",
        "doc": "Twostep, the foot on the clicked line falls past its end: the line is extrapolated, same "
               "branch as branch_end_legs",
        "setup": HEADERS,
        "input": PICK_HEADERS + "Twostep\n" + twostep(12000, 2000, 5000, 0, 10) + "\n",
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 3, 12200, 2000)],
        "log": {"branch": {"added": 1, "route": "ext_legs", "mode": "twostep"}},
    },
    {
        "id": "branch_twostep_toggle",
        "doc": "Twostep twice switches it back off: the branch goes to the nearest line (mode nearest)",
        "setup": HEADERS,
        "input": (PICK_HEADERS + "Twostep\nTwostep\n" + branch(3000, 2000, 10) + "\n"
                  + '(progn (if *cn-twostep* (zwt-fail "Twostep still on")) (princ))\n'),
        "expect": {"new_types": ONE_BRANCH},
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3200, 2000)],
        "log": {"branch": {"added": 1, "mode": "nearest"}},
    },
]
