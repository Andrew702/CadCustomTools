"""Rooms (RM) test cases for tools/zwcad_test/zwtest.py.

ROOMS, ROOMSTAG, ROOMSEDIT, ROOMSDELETE... open dialogs or prompts, so each case
evaluates LISP directly in the test drawing: `input` is a list of one-line forms
that call rm-* / ct-room-* functions. Every form is wrapped by (zwt-rm-try name
'(lambda () ...)): a LISP error in the wrapped code is recorded with zwt-fail as
"<name>: <message>" instead of crashing, and (zwt-rm-chk name ok) records a
mismatch with zwt-fail. A failed check shows up as a "setup: <name>" failure. A
case with no recorded error passes.

COMMON_SETUP (run before every case) sets every session global that a prompt or
dialog would otherwise ask for, so no prompt can appear. The session copies of the
area settings are set directly (rm-area-save is never called). The last setup
entity is the harness source: one dummy LINE that the cases never touch.

Fixtures are closed LWPOLYLINE rectangles in mm made with entmake
(zwt-rm-mkdet). The last form of every case is (zwt-rm-clean), which erases every
LWPOLYLINE and MTEXT in the drawing (the rooms, their views and their outlines).
"""

TOOL_DIR = "Rooms"
ENTRY = "Rooms.lsp"
ROOT_VAR = "*rm-root-dir*"
LOG_STEM = "rooms"
ENV_KEYS = []

COMMON_SETUP = [
    # --- helpers (zwt- prefix, test-side only)
    '(defun zwt-rm-chk (name ok) (if (not ok) (zwt-fail name)) (princ))',
    '(defun zwt-rm-try (name f / r) (setq r (vl-catch-all-apply f nil)) '
    '(if (vl-catch-all-error-p r) (zwt-fail (strcat name ": " (vl-catch-all-error-message r)))) (princ))',
    # closed 4-vertex rectangle x0 y0 w h (floats, mm): returns (rawArea centre ename) = the detRes of rm-new-room
    '(defun zwt-rm-mkdet (x0 y0 w h / e) '
    '(entmake (list (quote (0 . "LWPOLYLINE")) (quote (100 . "AcDbEntity")) (quote (8 . "0")) '
    '(quote (100 . "AcDbPolyline")) (quote (90 . 4)) (quote (70 . 1)) '
    '(list 10 x0 y0) (list 10 (+ x0 w) y0) (list 10 (+ x0 w) (+ y0 h)) (list 10 x0 (+ y0 h)))) '
    '(setq e (entlast)) (list (rm-bndry-raw-area e) (list (+ x0 (/ w 2.0)) (+ y0 (/ h 2.0)) 0.0) e))',
    # rewrite the 4 vertices of rectangle e (entmod keeps its XDATA)
    '(defun zwt-rm-stretch (e x0 y0 w h / pts i out) '
    '(setq pts (list (list x0 y0) (list (+ x0 w) y0) (list (+ x0 w) (+ y0 h)) (list x0 (+ y0 h))) i 0) '
    '(foreach g (entget e) (if (= (car g) 10) (setq out (cons (cons 10 (nth i pts)) out) i (1+ i)) '
    '(setq out (cons g out)))) (entmod (reverse out)))',
    # erase every LWPOLYLINE and MTEXT (rooms, views, outlines), clear the selection
    '(defun zwt-rm-clean (/ ss i) '
    '(setq ss (ssget "_X" (quote ((-4 . "<OR") (0 . "LWPOLYLINE") (0 . "MTEXT") (-4 . "OR>")))) i 0) '
    '(if ss (repeat (sslength ss) (entdel (ssname ss i)) (setq i (1+ i)))) '
    '(vl-catch-all-apply (quote sssetfirst) (list nil nil)) (princ))',
    '(foreach a (quote ("ROOM_DATA" "ROOMVIEW_DATA" "TAGBNDRY_DATA" "BNDRYTAGS_DATA")) (regapp a))',
    # --- session globals: nothing may prompt
    '(setq *rm-wall-en* "0" *rm-rtype* "Office" *rm-show-area-v* "1" *rm-show-hvac-v* "0" *rm-show-ff-v* "0")',
    '(setq *rm-chw-en* "1" *rm-ton-factor* 15.0 *rm-pipe-en* "1" *rm-pipe-unit* "mm" *rm-pipe-min-idx* 0)',
    '(setq *rm-hazard* "Light" *rm-cov-area* 18.6 *rm-custom-sched* "Ordinary" *rm-ff-pipe-unit* "inch")',
    '(setq *rm-multiline* "0" *rm-extra* "" *rm-show-area* "1" *rm-height* 250.0)',
    '(setq *rm-layer-area* "<Current>" *rm-layer-hvac* "<Current>" *rm-layer-ff* "<Current>" *rm-bndry-layer* "<Current>")',
    '(setq *rm-factor* 1e-6 *rm-bias* 0.0 *rm-round-mode* "nearest" *rm-prec* 2)',
    # --- the harness source (must be the last entity the setup makes)
    '(entmake (quote ((0 . "LINE") (8 . "0") (10 0.0 0.0 0.0) (11 1.0 0.0 0.0))))',
]


def step(name, expr):
    """A wrapped LISP step (setq / call) that records a LISP error as a failure."""
    return '(zwt-rm-try "%s" (quote (lambda () %s)))\n' % (name, expr)


def chk(name, ok_expr):
    """A wrapped check: zwt-fail when ok_expr is nil or raises a LISP error."""
    return step(name, '(zwt-rm-chk "%s" %s)' % (name, ok_expr))


CLEAN = "(zwt-rm-clean)\n"

# 5000 x 4000 mm = 20.00 m2
NEW_DATA = '(rm-room-new-data "Office#1" "Office" 20e6 T T nil)'
WALLS_DATA = "(rm-room-new-data \"Office#1\" \"Office\" 20e6 T T (quote (3.0 1.0 0 0 0 0 0 0 0)))"
ROUND = "(ct-room-parse (cdr (ct-room-xdata zwt-rm-d)))"

HVAC_FF_ON = step("views_on", '(setq *rm-show-hvac-v* "1" *rm-show-ff-v* "1")')
MAKE_ROOM = (
    step("fixture", "(setq zwt-rm-r (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) zwt-rm-e (caddr zwt-rm-r))")
    + step("new_room", "(setq zwt-rm-rec (rm-new-room zwt-rm-r nil))")
    + chk("record_made", '(and zwt-rm-rec (= (car zwt-rm-rec) "new"))')
)
# every view's stored text equals the label rebuilt from the room's current data
VIEW_TEXT_OK = (
    "(vl-every (quote (lambda (v) (= (ct-tag-raw-text v) "
    "(rm-view-label (ct-room-data zwt-rm-e) (ct-view-data v) nil)))) (ct-room-views zwt-rm-e))"
)

CASES = [
    {
        "id": "roomdata_roundtrip",
        "doc": "ct-room-parse of ct-room-xdata equals the room data; parsed area 20.0",
        "setup": [],
        "input": (step("build", "(setq zwt-rm-d %s)" % WALLS_DATA)
                  + chk("roundtrip_equal", "(equal %s zwt-rm-d 1e-9)" % ROUND)
                  + chk("parsed_area_20", '(equal (ct-room-get %s "area") 20.0 1e-9)' % ROUND)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "roomdata_name_hvac",
        "doc": "a room named HVAC with no sections round-trips with hvac nil and ff nil",
        "setup": [],
        "input": (step("build", '(setq zwt-rm-d (list (cons "name" "HVAC") (cons "type" "Office") '
                                '(cons "raw_area" 20e6) (cons "area" 20.0) (cons "hvac" nil) (cons "ff" nil)))')
                  + chk("roundtrip_equal", "(equal %s zwt-rm-d 1e-9)" % ROUND)
                  + chk("name_hvac", '(= (ct-room-get %s "name") "HVAC")' % ROUND)
                  + chk("hvac_nil", '(null (ct-room-get %s "hvac"))' % ROUND)
                  + chk("ff_nil", '(null (ct-room-get %s "ff"))' % ROUND)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "calc_values",
        "doc": "new 20 m2 room: gpm 3.2, pipe size, 2 sprinklers, FF pipe size",
        "setup": [],
        "input": (step("build", "(setq zwt-rm-d %s zwt-rm-hv (ct-room-get zwt-rm-d \"hvac\") "
                                "zwt-rm-ff (ct-room-get zwt-rm-d \"ff\"))" % NEW_DATA)
                  + chk("area_20", '(equal (ct-room-get zwt-rm-d "area") 20.0 1e-9)')
                  + chk("gpm_3_2", '(equal (ct-room-get zwt-rm-hv "gpm") 3.2 1e-9)')
                  + chk("pipe_size", '(= (ct-room-get zwt-rm-hv "pipe_size") (ct-pipe-size 3.2 0 "mm"))')
                  + chk("spr_count_2", '(= (ct-room-get zwt-rm-ff "spr_count") 2)')
                  + chk("ff_pipe_size", '(= (ct-room-get zwt-rm-ff "pipe_size") (rm-ff-pipe-size 2 "Light" "inch"))')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "manual_kept",
        "doc": "rm-room-calc keeps a manual gpm 9.9 and count 7; pipe sizes follow them",
        "setup": [],
        "input": (step("build", "(setq zwt-rm-d %s)" % NEW_DATA)
                  + step("set_manual",
                         '(setq zwt-rm-d (ct-room-put zwt-rm-d "hvac" (ct-room-put (ct-room-put '
                         '(ct-room-get zwt-rm-d "hvac") "gpm_manual" T) "gpm" 9.9)) '
                         'zwt-rm-d (ct-room-put zwt-rm-d "ff" (ct-room-put (ct-room-put '
                         '(ct-room-get zwt-rm-d "ff") "count_manual" T) "spr_count" 7)))')
                  + step("calc", "(setq zwt-rm-c (rm-room-calc zwt-rm-d) "
                                 'zwt-rm-hv (ct-room-get zwt-rm-c "hvac") zwt-rm-ff (ct-room-get zwt-rm-c "ff"))')
                  + chk("gpm_kept", '(equal (ct-room-get zwt-rm-hv "gpm") 9.9 1e-9)')
                  + chk("count_kept", '(= (ct-room-get zwt-rm-ff "spr_count") 7)')
                  + chk("pipe_follows_gpm", '(= (ct-room-get zwt-rm-hv "pipe_size") (ct-pipe-size 9.9 0 "mm"))')
                  + chk("ff_pipe_follows_count",
                        '(= (ct-room-get zwt-rm-ff "pipe_size") (rm-ff-pipe-size 7 "Light" "inch"))')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "new_room_views",
        "doc": "rm-new-room with AREA+HVAC+FF: room, 3 views, label text, two-way links",
        "setup": [],
        "input": (HVAC_FF_ON + MAKE_ROOM
                  + step("read", "(setq zwt-rm-d (ct-room-data zwt-rm-e) zwt-rm-v (ct-room-views zwt-rm-e))")
                  + chk("room_p", "(ct-room-p zwt-rm-e)")
                  + chk("three_views", "(= (length zwt-rm-v) 3)")
                  + chk("each_type_present",
                        "(vl-every (quote (lambda (vt) (ct-room-view zwt-rm-e vt))) *ct-view-types*)")
                  + chk("label_matches",
                        "(vl-every (quote (lambda (v) (= (ct-tag-raw-text v) "
                        "(rm-view-label zwt-rm-d (ct-view-data v) nil)))) zwt-rm-v)")
                  + chk("links_agree",
                        "(vl-every (quote (lambda (v) (equal (ct-room-of v) zwt-rm-e))) zwt-rm-v)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "numbering",
        "doc": "two rooms of type Office: Office#1, Office#2, next number 3",
        "setup": [],
        "input": (step("room1", "(setq zwt-rm-r1 (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) "
                                "zwt-rm-rec1 (rm-new-room zwt-rm-r1 nil))")
                  + step("room2", "(setq zwt-rm-r2 (zwt-rm-mkdet 10000.0 0.0 5000.0 4000.0) "
                                  "zwt-rm-rec2 (rm-new-room zwt-rm-r2 nil))")
                  + chk("records_made", "(and zwt-rm-rec1 zwt-rm-rec2)")
                  + chk("first_named", '(= (ct-room-name (caddr zwt-rm-r1)) "Office#1")')
                  + chk("second_named", '(= (ct-room-name (caddr zwt-rm-r2)) "Office#2")')
                  + chk("next_num_3", '(= (rm-next-num "Office") 3)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "refuse_existing",
        "doc": "rm-refuse-bndry returns T on a boundary that is already a room",
        "setup": [],
        "input": (MAKE_ROOM
                  + chk("refused", "(eq (rm-refuse-bndry zwt-rm-e) T)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "undo_new",
        "doc": "rm-undo-new (owned nil): views erased, ROOM_DATA removed, outline kept",
        "setup": [],
        "input": (HVAC_FF_ON + MAKE_ROOM
                  + step("views", "(setq zwt-rm-v (nth 3 zwt-rm-rec))")
                  + chk("views_made", "(= (length zwt-rm-v) 3)")
                  + step("undo", "(setq zwt-rm-res (rm-undo-new zwt-rm-rec))")
                  + chk("undo_returns_t", "(eq zwt-rm-res T)")
                  + chk("views_erased", "(vl-every (quote (lambda (v) (null (entget v)))) zwt-rm-v)")
                  + chk("room_data_removed", "(and (null (ct-room-p zwt-rm-e)) (null (ct-room-data zwt-rm-e)))")
                  + chk("outline_kept", "(and (entget zwt-rm-e) T)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "refresh_after_stretch",
        "doc": "outline stretched to 10000 x 4000: rm-refresh-room is updated, area 40.0, view texts match",
        "setup": [],
        "input": (HVAC_FF_ON + MAKE_ROOM
                  + step("stretch", "(zwt-rm-stretch zwt-rm-e 0.0 0.0 10000.0 4000.0)")
                  + step("refresh", "(setq zwt-rm-res (rm-refresh-room zwt-rm-e))")
                  + chk("result_updated", '(= zwt-rm-res "updated")')
                  + chk("area_40", '(equal (ct-room-get (ct-room-data zwt-rm-e) "area") 40.0 1e-9)')
                  + chk("views_kept", "(= (length (ct-room-views zwt-rm-e)) 3)")
                  + chk("view_text_matches", VIEW_TEXT_OK)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "check_issues",
        "doc": "rm-check-all: 0 on a fresh room, >= 1 after a stretch, 0 again after rm-refresh-room",
        "setup": [],
        "input": (MAKE_ROOM
                  + chk("clean_before", "(= (rm-check-all) 0)")
                  + step("stretch", "(zwt-rm-stretch zwt-rm-e 0.0 0.0 10000.0 4000.0)")
                  + chk("stale_found", "(>= (rm-check-all) 1)")
                  + step("refresh", "(setq zwt-rm-res (rm-refresh-room zwt-rm-e))")
                  + chk("clean_after", "(= (rm-check-all) 0)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "delete_room",
        "doc": "rm-delete-room on a tool-made boundary erases the boundary and its views",
        "setup": [],
        "input": (HVAC_FF_ON + MAKE_ROOM
                  + step("mark_made", "(ct-bndry-mark-made zwt-rm-e)")
                  + step("views", "(setq zwt-rm-v (ct-room-views zwt-rm-e))")
                  + chk("views_made", "(= (length zwt-rm-v) 3)")
                  + step("delete", "(setq zwt-rm-res (rm-delete-room zwt-rm-e))")
                  + chk("delete_returns_t", "(eq zwt-rm-res T)")
                  + chk("boundary_erased", "(null (entget zwt-rm-e))")
                  + chk("views_erased", "(vl-every (quote (lambda (v) (null (entget v)))) zwt-rm-v)")
                  + CLEAN),
        "expect": {},
    },
]
