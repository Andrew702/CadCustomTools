"""SimpleDistribution (SD) test cases for tools/zwcad_test/zwtest.py.

SDIST opens a dialog, so cases evaluate LISP directly in the test drawing:
`input` calls sd-* functions and records every mismatch with
(zwt-sd-chk name ok), which uses zwt-fail. A failed check shows up as a
"setup: <name>" failure. A case with no recorded error passes.

COMMON_SETUP defines two test blocks (ZWT_GRL, ZWT_HGR) once and makes one
dummy LINE as the harness source; cases make and use their own curves.
"""

TOOL_DIR = "SimpleDistribution"
ENTRY = "SimpleDistribution.lsp"
ROOT_VAR = "*sd-root-dir*"
LOG_STEM = "simpledistribution"
ENV_KEYS = []


def blockdef(name):
    return (
        '(if (not (tblsearch "BLOCK" "%s")) (progn '
        "(entmake '((0 . \"BLOCK\") (2 . \"%s\") (70 . 0) (10 0.0 0.0 0.0))) "
        "(entmake '((0 . \"LINE\") (8 . \"0\") (10 -100.0 0.0 0.0) (11 100.0 0.0 0.0))) "
        "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 0.0 0.0) (11 0.0 50.0 0.0))) "
        "(entmake '((0 . \"ENDBLK\")))))" % (name, name)
    )


COMMON_SETUP = [
    "(defun zwt-sd-chk (name ok) (if (not ok) (zwt-fail name)) (princ))",
    # cfg from the defaults with overrides: (zwt-sd-cfg '(("mode" . "count") ...))
    "(defun zwt-sd-cfg (ov / c kv) (setq c (sd-defaults)) "
    "(foreach kv ov (setq c (sd-cfg-put c (car kv) (cdr kv)))) c)",
    "(defun zwt-sd-line (a b) (entmake (list '(0 . \"LINE\") '(8 . \"0\") "
    "(cons 10 a) (cons 11 b))) (entlast))",
    "(defun zwt-sd-dlist-eq (a b) (and (= (length a) (length b)) "
    "(apply 'and (mapcar '(lambda (x y) (equal x y 1e-6)) a b))))",
    "(defun zwt-sd-ang-eq (a b / d) (setq d (rem (abs (- a b)) (* 2.0 pi))) "
    "(or (< d 1e-6) (> d (- (* 2.0 pi) 1e-6))))",
    "(defun zwt-sd-count (blk / ss i n v) (setq n 0 i 0 "
    "ss (ssget \"_X\" '((0 . \"INSERT\") (-3 (\"SDIST_DATA\"))))) "
    "(if ss (repeat (sslength ss) (setq v (sd-xd-parse (ssname ss i))) "
    "(if (and v (or (null blk) (= (cadr v) blk))) (setq n (1+ n))) (setq i (1+ i)))) n)",
    blockdef("ZWT_GRL"),
    blockdef("ZWT_HGR"),
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 -5000.0 0.0) (11 1.0 -5000.0 0.0)))",
]


def chk(name, ok_expr):
    return "(zwt-sd-chk %s %s)\n" % ('"%s"' % name, ok_expr)


def dists(name, call, expected):
    lst = "'(%s)" % " ".join("%s" % float(x) for x in expected)
    return chk(name, "(zwt-sd-dlist-eq %s %s)" % (call, lst))


LPOLY = (
    "(progn (entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") "
    "(100 . \"AcDbPolyline\") (90 . 3) (70 . 0) "
    "(10 0.0 0.0) (10 6000.0 0.0) (10 6000.0 6000.0))) (setq zwt-sd-e (entlast)) (princ))\n"
)

CASES = [
    {
        "id": "loaded",
        "doc": "*sd-loaded* is T after loading SimpleDistribution.lsp",
        "setup": [],
        "input": chk("sd_loaded", "(= *sd-loaded* T)"),
        "expect": {},
    },
    {
        "id": "run_dists",
        "doc": "max 9000/3000 -> 1500 4500 7500; count 4 on 8000; fixed; fixed start past the end -> nil",
        "setup": [],
        "input": (dists("max_9000", '(sd-run-dists 9000.0 "max" 3000.0 0 0.0)', [1500, 4500, 7500])
                  + dists("max_9001", '(sd-run-dists 9001.0 "max" 3000.0 0 0.0)',
                          [1125.125, 3375.375, 5625.625, 7875.875])
                  + dists("count_4", '(sd-run-dists 8000.0 "count" 0.0 4 0.0)', [1000, 3000, 5000, 7000])
                  + dists("fixed", '(sd-run-dists 9000.0 "fixed" 3000.0 0 1500.0)', [1500, 4500, 7500])
                  + chk("fixed_past_end", '(null (sd-run-dists 1000.0 "fixed" 3000.0 0 1500.0))')),
        "expect": {},
    },
    {
        "id": "split_total",
        "doc": "total split by length: 20 on 3 equal -> 7 7 6; 20 on 3000/6000/9000 -> 3 7 10; "
               "leftover tie -> longer line; 2 on 3 -> shortest 0; zero sum -> all 0; mode word",
        "setup": [],
        "input": (chk("equal_776", "(equal (sd-split-total '(9000.0 9000.0 9000.0) 20) '(7 7 6))")
                  + chk("prop_3_7_10", "(equal (sd-split-total '(3000.0 6000.0 9000.0) 20) '(3 7 10))")
                  + chk("tie_longer", "(equal (sd-split-total '(1000.0 3000.0) 2) '(0 2))")
                  + chk("few_shortest_0", "(equal (sd-split-total '(3000.0 6000.0 9000.0) 2) '(0 1 1))")
                  + chk("zero_sum", "(equal (sd-split-total '(0.0 0.0) 5) '(0 0))")
                  + chk("total_zero_n", '(null (sd-run-dists 5000.0 "total" 0.0 0 0.0))')
                  + chk("word_total",
                        "(= (sd-mode-word (zwt-sd-cfg '((\"mode\" . \"count\") (\"ctotal\" . \"1\")))) \"total\")")
                  + chk("word_count", "(= (sd-mode-word (zwt-sd-cfg '((\"mode\" . \"count\")))) \"count\")")
                  + chk("word_max_ctotal",
                        "(= (sd-mode-word (zwt-sd-cfg '((\"ctotal\" . \"1\")))) \"max\")")),
        "expect": {},
    },
    {
        "id": "apply_total",
        "doc": "count 20 total on 3000/6000/9000 lines -> 3+7+10 inserts, XDATA mode total; "
               "re-run with total 2 -> 0+1+1, the shortest line's old blocks still erased",
        "setup": [],
        "input": ("(setq zwt-sd-l (list (zwt-sd-line '(0.0 0.0 0.0) '(3000.0 0.0 0.0)) "
                  "(zwt-sd-line '(0.0 2000.0 0.0) '(6000.0 2000.0 0.0)) "
                  "(zwt-sd-line '(0.0 4000.0 0.0) '(9000.0 4000.0 0.0))))\n"
                  "(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_GRL\") (\"mode\" . \"count\") "
                  "(\"count\" . 20) (\"ctotal\" . \"1\") (\"clear\" . 0.0))))\n"
                  "(setq zwt-sd-pl (sd-make-plan zwt-sd-l zwt-sd-c nil))\n"
                  + chk("plan_n_3_7_10", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(3 7 10))")
                  + chk("plan_no_fallback", "(not (vl-some '(lambda (it) (nth 6 it)) zwt-sd-pl))")
                  + "(setq zwt-sd-res (sd-apply-plan zwt-sd-pl zwt-sd-c))\n"
                  + chk("inserted_20", "(= (cdr (assoc \"inserted\" zwt-sd-res)) 20)")
                  + chk("xdata_total", "(= (caddr (sd-xd-parse (ssname (ssget \"_X\" "
                        "'((0 . \"INSERT\") (-3 (\"SDIST_DATA\")))) 0))) \"total\")")
                  + "(setq zwt-sd-c (sd-cfg-put zwt-sd-c \"count\" 2))\n"
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l zwt-sd-c nil))\n"
                  + chk("plan_n_0_1_1", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(0 1 1))")
                  + chk("plan_keeps_empty_line", "(= (length zwt-sd-pl) 3)")
                  + "(setq zwt-sd-res (sd-apply-plan zwt-sd-pl zwt-sd-c))\n"
                  + chk("rerun_erased_20", "(= (cdr (assoc \"erased\" zwt-sd-res)) 20)")
                  + chk("rerun_count_2", "(= (zwt-sd-count \"ZWT_GRL\") 2)")),
        "expect": {},
    },
    {
        "id": "fallback",
        "doc": "1000 line, fixed start 1500 -> one position at 500, fallback flag, spacing = L",
        "setup": [],
        "input": ("(setq zwt-sd-e (zwt-sd-line '(0.0 0.0 0.0) '(1000.0 0.0 0.0)))\n"
                  "(setq zwt-sd-ld (sd-line-dists zwt-sd-e (zwt-sd-cfg '((\"mode\" . \"fixed\")))))\n"
                  + dists("fallback_mid", "(car zwt-sd-ld)", [500])
                  + chk("fallback_flag", "(nth 4 zwt-sd-ld)")
                  + chk("fallback_spacing", "(equal (nth 5 zwt-sd-ld) 1000.0 1e-6)")),
        "expect": {},
    },
    {
        "id": "clearance",
        "doc": "L polyline 6000+6000, corner at 6000, max 3000, clearance 2000: 4500->4000, 7500->8000",
        "setup": [],
        "input": (LPOLY
                  + dists("vertex_dists", "(sd-vertex-dists zwt-sd-e)", [6000])
                  + "(setq zwt-sd-ld (sd-line-dists zwt-sd-e (zwt-sd-cfg '((\"clear\" . 2000.0)))))\n"
                  + dists("clear_slid", "(car zwt-sd-ld)", [1500, 4000, 8000, 10500])
                  + chk("clear_slid_count", "(= (nth 3 zwt-sd-ld) 2)")
                  + "(setq zwt-sd-ld (sd-line-dists zwt-sd-e (zwt-sd-cfg '((\"clear\" . 0.0)))))\n"
                  + chk("clear_off", "(= (nth 3 zwt-sd-ld) 0)")),
        "expect": {},
    },
    {
        "id": "merge_closed",
        "doc": "closed 4000 square, fixed 4000 from 0: the position at L merges into the one at 0",
        "setup": [],
        "input": ("(progn (entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") "
                  "(100 . \"AcDbPolyline\") (90 . 4) (70 . 1) (10 0.0 0.0) (10 1000.0 0.0) "
                  "(10 1000.0 1000.0) (10 0.0 1000.0))) (setq zwt-sd-e (entlast)) (princ))\n"
                  "(setq zwt-sd-ld (sd-line-dists zwt-sd-e (zwt-sd-cfg '((\"mode\" . \"fixed\") "
                  "(\"spacing\" . 4000.0) (\"start\" . 0.0) (\"clear\" . 0.0)))))\n"
                  + dists("merge_one_left", "(car zwt-sd-ld)", [0])
                  + chk("merge_count", "(= (nth 6 zwt-sd-ld) 1)")),
        "expect": {},
    },
    {
        "id": "net_layout",
        "doc": "network stretch layout: free-free max (offset 0 / 300), free-junction half gap at the "
               "junction (both orientations), one block on the free end, junction-junction half gaps, "
               "closed N gaps, lone/short line -> L/2, share 0 -> nothing",
        "setup": [],
        "input": (dists("ff_max_0", '(car (sd-net-layout 9000.0 "free" "free" nil "max" 3000.0 0 0.0))',
                        [0, 3000, 6000, 9000])
                  + dists("ff_max_300", '(car (sd-net-layout 9000.0 "free" "free" nil "max" 3000.0 0 300.0))',
                          [300, 3100, 5900, 8700])
                  + dists("fj_max", '(car (sd-net-layout 3000.0 "free" "junction" nil "max" 3000.0 0 0.0))',
                          [0, 2000])
                  + dists("jf_max", '(car (sd-net-layout 3000.0 "junction" "free" nil "max" 3000.0 0 0.0))',
                          [1000, 3000])
                  + chk("fj_spacing",
                        '(equal (cdr (sd-net-layout 3000.0 "free" "junction" nil "max" 3000.0 0 0.0)) 2000.0 1e-6)')
                  + dists("fj_one", '(car (sd-net-layout 3000.0 "free" "junction" nil "count" 0.0 1 300.0))', [300])
                  + dists("fj_count_3", '(car (sd-net-layout 3000.0 "free" "junction" nil "count" 0.0 3 0.0))',
                          [0, 1200, 2400])
                  + dists("jj_max", '(car (sd-net-layout 9000.0 "junction" "junction" nil "max" 3000.0 0 0.0))',
                          [1500, 4500, 7500])
                  + dists("closed_max", '(car (sd-net-layout 4000.0 "loop" "loop" T "max" 1000.0 0 300.0))',
                          [0, 1000, 2000, 3000])
                  + dists("ff_one_mid", '(car (sd-net-layout 9000.0 "free" "free" nil "count" 0.0 1 0.0))', [4500])
                  + dists("ff_short", '(car (sd-net-layout 500.0 "free" "free" nil "count" 0.0 3 300.0))', [250])
                  + chk("jj_share_0", '(null (car (sd-net-layout 5000.0 "junction" "junction" nil "count" 0.0 0 0.0)))')),
        "expect": {},
    },
    {
        "id": "net_chain",
        "doc": "3 lines of 3000 end to end (3rd drawn backwards) are one run: max 3000 -> 0 3000 6000 9000, "
               "n per line 2 1 1, one stretch, 2 free ends; same through sd-make-plan",
        "setup": [],
        "input": ("(setq zwt-sd-l (list (zwt-sd-line '(0.0 9000.0 0.0) '(3000.0 9000.0 0.0)) "
                  "(zwt-sd-line '(3000.0 9000.0 0.0) '(6000.0 9000.0 0.0)) "
                  "(zwt-sd-line '(9000.0 9000.0 0.0) '(6000.0 9000.0 0.0))))\n"
                  "(setq zwt-sd-g (sd-net-graph zwt-sd-l) zwt-sd-a (sd-net-adj (car zwt-sd-g)) "
                  "zwt-sd-st (sd-net-stretches (car zwt-sd-g) zwt-sd-a (cadr zwt-sd-g)))\n"
                  + chk("one_stretch", "(= (length zwt-sd-st) 1)")
                  + chk("free_free", "(and (= (nth 1 (car zwt-sd-st)) \"free\") (= (nth 2 (car zwt-sd-st)) \"free\"))")
                  + chk("run_9000", "(equal (nth 4 (car zwt-sd-st)) 9000.0 1e-6)")
                  + "(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_GRL\") (\"ends\" . \"1\") (\"clear\" . 0.0))))\n"
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l zwt-sd-c nil))\n"
                  + chk("n_2_1_1", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(2 1 1))")
                  + chk("count_4", "(= (sd-plan-count zwt-sd-pl) 4)")
                  + chk("line3_at_start", "(equal (car (car (nth 9 (caddr zwt-sd-pl)))) '(9000.0 9000.0 0.0) 1e-3)")),
        "expect": {},
    },
    {
        "id": "net_tee",
        "doc": "6000 main with a 3000 branch off its middle, max 3000: main 0 2000 4000 6000, branch 1000 "
               "before the T and on its free end; total 7 -> 3+2+2 exact; total 2 < 3 free ends refused",
        "setup": [],
        "input": ("(setq zwt-sd-l (list (zwt-sd-line '(0.0 20000.0 0.0) '(6000.0 20000.0 0.0)) "
                  "(zwt-sd-line '(3000.0 20000.0 0.0) '(3000.0 23000.0 0.0))))\n"
                  "(setq zwt-sd-g (sd-net-graph zwt-sd-l) zwt-sd-a (sd-net-adj (car zwt-sd-g)) "
                  "zwt-sd-st (sd-net-stretches (car zwt-sd-g) zwt-sd-a (cadr zwt-sd-g)))\n"
                  + chk("three_segs", "(= (length (car zwt-sd-g)) 3)")
                  + chk("three_stretches", "(= (length zwt-sd-st) 3)")
                  + "(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_GRL\") (\"ends\" . \"1\") (\"clear\" . 0.0))))\n"
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l zwt-sd-c nil))\n"
                  + chk("main_4_branch_2", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(4 2))")
                  + chk("main_pts", "(zwt-sd-dlist-eq (mapcar '(lambda (p) (car (car p))) (nth 9 (car zwt-sd-pl))) "
                        "'(0.0 2000.0 4000.0 6000.0))")
                  + chk("branch_pts", "(zwt-sd-dlist-eq (mapcar '(lambda (p) (cadr (car p))) (nth 9 (cadr zwt-sd-pl))) "
                        "'(21000.0 23000.0))")
                  + "(setq zwt-sd-c (sd-cfg-put (sd-cfg-put (sd-cfg-put zwt-sd-c \"mode\" \"count\") "
                    "\"ctotal\" \"1\") \"count\" 7))\n"
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l zwt-sd-c nil))\n"
                  + chk("total_5_2", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(5 2))")
                  + chk("total_7", "(= (sd-plan-count zwt-sd-pl) 7)")
                  + chk("not_short", "(null *sd-net-short*)")
                  + "(setq zwt-sd-res (sd-apply-plan zwt-sd-pl zwt-sd-c))\n"
                  + chk("inserted_7", "(= (cdr (assoc \"inserted\" zwt-sd-res)) 7)")
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l (sd-cfg-put zwt-sd-c \"count\" 2) nil))\n"
                  + chk("short_no_plan", "(null zwt-sd-pl)")
                  + chk("short_3", "(= *sd-net-short* 3)")
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l (sd-cfg-put zwt-sd-c \"ends\" \"0\") nil))\n"
                  + chk("off_resets_short", "(null *sd-net-short*)")),
        "expect": {},
    },
    {
        "id": "net_ring_bend",
        "doc": "4 lines in a ring, count 4 -> closed, 0 1000 2000 3000 (joint blocks on the earlier line); "
               "polyline back at its start without the closed flag, max 1000 -> closed, 4 blocks; "
               "L of two lines, clearance 500 -> the bend block slides 500 onto the 2nd line",
        "setup": [],
        "input": ("(setq zwt-sd-l (list (zwt-sd-line '(0.0 30000.0 0.0) '(1000.0 30000.0 0.0)) "
                  "(zwt-sd-line '(1000.0 30000.0 0.0) '(1000.0 31000.0 0.0)) "
                  "(zwt-sd-line '(1000.0 31000.0 0.0) '(0.0 31000.0 0.0)) "
                  "(zwt-sd-line '(0.0 31000.0 0.0) '(0.0 30000.0 0.0))))\n"
                  "(setq zwt-sd-g (sd-net-graph zwt-sd-l) zwt-sd-a (sd-net-adj (car zwt-sd-g)) "
                  "zwt-sd-st (sd-net-stretches (car zwt-sd-g) zwt-sd-a (cadr zwt-sd-g)))\n"
                  + chk("ring_closed", "(and (= (length zwt-sd-st) 1) (nth 3 (car zwt-sd-st)))")
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l (zwt-sd-cfg '((\"ends\" . \"1\") (\"mode\" . \"count\") "
                    "(\"count\" . 4) (\"clear\" . 0.0))) nil))\n"
                  + chk("ring_n", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(2 1 1 0))")
                  + "(progn (entmake '((0 . \"LWPOLYLINE\") (100 . \"AcDbEntity\") (8 . \"0\") "
                    "(100 . \"AcDbPolyline\") (90 . 5) (70 . 0) (10 0.0 33000.0) (10 1000.0 33000.0) "
                    "(10 1000.0 34000.0) (10 0.0 34000.0) (10 0.0 33000.0))) (setq zwt-sd-e (entlast)) (princ))\n"
                  + "(setq zwt-sd-pl (sd-make-plan (list zwt-sd-e) (zwt-sd-cfg '((\"ends\" . \"1\") "
                    "(\"spacing\" . 1000.0) (\"clear\" . 0.0))) nil))\n"
                  + chk("poly_loop_4", "(= (nth 4 (car zwt-sd-pl)) 4)")
                  + "(setq zwt-sd-l (list (zwt-sd-line '(0.0 40000.0 0.0) '(3000.0 40000.0 0.0)) "
                    "(zwt-sd-line '(3000.0 40000.0 0.0) '(3000.0 43000.0 0.0))))\n"
                  + "(setq zwt-sd-g (sd-net-graph zwt-sd-l) zwt-sd-a (sd-net-adj (car zwt-sd-g)) "
                    "zwt-sd-st (sd-net-stretches (car zwt-sd-g) zwt-sd-a (cadr zwt-sd-g)))\n"
                  + dists("bend_corner", "(sd-net-corners (car (car zwt-sd-st)) nil zwt-sd-l)", [3000])
                  + "(setq zwt-sd-pl (sd-make-plan zwt-sd-l (zwt-sd-cfg '((\"ends\" . \"1\") (\"clear\" . 500.0))) nil))\n"
                  + chk("bend_n_1_2", "(equal (mapcar '(lambda (it) (nth 4 it)) zwt-sd-pl) '(1 2))")
                  + chk("bend_slid", "(equal (car (car (nth 9 (cadr zwt-sd-pl)))) '(3000.0 40500.0 0.0) 1e-3)")),
        "expect": {},
    },
    {
        "id": "poses",
        "doc": "both sides rot180 / mirror, centered upright on a reversed line, one side by picked point",
        "setup": [],
        "input": ("(setq zwt-sd-e (zwt-sd-line '(0.0 0.0 0.0) '(10000.0 0.0 0.0)))\n"
                  "(setq zwt-sd-p (sd-poses zwt-sd-e '(5000.0) (zwt-sd-cfg '((\"pos\" . \"both\") "
                  "(\"offset\" . 200.0))) 1))\n"
                  + chk("both_count", "(= (length zwt-sd-p) 2)")
                  + chk("both_1_pt", "(equal (car (car zwt-sd-p)) '(5000.0 200.0 0.0) 1e-6)")
                  + chk("both_1_rot", "(zwt-sd-ang-eq (cadr (car zwt-sd-p)) 0.0)")
                  + chk("both_2_pt", "(equal (car (cadr zwt-sd-p)) '(5000.0 -200.0 0.0) 1e-6)")
                  + chk("both_2_rot180", "(zwt-sd-ang-eq (cadr (cadr zwt-sd-p)) pi)")
                  + chk("both_2_side", "(= (nth 4 (cadr zwt-sd-p)) 2)")
                  + "(setq zwt-sd-p (sd-poses zwt-sd-e '(5000.0) (zwt-sd-cfg '((\"pos\" . \"both\") "
                    "(\"orient2\" . \"mirror\") (\"xrot\" . 90))) 1))\n"
                  + chk("mirror_rot", "(zwt-sd-ang-eq (cadr (cadr zwt-sd-p)) (- (/ pi 2.0)))")
                  + chk("mirror_yscale", "(minusp (nth 3 (cadr zwt-sd-p)))")
                  + "(setq zwt-sd-r (zwt-sd-line '(10000.0 1000.0 0.0) '(0.0 1000.0 0.0)))\n"
                  + chk("center_upright",
                        "(zwt-sd-ang-eq (cadr (car (sd-poses zwt-sd-r '(5000.0) (zwt-sd-cfg nil) 1))) 0.0)")
                  + chk("side_sign_right", "(= (sd-side-sign zwt-sd-e '(5000.0 -1000.0 0.0)) -1)")
                  + "(setq zwt-sd-p (sd-poses zwt-sd-e '(5000.0) (zwt-sd-cfg '((\"pos\" . \"side\") "
                    "(\"offset\" . 200.0))) -1))\n"
                  + chk("side_right_pt", "(equal (car (car zwt-sd-p)) '(5000.0 -200.0 0.0) 1e-6)")
                  + chk("side_right_rot", "(zwt-sd-ang-eq (cadr (car zwt-sd-p)) pi)")),
        "expect": {},
    },
    {
        "id": "apply_rerun_export",
        "doc": "9000 line: 3 inserts with XDATA; re-run same block replaces; other block adds; CSV counts",
        "setup": [],
        "input": ("(setq zwt-sd-e (zwt-sd-line '(0.0 0.0 0.0) '(9000.0 0.0 0.0)))\n"
                  "(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_GRL\"))))\n"
                  "(setq zwt-sd-res (sd-apply-plan (sd-make-plan (list zwt-sd-e) zwt-sd-c nil) zwt-sd-c))\n"
                  + chk("first_inserted_3", "(= (cdr (assoc \"inserted\" zwt-sd-res)) 3)")
                  + chk("first_count_3", "(= (zwt-sd-count \"ZWT_GRL\") 3)")
                  + "(setq zwt-sd-res (sd-apply-plan (sd-make-plan (list zwt-sd-e) zwt-sd-c nil) zwt-sd-c))\n"
                  + chk("rerun_erased_3", "(= (cdr (assoc \"erased\" zwt-sd-res)) 3)")
                  + chk("rerun_count_3", "(= (zwt-sd-count \"ZWT_GRL\") 3)")
                  + "(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_HGR\") (\"mode\" . \"count\") (\"count\" . 2))))\n"
                  + "(setq zwt-sd-res (sd-apply-plan (sd-make-plan (list zwt-sd-e) zwt-sd-c nil) zwt-sd-c))\n"
                  + chk("other_erased_0", "(= (cdr (assoc \"erased\" zwt-sd-res)) 0)")
                  + chk("total_5", "(= (zwt-sd-count nil) 5)")
                  + "(setq zwt-sd-x (sd-export-csv (strcat (getvar \"TEMPPREFIX\") \"zwt_sdist.csv\")))\n"
                  + chk("export_inserts_5", "(= (cdr (assoc \"inserts\" zwt-sd-x)) 5)")
                  + chk("export_totals_2", "(= (cdr (assoc \"totals\" zwt-sd-x)) 2)")
                  + chk("export_lines_2", "(= (cdr (assoc \"lines\" zwt-sd-x)) 2)")),
        "expect": {},
    },
    # CMd (SDIST's Insert? prompt) can't be reached: SDIST opens its dialog
    # first. These cases drive the shared helper it calls, common
    # ct-run-nested, through the test command ZWTSDNEST (in an SDIST log run).
    {
        "id": "nested_cmd",
        "doc": "ct-run-nested: a LINE runs, LISP commands (also _-prefixed) and U are refused, Enter goes back",
        "setup": [],
        "input": ("ZWTSDNEST\n_.LINE\n0,0\n1000,0\n\nZWTSDNEST\n_ZWTSDNEST\nU\n\n"
                  + chk("nested_ran_1", "(= zwt-nest-n 1)")
                  + chk("line_drawn", "(ssget \"_X\" '((0 . \"LINE\") (10 0.0 0.0 0.0)))")),
        "expect": {},
    },
    {
        "id": "nested_cmd_esc",
        "doc": "ct-run-nested: Esc inside the command ends only it; the prompt comes back and CMDECHO is restored",
        "setup": [],
        "input": ("ZWTSDNEST\n_.LINE\n0,0\n\x1b\n"
                  + chk("nested_ran_1", "(= zwt-nest-n 1)")
                  + chk("cmdecho_restored", "(= zwt-nest-echo 0)")),
        "expect": {},
    },
    # SDIST's own CMd (sd-run-pass through ZWTSDPASS): two lines selected, CMd
    # erases one, back at the prompt the pass re-plans without it, then Accept
    {
        "id": "pass_cmd_replan",
        "doc": "SDIST CMd: ERASE one of two selected lines inside CMd; the re-plan drops it, Accept puts "
               "3 blocks on the other line only",
        "setup": ["(setq zwt-sd-a (zwt-sd-line '(0.0 0.0 0.0) '(9000.0 0.0 0.0)) "
                  "zwt-sd-b (zwt-sd-line '(0.0 2000.0 0.0) '(9000.0 2000.0 0.0)))",
                  # last: an untouched LINE as the harness source (CMd erases line b)
                  "(zwt-sd-line '(0.0 -3000.0 0.0) '(1.0 -3000.0 0.0))"],
        "input": ("(setq zwt-sd-c (zwt-sd-cfg '((\"block\" . \"ZWT_GRL\") (\"mode\" . \"count\") (\"count\" . 3))))\n"
                  "ZWTSDPASS\n4500,0\n4500,2000\n\nCMd\n_.ERASE\n4500,2000\n\n\nAccept\n"
                  + chk("line_b_erased", "(null (entget zwt-sd-b))")
                  + chk("three_blocks", "(= (zwt-sd-count \"ZWT_GRL\") 3)")
                  + chk("run_done", "(= zwt-sd-done T)")),
        "expect": {},
    },
]

COMMON_SETUP += [
    # ZWTSDPASS: test-only command = SDIST passes (sd-run-pass) with cfg zwt-sd-c, no
    # dialog (Settings would only re-run a pass), with sd-run's locals bound here
    '(defun c:ZWTSDPASS (/ picked sidePt skipDlg done e) (setq e (getvar "CMDECHO")) (setvar "CMDECHO" 0) '
    # a refused total (*sd-net-short*) would go back to the dialog: stop there
    '(sd-log-begin "SDIST" nil) (while (not done) (sd-run-pass zwt-sd-c) '
    '(if *sd-net-short* (progn (sd-log-end "cancelled" nil) (setq done T)))) (setq zwt-sd-done done) '
    '(setvar "CMDECHO" e) (princ))',
    '(defun c:ZWTSDNEST (/ e) (setq e (getvar "CMDECHO")) (setvar "CMDECHO" 0) (sd-log-begin "SDIST" nil) '
    # zwt-nest-echo: CMDECHO right after ct-run-nested, must be back to the 0 set here
    '(setq zwt-nest-n (ct-run-nested "SimpleDistribution") zwt-nest-echo (getvar "CMDECHO")) '
    '(sd-log-end "done" nil) (setvar "CMDECHO" e) (princ))',
]
