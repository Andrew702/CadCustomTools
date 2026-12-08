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
# Fittings from ChwNet/blocks (library insert into the blank drawing), blocks.csv:
#   CHW-FLOW-ARROW x [-189.5, 189.6], length_mm 200 -> scale 200 / 379.1
#     (Andrew 2026-12-02: arrows were flipped -> supply x-end-rev, return x-end)
#     supply x-end-rev: minX end on the unit end, rot angEnd + pi -> base 189.5*s back
#     return x-end: maxX end on the unit end, rot angEnd -> base 189.6*s back
#   valves (no length_mm): 200 mm along the pipe * fit scale (1.0 here), so
#   Gate Valve x [-161.3, 161.3], s = 200/322.6: near edge 300 -> base 300 + 100 = 400
#   BTU Meter x [-89.3, 72.0], s = 200/161.3: near edge 300 -> base 300 + 89.3*s = 410.73
#   Balancing Valve x [-100.8, 100.8], s = 200/201.6: near edge 300 + 200 + 150 = 650 -> base 750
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
SA = 200.0 / 379.1
ARROW_S, ARROW_R = 189.5 * SA, 189.6 * SA   # base back from the unit end
GV_D, BTU_D, BV_D = 400.0, 300.0 + 89.3 * 200.0 / 161.3, 750.0      # insertion points from the header
THREE_HALF_PI = 4.7123889804


def box_size(dx, dy, cx=None, cy=None):
    """LISP check: exactly one box polyline on ZWT_VTAG whose extents are dx (X) by dy (Y),
    centred on (cx, cy) when given."""
    centre = ""
    if cx is not None:
        centre = ("(if (not (and (equal (* 0.5 (+ (apply 'max (mapcar 'car zwt-p)) (apply 'min (mapcar 'car zwt-p)))) %s 0.01) "
                  "(equal (* 0.5 (+ (apply 'max (mapcar 'cadr zwt-p)) (apply 'min (mapcar 'cadr zwt-p)))) %s 0.01))) "
                  "(zwt-fail \"BTU meter box centre is off\")) " % (float(cx), float(cy)))
    return ("(progn (setq zwt-bx (ssget \"_X\" '((0 . \"LWPOLYLINE\") (8 . \"ZWT_VTAG\")))) "
            "(if (not (and zwt-bx (= (sslength zwt-bx) 1))) (zwt-fail \"BTU meter box: expected one\") "
            "(progn (setq zwt-p (mapcar 'cdr (vl-remove-if-not '(lambda (g) (= (car g) 10)) "
            "(entget (ssname zwt-bx 0))))) "
            "(setq zwt-dx (- (apply 'max (mapcar 'car zwt-p)) (apply 'min (mapcar 'car zwt-p))) "
            "zwt-dy (- (apply 'max (mapcar 'cadr zwt-p)) (apply 'min (mapcar 'cadr zwt-p)))) "
            "(if (not (and (equal zwt-dx %s 0.01) (equal zwt-dy %s 0.01))) "
            "(zwt-fail (strcat \"BTU meter box \" (rtos zwt-dx 2 1) \" x \" (rtos zwt-dy 2 1) "
            "\", expected %s x %s\"))) %s)) (princ))\n" % (float(dx), float(dy), dx, dy, centre))


def branch(x, y, gpm, flip=False):
    """Terminal point, preview (Flip?) then Accept, Value, gpm."""
    return "%d,%d\n%s\n\n%s\n" % (x, y, "Flip\n" if flip else "", gpm)


def fittings(xs, xr, s_arrow=None, r_arrow=None, y=2000):
    """Expected inserts: supply drop at xs, return drop at xr, units at height y.
    s_arrow / r_arrow override the arrow (x, y, rot) for L-bend paths."""
    return [("CHW-FLOW-ARROW", "ZWT_S") + (s_arrow or (xs, y - ARROW_S, THREE_HALF_PI)),
            ("Gate Valve", "ZWT_S", xs, GV_D, HALF_PI),
            ("CHW-FLOW-ARROW", "ZWT_R") + (r_arrow or (xr, y - ARROW_R, HALF_PI)),
            ("BTU Meter", "ZWT_R", xr, -480 + BTU_D, HALF_PI),
            ("Balancing Valve", "ZWT_R", xr, -480 + BV_D, HALF_PI)]


CASES += [
    {
        "id": "branch_basic",
        "doc": "Branches, BTU meter box off: perpendicular S/R branches, GV on the supply header, BTU + BV on return",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 3480, 2000)],
        "inserts": fittings(3000, 3480),
        "boxes": 0,
        "label_x": [("GV", "<", 3000), ("BM", ">", 3480), ("BV", ">", 3480)],
        "log": {"branch": {"added": 1, "s_fittings": 2, "r_fittings": 3, "labels": 3,
                           "s_vertices": 2}},
    },
    {
        "id": "branch_box_size",
        # box on, 800 long x 1400 wide, gap 150: valve length (800 - 3 x 150) / 2 = 175.
        # Nearer header = supply (y 0): box y 300..1100, x 2540..3940 (centre 3240, between
        # the pipes at 3000 / 3480). Return group BM + gap + BV = 500 from y 450: BM 450..625,
        # BV 775..950. GV centred: 612.5..787.5. Inserts: GV / BV symmetric (+87.5), BM base
        # 89.3 of 161.3 from its near edge. Labels: auto height 1400 / 8 = 175.
        "doc": "BTU meter box is the master: 800 x 1400 box 300 from the nearer header, valves 175 long "
               "inside it, each pipe's group centred on the box middle, labels box width / 8",
        "setup": HEADERS + ['(setq *cn-box* "1" *cn-box-len* 800.0 *cn-box-wid* 1400.0 *cn-vtag-height* 0.0)'],
        "input": (PICK_HEADERS + branch(3000, 2000, 10) + "\n" + box_size(1400, 800, 3240, 700)
                  + '(progn (setq zwt-lb (ssget "_X" (quote ((0 . "MTEXT") (8 . "ZWT_VTAG"))))) '
                    '(if (not (and zwt-lb (= (sslength zwt-lb) 3) (vl-every (quote (lambda (i) '
                    '(equal (cdr (assoc 40 (entget (ssname zwt-lb i)))) 175.0 1e-6))) (list 0 1 2)))) '
                    '(zwt-fail "valve labels not 3 x height 175")) (princ))\n'),
        "expect": {"new_types": {"LWPOLYLINE": 3, "INSERT": 5, "MTEXT": 3}},
        "boxes": 1,
        "inserts": [("CHW-FLOW-ARROW", "ZWT_S", 3000, 2000 - ARROW_S, THREE_HALF_PI),
                    ("Gate Valve", "ZWT_S", 3000, 700.0, HALF_PI),
                    ("CHW-FLOW-ARROW", "ZWT_R", 3480, 2000 - ARROW_R, HALF_PI),
                    ("BTU Meter", "ZWT_R", 3480, 450.0 + 89.3 * 175.0 / 161.3, HALF_PI),
                    ("Balancing Valve", "ZWT_R", 3480, 862.5, HALF_PI)],
        "log": {"branch": {"added": 1, "box_fits": True}},
    },
    {
        "id": "branch_box_small",
        "doc": "BTU meter box 800 long x 200 wide: the pipes (480 apart) and labels reach outside, drawn anyway with the warning",
        "setup": HEADERS + ['(setq *cn-box* "1" *cn-box-len* 800.0 *cn-box-wid* 200.0)'],
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "\n" + box_size(200, 800, 3240, 700),
        "expect": {"new_types": {"LWPOLYLINE": 3, "INSERT": 5, "MTEXT": 3}},
        "boxes": 1,
        "log": {"branch": {"added": 1, "box_fits": False, "warning": "outside the BTU meter box"}},
    },
    {
        "id": "branch_box_short",
        "doc": "BTU meter box 300 long with 150 mm gaps has no room for 2 valves: Branches refuses, nothing drawn",
        "setup": HEADERS + ['(setq *cn-box* "1" *cn-box-len* 300.0 *cn-box-wid* 400.0)'],
        "input": BRANCHES,
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 0}},
    },
    {
        "id": "branch_flip",
        "doc": "Flip puts the return branch on the other side of the supply point",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10, flip=True) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "plines": [("ZWT_S", 2, 3000, 2000), ("ZWT_R", 2, 2520, 2000)],
        "inserts": fittings(3000, 2520),
        "label_x": [("GV", ">", 3000), ("BM", "<", 2520), ("BV", "<", 2520)],
        "log": {"branch": {"added": 1, "side": -1}},
    },
    {
        "id": "branch_lbend",
        "doc": "terminal past the supply header end: supply L-bends onto its end, return drops straight",
        "setup": [HEADERS[0], R_LONG],
        "input": PICK_HEADERS.replace("5000,-480", "12000,-480") + branch(12000, 2000, 10) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 2, 12480, 2000)],
        # supply unit-end leg runs along +X (12000 <- 10000): arrow at 12000 - 189.5*s, rot pi
        "inserts": fittings(10000, 12480, s_arrow=(12000 - ARROW_S, 2000.0, 3.1415926536)),
        "label_x": [("GV", "<", 10000), ("BM", ">", 12480), ("BV", ">", 12480)],
        "log": {"branch": {"added": 1, "s_vertices": 3, "r_vertices": 2}},
    },
    {
        "id": "branch_lbend_flip",
        "doc": "L-bend + Flip: start points swap order vs. the header legs; labels still outside the pair",
        "setup": [HEADERS[0], R_LONG],
        "input": PICK_HEADERS.replace("5000,-480", "12000,-480") + branch(12000, 2000, 10, flip=True) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "plines": [("ZWT_S", 3, 12000, 2000), ("ZWT_R", 2, 11520, 2000)],
        "inserts": fittings(10000, 11520, s_arrow=(12000 - ARROW_S, 2000.0, 3.1415926536)),
        "label_x": [("GV", "<", 10000), ("BM", ">", 11520), ("BV", ">", 11520)],
        "log": {"branch": {"added": 1, "s_vertices": 3, "r_vertices": 2, "side": -1}},
    },
    {
        "id": "branch_overlap_refused",
        "doc": "both headers end together: L-bends would overlap, Accept refused, then Skip",
        "setup": HEADERS,
        "input": PICK_HEADERS + "12000,2000\n\nSkip\n\n",
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 0}},
    },
    {
        "id": "branch_header_pieces",
        "doc": "supply header broken at a valve, both pieces picked: straight drop onto the 2nd piece",
        "setup": [line(4072, 0, 10000, 0), line(0, 0, 4000, 0), HEADERS[1]],
        "input": BRANCHES + "2000,0\n7000,0\n\n5000,-480\n\n" + branch(6000, 2000, 10) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "plines": [("ZWT_S", 2, 6000, 2000), ("ZWT_R", 2, 6480, 2000)],
        "inserts": fittings(6000, 6480),
        "log": {"branch": {"added": 1, "s_vertices": 2}},
    },
    {
        "id": "return_sized",
        "doc": "units 500 mm apart: each return end takes its own unit's flow (stored return point)",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(3500, 2000, 20) + "\n" + RUN_R,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 10, "MTEXT": 10}},
        "labels": ["BM", "BM", "BV", "BV", "GV", "GV"],
        "tags": [("50mm", 30.0), ("40mm", 20.0), ("32mm", 10.0), ("40mm", 20.0)],
        "log": {"runs": 2,
                "tree": {"root_gpm": 30.0, "leaves_loaded": 2, "terminals_unmatched": 0,
                         "runs": 5, "unloaded_runs": 1, "tags_placed": 4, "loop_edges": 0}},
    },
    {
        "id": "branch_undo",
        "doc": "Undo removes the last branch, its fittings and its terminal",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "Undo\n\n",
        "expect": {"new_count": 0},
        "log": {"branch": {"added": 1, "undone": 1, "terminals_left": 0}},
    },
    {
        "id": "branch_then_size",
        "doc": "two branches, then sizing: tees found, flows from the stored terminals",
        "setup": HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(7000, 2000, 20) + "\n" + RUN,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 10, "MTEXT": 10}},
        "labels": ["BM", "BM", "BV", "BV", "GV", "GV"],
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
    {
        "id": "branch_no_box",
        "doc": "BTU meter box off (explicit): same branch, no box polyline",
        "setup": HEADERS + ['(setq *cn-box* "0")'],
        "input": PICK_HEADERS + branch(3000, 2000, 10) + "\n",
        "expect": {"new_types": {"LWPOLYLINE": 2, "INSERT": 5, "MTEXT": 3}},
        "labels": ["BM", "BV", "GV"],
        "boxes": 0,
        "log": {"branch": {"added": 1}},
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
    '(setq *cn-s-layer* "ZWT_S" *cn-r-layer* "ZWT_R" *cn-ret-offset* 480.0'
    ' *cn-fit-scale* 1.0 *cn-fit-start* 300.0 *cn-fit-gap* 150.0'
    ' *cn-vtag-layer* "ZWT_VTAG" *cn-vtag-height* 50.0 *cn-box* "0"'
    ' *cn-box-len* 600.0 *cn-box-wid* 400.0)',
]

# --------------------------------------------------------------------------
# CHWNETEXPORT: the BOQ core (cn-export-boq path rootS rootR) after two branches.
# Supply: header 0..10000 (tees 3000, 7000), branches 2000 long, 10 + 20 gpm:
#   32mm 2.00 (1 run), 40mm 4.00 + 2.00 (2), 50mm 3.00 (1), no flow 7000..10000 3.00 (1)
# Return: branches from y 2000 to -480 (2480 long) at 3480 / 7480:
#   32mm 2.48 (1), 40mm 4.00 + 2.48 (2), 50mm 3.48 (1), no flow 2.52 (1)
# --------------------------------------------------------------------------
BOQ_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "out", "chwnet_boq.csv")
BOQ_LISP = BOQ_PATH.replace("\\", "/")
CASES += [
    {
        "id": "boq_export",
        "doc": "BOQ CSV: drawn length per size and service (+ no flow), fittings on the network",
        "setup": ['(setvar "INSUNITS" 4)', '(vl-file-delete "%s")' % BOQ_LISP] + HEADERS,
        "input": PICK_HEADERS + branch(3000, 2000, 10) + branch(7000, 2000, 20) + "\n"
                 + '(progn (cn-log-begin "CHWNETEXPORT" nil) (setq zwt-boq (cn-export-boq "%s" '
                   "(list 0.0 0.0) (list 0.0 -480.0))) (cn-log-end \"done\" nil) (princ))\n" % BOQ_LISP,
        "expect": {"new_types": {"LWPOLYLINE": 4, "INSERT": 10, "MTEXT": 6}},
        "boq": {
            "pipes": [("Supply", "32mm", 2.00, 1), ("Supply", "40mm", 6.00, 2),
                      ("Supply", "50mm", 3.00, 1), ("Supply", "no flow", 3.00, 1),
                      ("Return", "32mm", 2.48, 1), ("Return", "40mm", 6.48, 2),
                      ("Return", "50mm", 3.48, 1), ("Return", "no flow", 2.52, 1)],
            "totals": {"Supply": "=SUM(C3:C6)", "Return": "=SUM(C8:C11)"},
            "fittings": [("Supply", "CHW-FLOW-ARROW", "", 2), ("Supply", "Gate Valve", "GV", 2),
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
    # valve labels: texts on ZWT_VTAG, each within 600 mm of a labelled fitting
    if "labels" in case:
        lbls = [e for e in new if e.get("type") == "MTEXT" and e.get("8") == "ZWT_VTAG"]
        got = sorted(e.get("1") for e in lbls)
        if got != sorted(case["labels"]):
            fails.append("valve labels %s != expected %s" % (got, sorted(case["labels"])))
        fits = [xy(e.get("10")) for e in new if e.get("type") == "INSERT"
                and e.get("2") in ("Gate Valve", "BTU Meter", "Balancing Valve")]
        for e in lbls:
            lx, ly = xy(e.get("10"))
            if not any(((lx - fx) ** 2 + (ly - fy) ** 2) ** 0.5 < 600 for fx, fy in fits):
                fails.append("label %s at (%s) is not next to a valve" % (e.get("1"), e.get("10")))
    # valve labels all at one distance from their pipe axis (the header legs are
    # vertical in these cases, so |label x - nearest valve x|)
    if "labels" in case:
        offs = []
        for e in lbls:
            lx, ly = xy(e.get("10"))
            if fits:
                near = min(((lx - fx) ** 2 + (ly - fy) ** 2, fx) for fx, fy in fits)
                offs.append(abs(lx - near[1]))
        if offs and max(offs) - min(offs) > 0.5:
            fails.append("label offsets from the pipe differ: %s" % [round(o, 1) for o in offs])
    # label sides: (text, "<" / ">", x) - outer side of the supply/return pair
    for txt, op, x in case.get("label_x", []):
        for e in [e for e in new if e.get("type") == "MTEXT" and e.get("1") == txt]:
            lx = xy(e.get("10"))[0]
            if lx is None or not (lx < x if op == "<" else lx > x):
                fails.append("label %s at x %s, expected %s %s" % (txt, lx, op, x))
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
    # valve boxes: closed 4-vertex polylines on the label layer
    if "boxes" in case:
        boxes = [e for e in new if e.get("type") == "LWPOLYLINE" and e.get("8") == "ZWT_VTAG"]
        if len(boxes) != case["boxes"]:
            fails.append("valve boxes x%d, expected %d" % (len(boxes), case["boxes"]))
        for b in boxes:
            if int(b.get("90") or 0) != 4 or not (int(b.get("70") or 0) & 1):
                fails.append("box %s: %s vertices, flags %s (want 4, closed)"
                             % (b.get("handle"), b.get("90"), b.get("70")))
    # branch polylines: (layer, vertex count, first vertex x, y); boxes left out
    if "plines" in case:
        got = sorted((e.get("8"), int(e.get("90") or 0)) + tuple(round(c) for c in xy(e.get("10")))
                     for e in new if e.get("type") == "LWPOLYLINE" and e.get("8") != "ZWT_VTAG")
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
        if "box_fits" in exp and a.get("box_fits") != exp["box_fits"]:
            fails.append("BRANCH_ADDED box_fits = %r, expected %r" % (a.get("box_fits"), exp["box_fits"]))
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
