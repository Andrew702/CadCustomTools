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

The migrate_* / report_* cases build old HvacRoom tags (ROOMTAG_DATA) with
entmake + XDATA (zwt-rm-old) and call rm-mig-run directly.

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
    # room data d as ct-room-parse returns it: "id" ("" when missing) and "synced" at the end
    '(defun zwt-rm-v4 (d) (ct-room-put (ct-room-put d "id" (ct-room-id d)) "synced" (ct-room-get d "synced")))',
    # --- session globals: nothing may prompt
    '(setq *rm-wall-en* "0" *rm-rtype* "Office" *rm-show-area-v* "1" *rm-show-hvac-v* "0" *rm-show-ff-v* "0")',
    '(setq *rm-chw-en* "1" *rm-ton-factor* 15.0 *rm-pipe-en* "1" *rm-pipe-unit* "mm" *rm-pipe-min-idx* 0)',
    '(setq *rm-hazard* "Light" *rm-cov-area* 18.6 *rm-custom-sched* "Ordinary" *rm-ff-pipe-unit* "inch")',
    '(setq *rm-multiline* "0" *rm-extra* "" *rm-show-area* "1" *rm-height* 250.0)',
    '(setq *rm-floor* "" *rm-show-floor* "0")',
    # clear every start number this drawing holds, and the ROOMSSYNC state
    '(vl-catch-all-apply (quote vlax-ldata-delete) (list "CT_ROOMS" "start_nums"))',
    '(vl-catch-all-apply (quote vlax-ldata-delete) (list "CT_ROOMS" "sync"))',
    # --- ROOMSSYNC fixtures: master DWGs are written with -WBLOCK * from the test drawing
    '(defun zwt-rm-wblock (p / fd) (if (findfile p) (vl-file-delete p)) (setq fd (getvar "FILEDIA")) '
    '(setvar "FILEDIA" 0) (command "_.-WBLOCK" p "*") (setvar "FILEDIA" fd) (findfile p))',
    # room at x, w wide x 4000, on floor, with room ID id and an AREA tag; returns its boundary
    '(defun zwt-rm-mk (x w floor id / r) (setq *rm-floor* floor) '
    '(setq r (rm-new-room (zwt-rm-mkdet x 0.0 w 4000.0) nil)) '
    '(ct-room-write (cadr r) (ct-room-put (ct-room-data (cadr r)) "id" id)) (cadr r))',
    # sync master p (floors list) without prompts; returns rm-sync-apply's result
    '(defun zwt-rm-sync (p floors first ad dl / src rd res) (setq src (rm-sync-open p) rd (rm-sync-read src) '
    'res (rm-sync-apply src rd floors first ad dl)) (setq rd nil) (rm-sync-close src) '
    '(if (listp res) (rm-sync-save-state p floors (cadr src))) res)',
    # closed LWPOLYLINE through pts ((x y) ...): returns the detRes of rm-new-room
    '(defun zwt-rm-mkpts (pts / e) (entmake (append (list (quote (0 . "LWPOLYLINE")) (quote (100 . "AcDbEntity")) '
    '(quote (8 . "0")) (quote (100 . "AcDbPolyline")) (cons 90 (length pts)) (quote (70 . 1))) '
    '(mapcar (quote (lambda (p) (cons 10 p))) pts))) (setq e (entlast)) '
    '(list (rm-bndry-raw-area e) (list (car (car pts)) (cadr (car pts)) 0.0) e))',
    # room boundary here with room ID id, or nil
    '(defun zwt-rm-by-id (id) (vl-some (quote (lambda (b) (if (= (ct-room-id (ct-room-data b)) id) b))) (ct-room-all T)))',
    '(setq *rm-layer-area* "<Current>" *rm-layer-hvac* "<Current>" *rm-layer-ff* "<Current>" *rm-bndry-layer* "<Current>")',
    '(setq *rm-factor* 1e-6 *rm-bias* 0.0 *rm-round-mode* "nearest" *rm-prec* 2)',
    # --- ROOMSMIGRATE fixtures: old HvacRoom tags (ROOMTAG_DATA)
    '(regapp "ROOMTAG_DATA")',
    # old tag MTEXT at x y on layer lay with XDATA apps xds (list of app lists) and text txt
    '(defun zwt-rm-old (x y lay xds txt) (entmake (list (quote (0 . "MTEXT")) (quote (100 . "AcDbEntity")) '
    '(cons 8 lay) (quote (100 . "AcDbMText")) (list 10 x y 0.0) (quote (40 . 250.0)) (quote (71 . 5)) '
    '(cons 1 txt) (cons -3 xds))) (entlast))',
    # ROOMTAG_DATA of a 20 m2 Office with CHW on, ton factor 15, pipe (nil = pipe sizing off)
    '(defun zwt-rm-hvx (name gpm pipe) (list "ROOMTAG_DATA" (cons 1000 name) (cons 1000 "Office") (cons 1040 20.0) '
    '(cons 1070 1) (cons 1040 gpm) (cons 1040 15.0) (cons 1070 (if pipe 1 0)) (cons 1000 (if pipe pipe ""))))',
    # the label text HvacRoom wrote (same format as rm-hvac-label)
    '(defun zwt-rm-hvt (name gpm pipe extra sep) (rm-hvac-label name 20.0 2 extra sep T gpm pipe nil))',
    # old HVAC tag Office#1 at x y with gpm / pipe / extra / sep; returns its ename
    '(defun zwt-rm-hv (x y lay gpm pipe extra sep) (zwt-rm-old x y lay (list (zwt-rm-hvx "Office#1" gpm pipe)) '
    '(zwt-rm-hvt "Office#1" gpm pipe extra sep)))',
    # a field of the first room record of the rm-mig-run result zwt-rm-res
    '(defun zwt-rm-mrec (key) (ct-room-get (car (ct-room-get zwt-rm-res "rooms")) key))',
    # ZWTRMPICK: test-only command = the ROOMS pick loop (rm-pick-loop) inside a
    # ROOMS log run, with the c:ROOMS locals it uses bound here; the counts
    # (created updated undone) go to zwt-rm-counts
    # (CMDECHO 0 like c:ROOMS; *error* lets the preview go and closes the log run)
    '(defun c:ZWTRMPICK (/ *error* oldEcho keepLoop pickMode updMode previewEnt previewOwned lastAction '
    'createdCnt updatedCnt undoneCnt) '
    '(defun *error* (msg) (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned)) '
    '(if oldEcho (setvar "CMDECHO" oldEcho)) (rm-log-end "cancelled" nil) (princ)) '
    '(setq oldEcho (getvar "CMDECHO") pickMode "point" createdCnt 0 updatedCnt 0 undoneCnt 0 keepLoop T) '
    '(setvar "CMDECHO" 0) (rm-log-begin "ROOMS" nil) (rm-pick-loop) '
    '(if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned)) '
    '(setq zwt-rm-counts (list createdCnt updatedCnt undoneCnt)) (rm-log-end "done" nil) '
    '(setvar "CMDECHO" oldEcho) (princ))',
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
                  + chk("roundtrip_equal", "(equal %s (zwt-rm-v4 zwt-rm-d) 1e-9)" % ROUND)
                  + chk("parsed_area_20", '(equal (ct-room-get %s "area") 20.0 1e-9)' % ROUND)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "roomdata_name_hvac",
        "doc": "a room named HVAC with no sections round-trips with hvac nil and ff nil",
        "setup": [],
        "input": (step("build", '(setq zwt-rm-d (list (cons "name" "HVAC") (cons "type" "Office") '
                                '(cons "floor" "") (cons "raw_area" 20e6) (cons "area" 20.0) (cons "hvac" nil) (cons "ff" nil)))')
                  + chk("roundtrip_equal", "(equal %s (zwt-rm-v4 zwt-rm-d) 1e-9)" % ROUND)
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
                  + chk("next_num_3", '(= (rm-next-num "" "Office") 3)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "start_number",
        "doc": "start number 1 with Office#1-#2 present: next room is Office#1 anyway, the start "
               "moves on per room and back on undo, clearing it returns to highest + 1",
        "setup": [],
        "input": (step("room1", "(setq zwt-rm-r1 (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) "
                                "zwt-rm-rec1 (rm-new-room zwt-rm-r1 nil))")
                  + step("room2", "(setq zwt-rm-r2 (zwt-rm-mkdet 10000.0 0.0 5000.0 4000.0) "
                                  "zwt-rm-rec2 (rm-new-room zwt-rm-r2 nil))")
                  + chk("auto_next_3", '(= (rm-next-num "" "Office") 3)')
                  + chk("start_saved", '(rm-start-num-set "" "Office" 1)')
                  + chk("start_read_any_case", '(= (rm-start-num-get "" "OFFICE") 1)')
                  + chk("next_is_start", '(= (rm-next-num "" "Office") 1)')
                  + step("room3", "(setq zwt-rm-r3 (zwt-rm-mkdet 20000.0 0.0 5000.0 4000.0) "
                                  "zwt-rm-rec3 (rm-new-room zwt-rm-r3 nil))")
                  + chk("room3_named_1", '(= (ct-room-name (caddr zwt-rm-r3)) "Office#1")')
                  + chk("start_moved_2", '(= (rm-start-num-get "" "Office") 2)')
                  + chk("undo_room3", "(rm-undo-new zwt-rm-rec3)")
                  + chk("start_back_1", '(= (rm-start-num-get "" "Office") 1)')
                  + step("room4", "(setq zwt-rm-r4 (zwt-rm-mkdet 30000.0 0.0 5000.0 4000.0) "
                                  "zwt-rm-rec4 (rm-new-room zwt-rm-r4 nil))")
                  + step("room5", "(setq zwt-rm-r5 (zwt-rm-mkdet 40000.0 0.0 5000.0 4000.0) "
                                  "zwt-rm-rec5 (rm-new-room zwt-rm-r5 nil))")
                  + chk("room4_named_1", '(= (ct-room-name (caddr zwt-rm-r4)) "Office#1")')
                  + chk("room5_named_2", '(= (ct-room-name (caddr zwt-rm-r5)) "Office#2")')
                  + chk("start_moved_3", '(= (rm-start-num-get "" "Office") 3)')
                  + chk("other_type_auto", '(and (null (rm-start-num-get "" "Cafe")) (= (rm-next-num "" "Cafe") 1))')
                  + chk("start_cleared", '(rm-start-num-set "" "Office" nil)')
                  + chk("cleared_auto_next_3", '(and (null (rm-start-num-get "" "Office")) (= (rm-next-num "" "Office") 3))')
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
                  + step("refresh", "(setq zwt-rm-res (rm-refresh-room zwt-rm-e nil))")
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
                  + step("refresh", "(setq zwt-rm-res (rm-refresh-room zwt-rm-e nil))")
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

# --- ROOMSMIGRATE (phase 2): old HVAC tags linked to a 5000 x 4000 mm outline (20.00 m2).
MAKE_RECT = step("rect", "(setq zwt-rm-r (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) zwt-rm-e (caddr zwt-rm-r))")
HV_TAG = step("hvac_tag", '(setq zwt-rm-t1 (zwt-rm-hv 2500.0 2000.0 "0" 3.2 "20mm" "" " "))')
LINK1 = step("link", "(ct-bndry-link zwt-rm-t1 zwt-rm-e)")
MIGRATE = step("migrate", '(setq zwt-rm-res (rm-mig-run "migrate"))')
HV = '(ct-room-get (ct-room-data zwt-rm-e) "hvac")'
IS_VIEW = '(and (= (ct-view-type zwt-rm-t1) "HVAC") (null (ct-xdata-items zwt-rm-t1 "ROOMTAG_DATA")))'
STILL_OLD = '(and (ct-xdata-items zwt-rm-t1 "ROOMTAG_DATA") (null (ct-view-type zwt-rm-t1)))'

CASES += [
    {
        "id": "migrate_linked",
        "doc": "a linked HVAC tag Office#1: one room, the tag is its HVAC view (same handle), ROOMTAG_DATA gone, "
               "GPM calculated, report counts 1 migrated",
        "setup": [],
        "input": (MAKE_RECT + HV_TAG + LINK1 + MIGRATE
                  + chk("result_migrated", '(= (zwt-rm-mrec "result") "migrated")')
                  + chk("room_made", '(= (ct-room-name zwt-rm-e) "Office#1")')
                  + chk("same_handle_view", IS_VIEW)
                  + chk("one_view", "(= (length (ct-room-views zwt-rm-e)) 1)")
                  + chk("no_ff_section", '(null (ct-room-get (ct-room-data zwt-rm-e) "ff"))')
                  + chk("gpm_calculated", '(and (not (ct-room-get %s "gpm_manual")) (equal (ct-room-get %s "gpm") 3.2 1e-9))' % (HV, HV))
                  + chk("pipe_20mm", '(and (ct-room-get %s "pipe_en") (= (ct-room-get %s "pipe_size") "20mm"))' % (HV, HV))
                  + chk("view_text_matches", VIEW_TEXT_OK)
                  + chk("report_counts", '(= (ct-room-get (rm-mig-report zwt-rm-res) "migrated") 1)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_two_hvac",
        "doc": "two HVAC tags on one outline: stopped (duplicate_hvac), nothing changed",
        "setup": [],
        "input": (MAKE_RECT + HV_TAG
                  + step("hvac_tag2", '(setq zwt-rm-t2 (zwt-rm-hv 2500.0 1000.0 "0" 3.2 "20mm" "" " "))')
                  + step("link", "(foreach tg (list zwt-rm-t1 zwt-rm-t2) (ct-bndry-link tg zwt-rm-e))")
                  + MIGRATE
                  + chk("result_stopped", '(and (= (zwt-rm-mrec "result") "stopped") (= (zwt-rm-mrec "reason") "duplicate_hvac"))')
                  + chk("no_room", "(not (ct-room-p zwt-rm-e))")
                  + chk("tags_still_old", STILL_OLD)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_manual_gpm",
        "doc": "hand-typed GPM 9.9 (the tag's area and ton factor give 3.2): kept as manual",
        "setup": [],
        "input": (MAKE_RECT
                  + step("hvac_tag", '(setq zwt-rm-t1 (zwt-rm-hv 2500.0 2000.0 "0" 9.9 nil "" " "))')
                  + LINK1 + MIGRATE
                  + chk("result_migrated", '(= (zwt-rm-mrec "result") "migrated")')
                  + chk("gpm_manual", '(and (ct-room-get %s "gpm_manual") (equal (ct-room-get %s "gpm") 9.9 1e-9))' % (HV, HV))
                  + chk("pipe_off", '(not (ct-room-get %s "pipe_en"))' % HV)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_min_dia",
        "doc": "pipe 25mm stored for 3.2 gpm (the table gives 20mm): Min Dia set to 25mm, size kept, unit mm",
        "setup": [],
        "input": (MAKE_RECT
                  + step("hvac_tag", '(setq zwt-rm-t1 (zwt-rm-hv 2500.0 2000.0 "0" 3.2 "25mm" "" " "))')
                  + LINK1 + MIGRATE
                  + chk("min_idx_25mm", '(= (ct-room-get %s "pipe_min_idx") (vl-position "25mm" (ct-pipe-size-labels "mm")))' % HV)
                  + chk("size_kept", '(= (ct-room-get %s "pipe_size") "25mm")' % HV)
                  + chk("unit_mm", '(= (ct-room-get %s "pipe_unit") "mm")' % HV)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_constant_text",
        "doc": "constant text kept: single-line tag with LVL 2, multi-line tag with NOTE A",
        "setup": [],
        "input": (MAKE_RECT
                  + step("hvac_tag", '(setq zwt-rm-t1 (zwt-rm-hv 2500.0 2000.0 "0" 3.2 "20mm" "LVL 2" " "))')
                  + LINK1
                  + step("rect2", "(setq zwt-rm-r2 (zwt-rm-mkdet 10000.0 0.0 5000.0 4000.0) zwt-rm-e2 (caddr zwt-rm-r2))")
                  + step("hvac_tag2", r'(setq zwt-rm-t2 (zwt-rm-hv 12500.0 2000.0 "0" 3.2 "20mm" "NOTE A" "\\P"))')
                  + step("link2", "(ct-bndry-link zwt-rm-t2 zwt-rm-e2)")
                  + MIGRATE
                  + chk("both_migrated", '(= (ct-room-get (rm-mig-report zwt-rm-res) "migrated") 2)')
                  + chk("single_line_extra", '(and (= (ct-room-get (ct-view-data zwt-rm-t1) "extra") "LVL 2") '
                                             '(not (ct-room-get (ct-view-data zwt-rm-t1) "multiline")))')
                  + chk("multi_line_extra", '(and (= (ct-room-get (ct-view-data zwt-rm-t2) "extra") "NOTE A") '
                                            '(ct-room-get (ct-view-data zwt-rm-t2) "multiline"))')
                  + chk("view_text_matches", VIEW_TEXT_OK)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_unlinked",
        "doc": "an HVAC tag with no boundary link is listed in unlinked and left unchanged; no room is made",
        "setup": [],
        "input": (MAKE_RECT + HV_TAG + MIGRATE
                  + chk("unlinked_listed", '(equal (ct-room-get zwt-rm-res "unlinked") (list zwt-rm-t1))')
                  + chk("no_rooms", '(null (ct-room-get zwt-rm-res "rooms"))')
                  + chk("tag_still_old", STILL_OLD)
                  + chk("no_room", "(not (ct-room-p zwt-rm-e))")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_existing_room",
        "doc": "an HVAC tag Office#1 linked to the existing Rooms room Office#1 (AREA tag only, no HVAC section): "
               "it joins the room as its HVAC view and the room gets an HVAC section",
        "setup": [],
        "input": (MAKE_ROOM
                  + chk("no_hvac_before", "(null %s)" % HV)
                  + HV_TAG + LINK1 + MIGRATE
                  + chk("result_migrated", '(= (zwt-rm-mrec "result") "migrated")')
                  + chk("joined_as_view", IS_VIEW)
                  + chk("two_views", "(= (length (ct-room-views zwt-rm-e)) 2)")
                  + chk("hvac_section_added", '(and %s (equal (ct-room-get %s "gpm") 3.2 1e-9))' % (HV, HV))
                  + chk("view_text_matches", VIEW_TEXT_OK)
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "report_unchanged",
        "doc": "Report: the linked tag would migrate; nothing changes (no room data, tag text and XDATA unchanged)",
        "setup": [],
        "input": (MAKE_RECT + HV_TAG + LINK1
                  + step("text_before", "(setq zwt-rm-tx (ct-tag-raw-text zwt-rm-t1))")
                  + step("report", '(setq zwt-rm-res (rm-mig-run "report"))')
                  + chk("would_migrate", '(= (zwt-rm-mrec "result") "would_migrate")')
                  + chk("no_room", "(not (ct-room-p zwt-rm-e))")
                  + chk("tag_unchanged", '(and %s (= (ct-tag-raw-text zwt-rm-t1) zwt-rm-tx))' % STILL_OLD)
                  + chk("report_counts", '(= (ct-room-get (rm-mig-report zwt-rm-res) "would_migrate") 1)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "migrate_locked",
        "doc": "HVAC tag on a locked layer: stopped (locked) in Report and Migrate, no room data, the tag unchanged",
        "setup": [],
        "input": (MAKE_RECT
                  + step("layer", '(zwt-layer "ZWT_LK" 1 nil)')
                  + step("hvac_tag", '(setq zwt-rm-t1 (zwt-rm-hv 2500.0 2000.0 "ZWT_LK" 3.2 "20mm" "" " "))')
                  + LINK1
                  + step("lock", '(zwt-layer "ZWT_LK" 1 T)')
                  + step("report", '(setq zwt-rm-res (rm-mig-run "report"))')
                  + chk("report_sees_locked", '(= (zwt-rm-mrec "reason") "locked")')
                  + MIGRATE
                  + chk("result_stopped_locked", '(and (= (zwt-rm-mrec "result") "stopped") (= (zwt-rm-mrec "reason") "locked"))')
                  + chk("no_room", "(not (ct-room-p zwt-rm-e))")
                  + chk("tag_unchanged", STILL_OLD)
                  + step("unlock", '(zwt-layer "ZWT_LK" 1 nil)')
                  + CLEAN),
        "expect": {},
    },
]


# --------------------------------------------------------------------------
# Floors and ROOMSMASS (plan docs/plans/rooms-floor-mass-plan.md)
# --------------------------------------------------------------------------

def room_at(var, x, floor=""):
    """New room (rm-new-room) on floor at x; zwt-<var>-e = its boundary, zwt-<var>-rec = undo record."""
    return (step(var + "_floor", '(setq *rm-floor* "%s")' % floor)
            + step(var, "(setq zwt-%s-r (zwt-rm-mkdet %s 0.0 5000.0 4000.0) zwt-%s-e (caddr zwt-%s-r) "
                        "zwt-%s-rec (rm-new-room zwt-%s-r nil))" % (var, x, var, var, var, var)))


def area_text(var):
    """Stored text of the AREA view of room zwt-<var>-e (match it with vl-string-search:
    in wcmatch "#" is any digit)."""
    return '(ct-tag-raw-text (ct-room-view zwt-%s-e "AREA"))' % var


CASES += [
    {
        "id": "floor_roundtrip",
        "doc": "floor GF round-trips (ROOM_DATA v4); a v2 header parses with floor \"\"; view showFloor round-trips",
        "setup": [],
        "input": (step("build", '(setq zwt-rm-d (ct-room-put %s "floor" "GF"))' % NEW_DATA)
                  + chk("roundtrip_equal", "(equal %s (zwt-rm-v4 zwt-rm-d) 1e-9)" % ROUND)
                  + chk("version_4", "(equal (cadr (ct-room-xdata zwt-rm-d)) (quote (1070 . 4)))")
                  + chk("v2_floor_empty", '(= (ct-room-floor (ct-room-parse (quote ((1070 . 2) (1000 . "A#1") '
                                          '(1000 . "A") (1040 . 5.0) (1040 . 5.0))))) "")')
                  + chk("v2_area", '(equal (ct-room-get (ct-room-parse (quote ((1070 . 2) (1000 . "A#1") '
                                   '(1000 . "A") (1040 . 5.0) (1040 . 6.0)))) "area") 6.0 1e-9)')
                  + chk("view_show_floor", '(ct-room-get (ct-view-parse (cdr (ct-view-xdata "AREA" nil "" T T))) "show_floor")')
                  + chk("old_view_no_floor", '(null (ct-room-get (ct-view-parse (quote ((1000 . "AREA") (1070 . 0) '
                                             '(1000 . "") (1070 . 1)))) "show_floor"))')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "floor_prefix",
        "doc": "floor GF + Floor prefix on: AREA tag reads GF-Office#1; prefix off or unassigned floor: Office#1",
        "setup": [],
        "input": (step("prefix_on", '(setq *rm-show-floor* "1")')
                  + room_at("a", "0.0", "GF")
                  + chk("a_named", '(= (ct-room-name zwt-a-e) "Office#1")')
                  + chk("a_floor", '(= (ct-room-floor (ct-room-data zwt-a-e)) "GF")')
                  + chk("a_prefixed", '(eq (vl-string-search "GF-Office#1" %s) 0)' % area_text("a"))
                  + room_at("b", "10000.0", "")
                  + chk("b_no_prefix", '(eq (vl-string-search "Office#1" %s) 0)' % area_text("b"))
                  + step("prefix_off", '(setq *rm-show-floor* "0")')
                  + room_at("c", "20000.0", "GF")
                  + chk("c_no_prefix", '(eq (vl-string-search "Office#2" %s) 0)' % area_text("c"))
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "floor_numbering",
        "doc": "numbering per floor: GF Office#1, #2; floor 01 starts at 1; start number on 01 only; "
               "two Office#1 on different floors are not duplicates, on one floor they are",
        "setup": [],
        "input": (room_at("a", "0.0", "GF") + room_at("b", "10000.0", "GF")
                  + chk("gf_numbers", '(and (= (ct-room-name zwt-a-e) "Office#1") (= (ct-room-name zwt-b-e) "Office#2"))')
                  + chk("gf_next_3", '(= (rm-next-num "GF" "Office") 3)')
                  + chk("gf_any_case", '(= (rm-next-num "gf" "Office") 3)')
                  + chk("f01_next_1", '(= (rm-next-num "01" "Office") 1)')
                  + room_at("c", "20000.0", "01")
                  + chk("c_named_1", '(= (ct-room-name zwt-c-e) "Office#1")')
                  + chk("clean_check", "(= (rm-check-all) 0)")
                  + chk("start_01", '(rm-start-num-set "01" "Office" 5)')
                  + chk("start_01_only", '(and (= (rm-next-num "01" "Office") 5) (= (rm-next-num "GF" "Office") 3) '
                                         '(= (rm-next-num "" "Office") 1))')
                  + room_at("d", "30000.0", "01")
                  + chk("d_named_5", '(and (= (ct-room-name zwt-d-e) "Office#5") (= (rm-start-num-get "01" "Office") 6))')
                  + chk("start_cleared", '(rm-start-num-set "01" "Office" nil)')
                  + step("dup_same_floor", '(rm-room-save zwt-d-e (ct-room-put (ct-room-data zwt-d-e) "name" "Office#1"))')
                  + chk("dup_found", "(= (rm-check-all) 1)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "mass_floor_unassigned",
        "doc": "ROOMSMASS floor B1 with 'only rooms with no floor': the two unassigned rooms get B1, the GF room keeps GF",
        "setup": [],
        "input": (room_at("a", "0.0", "") + room_at("b", "10000.0", "") + room_at("c", "20000.0", "GF")
                  + step("spec", '(setq zwt-spec (list (cons "floor" "B1") (cons "floor_only_unassigned" T)))')
                  + step("run", "(setq zwt-cnt (rm-mass-run (list zwt-a-e zwt-b-e zwt-c-e) zwt-spec))")
                  + chk("counts", "(equal zwt-cnt (quote (2 1 0 0)))")
                  + chk("a_b1", '(= (ct-room-floor (ct-room-data zwt-a-e)) "B1")')
                  + chk("b_b1", '(= (ct-room-floor (ct-room-data zwt-b-e)) "B1")')
                  + chk("c_gf", '(= (ct-room-floor (ct-room-data zwt-c-e)) "GF")')
                  + step("spec_all", '(setq zwt-spec (list (cons "floor" "02") (cons "floor_only_unassigned" nil)))')
                  + step("run_all", "(rm-mass-run (list zwt-c-e) zwt-spec)")
                  + chk("c_02", '(= (ct-room-floor (ct-room-data zwt-c-e)) "02")')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "mass_swap_tags",
        "doc": "room with only an HVAC tag: tags (Area on, HVAC off) -> HVAC tag erased, AREA tag added, HVAC data kept",
        "setup": [],
        "input": (step("hvac_only", '(setq *rm-show-area-v* "0" *rm-show-hvac-v* "1")')
                  + room_at("a", "0.0", "")
                  + step("hv_tag", '(setq zwt-hv (ct-room-view zwt-a-e "HVAC"))')
                  + chk("has_hvac_tag", "(and zwt-hv (null (ct-room-view zwt-a-e \"AREA\")))")
                  + step("apply", '(setq zwt-res (rm-mass-apply zwt-a-e (list (cons "tags" (list T nil nil)))))')
                  + chk("changed", '(and (= (car zwt-res) "changed") (= (nth 2 zwt-res) 1) (= (nth 3 zwt-res) 1))')
                  + chk("hvac_tag_erased", "(null (entget zwt-hv))")
                  + chk("area_tag_added", '(and (ct-room-view zwt-a-e "AREA") (null (ct-room-view zwt-a-e "HVAC")))')
                  + chk("hvac_data_kept", '(ct-room-get (ct-room-data zwt-a-e) "hvac")')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "mass_hvac_values",
        "doc": "ROOMSMASS GPM 12.5 -> manual 12.5 on the tag; Recompute -> 3.2 again; ton factor 10 -> 4.8",
        "setup": [],
        "input": (step("hvac_tag", '(setq *rm-show-hvac-v* "1")')
                  + room_at("a", "0.0", "")
                  + step("gpm", '(rm-mass-apply zwt-a-e (list (cons "gpm" 12.5)))')
                  + step("hv", '(setq zwt-hv (ct-room-get (ct-room-data zwt-a-e) "hvac"))')
                  + chk("gpm_manual", '(and (ct-room-get zwt-hv "gpm_manual") (equal (ct-room-get zwt-hv "gpm") 12.5 1e-9))')
                  + chk("tag_12_5", '(wcmatch (ct-tag-raw-text (ct-room-view zwt-a-e "HVAC")) "*12.5*")')
                  + step("recompute", '(rm-mass-apply zwt-a-e (list (cons "gpm" (quote RECOMPUTE))))')
                  + step("hv2", '(setq zwt-hv (ct-room-get (ct-room-data zwt-a-e) "hvac"))')
                  + chk("gpm_auto", '(and (not (ct-room-get zwt-hv "gpm_manual")) (equal (ct-room-get zwt-hv "gpm") 3.2 1e-9))')
                  + step("ton", '(rm-mass-apply zwt-a-e (list (cons "ton_factor" 10.0)))')
                  + chk("gpm_4_8", '(equal (ct-room-get (ct-room-get (ct-room-data zwt-a-e) "hvac") "gpm") 4.8 1e-9)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "mass_section_rules",
        "doc": "HVAC data off while the HVAC tag stays: skipped, nothing changed; with the HVAC tag unticked: section removed. "
               "Type Clinic keeps the number; unchanged spec reports unchanged",
        "setup": [],
        "input": (step("hvac_tag", '(setq *rm-show-hvac-v* "1")')
                  + room_at("a", "0.0", "")
                  + step("before", "(setq zwt-d (ct-room-data zwt-a-e))")
                  + step("off", '(setq zwt-res (rm-mass-apply zwt-a-e (list (cons "hvac_en" nil))))')
                  + chk("skipped", '(and (= (car zwt-res) "skipped") (= (cadr zwt-res) "hvac_tag_shown"))')
                  + chk("unchanged_data", "(equal (ct-room-data zwt-a-e) zwt-d 1e-9)")
                  + step("off_untag", '(setq zwt-res (rm-mass-apply zwt-a-e (list (cons "hvac_en" nil) (cons "tags" (list T nil nil)))))')
                  + chk("section_off", '(and (= (car zwt-res) "changed") (null (ct-room-get (ct-room-data zwt-a-e) "hvac")))')
                  + step("type", '(rm-mass-apply zwt-a-e (list (cons "type" "Clinic")))')
                  + chk("clinic_1", '(and (= (ct-room-name zwt-a-e) "Clinic#1") (= (ct-room-get (ct-room-data zwt-a-e) "type") "Clinic"))')
                  + chk("tag_renamed", '(eq (vl-string-search "Clinic#1" %s) 0)' % area_text("a"))
                  + step("same", '(setq zwt-res (rm-mass-apply zwt-a-e (list (cons "type" "Clinic"))))')
                  + chk("unchanged", '(= (car zwt-res) "unchanged")')
                  + CLEAN),
        "expect": {},
    },
]


# --------------------------------------------------------------------------
# Dialog defaults saved per drawing (rm-dlg-settings-save / -load)
# --------------------------------------------------------------------------

CLEAR_DLG = step("clear_dlg", '(foreach e *rm-dlg-settings* (vl-catch-all-apply (quote vlax-ldata-delete) '
                              '(list "CT_ROOMS" (strcat "dlg_" (car e)))))')

CASES += [
    {
        "id": "dialog_settings_per_drawing",
        "doc": "saved dialog defaults come back after the session values change; a missing key keeps the "
               "session value; a bad stored value is ignored",
        "setup": [],
        "input": (CLEAR_DLG
                  + step("none_saved", '(setq zwt-n (rm-dlg-settings-load))')
                  + chk("nothing_loaded", "(= zwt-n 0)")
                  + chk("session_kept", '(= *rm-rtype* "Office")')
                  + step("values", '(setq *rm-rtype* "Clinic" *rm-floor* "GF" *rm-height* 300.0 *rm-show-hvac-v* "1" '
                                   '*rm-ton-factor* 12.0 *rm-pipe-min-idx* 2 *rm-hazard* "Extra" *rm-layer-area* "0" '
                                   '*rm-extra* "' + 'L' * 200 + '")')
                  + chk("long_extra_saved", "(rm-dlg-settings-save)")
                  + step("reload_long", '(progn (setq *rm-extra* "") (rm-dlg-settings-load))')
                  + chk("long_extra_back", "(= (strlen *rm-extra*) 200)")
                  + chk("saved", "(rm-dlg-settings-save)")
                  + step("change", '(setq *rm-rtype* "Cafe" *rm-floor* "" *rm-height* 100.0 *rm-show-hvac-v* "0" '
                                   '*rm-ton-factor* 15.0 *rm-pipe-min-idx* 0 *rm-hazard* "Light" *rm-layer-area* "<Current>")')
                  + step("load", '(setq zwt-n (rm-dlg-settings-load))')
                  + chk("all_loaded", "(and (= zwt-n (length *rm-dlg-settings*)) (= *rm-dlg-loaded* zwt-n))")
                  + chk("restored", '(and (= *rm-rtype* "Clinic") (= *rm-floor* "GF") (equal *rm-height* 300.0 1e-9) '
                                    '(= *rm-show-hvac-v* "1") (equal *rm-ton-factor* 12.0 1e-9) (= *rm-pipe-min-idx* 2) '
                                    '(= *rm-hazard* "Extra") (= *rm-layer-area* "0"))')
                  + step("bad_pair", '(progn (vlax-ldata-put "CT_ROOMS" "dlg_cov_area" -1.0) '
                                     '(setq *rm-cov-area* 9.3 *rm-cov-str* "9.3") (rm-dlg-settings-load))')
                  + chk("pair_kept_together", '(and (equal *rm-cov-area* 9.3 1e-9) (= *rm-cov-str* "9.3"))')
                  + step("bad_and_missing", '(progn (vlax-ldata-put "CT_ROOMS" "dlg_hazard" "Huge") '
                                            '(vlax-ldata-put "CT_ROOMS" "dlg_height" -5.0) '
                                            '(vlax-ldata-delete "CT_ROOMS" "dlg_floor") '
                                            '(setq *rm-hazard* "Ordinary" *rm-height* 250.0 *rm-floor* "B1"))')
                  + step("load2", "(rm-dlg-settings-load)")
                  + chk("bad_ignored", '(and (= *rm-hazard* "Ordinary") (equal *rm-height* 250.0 1e-9))')
                  + chk("missing_kept", '(= *rm-floor* "B1")')
                  + CLEAR_DLG
                  + CLEAN),
        "expect": {},
    },
    # Cmd at the ROOMS pick prompt (rm-pick-loop through ZWTRMPICK): a room is
    # picked, Cmd draws a LINE (U refused: it would undo the LINE), back at the
    # prompt the one-step Undo still removes the room, Enter ends the loop
    {
        "id": "pick_cmd",
        "doc": "ROOMS pick loop: pick a room, Cmd LINE (U refused), back, Undo still removes the room and its tag",
        # last: an untouched LINE as the harness source (CLEAN erases the rectangle)
        "setup": ["(setq zwt-rm-r (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) zwt-rm-e (caddr zwt-rm-r))",
                  '(entmake (quote ((0 . "LINE") (8 . "0") (10 0.0 -1000.0 0.0) (11 1.0 -1000.0 0.0))))'],
        "input": ("ZWTRMPICK\n2500,2000\nCmd\n_.LINE\n6000,0\n7000,0\n\nU\n\nUndo\n\n"
                  + chk("counts_1_0_1", "(equal zwt-rm-counts (list 1 0 1))")
                  # the pick traced its own outline (zwt-rm-e has no room data, so it isn't
                  # reused); Undo erased it, so no room outline may be left
                  + chk("no_room_left", "(null (ssget \"_X\" (quote ((-3 (\"ROOM_DATA\"))))))")
                  + chk("no_view_left", "(null (ssget \"_X\" (quote ((-3 (\"ROOMVIEW_DATA\"))))))")
                  + chk("line_kept", "(ssget \"_X\" (quote ((0 . \"LINE\") (10 6000.0 0.0 0.0))))")
                  + CLEAN),
        "expect": {},
    },
]

# --------------------------------------------------------------------------
# Room IDs (ROOM_DATA v4, docs/plans/rooms-sync-plan.md step 2)
# --------------------------------------------------------------------------

# ROOM_DATA v3 (no id) of a 20 m2 Office#9 with no sections
V3_XDATA = ('(list "ROOM_DATA" (cons 1070 3) (cons 1000 "Office#9") (cons 1000 "Office") (cons 1000 "") '
            '(cons 1040 20e6) (cons 1040 20.0))')
ID_OF = '(ct-room-id (ct-room-data %s))'

CASES += [
    {
        "id": "room_id_new",
        "doc": "a new room gets a 38-char GUID id, not synced; a write without an id key keeps it; v4 round-trips id + synced",
        "setup": [],
        "input": (MAKE_ROOM
                  + step("id", "(setq zwt-rm-id %s)" % (ID_OF % "zwt-rm-e"))
                  + chk("guid_38", '(and (= (strlen zwt-rm-id) 38) (= (substr zwt-rm-id 1 1) "{"))')
                  + chk("not_synced", "(not (ct-room-synced-p (ct-room-data zwt-rm-e)))")
                  + step("rewrite", "(ct-room-write zwt-rm-e %s)" % NEW_DATA)
                  + chk("id_kept", "(= %s zwt-rm-id)" % (ID_OF % "zwt-rm-e"))
                  + step("build", '(setq zwt-rm-d (ct-room-put (ct-room-put %s "id" "{X}") "synced" T))' % NEW_DATA)
                  + chk("v4_roundtrip", "(equal %s zwt-rm-d 1e-9)" % ROUND)
                  + chk("v3_parses_no_id", '(= (ct-room-id (ct-room-parse (cdr %s))) "")' % V3_XDATA)
                  + chk("given_id_written", '(and (ct-room-write zwt-rm-e (ct-room-put %s "id" "{GIVEN}")) '
                                            '(= %s "{GIVEN}"))' % (NEW_DATA, ID_OF % "zwt-rm-e"))
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "room_id_v3_refresh",
        "doc": "a v3 room (no id): ROOMSCHECK reports missing_id, rm-refresh-room gives it an id and the check is clean",
        "setup": [],
        "input": (step("fixture", "(setq zwt-rm-r (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0) zwt-rm-e (caddr zwt-rm-r))")
                  + step("v3", "(ct-replace-xdata-app zwt-rm-e %s)" % V3_XDATA)
                  + chk("no_id", '(= %s "")' % (ID_OF % "zwt-rm-e"))
                  + chk("missing_found", "(= (rm-check-all) 1)")
                  + step("refresh", "(setq zwt-rm-res (rm-refresh-room zwt-rm-e nil))")
                  + chk("result_updated", '(= zwt-rm-res "updated")')
                  + chk("id_given", '(= (strlen %s) 38)' % (ID_OF % "zwt-rm-e"))
                  + chk("version_4", "(equal (car (ct-xdata-items zwt-rm-e \"ROOM_DATA\")) (quote (1070 . 4)))")
                  + chk("clean_after", "(= (rm-check-all) 0)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "room_id_duplicate",
        "doc": "a COPY of a synced room boundary has the same id: duplicate_id on the copy; refresh re-issues the copy's id "
               "and makes it local; the original keeps its id and stays synced",
        "setup": [],
        "input": (MAKE_ROOM
                  + step("synced", '(ct-room-write zwt-rm-e (ct-room-put (ct-room-data zwt-rm-e) "synced" T))')
                  + step("id", "(setq zwt-rm-id %s)" % (ID_OF % "zwt-rm-e"))
                  + step("copy", "(setq zwt-rm-c (vlax-vla-object->ename (vla-copy (vlax-ename->vla-object zwt-rm-e))))")
                  + chk("copy_same_id", "(= %s zwt-rm-id)" % (ID_OF % "zwt-rm-c"))
                  + chk("dups_is_copy", "(equal (rm-id-dups (ct-room-all T)) (list zwt-rm-c))")
                  + chk("dup_found", "(>= (rm-check-all) 1)")
                  + step("refresh", "(rm-refresh-room zwt-rm-c (rm-id-dups (ct-room-all T)))")
                  + chk("copy_new_id", "(and (/= %s zwt-rm-id) (= (strlen %s) 38))" % (ID_OF % "zwt-rm-c", ID_OF % "zwt-rm-c"))
                  + chk("copy_local", "(not (ct-room-synced-p (ct-room-data zwt-rm-c)))")
                  + chk("orig_kept", "(= %s zwt-rm-id)" % (ID_OF % "zwt-rm-e"))
                  + chk("orig_synced", "(ct-room-synced-p (ct-room-data zwt-rm-e))")
                  + chk("no_dups", "(null (rm-id-dups (ct-room-all T)))")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "room_id_dup_after_move",
        "doc": "room COPYed, then moved onto a newer outline (UPdate, rm-room-move): the moved room with tags keeps the id, "
               "the older tagless copy is the duplicate",
        "setup": [],
        "input": (MAKE_ROOM
                  + step("id", "(setq zwt-rm-id %s)" % (ID_OF % "zwt-rm-e"))
                  + step("copy", "(setq zwt-rm-c (vlax-vla-object->ename (vla-copy (vlax-ename->vla-object zwt-rm-e))))")
                  + step("new_outline", "(setq zwt-rm-n (caddr (zwt-rm-mkdet 0.0 0.0 6000.0 4000.0)))")
                  + chk("moved", "(rm-room-move zwt-rm-e zwt-rm-n (ct-room-data zwt-rm-e))")
                  + chk("moved_keeps_id", "(= %s zwt-rm-id)" % (ID_OF % "zwt-rm-n"))
                  + chk("dups_is_copy", "(equal (rm-id-dups (ct-room-all T)) (list zwt-rm-c))")
                  + CLEAN),
        "expect": {},
    },
]

# --------------------------------------------------------------------------
# ROOMSSYNC (docs/plans/rooms-sync-plan.md step 3). Masters are built in the
# test drawing with fixed room IDs, written with -WBLOCK * to the temp folder,
# then erased (zwt-rm-clean) so the drawing plays the discipline drawing.
# --------------------------------------------------------------------------

CNT = '(ct-room-get zwt-rm-res "%s")'


def master_path(name):
    """LISP expression: temp path of master DWG name (one file per case, so a file
    still locked by an earlier read is never rewritten)."""
    return '(strcat (getvar "TEMPPREFIX") "zwt_rm_%s.dwg")' % name


def master1(path):
    """Master 1 at path: A, B on GF (5000 wide = 20 m2), C on 1F."""
    return (step("m1_rooms", '(progn (zwt-rm-mk 0.0 5000.0 "GF" "{A}") (zwt-rm-mk 6000.0 5000.0 "GF" "{B}") '
                             '(zwt-rm-mk 12000.0 5000.0 "1F" "{C}"))')
            + chk("m1_written", "(zwt-rm-wblock %s)" % path)
            + step("m1_clean", "(zwt-rm-clean)"))


def master2(path):
    """Master 2 at path: A becomes an L of 6 vertices (25 m2), B unchanged, C gone."""
    return (step("m2_a", '(progn (setq *rm-floor* "GF") (setq zwt-m2-r (rm-new-room (zwt-rm-mkpts (list (list 0.0 0.0) '
                         '(list 7500.0 0.0) (list 7500.0 4000.0) (list 2500.0 4000.0) (list 2500.0 2000.0) (list 0.0 2000.0))) nil)) '
                         '(ct-room-write (cadr zwt-m2-r) (ct-room-put (ct-room-data (cadr zwt-m2-r)) "id" "{A}")))')
            + step("m2_b", '(zwt-rm-mk 6000.0 5000.0 "GF" "{B}")')
            + chk("m2_written", "(zwt-rm-wblock %s)" % path)
            + step("m2_clean", "(zwt-rm-clean)"))

# master files of sync_update_delete (the other cases use master_path(<case>) inline)
MA = master_path("upd1")
MB = master_path("upd2")

CASES += [
    {
        "id": "sync_paths",
        "doc": "ct-sync-rel-path / ct-sync-join: sibling folder, same folder, UNC share, other drive",
        "setup": [],
        "input": (chk("rel_sibling", r'(= (ct-sync-rel-path "C:\\p\\hvac\\" "C:\\p\\rooms\\m.dwg") "..\\rooms\\m.dwg")')
                  + chk("rel_same", r'(= (ct-sync-rel-path "C:\\p\\" "c:\\P\\m.dwg") "m.dwg")')
                  + chk("rel_other_drive", r'(= (ct-sync-rel-path "C:\\p\\" "D:\\p\\m.dwg") "")')
                  + chk("join_up", r'(= (strcase (ct-sync-join "C:\\p\\hvac\\" "..\\rooms\\m.dwg")) "C:\\P\\ROOMS\\M.DWG")')
                  + chk("join_unc", r'(= (ct-sync-join "\\\\PC\\S\\a\\" "..\\b\\m.dwg") "\\\\PC\\S\\b\\m.dwg")')
                  + chk("rel_unc", r'(= (ct-sync-rel-path "\\\\PC\\S\\a\\" "\\\\PC\\S\\b\\m.dwg") "..\\b\\m.dwg")')),
        "expect": {},
    },
    {
        "id": "sync_create",
        "doc": "first sync of floor GF: copies of A and B made (synced, same ID / area, no tags, made mark, "
               "no master tag links); C (1F) not copied; state saved; a second sync changes nothing",
        "setup": [],
        "input": (master1(master_path("create"))
                  + step("sync", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF") T "no" "no"))' % master_path("create"))
                  + chk("created_2", "(= %s 2)" % (CNT % "created"))
                  + step("ab", '(setq zwt-a-e (zwt-rm-by-id "{A}") zwt-b-e (zwt-rm-by-id "{B}"))')
                  + chk("a_b_here", "(and zwt-a-e zwt-b-e)")
                  + chk("c_not_here", '(null (zwt-rm-by-id "{C}"))')
                  + chk("a_synced", "(ct-room-synced-p (ct-room-data zwt-a-e))")
                  + chk("a_area_20", '(equal (ct-room-get (ct-room-data zwt-a-e) "area") 20.0 1e-9)')
                  + chk("a_no_tags", "(null (ct-room-views zwt-a-e))")
                  + chk("a_made", "(ct-bndry-made-p zwt-a-e)")
                  + chk("a_no_master_links", '(null (assoc 1005 (ct-xdata-items zwt-a-e "BNDRYTAGS_DATA")))')
                  + chk("state_floors", '(equal (ct-room-get (ct-sync-state) "floors") (list "GF"))')
                  + chk("state_path", '(= (strcase (ct-sync-master-path (ct-sync-state))) (strcase %s))' % master_path("create"))
                  + step("again", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF") nil "no" "no"))' % master_path("create"))
                  + chk("again_unchanged_2", "(and (= %s 2) (= %s 0) (= %s 0))"
                        % (CNT % "unchanged", CNT % "created", CNT % "updated"))
                  + chk("still_2_rooms", "(= (length (ct-room-all T)) 2)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_update_delete",
        "doc": "copy of A with a local AREA tag: master 2 turns A into a 6-vertex L (25 m2) -> updated in place (same "
               "handle, 6 vertices, tag text rewritten, tag still linked, tag now outside listed); C gone from the "
               "master: kept on No, deleted on Yes",
        "setup": [],
        "input": (master1(MA) + master2(MB)
                  + step("sync1", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF" "1F") T "no" "no"))' % MA)
                  + chk("created_3", "(= %s 3)" % (CNT % "created"))
                  + step("a", '(setq zwt-a-e (zwt-rm-by-id "{A}") zwt-a-h (cdr (assoc 5 (entget zwt-a-e))))')
                  + step("tag", '(setq zwt-a-t (car (rm-views-place zwt-a-e (ct-room-data zwt-a-e) '
                                '(list 1000.0 3000.0 0.0) (list "AREA"))))')
                  + chk("tag_linked", "(equal (ct-room-of zwt-a-t) zwt-a-e)")
                  + step("sync2_no", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF" "1F") nil "no" "no"))' % MB)
                  + chk("updated_1", "(and (= %s 1) (= %s 1) (= %s 1))"
                        % (CNT % "updated", CNT % "unchanged", CNT % "kept"))
                  + chk("same_handle", '(= (cdr (assoc 5 (entget (zwt-rm-by-id "{A}")))) zwt-a-h)')
                  + chk("six_vertices", "(= (cdr (assoc 90 (entget zwt-a-e))) 6)")
                  + chk("area_25", '(equal (ct-room-get (ct-room-data zwt-a-e) "area") 25.0 1e-9)')
                  + chk("tag_still_linked", "(equal (ct-room-of zwt-a-t) zwt-a-e)")
                  + chk("tag_text_25", '(vl-string-search "25" (ct-tag-raw-text zwt-a-t))')
                  + chk("tag_outside_1", "(= %s 1)" % (CNT % "tags_outside"))
                  + chk("c_kept", '(zwt-rm-by-id "{C}")')
                  + step("sync2_yes", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF" "1F") nil "no" "yes"))' % MB)
                  + chk("deleted_1", "(= %s 1)" % (CNT % "deleted"))
                  + chk("c_gone", '(null (zwt-rm-by-id "{C}"))')
                  + chk("two_left", "(= (length (ct-room-all T)) 2)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_adopt",
        "doc": "first sync with a local GF Office#1 (same floor + name as master A, own tag): adopted on Yes, keeps its "
               "handle and tag, gets A's ID and synced flag; no extra copy of A",
        "setup": [],
        "input": (master1(master_path("adopt"))
                  + step("local", '(progn (setq *rm-floor* "GF") '
                                  '(setq zwt-l-e (cadr (rm-new-room (zwt-rm-mkdet 0.0 10000.0 5000.0 4000.0) nil))))')
                  + chk("local_name", '(= (ct-room-full-name (ct-room-data zwt-l-e)) "GF-Office#1")')
                  + step("sync", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF") T "yes" "no"))' % master_path("adopt"))
                  + chk("adopted_1", "(and (= %s 1) (= %s 1))" % (CNT % "adopted", CNT % "created"))
                  + chk("local_is_a", '(equal (zwt-rm-by-id "{A}") zwt-l-e)')
                  + chk("local_synced", "(ct-room-synced-p (ct-room-data zwt-l-e))")
                  + chk("local_tag_kept", "(= (length (ct-room-views zwt-l-e)) 1)")
                  + chk("two_rooms", "(= (length (ct-room-all T)) 2)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_master_no_id",
        "doc": "a master room without an ID (ROOM_DATA v3): rm-sync-apply returns master_no_id and copies nothing",
        "setup": [],
        "input": (step("v3", "(ct-replace-xdata-app (caddr (zwt-rm-mkdet 0.0 0.0 5000.0 4000.0)) %s)" % V3_XDATA)
                  + chk("m_written", "(zwt-rm-wblock %s)" % master_path("noid"))
                  + step("clean", "(zwt-rm-clean)")
                  + step("sync", '(setq zwt-rm-res (zwt-rm-sync %s (list "") T "no" "no"))' % master_path("noid"))
                  + chk("no_id_result", '(= zwt-rm-res "master_no_id")')
                  + chk("nothing_copied", "(null (ct-room-all T))")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_cmd",
        "doc": "ROOMSSYNC command with a saved state: Enter at [Master/Floors/Sync] syncs GF from master 1",
        "setup": [],
        "input": (master1(master_path("cmd"))
                  + step("state", '(rm-sync-save-state %s (list "GF") "file")' % master_path("cmd"))
                  + "ROOMSSYNC\n\n"
                  + chk("a_b_here", '(and (zwt-rm-by-id "{A}") (zwt-rm-by-id "{B}") (null (zwt-rm-by-id "{C}")))')
                  + chk("no_tmp_left", "(= (length (ct-room-all T)) 2)")
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_id_clash",
        "doc": "a local room (not synced) already has master room A's ID and adoption is declined: A is skipped and "
               "listed, the local room is untouched, B is created",
        "setup": [],
        "input": (master1(master_path("clash"))
                  + step("local", '(setq zwt-l-e (zwt-rm-mk 0.0 5000.0 "B1" "{A}"))')
                  + step("sync", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF") T "no" "no"))' % master_path("clash"))
                  + chk("skipped_1", "(and (= %s 1) (= %s 1))" % (CNT % "skipped", CNT % "created"))
                  + chk("local_untouched", '(and (not (ct-room-synced-p (ct-room-data zwt-l-e))) '
                                           '(= (ct-room-floor (ct-room-data zwt-l-e)) "B1"))')
                  + chk("one_with_a", '(= 1 (length (vl-remove-if-not (quote (lambda (b) (= (ct-room-id (ct-room-data b)) "{A}"))) '
                                      '(ct-room-all T))))')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_locked_layer",
        "doc": "the synced copies' layer is locked: a resync from master 2 still updates A (unlocked for the sync) and "
               "the layer is locked again afterwards",
        "setup": [],
        "input": (master1(master_path("lock1")) + master2(master_path("lock2"))
                  + step("sync1", '(zwt-rm-sync %s (list "GF") T "no" "no")' % master_path("lock1"))
                  + step("lock", '(progn (command "_.-LAYER" "_N" "ZWT_RM_LOCK" "") '
                                 '(foreach b (ct-room-all T) (entmod (subst (cons 8 "ZWT_RM_LOCK") (assoc 8 (entget b)) (entget b)))) '
                                 '(command "_.-LAYER" "_LO" "ZWT_RM_LOCK" ""))')
                  + chk("locked_before", '(= 4 (logand 4 (cdr (assoc 70 (tblsearch "LAYER" "ZWT_RM_LOCK")))))')
                  + step("sync2", '(setq zwt-rm-res (zwt-rm-sync %s (list "GF") nil "no" "no"))' % master_path("lock2"))
                  + chk("updated_a", "(and (= %s 2) (= %s 0))" % (CNT % "updated", CNT % "failed"))
                  + chk("area_25", '(equal (ct-room-get (ct-room-data (zwt-rm-by-id "{A}")) "area") 25.0 1e-9)')
                  + chk("locked_after", '(= 4 (logand 4 (cdr (assoc 70 (tblsearch "LAYER" "ZWT_RM_LOCK")))))')
                  + step("unlock", '(command "_.-LAYER" "_U" "ZWT_RM_LOCK" "")')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_guards",
        "doc": "a synced copy is read-only: ROOMSEDIT refused, ROOMSMASS data change skipped (tag change allowed), "
               "ROOMSTAG refuses a missing HVAC section, ROOMSREFRESH and ROOMSCHECK keep the master's area after a "
               "stretch",
        "setup": [],
        "input": (master1(master_path("guard"))
                  + step("sync", '(zwt-rm-sync %s (list "GF") T "no" "no")' % master_path("guard"))
                  + step("a", '(setq zwt-a-e (zwt-rm-by-id "{A}") zwt-a-d (ct-room-data zwt-a-e))')
                  + chk("refuse_helper", '(rm-synced-refuse zwt-a-e zwt-a-d "TEST")')
                  + chk("edit_refused", "(null (rm-edit-room zwt-a-e))")
                  + chk("mass_data_skipped", '(equal (cadr (rm-mass-apply zwt-a-e (list (cons "floor" "B1")))) "synced")')
                  + chk("mass_tag_ok", '(= (car (rm-mass-apply zwt-a-e (list (cons "tags" (list T nil nil))))) "changed")')
                  + chk("tag_added", "(= (length (ct-room-views zwt-a-e)) 1)")
                  + chk("hvac_tag_refused", '(null (rm-tag-add zwt-a-e "HVAC"))')
                  + chk("no_hvac_section", '(null (ct-room-get (ct-room-data zwt-a-e) "hvac"))')
                  + step("stretch", "(zwt-rm-stretch zwt-a-e 0.0 0.0 10000.0 4000.0)")
                  + chk("refresh_unchanged", '(= (rm-refresh-room zwt-a-e nil) "unchanged")')
                  + chk("area_still_20", '(equal (ct-room-get (ct-room-data zwt-a-e) "area") 20.0 1e-9)')
                  + chk("check_clean", "(= (rm-check-all) 0)")
                  + chk("data_same", '(equal (ct-room-data zwt-a-e) zwt-a-d 1e-9)')
                  + CLEAN),
        "expect": {},
    },
    {
        "id": "sync_stale",
        "doc": "ct-sync-stale: nil right after a sync; the path once the master's recorded file time differs; "
               "ROOMSCHECK then reports stale_sync",
        "setup": [],
        "input": (master1(master_path("stale"))
                  + step("sync", '(zwt-rm-sync %s (list "GF") T "no" "no")' % master_path("stale"))
                  + chk("fresh", "(null (ct-sync-stale))")
                  + chk("check_fresh", "(= (rm-check-all) 0)")
                  + step("age", '(rm-ldata-put "sync" (ct-room-put (ct-sync-state) "master_time" (list 2000 1 6 1 0 0 0 0)))')
                  + chk("stale_path", '(= (strcase (ct-sync-stale)) (strcase %s))' % master_path("stale"))
                  + chk("check_stale", "(= (rm-check-all) 1)")
                  + CLEAN),
        "expect": {},
    },
]

