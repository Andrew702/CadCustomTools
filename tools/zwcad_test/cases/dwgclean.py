"""DwgClean (DCL) test cases for tools/zwcad_test/zwtest.py.

DWGCLEAN opens a dialog and DCLEXPORT needs a saved drawing, so cases call
the dcl- functions directly: rows come from a temp CSV (dcl-std-load), the
plan from dcl-scan, the changes from dcl-apply. Every mismatch is recorded
with (zwt-dcl-chk name ok) -> zwt-fail, shown as "setup: <name>".
Layers and blocks outlive zwt-reset (it only empties model space), so each
case uses its own names (T<n>_ / ZWT_<n>).
"""

import os

TOOL_DIR = "DwgClean"
_HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD_FLAGS = os.path.join(_HERE, "probe_dcl_flags_old.lsp").replace("\\", "/")
TIMING_OUT = os.path.join(_HERE, "out", "dwgclean_timing.txt").replace("\\", "/")
ENTRY = "DwgClean.lsp"
ROOT_VAR = "*dcl-root-dir*"
LOG_STEM = "dwgclean"
ENV_KEYS = []


def L(s):
    """Python str -> LISP string literal."""
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def rows(*lines):
    """(setq zwt-dcl-rows ...) from CSV lines (header added)."""
    hdr = "Type,Old,Match,New,Color,Linetype,Lineweight,Plot,Description"
    return "(setq zwt-dcl-rows (zwt-dcl-rows (list %s)))\n" % " ".join(L(x) for x in (hdr,) + lines)


def chk(name, expr):
    return "(zwt-dcl-chk %s %s)\n" % (L(name), expr)


def chkv(name, expr, val):
    return "(zwt-dcl-chkv %s %s %s)\n" % (L(name), expr, val)


COMMON_SETUP = [
    "(defun zwt-dcl-chk (name ok) (if (not ok) (zwt-fail name)) (princ))",
    # failure message with a value: name=<value>
    "(defun zwt-dcl-chkv (name ok v) (if (not ok) (zwt-fail (strcat name \"=\" (vl-prin1-to-string v)))) (princ))",
    # rows from CSV lines through a temp file; errors kept in zwt-dcl-errs
    "(defun zwt-dcl-rows (lines / p f ld) (setq p (vl-filename-mktemp \"zwtdcl.csv\") f (open p \"w\")) "
    "(foreach l lines (write-line l f)) (close f) (setq ld (dcl-std-load p)) (vl-file-delete p) "
    "(setq zwt-dcl-errs (cadr ld)) (car ld))",
    # layer with lock / freeze flags
    "(defun zwt-dcl-lay (name lock frz) (if (not (tblsearch \"LAYER\" name)) "
    "(entmake (list '(0 . \"LAYER\") '(100 . \"AcDbSymbolTableRecord\") '(100 . \"AcDbLayerTableRecord\") "
    "(cons 2 name) (cons 70 (+ (if lock 4 0) (if frz 1 0))) '(62 . 7) '(6 . \"Continuous\")))) name)",
    "(defun zwt-dcl-line (lay a b) (entmake (list '(0 . \"LINE\") (cons 8 lay) (cons 10 a) (cons 11 b))) (entlast))",
    "(defun zwt-dcl-text (lay p s) (entmake (list '(0 . \"TEXT\") (cons 8 lay) (cons 10 p) '(40 . 100.0) (cons 1 s))) (entlast))",
    "(defun zwt-dcl-lay-of (e) (cdr (assoc 8 (entget e))))",
    "(defun zwt-dcl-name-of (e) (cdr (assoc 2 (entget e))))",
    # block from entity dxf lists (ATTDEFs set flag 2)
    "(defun zwt-dcl-blk (name ents) (if (not (tblsearch \"BLOCK\" name)) (progn "
    "(entmake (list '(0 . \"BLOCK\") (cons 2 name) (cons 70 (if (vl-some '(lambda (d) (= (cdr (assoc 0 d)) \"ATTDEF\")) ents) 2 0)) '(10 0.0 0.0 0.0))) "
    "(foreach d ents (entmake d)) (entmake '((0 . \"ENDBLK\"))))) name)",
    "(defun zwt-dcl-ins (name pt lay) (entmake (list '(0 . \"INSERT\") (cons 2 name) (cons 8 lay) (cons 10 pt))) (entlast))",
    # insert with attributes ((tag . value) ...) and XDATA app ZWT_DCL; entlast is the INSERT
    "(defun zwt-dcl-ains (name pt vals) (regapp \"ZWT_DCL\") "
    "(entmake (list '(0 . \"INSERT\") '(66 . 1) (cons 2 name) '(8 . \"0\") (cons 10 pt) '(-3 (\"ZWT_DCL\" (1000 . \"keep\"))))) "
    "(foreach tv vals (entmake (list '(0 . \"ATTRIB\") '(8 . \"0\") (cons 10 pt) '(40 . 1.0) (cons 1 (cdr tv)) (cons 2 (car tv)) '(70 . 0)))) "
    "(entmake '((0 . \"SEQEND\") (8 . \"0\"))) (entlast))",
    "(defun zwt-dcl-attvals (e / n out) (setq n (entnext e)) "
    "(while (and n (= (cdr (assoc 0 (entget n))) \"ATTRIB\")) "
    "(setq out (cons (cons (cdr (assoc 2 (entget n))) (cdr (assoc 1 (entget n)))) out) n (entnext n))) (reverse out))",
    "(defun zwt-dcl-run (acts ticked byl) (setq zwt-dcl-plan (dcl-scan zwt-dcl-rows acts)) "
    "(setq zwt-dcl-res (dcl-apply zwt-dcl-plan zwt-dcl-rows ticked byl)))",
    "(defun zwt-dcl-locked (n) (= 4 (logand 4 (cdr (assoc 70 (tblsearch \"LAYER\" n))))))",
    "(defun zwt-dcl-frozen (n) (= 1 (logand 1 (cdr (assoc 70 (tblsearch \"LAYER\" n))))))",
    # one undo step: run a stored plan inside a command
    "(defun c:ZWTDCLRUN () (dcl-apply zwt-dcl-plan zwt-dcl-rows nil nil) (princ))",
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 -90000.0 0.0) (11 1.0 -90000.0 0.0)))",
]

LINE2 = lambda n: [  # two-line block contents as dxf list text
    "(list '(0 . \"LINE\") '(8 . \"0\") '(10 0.0 0.0 0.0) '(11 %s.0 0.0 0.0))" % n,
    "(list '(0 . \"LINE\") '(8 . \"0\") '(10 0.0 0.0 0.0) '(11 0.0 %s.0 0.0))" % n,
]


def blk(name, ents):
    return "(zwt-dcl-blk %s (list %s))\n" % (L(name), " ".join(ents))


CASES = [
    {
        "id": "loaded",
        "doc": "*dcl-loaded* is T after loading DwgClean.lsp",
        "setup": [],
        "input": chk("dcl_loaded", "(= *dcl-loaded* T)"),
        "expect": {},
    },
    {
        "id": "csv_parse",
        "doc": "rows: quoted R,G,B and Match, lineweight mm / Default, plot, bad rows reported with line numbers",
        "setup": [],
        "input": (rows("LAYER,*WALL*,,A-WALL,\"10,20,30\",HIDDEN,0.35,N,Walls",
                       "OBJECT,*,\"TEXT,MTEXT\",A-ANNO,3,,Default,Y,",
                       "BLOCK,Door*,,A-DOOR,,,,,",
                       "FOO,x,,y,,,,,",
                       "LAYER,a,,b,999,,,,",
                       "OBJECT,*,,A-X,,,,,",
                       "LAYER,c,,bad*name,,,,,",
                       "OBJECT,*,LINE:*X*,A-X,,,,,",
                       "LAYER,d,,e,,,0.33,,")
                  + chk("rows_3", "(= (length zwt-dcl-rows) 3)")
                  + chk("errors_6", "(= (length zwt-dcl-errs) 6)")
                  + chk("rgb", "(equal (dcl-row-color (car zwt-dcl-rows)) '(rgb 10 20 30))")
                  + chk("lw_35", "(= (dcl-row-lw (car zwt-dcl-rows)) 35)")
                  + chk("plot_n", "(= (dcl-row-plot (car zwt-dcl-rows)) \"N\")")
                  + chk("match_kinds", "(equal (dcl-row-match (cadr zwt-dcl-rows)) '((\"TEXT\" \"MTEXT\") \"\"))")
                  + chk("aci_3", "(equal (dcl-row-color (cadr zwt-dcl-rows)) '(aci 3))")
                  + chk("lw_default", "(= (dcl-row-lw (cadr zwt-dcl-rows)) -3)")
                  + chk("err_line_no", "(wcmatch (car zwt-dcl-errs) \"line 5:*\")")
                  + chk("semicolon_split", "(equal (ct-csv-split \"a;\\\"b;c\\\";d\" \";\") '(\"a\" \"b;c\" \"d\"))")
                  + chk("quote_escape", "(equal (ct-csv-split \"\\\"x \\\"\\\"y\\\"\\\"\\\",z\" \",\") '(\"x \\\"y\\\"\" \"z\"))")),
        "expect": {},
    },
    {
        "id": "wildcards",
        "doc": "* and ? only; . # - , literal; case-insensitive; \\U+ names exact and with *",
        "setup": [],
        "input": (chk("star", "(dcl-name-match-p \"Arch-Wall-1\" \"*WALL*\")")
                  + chk("question", "(dcl-name-match-p \"W1\" \"W?\")")
                  + chk("dot_literal", "(not (dcl-name-match-p \"AxWALL\" \"A.WALL*\"))")
                  + chk("dot_match", "(dcl-name-match-p \"A.WALL-2\" \"A.WALL*\")")
                  + chk("hash_literal", "(not (dcl-name-match-p \"A5\" \"A#\"))")
                  + chk("comma_literal", "(dcl-name-match-p \"A,B\" \"A,B\")")
                  + chk("case", "(dcl-name-match-p \"a-wall\" \"A-WALL\")")
                  + chk("uni_exact", "(dcl-name-match-p \"UNI_\\\\U+062C\\\\U+062F\" \"uni_\\\\U+062c\\\\U+062f\")")
                  + chk("uni_star", "(dcl-name-match-p \"UNI_\\\\U+062C\\\\U+062F\" \"UNI_*\")")
                  + chk("uni_star_inside", "(dcl-name-match-p \"UNI_\\\\U+062C\\\\U+062F\" \"*\\\\U+062C*\")")
                  + chk("valid_uni_name", "(dcl-valid-name-p \"A-\\\\U+062C\")")
                  + chk("invalid_name", "(not (dcl-valid-name-p \"A<B\"))")),
        "expect": {},
    },
    {
        "id": "layer_rename",
        "doc": "LAYER row to a new name renames the layer: same objects, same handles",
        "setup": ['(zwt-dcl-lay "T1_OLD" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T1_OLD" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))',
                  '(setq zwt-h (cdr (assoc 5 (entget zwt-a))))'],
        "input": (rows("LAYER,T1_OLD,,T1-NEW,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("old_gone", "(null (tblsearch \"LAYER\" \"T1_OLD\"))")
                  + chk("new_there", "(tblsearch \"LAYER\" \"T1-NEW\")")
                  + chk("line_on_new", "(= (zwt-dcl-lay-of zwt-a) \"T1-NEW\")")
                  + chk("handle_kept", "(eq (handent zwt-h) zwt-a)")
                  + chk("renamed_1", "(= (cdr (assoc \"layers_renamed\" zwt-dcl-res)) 1)")),
        "expect": {},
    },
    {
        "id": "layer_merge_locked",
        "doc": "two old layers (locked / frozen, one used inside a block) merge into an existing locked layer; "
               "old layers deleted, target keeps its lock",
        "setup": ['(zwt-dcl-lay "T2_A" T nil)', '(zwt-dcl-lay "T2_B" nil T)', '(zwt-dcl-lay "T2-DST" T nil)',
                  blk("ZWT_2B", ["(list '(0 . \"LINE\") '(8 . \"T2_A\") '(10 0.0 0.0 0.0) '(11 5.0 0.0 0.0))"]).strip(),
                  '(zwt-dcl-ins "ZWT_2B" \'(0.0 500.0 0.0) "0")',
                  '(setq zwt-a (zwt-dcl-line "T2_A" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))',
                  '(setq zwt-b (zwt-dcl-line "T2_B" \'(0.0 100.0 0.0) \'(100.0 100.0 0.0)))'],
        "input": (rows("LAYER,T2_?,,T2-DST,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("a_moved", "(= (zwt-dcl-lay-of zwt-a) \"T2-DST\")")
                  + chk("b_moved", "(= (zwt-dcl-lay-of zwt-b) \"T2-DST\")")
                  + chk("in_block_moved", "(= (zwt-dcl-lay-of (entnext (tblobjname \"BLOCK\" \"ZWT_2B\"))) \"T2-DST\")")
                  + chk("a_deleted", "(null (tblsearch \"LAYER\" \"T2_A\"))")
                  + chk("b_deleted", "(null (tblsearch \"LAYER\" \"T2_B\"))")
                  + chk("dst_locked", "(zwt-dcl-locked \"T2-DST\")")
                  + chk("no_problems", "(null (cdr (assoc \"problems\" zwt-dcl-res)))")),
        "expect": {},
    },
    {
        "id": "new_layer_state",
        "doc": "merge into a new name: first old layer renamed (keeps its lock), second merged in",
        "setup": ['(zwt-dcl-lay "T3_SRC1" T nil)', '(zwt-dcl-lay "T3_SRC2" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T3_SRC1" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))',
                  '(setq zwt-b (zwt-dcl-line "T3_SRC2" \'(0.0 100.0 0.0) \'(100.0 100.0 0.0)))'],
        "input": (rows("LAYER,T3_SRC*,,T3-NEW,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("both_on_new", "(and (= (zwt-dcl-lay-of zwt-a) \"T3-NEW\") (= (zwt-dcl-lay-of zwt-b) \"T3-NEW\"))")
                  + chk("sources_gone", "(and (null (tblsearch \"LAYER\" \"T3_SRC1\")) (null (tblsearch \"LAYER\" \"T3_SRC2\")))")
                  + chk("new_locked", "(zwt-dcl-locked \"T3-NEW\")")),
        "expect": {},
    },
    {
        "id": "object_rules",
        "doc": "OBJECT rules split a messy layer (door insert, text, inside a block too); what is left is no "
               "longer mixed, so its LAYER row applies; layer 0 objects never move",
        "setup": ['(zwt-dcl-lay "T4_MESS" nil nil)',
                  blk("ZWT_4DOOR", LINE2(900)).strip(),
                  blk("ZWT_4B", ["(list '(0 . \"TEXT\") '(8 . \"T4_MESS\") '(10 0.0 0.0 0.0) '(40 . 10.0) '(1 . \"in block\"))"]).strip(),
                  '(setq zwt-i (zwt-dcl-ins "ZWT_4DOOR" \'(0.0 0.0 0.0) "T4_MESS"))',
                  '(setq zwt-t (zwt-dcl-text "T4_MESS" \'(0.0 500.0 0.0) "Kitchen"))',
                  '(setq zwt-z (zwt-dcl-text "0" \'(0.0 900.0 0.0) "on zero"))',
                  '(setq zwt-a (zwt-dcl-line "T4_MESS" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))'],
        "input": (rows("OBJECT,T4_MESS,INSERT:*DOOR*,T4-DOOR,,,,,",
                       "OBJECT,*,TEXT,T4-ANNO,,,,,",
                       "LAYER,T4_MESS,,T4-LINES,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("door_moved", "(= (zwt-dcl-lay-of zwt-i) \"T4-DOOR\")")
                  + chk("text_moved", "(= (zwt-dcl-lay-of zwt-t) \"T4-ANNO\")")
                  + chk("block_text_moved", "(= (zwt-dcl-lay-of (entnext (tblobjname \"BLOCK\" \"ZWT_4B\"))) \"T4-ANNO\")")
                  + chk("zero_kept", "(= (zwt-dcl-lay-of zwt-z) \"0\")")
                  + chk("rest_renamed", "(= (zwt-dcl-lay-of zwt-a) \"T4-LINES\")")
                  + chk("mess_gone", "(null (tblsearch \"LAYER\" \"T4_MESS\"))")),
        "expect": {},
    },
    {
        "id": "mixed_layer",
        "doc": "a mixed layer's LAYER row waits for a tick: unticked -> unchanged, ticked -> renamed",
        "setup": ['(zwt-dcl-lay "T5_MIX" nil nil)',
                  '(setq zwt-t (zwt-dcl-text "T5_MIX" \'(0.0 0.0 0.0) "x"))',
                  '(setq zwt-a (zwt-dcl-line "T5_MIX" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))'],
        "input": (rows("LAYER,T5_MIX,,T5-NEW,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("is_mixed", "(nth 4 (assoc \"T5_MIX\" (cdr (assoc \"layers\" zwt-dcl-plan))))")
                  + chk("unticked_kept", "(= (zwt-dcl-lay-of zwt-a) \"T5_MIX\")")
                  + "(zwt-dcl-run nil '(\"T5_MIX\") nil)\n"
                  + chk("ticked_renamed", "(= (zwt-dcl-lay-of zwt-a) \"T5-NEW\")")),
        "expect": {},
    },
    {
        "id": "dup_blocks",
        "doc": "copies of a block (Door_2, Xref$0$Door, A$C<hex>) with the same contents merge into the base; "
               "a copy with other contents stays; a group without the base name gets it",
        "setup": [blk("ZWT_D6", LINE2(10)).strip(), blk("ZWT_D6_2", LINE2(10)).strip(),
                  blk("XR$0$ZWT_D6", LINE2(10)).strip(), blk("A$C1F2E", LINE2(10)).strip(),
                  blk("ZWT_D6_3", LINE2(10) + ["(list '(0 . \"CIRCLE\") '(8 . \"0\") '(10 0.0 0.0 0.0) '(40 . 3.0))"]).strip(),
                  blk("ZWT_D7_1", LINE2(20)).strip(), blk("ZWT_D7_2", LINE2(20)).strip(),
                  '(setq zwt-i2 (zwt-dcl-ins "ZWT_D6_2" \'(0.0 0.0 0.0) "0"))',
                  '(setq zwt-ix (zwt-dcl-ins "XR$0$ZWT_D6" \'(50.0 0.0 0.0) "0"))',
                  '(setq zwt-ip (zwt-dcl-ins "A$C1F2E" \'(100.0 0.0 0.0) "0"))',
                  '(setq zwt-i3 (zwt-dcl-ins "ZWT_D6_3" \'(150.0 0.0 0.0) "0"))',
                  '(setq zwt-i7 (zwt-dcl-ins "ZWT_D7_2" \'(200.0 0.0 0.0) "0"))',
                  '(zwt-dcl-ins "ZWT_D7_2" \'(250.0 0.0 0.0) "0")',
                  '(zwt-dcl-ins "ZWT_D7_1" \'(300.0 0.0 0.0) "0")'],
        "input": (rows("LAYER,NO_SUCH_LAYER,,X,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("i2_base", "(= (zwt-dcl-name-of zwt-i2) \"ZWT_D6\")")
                  + chk("ix_base", "(= (zwt-dcl-name-of zwt-ix) \"ZWT_D6\")")
                  + chk("ip_base", "(= (zwt-dcl-name-of zwt-ip) \"ZWT_D6\")")
                  + chk("copies_deleted", "(not (or (tblsearch \"BLOCK\" \"ZWT_D6_2\") (tblsearch \"BLOCK\" \"XR$0$ZWT_D6\") (tblsearch \"BLOCK\" \"A$C1F2E\")))")
                  + chk("different_kept", "(and (tblsearch \"BLOCK\" \"ZWT_D6_3\") (= (zwt-dcl-name-of zwt-i3) \"ZWT_D6_3\"))")
                  + chk("d7_base_name", "(= (zwt-dcl-name-of zwt-i7) \"ZWT_D7\")")
                  + chk("d7_copies_gone", "(not (or (tblsearch \"BLOCK\" \"ZWT_D7_1\") (tblsearch \"BLOCK\" \"ZWT_D7_2\")))")),
        "expect": {},
    },
    {
        "id": "block_redirect",
        "doc": "BLOCK row onto an existing different block redirects inserts: handle and XDATA kept, values by tag, "
               "the dropped value is reported; BLOCK row to a free name renames",
        "setup": [blk("ZWT_B8_OLD", LINE2(30) + [
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 1.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"t1\") '(2 . \"TAG1\") '(70 . 0))",
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 2.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"t3\") '(2 . \"TAG3\") '(70 . 0))"]).strip(),
                  blk("ZWT_B8_STD", LINE2(40) + [
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 1.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"t1\") '(2 . \"TAG1\") '(70 . 0))",
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 2.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"t2\") '(2 . \"TAG2\") '(70 . 0))"]).strip(),
                  blk("ZWT_B8_FREE", LINE2(50)).strip(),
                  '(setq zwt-f (zwt-dcl-ins "ZWT_B8_FREE" \'(500.0 0.0 0.0) "0"))',
                  '(setq zwt-i (zwt-dcl-ains "ZWT_B8_OLD" \'(0.0 0.0 0.0) \'(("TAG1" . "v1") ("TAG3" . "v3"))))',
                  '(setq zwt-h (cdr (assoc 5 (entget zwt-i))))'],
        "input": (rows("BLOCK,ZWT_B8_OLD,,ZWT_B8_STD,,,,,", "BLOCK,ZWT_B8_FREE,,A-B8-FREE,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chkv("lost_reported", "(equal (car (cdr (assoc \"lost\" zwt-dcl-plan))) (list zwt-h \"ZWT_B8_OLD\" \"TAG3\" \"v3\"))",
                         "(list zwt-h zwt-i (cdr (assoc \"lost\" zwt-dcl-plan)))")
                  + chk("redirected", "(= (zwt-dcl-name-of zwt-i) \"ZWT_B8_STD\")")
                  + chkv("handle_kept", "(eq (handent zwt-h) zwt-i)", "(list zwt-h (handent zwt-h) zwt-i (cdr (assoc 5 (entget zwt-i))))")
                  + chk("xdata_kept", "(assoc -3 (entget zwt-i '(\"ZWT_DCL\")))")
                  + chk("values_by_tag", "(equal (zwt-dcl-attvals zwt-i) '((\"TAG1\" . \"v1\") (\"TAG2\" . \"\")))")
                  + chk("old_def_gone", "(null (tblsearch \"BLOCK\" \"ZWT_B8_OLD\"))")
                  + chk("free_renamed", "(= (zwt-dcl-name-of zwt-f) \"A-B8-FREE\")")),
        "expect": {},
    },
    {
        "id": "actions_win",
        "doc": "an actions-file move wins over an OBJECT rule for the same object; dcl-actions-load reads Handle,Target,Reason",
        "setup": ['(zwt-dcl-lay "T9_A" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T9_A" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))',
                  '(setq zwt-b (zwt-dcl-line "T9_A" \'(0.0 100.0 0.0) \'(100.0 100.0 0.0)))'],
        "input": (rows("OBJECT,T9_A,LINE,T9-Y,,,,,")
                  + "(setq zwt-p (vl-filename-mktemp \"zwtact.csv\") zwt-fp (open zwt-p \"w\"))\n"
                  + "(write-line \"Handle,Target,Reason\" zwt-fp)\n"
                  + "(write-line (strcat (cdr (assoc 5 (entget zwt-a))) \",T9-X,looks like a wall\") zwt-fp)\n"
                  + "(write-line \"FFFFFF,T9-X,no such\" zwt-fp)\n"
                  + "(close zwt-fp)\n"
                  + "(setq zwt-acts (dcl-actions-load zwt-p))\n(vl-file-delete zwt-p)\n"
                  + chk("one_action", "(= (length (car zwt-acts)) 1)")
                  + chk("bad_handle_reported", "(= (length (cadr zwt-acts)) 1)")
                  + "(zwt-dcl-run (car zwt-acts) nil nil)\n"
                  + chk("action_won", "(= (zwt-dcl-lay-of zwt-a) \"T9-X\")")
                  + chk("rule_moved_other", "(= (zwt-dcl-lay-of zwt-b) \"T9-Y\")")),
        "expect": {},
    },
    {
        "id": "props_bylayer",
        "doc": "standard properties: true colour, linetype loaded from zwcadiso.lin, lineweight, plot, description; "
               "missing linetype reported; ByLayer reset of an overridden line",
        "setup": ['(zwt-dcl-lay "T10_L" nil nil)', '(zwt-dcl-lay "T10_M" nil nil)',
                  "(entmake '((0 . \"LINE\") (8 . \"T10_L\") (62 . 1) (370 . 50) (10 0.0 0.0 0.0) (11 100.0 0.0 0.0)))",
                  '(setq zwt-a (entlast))',
                  '(zwt-dcl-line "T10_M" \'(0.0 100.0 0.0) \'(100.0 100.0 0.0))'],
        "input": (rows("LAYER,T10_L,,T10-STD,\"10,200,30\",HIDDEN2,0.35,N,Walls test",
                       "LAYER,T10_M,,T10-MISS,,NO_SUCH_LT,,,")
                  + "(zwt-dcl-run nil nil T)\n"
                  + "(setq zwt-o (vla-Item (vla-get-Layers (vla-get-ActiveDocument (vlax-get-acad-object))) \"T10-STD\"))\n"
                  + chkv("truecolor", "(= (cdr (assoc 420 (entget (tblobjname \"LAYER\" \"T10-STD\")))) (+ (* 10 65536) (* 200 256) 30))",
                         "(list (entget (tblobjname \"LAYER\" \"T10-STD\")) (cdr (assoc \"problems\" zwt-dcl-res)))")
                  + chk("linetype", "(= (strcase (vla-get-Linetype zwt-o)) \"HIDDEN2\")")
                  + chk("lineweight", "(= (vla-get-Lineweight zwt-o) 35)")
                  + chk("no_plot", "(= (vla-get-Plottable zwt-o) :vlax-false)")
                  + chk("description", "(= (vla-get-Description zwt-o) \"Walls test\")")
                  + chk("missing_lt_reported", "(vl-some '(lambda (p) (wcmatch p \"*NO_SUCH_LT*\")) (cdr (assoc \"problems\" zwt-dcl-res)))")
                  + chk("bylayer_color", "(member (cdr (assoc 62 (entget zwt-a))) '(nil 256))")
                  + chk("bylayer_lw", "(member (cdr (assoc 370 (entget zwt-a))) '(nil -1))")),
        "expect": {},
    },
    {
        "id": "chain_conflict",
        "doc": "A -> B while B -> C: A is a conflict and stays, B is renamed to C",
        "setup": ['(zwt-dcl-lay "T12_A" nil nil)', '(zwt-dcl-lay "T12_B" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T12_A" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))',
                  '(setq zwt-b (zwt-dcl-line "T12_B" \'(0.0 100.0 0.0) \'(100.0 100.0 0.0)))'],
        "input": (rows("LAYER,T12_A,,T12_B,,,,,", "LAYER,T12_B,,T12-C,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("a_stays", "(= (zwt-dcl-lay-of zwt-a) \"T12_A\")")
                  + chk("b_renamed", "(= (zwt-dcl-lay-of zwt-b) \"T12-C\")")
                  + chk("conflict_reported", "(vl-some '(lambda (p) (wcmatch p \"*itself renamed*\")) (cdr (assoc \"problems\" zwt-dcl-res)))")),
        "expect": {},
    },
    {
        "id": "unicode_layer",
        "doc": "a layer named with \\U+ escapes (Arabic) matched exactly and renamed",
        "setup": ['(zwt-dcl-lay "UNI_\\\\U+062C\\\\U+062F\\\\U+0627\\\\U+0631" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "UNI_\\\\U+062C\\\\U+062F\\\\U+0627\\\\U+0631" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))'],
        "input": (rows("LAYER,UNI_\\U+062C\\U+062F\\U+0627\\U+0631,,A-WALL-UNI,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("renamed", "(= (zwt-dcl-lay-of zwt-a) \"A-WALL-UNI\")")),
        "expect": {},
    },
    {
        "id": "one_undo",
        "doc": "dcl-apply inside a command (ZWTDCLRUN) is undone by one U",
        "setup": ['(zwt-dcl-lay "T13_OLD" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T13_OLD" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0)))'],
        "input": (rows("LAYER,T13_OLD,,T13-NEW,3,,,,")
                  + "(setq zwt-dcl-plan (dcl-scan zwt-dcl-rows nil))\n"
                  + "ZWTDCLRUN\n_.U\n"
                  + chk("back_on_old", "(= (zwt-dcl-lay-of zwt-a) \"T13_OLD\")")
                  + chk("new_gone", "(null (tblsearch \"LAYER\" \"T13-NEW\"))")),
        "expect": {},
    },
    {
        "id": "flags",
        "doc": "geometry flags on one layer (mm): wall pair, door arc + leaf, 3-line window, furniture block x5, "
               "annotation minority",
        "setup": ['(zwt-dcl-lay "T14_F" nil nil)', "(setvar \"INSUNITS\" 4)",
                  blk("ZWT_14CHAIR", LINE2(400)).strip(),
                  '(zwt-dcl-line "T14_F" \'(0.0 0.0 0.0) \'(3000.0 0.0 0.0))',
                  '(zwt-dcl-line "T14_F" \'(0.0 200.0 0.0) \'(3000.0 200.0 0.0))',
                  "(entmake '((0 . \"ARC\") (8 . \"T14_F\") (10 5000.0 0.0 0.0) (40 . 900.0) (50 . 0.0) (51 . 1.5707963)))",
                  '(zwt-dcl-line "T14_F" \'(5000.0 0.0 0.0) \'(5000.0 900.0 0.0))',
                  '(zwt-dcl-line "T14_F" \'(8000.0 0.0 0.0) \'(9200.0 0.0 0.0))',
                  '(zwt-dcl-line "T14_F" \'(8000.0 100.0 0.0) \'(9200.0 100.0 0.0))',
                  '(zwt-dcl-line "T14_F" \'(8000.0 200.0 0.0) \'(9200.0 200.0 0.0))',
                  '(foreach x \'(0.0 1000.0 2000.0 3000.0 4000.0) (zwt-dcl-ins "ZWT_14CHAIR" (list x 5000.0 0.0) "T14_F"))',
                  '(zwt-dcl-text "T14_F" \'(0.0 8000.0 0.0) "note")'],
        "input": ("(setq zwt-ents (mapcar '(lambda (e) (cons e (entget e))) (vl-remove-if-not "
                  "'(lambda (e) (= (cdr (assoc 8 (entget e))) \"T14_F\")) (dcl-space-ents))))\n"
                  + "(setq zwt-fl (dcl-layer-flags zwt-ents))\n"
                  + chk("wall", "(assoc \"wall\" zwt-fl)")
                  + chk("door", "(assoc \"door\" zwt-fl)")
                  + chk("window", "(assoc \"window\" zwt-fl)")
                  + chk("furniture_5", "(>= (cadr (assoc \"furniture\" zwt-fl)) 5)")
                  + chk("annotation", "(assoc \"annotation\" zwt-fl)")),
        "expect": {},
    },
    {
        "id": "svg_profile",
        "doc": "layer profile + SVG file: elements with handle ids, ASCII JSON for a \\U+ name",
        "setup": ['(zwt-dcl-lay "T15_S" nil nil)',
                  '(setq zwt-a (zwt-dcl-line "T15_S" \'(0.0 0.0 0.0) \'(100.0 50.0 0.0)))',
                  "(entmake '((0 . \"CIRCLE\") (8 . \"T15_S\") (10 50.0 50.0 0.0) (40 . 10.0)))",
                  '(zwt-dcl-text "T15_S" \'(0.0 80.0 0.0) "Fa\\\\U+00E7ade & <x>")'],
        "input": ("(setq *dcl-def-ids* nil zwt-ents (cdr (assoc \"T15_S\" (dcl-group-by-layer (dcl-space-ents)))))\n"
                  "(setq zwt-pr (dcl-layer-profile \"T15_S\" zwt-ents nil (dcl-scan nil nil) nil))\n"
                  + chk("count_3", "(= (cdr (assoc \"count\" (car zwt-pr))) 3)")
                  + chk("elems_3", "(= (length (cadr zwt-pr)) 3)")
                  + chk("bbox", "(equal (cadddr zwt-pr) '(0.0 0.0 100.0 80.0) 1.0)")
                  + "(setq zwt-p (vl-filename-mktemp \"zwtdcl.svg\"))\n"
                  + "(dcl-svg-write zwt-p (cadr zwt-pr) (caddr zwt-pr) (cadddr zwt-pr) \"#111\")\n"
                  + "(setq zwt-fp (open zwt-p \"r\") zwt-all \"\")\n"
                  + "(while (setq zwt-ln (read-line zwt-fp)) (setq zwt-all (strcat zwt-all zwt-ln)))\n(close zwt-fp)\n(vl-file-delete zwt-p)\n"
                  + chk("line_id", "(vl-string-search (strcat \"<line id=\\\"h\" (cdr (assoc 5 (entget zwt-a)))) zwt-all)")
                  # ZWCAD stores \\U+00E7 in TEXT as the ANSI byte, so either reference is right
                  + chkv("xml_escaped", "(or (vl-string-search \"Fa&#x00E7;ade &amp; &lt;x&gt;\" zwt-all) "
                         "(vl-string-search \"Fa&#231;ade &amp; &lt;x&gt;\" zwt-all))", "zwt-all")
                  + chk("json_ascii", "(= (dcl-ascii (strcat \"a\" (chr 231))) \"a\\\\u00E7\")")),
        "expect": {},
    },
    {
        "id": "csv_bom",
        "doc": "a UTF-8 byte-order mark in front of Type (Excel 'CSV UTF-8') still reads every column",
        "setup": [],
        "input": ("(setq zwt-p (vl-filename-mktemp \"zwtbom.csv\") zwt-fp (open zwt-p \"w\"))\n"
                  "(write-line (strcat (chr 239) (chr 187) (chr 191) \"Type,Old,Match,New\") zwt-fp)\n"
                  "(write-line \"LAYER,X1,,A-X1\" zwt-fp)\n(close zwt-fp)\n"
                  "(setq zwt-ld (dcl-std-load zwt-p))\n(vl-file-delete zwt-p)\n"
                  + chkv("bom_row", "(and (= (length (car zwt-ld)) 1) (null (cadr zwt-ld)))", "zwt-ld")),
        "expect": {},
    },
    {
        "id": "block_chain_cycle",
        "doc": "BLOCK chain (A -> B while B -> C) is a conflict; a redirect into a block that holds the source "
               "is a conflict (no block holding itself)",
        "setup": [blk("ZWT_C16_A", LINE2(11)).strip(), blk("ZWT_C16_B", LINE2(12)).strip(),
                  blk("ZWT_C16_LEAF", LINE2(13)).strip(),
                  blk("ZWT_C16_FRAME", LINE2(14) + ["(list '(0 . \"INSERT\") '(2 . \"ZWT_C16_LEAF\") '(8 . \"0\") '(10 0.0 0.0 0.0))"]).strip(),
                  '(setq zwt-a (zwt-dcl-ins "ZWT_C16_A" \'(0.0 0.0 0.0) "0"))',
                  '(setq zwt-l (zwt-dcl-ins "ZWT_C16_LEAF" \'(100.0 0.0 0.0) "0"))'],
        "input": (rows("BLOCK,ZWT_C16_A,,ZWT_C16_B,,,,,", "BLOCK,ZWT_C16_B,,ZWT_C16_C,,,,,",
                       "BLOCK,ZWT_C16_LEAF,,ZWT_C16_FRAME,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chkv("chain_conflict", "(vl-some '(lambda (op) (and (= (car op) \"conflict\") (= (cadr op) \"ZWT_C16_A\"))) (cdr (assoc \"blocks\" zwt-dcl-plan)))",
                         "(cdr (assoc \"blocks\" zwt-dcl-plan))")
                  + chk("a_kept", "(= (zwt-dcl-name-of zwt-a) \"ZWT_C16_A\")")
                  + chk("b_renamed", "(tblsearch \"BLOCK\" \"ZWT_C16_C\")")
                  + chk("cycle_conflict", "(vl-some '(lambda (op) (and (= (car op) \"conflict\") (= (cadr op) \"ZWT_C16_LEAF\"))) (cdr (assoc \"blocks\" zwt-dcl-plan)))")
                  + chk("leaf_kept", "(and (tblsearch \"BLOCK\" \"ZWT_C16_LEAF\") (= (zwt-dcl-name-of zwt-l) \"ZWT_C16_LEAF\"))")),
        "expect": {},
    },
    {
        "id": "dup_nested",
        "doc": "copies holding different nested blocks don't merge; same nested contents do",
        "setup": [blk("ZWT_N17GLASS", LINE2(5)).strip(), blk("ZWT_N17GLASS_2", LINE2(6)).strip(),
                  blk("ZWT_N17FRAME", LINE2(20) + ["(list '(0 . \"INSERT\") '(2 . \"ZWT_N17GLASS\") '(8 . \"0\") '(10 0.0 0.0 0.0))"]).strip(),
                  blk("ZWT_N17FRAME_2", LINE2(20) + ["(list '(0 . \"INSERT\") '(2 . \"ZWT_N17GLASS_2\") '(8 . \"0\") '(10 0.0 0.0 0.0))"]).strip(),
                  '(setq zwt-f2 (zwt-dcl-ins "ZWT_N17FRAME_2" \'(0.0 0.0 0.0) "0"))'],
        "input": (rows("LAYER,NO_SUCH_LAYER,,X,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chk("frame2_kept", "(and (tblsearch \"BLOCK\" \"ZWT_N17FRAME_2\") (= (zwt-dcl-name-of zwt-f2) \"ZWT_N17FRAME_2\"))")),
        "expect": {},
    },
    {
        "id": "block_case_rename",
        "doc": "a block renamed to the same name in another case: one block, new case, inserts follow",
        "setup": [blk("zwt_k18_door", LINE2(7)).strip(),
                  '(setq zwt-i (zwt-dcl-ins "zwt_k18_door" \'(0.0 0.0 0.0) "0"))'],
        "input": (rows("BLOCK,zwt_k18_door,,ZWT_K18_DOOR,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + "(setq zwt-n 0 zwt-d (tblnext \"BLOCK\" T))\n"
                  + "(while zwt-d (if (= (strcase (cdr (assoc 2 zwt-d))) \"ZWT_K18_DOOR\") (setq zwt-n (1+ zwt-n))) (setq zwt-d (tblnext \"BLOCK\")))\n"
                  + chkv("one_record", "(= zwt-n 1)", "zwt-n")
                  + chkv("new_case", "(= (zwt-dcl-name-of zwt-i) \"ZWT_K18_DOOR\")", "(zwt-dcl-name-of zwt-i)")),
        "expect": {},
    },
    {
        "id": "lost_after_dup",
        "doc": "duplicate copies merged into a survivor that a BLOCK row then redirects: lost values of every "
               "copy's inserts are reported",
        "setup": [blk("ZWT_L19_1", LINE2(8) + [
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 1.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"n\") '(2 . \"NOTE\") '(70 . 0))"]).strip(),
                  blk("ZWT_L19_2", LINE2(8) + [
                      "(list '(0 . \"ATTDEF\") '(8 . \"0\") '(10 0.0 1.0 0.0) '(40 . 1.0) '(1 . \"\") '(3 . \"n\") '(2 . \"NOTE\") '(70 . 0))"]).strip(),
                  blk("ZWT_L19_STD", LINE2(9)).strip(),
                  '(zwt-dcl-ains "ZWT_L19_1" \'(0.0 0.0 0.0) \'(("NOTE" . "a")))',
                  '(zwt-dcl-ains "ZWT_L19_2" \'(50.0 0.0 0.0) \'(("NOTE" . "b")))'],
        "input": (rows("BLOCK,ZWT_L19,,ZWT_L19_STD,,,,,")
                  + "(zwt-dcl-run nil nil nil)\n"
                  + chkv("two_lost", "(= (length (cdr (assoc \"lost\" zwt-dcl-plan))) 2)", "(cdr (assoc \"lost\" zwt-dcl-plan))")),
        "expect": {},
    },
    {
        "id": "apply_error_relock",
        "doc": "an error midway through dcl-apply still puts the layer locks back and reports the error",
        "setup": ['(zwt-dcl-lay "T20_L" T nil)', '(zwt-dcl-line "T20_L" \'(0.0 0.0 0.0) \'(100.0 0.0 0.0))'],
        "input": ("(setq zwt-r (dcl-apply (list (cons \"moves\" nil) (cons \"layers\" nil) "
                  "(cons \"blocks\" (list (list \"dup\" \"X\" \"Y\" 5)))) nil nil nil))\n"
                  + chkv("error_reported", "(assoc \"error\" zwt-r)", "zwt-r")
                  + chk("relocked", "(zwt-dcl-locked \"T20_L\")")
                  + chk("state_cleared", "(null *dcl-lock-states*)")),
        "expect": {},
    },
    {
        "id": "speed_flags",
        "doc": "the sweep-based wall / window / door flags give the same counts as the old pairwise ones "
               "(mm and 25.4 mm per unit) and stay fast on ~13k segments; timings go to out/dwgclean_timing.txt",
        "timeout": 240,
        "setup": [],
        "input": ("(load " + L(OLD_FLAGS) + ")\n"
                  # synthetic layer as dxf lists: runs of collinear 900 pieces (pipes), 150 dashes, windows, doors
                  "(defun zwt-dcl-synth (nRuns nSeg nArcs / out h ln k i x y a c s ang)\n"
                  "  (setq h 0)\n"
                  "  (defun ln (p q) (setq h (1+ h) out (cons (list '(0 . \"LINE\") (cons 5 (itoa h)) (cons 10 p) (cons 11 q)) out)))\n"
                  "  (setq k 0)\n"
                  "  (repeat nRuns\n"
                  "    (setq ang (if (= (rem k 3) 2) (/ pi 6.0) 0.0) c (cos ang) s (sin ang) i 0 y (* k 300.0))\n"
                  "    (repeat nSeg\n"
                  "      (setq x (* i 1000.0))\n"
                  "      (ln (list (- (* c x) (* s y)) (+ (* s x) (* c y)) 0.0) (list (- (* c (+ x 900.0)) (* s y)) (+ (* s (+ x 900.0)) (* c y)) 0.0))\n"
                  "      (setq x (+ x 100.0))\n"
                  "      (if (= (rem i 4) 0) (ln (list x (+ y 7.0) 0.0) (list (+ x 40.0) (+ y 7.0) 0.0)))\n"
                  "      (setq i (1+ i)))\n"
                  "    (setq k (1+ k)))\n"
                  "  (setq i 0)\n"
                  "  (repeat (/ nRuns 2)\n"
                  "    (setq x (* i 2500.0) y -3000.0)\n"
                  "    (ln (list x y 0.0) (list (+ x 1200.0) y 0.0)) (ln (list x (+ y 100.0) 0.0) (list (+ x 1200.0) (+ y 100.0) 0.0))\n"
                  "    (ln (list x (+ y 200.0) 0.0) (list (+ x 1200.0) (+ y 200.0) 0.0))\n"
                  "    (setq i (1+ i)))\n"
                  "  (setq i 0)\n"
                  "  (repeat nArcs\n"
                  "    (setq x (* i 3000.0) y -8000.0 h (1+ h))\n"
                  "    (setq out (cons (list '(0 . \"ARC\") (cons 5 (itoa h)) (list 10 x y 0.0) (cons 40 (if (= (rem i 5) 0) 30.0 900.0)) (cons 50 0.0) (cons 51 (/ pi 2.0))) out))\n"
                  "    (ln (list x y 0.0) (list x (+ y (if (= (rem i 5) 0) 30.0 900.0)) 0.0))\n"
                  "    (if (= (rem i 7) 0) (ln (list (+ x 5000.0) y 0.0) (list (+ x 5900.0) y 0.0)))\n"
                  "    (setq i (1+ i)))\n"
                  "  out)\n"
                  "(defun zwt-dcl-bk (dl) (dcl-seg-buckets (dcl-seg-infos dl)))\n"
                  "(defun zwt-dcl-obk (dl) (zwt-old-seg-buckets (dcl-seg-infos dl)))\n"
                  "(defun zwt-dcl-ms (t0) (- (getvar \"MILLISECS\") t0))\n"
                  "(setq zwt-small (zwt-dcl-synth 12 50 120) zwt-tm nil)\n"
                  "(foreach mm '(1.0 25.4)\n"
                  "  (setq zwt-t0 (getvar \"MILLISECS\") zwt-obk (zwt-dcl-obk zwt-small)\n"
                  "        zwt-o (list (zwt-old-flag-wall zwt-obk mm) (zwt-old-flag-window zwt-obk mm) (zwt-old-flag-door zwt-small mm))\n"
                  "        zwt-tm (cons (list \"old_small\" mm (zwt-dcl-ms zwt-t0)) zwt-tm))\n"
                  "  (setq zwt-t0 (getvar \"MILLISECS\") zwt-bk (zwt-dcl-bk zwt-small)\n"
                  "        zwt-n (list (dcl-flag-wall zwt-bk mm) (dcl-flag-window zwt-bk mm) (dcl-flag-door zwt-small mm))\n"
                  "        zwt-tm (cons (list \"new_small\" mm (zwt-dcl-ms zwt-t0)) zwt-tm))\n"
                  "  (setq zwt-tm (cons (list \"counts\" mm (mapcar 'cadr zwt-o) (mapcar 'cadr zwt-n)) zwt-tm))\n"
                  "  (zwt-dcl-chkv (strcat \"same_counts_\" (rtos mm 2 1)) (equal (mapcar 'cadr zwt-o) (mapcar 'cadr zwt-n))\n"
                  "                (list (mapcar 'cadr zwt-o) (mapcar 'cadr zwt-n)))\n"
                  "  (zwt-dcl-chkv (strcat \"flags_found_\" (rtos mm 2 1)) (vl-every '(lambda (f) (> (cadr f) 0)) (if (= mm 1.0) zwt-n (list (car zwt-n)))) (mapcar 'cadr zwt-n)))\n"
                  "(setq zwt-big (zwt-dcl-synth 120 80 1500))\n"
                  "(foreach mm '(1.0 25.4)\n"
                  "  (setq zwt-t0 (getvar \"MILLISECS\") zwt-bk (zwt-dcl-bk zwt-big)\n"
                  "        zwt-n (list (dcl-flag-wall zwt-bk mm) (dcl-flag-window zwt-bk mm) (dcl-flag-door zwt-big mm))\n"
                  "        zwt-ms (zwt-dcl-ms zwt-t0)\n"
                  "        zwt-tm (cons (list \"new_big\" mm (length zwt-big) zwt-ms (mapcar 'cadr zwt-n)) zwt-tm))\n"
                  "  (zwt-dcl-chkv (strcat \"big_fast_\" (rtos mm 2 1)) (< zwt-ms 20000) zwt-ms))\n"
                  # counters, group count, ascii on a long line
                  # 50k keys over 300 names (a big drawing's layers): alist counter vs dcl-count-keys
                  "(setq zwt-keys nil zwt-i 0)\n"
                  "(repeat 50000 (setq zwt-i (1+ zwt-i) zwt-keys (cons (strcat \"LAYER-\" (itoa (rem (* zwt-i 7919) 300))) zwt-keys)))\n"
                  "(setq zwt-t0 (getvar \"MILLISECS\") zwt-ob nil) (foreach k zwt-keys (setq zwt-ob (dcl-bump k 1 zwt-ob)))\n"
                  "(setq zwt-tm (cons (list \"bump_50k_300\" (zwt-dcl-ms zwt-t0)) zwt-tm))\n"
                  "(setq zwt-t0 (getvar \"MILLISECS\") zwt-ck (dcl-count-keys zwt-keys) zwt-tm (cons (list \"count_keys_50k_300\" (zwt-dcl-ms zwt-t0)) zwt-tm))\n"
                  + chkv("count_keys", "(and (= (length zwt-ck) 300) (= (apply '+ (mapcar 'cdr zwt-ck)) 50000) "
                         "(vl-every '(lambda (p) (= (cdr p) (cdr (assoc (car p) zwt-ob)))) zwt-ck))", "(length zwt-ck)")
                  + chkv("count_keys_mixed_case", "(equal (vl-sort (dcl-count-keys '(\"b\" \"A\" \"a\" \"B\" \"a\")) '(lambda (x y) (< (car x) (car y)))) "
                         "'((\"A\" . 1) (\"B\" . 1) (\"a\" . 2) (\"b\" . 1)))", "(dcl-count-keys '(\"b\" \"A\" \"a\" \"B\" \"a\"))")
                  + chkv("group_count", "(and (= (length (setq zwt-gc (dcl-group-count '((4 10) (0 3) (4 10) (4 11) (4 10))))) 3) "
                         "(= (cdr (assoc '(4 10) zwt-gc)) 3) (= (cdr (assoc '(0 3) zwt-gc)) 1))",
                         "(dcl-group-count '((4 10) (0 3) (4 10) (4 11) (4 10)))")
                  + "(setq zwt-s \"\") (repeat 2000 (setq zwt-s (strcat zwt-s \"abcdefghij\"))) (setq zwt-s (strcat zwt-s (chr 231)))\n"
                  "(setq zwt-t0 (getvar \"MILLISECS\") zwt-a (dcl-ascii zwt-s) zwt-tm (cons (list \"ascii_20k\" (zwt-dcl-ms zwt-t0)) zwt-tm))\n"
                  + chk("ascii_long", "(and (= (strlen zwt-a) 20006) (= (substr zwt-a 20001) \"\\\\u00E7\"))")
                  + "(zwt-write " + L(TIMING_OUT) + " (vl-prin1-to-string (reverse zwt-tm)))\n"),
        "expect": {},
    },
    {
        "id": "defs_cache",
        "doc": "block <defs> are rendered once per export (cache on) and never kept outside an export (cache off)",
        "setup": [blk("ZWT_C21_B", LINE2(21)).strip(),
                  '(zwt-dcl-lay "T21_A" nil nil)', '(zwt-dcl-lay "T21_B" nil nil)',
                  '(zwt-dcl-ins "ZWT_C21_B" \'(0.0 0.0 0.0) "T21_A")', '(zwt-dcl-ins "ZWT_C21_B" \'(100.0 0.0 0.0) "T21_B")'],
        "input": ("(setq *dcl-def-ids* nil *dcl-def-cache* nil *dcl-def-caching* nil)\n"
                  "(setq zwt-g (dcl-group-by-layer (dcl-space-ents)))\n"
                  "(setq zwt-pa (dcl-layer-profile \"T21_A\" (cdr (assoc \"T21_A\" zwt-g)) nil (dcl-scan nil nil) nil))\n"
                  "(setq zwt-pb (dcl-layer-profile \"T21_B\" (cdr (assoc \"T21_B\" zwt-g)) nil (dcl-scan nil nil) nil))\n"
                  "(setq zwt-p (vl-filename-mktemp \"zwtdcl.svg\"))\n"
                  "(dcl-svg-write zwt-p (cadr zwt-pa) (caddr zwt-pa) '(0.0 0.0 200.0 50.0) \"#111\")\n"
                  + chk("off_no_cache", "(null *dcl-def-cache*)")
                  + "(setq *dcl-def-caching* T)\n"
                  "(dcl-svg-write zwt-p (cadr zwt-pa) (caddr zwt-pa) '(0.0 0.0 200.0 50.0) \"#111\")\n"
                  "(dcl-svg-write zwt-p (cadr zwt-pb) (caddr zwt-pb) '(0.0 0.0 200.0 50.0) \"#111\")\n"
                  + chkv("one_entry", "(= (length *dcl-def-cache*) 1)", "*dcl-def-cache*")
                  + "(setq zwt-fp (open zwt-p \"r\") zwt-all \"\")\n"
                  "(while (setq zwt-ln (read-line zwt-fp)) (setq zwt-all (strcat zwt-all zwt-ln)))\n(close zwt-fp)\n(vl-file-delete zwt-p)\n"
                  "(setq *dcl-def-cache* nil *dcl-def-caching* nil)\n"
                  + chkv("def_written", "(and (vl-string-search \"<g id=\\\"b\" zwt-all) (vl-string-search \"<use\" zwt-all) "
                         "(= 2 (length (vl-remove-if-not '(lambda (x) x) (list (vl-string-search \"<line\" zwt-all) "
                         "(vl-string-search \"<line\" zwt-all (1+ (vl-string-search \"<line\" zwt-all))))))))", "zwt-all")),
        "expect": {},
    },
]
