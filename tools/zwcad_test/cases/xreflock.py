"""XrefLock RefLock (REFEDIT working-set lock) test cases for tools/zwcad_test/zwtest.py.

Cases open the block insert with -REFEDIT and a typed pick (ZWCAD 2024 opens it
with no further prompt), put objects in the pickfirst set with sssetfirst (the
pickfirst reactor runs the filters, as for a click) and check what stays
selected through (zwt-xl-chk name ok), which uses zwt-fail: a failed check shows
up as "setup: <name>". Every case closes REFEDIT with zwt-xl-close
(REFCLOSE from LISP with CMDDIA 0 / EXPERT 5, so no dialog). check_log looks
for case["log"]: a list of {event, **data fields} that must each match one
new log line.

Fixture fix(block) (case setup): block <block> = lines (0,0)-(10,0) and
(0,0)-(0,10), inserted at 0,0 (zwt-ins); host lines (50,0)-(60,0) (zwt-host2)
and, last, (50,20)-(60,20) (zwt-host, the harness source). drawn_object saves
a third line into its block, so it uses its own block ZWT_XLD; the others use
ZWT_XLB, which no case changes.

A REFEDIT a failed case leaves open can only be discarded after zwt-reset has
erased its objects (the harness resets before COMMON_SETUP), so every case
closes its own edit.
"""

TOOL_DIR = "XrefLock"
ENTRY = "XrefLock.lsp"
ROOT_VAR = "*xlk-root-dir*"
LOG_STEM = "xreflock"
ENV_KEYS = []

COMMON_SETUP = [
    "(defun zwt-xl-chk (name ok) (if (not ok) (zwt-fail name)) (princ))",
    "(defun zwt-xl-ss (lst / s) (setq s (ssadd)) (foreach e lst (ssadd e s)) s)",
    "(defun zwt-xl-has (ss lst) (if (null lst) (null ss) (and ss (= (sslength ss) (length lst)) "
    "(apply 'and (mapcar '(lambda (e) (if (ssmemb e ss) T nil)) lst)))))",
    # entities after e (the REFEDIT copies and anything drawn later)
    "(defun zwt-xl-after (e / out) (while (setq e (entnext e)) (setq out (cons e out))) (reverse out))",
    "(defun zwt-xl-blk-count (name / e n) (setq n 0 e (tblobjname \"BLOCK\" name)) "
    "(while (setq e (entnext e)) (setq n (1+ n))) n)",
    # REFCLOSE from LISP without dialogs; at most 3 extra Enters, then cancel
    "(defun zwt-xl-close (opt / cd ex n r) (setq cd (getvar \"CMDDIA\") ex (getvar \"EXPERT\")) "
    "(setvar \"CMDDIA\" 0) (setvar \"EXPERT\" 5) "
    "(setq r (vl-catch-all-apply '(lambda () (command \"_.REFCLOSE\" opt) (setq n 0) "
    "(while (and (> (getvar \"CMDACTIVE\") 0) (< n 3)) (command \"\") (setq n (1+ n))) "
    "(if (> (getvar \"CMDACTIVE\") 0) (command))))) "
    "(setvar \"CMDDIA\" cd) (setvar \"EXPERT\" ex) "
    "(if (vl-catch-all-error-p r) (zwt-fail (strcat \"zwt-xl-close: \" (vl-catch-all-error-message r)))) (princ))",
    # Enter at most 3 times while a command waits, then cancel (never loops)
    "(defun zwt-xl-finish (/ n) (setq n 0) (while (and (> (getvar \"CMDACTIVE\") 0) (< n 3)) "
    "(command \"\") (setq n (1+ n))) (if (> (getvar \"CMDACTIVE\") 0) (command)) (princ))",
    "(defun zwt-xl-blockdef (name) (if (not (tblsearch \"BLOCK\" name)) (progn "
    "(entmake (list '(0 . \"BLOCK\") (cons 2 name) '(70 . 0) '(10 0.0 0.0 0.0))) "
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 0.0 0.0) (11 10.0 0.0 0.0))) "
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 0.0 0.0 0.0) (11 0.0 10.0 0.0))) "
    "(entmake '((0 . \"ENDBLK\"))))) (princ))",
    # T if every entity in lst is a LINE
    "(defun zwt-xl-lines-p (lst) (apply 'and (mapcar '(lambda (e) (= (cdr (assoc 0 (entget e))) \"LINE\")) lst)))",
    # a case that failed mid-edit must not leak REFEDIT into the next one
    "(if (xlk-re-layer-open-p) (zwt-xl-close \"_D\"))",
    "(zwt-xl-blockdef \"ZWT_XLB\")",
    "(zwt-xl-blockdef \"ZWT_XLD\")",
    "(sssetfirst nil nil)",
    "(setq *xlk-re-active* T)",
    "(xlk-re-clear)",
]


def fix(block="ZWT_XLB"):
    return [
        "(entmake '((0 . \"INSERT\") (2 . \"%s\") (8 . \"0\") (10 0.0 0.0 0.0)))" % block,
        "(setq zwt-ins (entlast))",
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 50.0 0.0 0.0) (11 60.0 0.0 0.0)))",
    "(setq zwt-host2 (entlast))",
    "(entmake '((0 . \"LINE\") (8 . \"0\") (10 50.0 20.0 0.0) (11 60.0 20.0 0.0)))",
        "(setq zwt-host (entlast))",
    ]


FIX = fix()

# -REFEDIT on the insert (typed point on its (0,0)-(10,0) line); the copies
# are the entities after zwt-host
OPEN = "_-REFEDIT\n5,0\n(setq zwt-copies (zwt-xl-after zwt-host))\n"


def chk(name, ok_expr):
    return "(zwt-xl-chk %s %s)\n" % ('"%s"' % name, ok_expr)


def pick(lst):
    """Put objects in the pickfirst set; the pickfirst reactor filters it."""
    return "(sssetfirst nil (zwt-xl-ss %s))\n" % lst


def kept(name, lst):
    return chk(name, "(zwt-xl-has (ssget \"_I\") %s)" % lst)


CLOSE_S = "(sssetfirst nil nil)\n(zwt-xl-close \"_S\")\n"
CLOSE_D = "(sssetfirst nil nil)\n(zwt-xl-close \"_D\")\n"

CASES = [
    {
        "id": "loaded",
        "doc": "REFLOCK commands defined, RefLock on, both tagged reactors installed",
        "setup": FIX,
        "input": (chk("xlk_loaded", "(= *xlk-loaded* T)")
                  + chk("commands", "(and c:REFLOCK c:RFL c:REFLOCKON c:REFLOCKOFF)")
                  + chk("reflock_on", "(= *xlk-re-active* T)")
                  + chk("one_cmd_reactor", "(= 1 (length (vl-remove-if-not '(lambda (r) "
                        "(equal (vlr-data r) \"XREFLOCK_REFEDIT_REACTOR\")) "
                        "(apply 'append (mapcar 'cdr (vlr-reactors :vlr-command-reactor))))))")
                  + chk("one_pf_reactor", "(= 1 (length (vl-remove-if-not '(lambda (r) "
                        "(equal (vlr-data r) \"XREFLOCK_PICKFIRST_REACTOR\")) "
                        "(apply 'append (mapcar 'cdr (vlr-reactors :vlr-miscellaneous-reactor))))))")
                  + chk("not_open", "(not (xlk-re-layer-open-p))")),
        "expect": {},
    },
    {
        "id": "handle_compare",
        "doc": "xlk-re-handle-above-p: hex by length then string, case-insensitive, equal is not above",
        "setup": FIX,
        "input": (chk("6B_68", "(xlk-re-handle-above-p \"6B\" \"68\")")
                  + chk("68_6B", "(not (xlk-re-handle-above-p \"68\" \"6B\"))")
                  + chk("100_FF", "(xlk-re-handle-above-p \"100\" \"FF\")")
                  + chk("FF_100", "(not (xlk-re-handle-above-p \"FF\" \"100\"))")
                  + chk("lower_case", "(xlk-re-handle-above-p \"6b\" \"6A\")")
                  + chk("equal", "(not (xlk-re-handle-above-p \"6A\" \"6A\"))")
                  + chk("A_9", "(xlk-re-handle-above-p \"A\" \"9\")")),
        "expect": {},
    },
    {
        "id": "outside_refedit",
        "doc": "No REFEDIT: nothing dropped; a stale DONE mark whose RefEdit layer is gone is "
               "closed (logged via PICKFIRST) and drops nothing",
        "setup": FIX,
        "input": (pick("(list zwt-ins zwt-host zwt-host2)")
                  + kept("all_kept", "(list zwt-ins zwt-host zwt-host2)")
                  + "(sssetfirst nil nil)\n"
                  + "(setq *xlk-re-mark* (cdr (assoc 5 (entget zwt-host))) *xlk-re-mark-cmd* \"DONE\" "
                    "*xlk-re-layer* \"ZWT_NO_SUCH_LAYER\")\n"
                  + pick("(list zwt-host)")
                  + kept("stale_kept", "(list zwt-host)")
                  + chk("stale_cleared", "(null *xlk-re-mark*)")
                  + "(sssetfirst nil nil)\n"),
        "expect": {},
        "log": [{"event": "REFLOCK_CLOSED", "cmd": "PICKFIRST"}],
    },
    {
        "id": "refedit_filter",
        "doc": "-REFEDIT: mark = host handle, RefEdit layer remembered; host lines and the edited "
               "INSERT dropped from pickfirst, the 2 LINE copies kept; REFCLOSE Save clears the state",
        "setup": FIX,
        "input": (OPEN
                  + chk("two_copies", "(= (length zwt-copies) 2)")
                  + chk("copies_lines", "(zwt-xl-lines-p zwt-copies)")
                  + chk("layer_open", "(xlk-re-edit-open-p)")
                  + chk("layer_name", "(= *xlk-re-layer* \"0-REFEDIT0\")")
                  + chk("insert_moved", "(= (strcase (cdr (assoc 8 (entget zwt-ins)))) \"0-REFEDIT0\")")
                  + chk("mark_host", "(= *xlk-re-mark* (cdr (assoc 5 (entget zwt-host))))")
                  + chk("mark_done", "(= *xlk-re-mark-cmd* \"DONE\")")
                  + chk("state_open", "(= (xlk-re-state-name) \"open\")")
                  + chk("copy_in_set", "(xlk-re-in-working-set-p (car zwt-copies))")
                  + chk("host_not_in_set", "(not (xlk-re-in-working-set-p zwt-host))")
                  + pick("(append (list zwt-host zwt-host2 zwt-ins) zwt-copies)")
                  + kept("copies_only", "zwt-copies")
                  + "(sssetfirst nil nil)\n"
                  + pick("(list zwt-host)")
                  + kept("host_only_empty", "nil")
                  + CLOSE_S
                  + chk("closed_layer", "(not (xlk-re-layer-open-p))")
                  + chk("closed_layer_name", "(null *xlk-re-layer*)")
                  + chk("closed_mark", "(null *xlk-re-mark*)")
                  + chk("closed_state", "(= (xlk-re-state-name) \"closed\")")
                  + pick("(list zwt-host zwt-host2)")
                  + kept("after_close_kept", "(list zwt-host zwt-host2)")
                  + "(sssetfirst nil nil)\n"),
        "expect": {},
        "log": [{"event": "REFLOCK_MARK", "cmd": "-REFEDIT"},
                {"event": "REFLOCK_FILTERED", "count_before": 5, "dropped": 3, "count_after": 2},
                {"event": "REFLOCK_FILTERED", "count_before": 1, "dropped": 1, "count_after": 0},
                {"event": "REFLOCK_CLOSED", "cmd": "REFCLOSE", "paused": False}],
    },
    {
        "id": "drawn_object",
        "doc": "A line drawn during the edit stays selectable and joins the block (ZWT_XLD) on Save",
        "setup": fix("ZWT_XLD"),
        "input": (OPEN
                  + "(command \"_.LINE\" \"200,0\" \"210,0\" \"\")\n"
                  + "(setq zwt-drawn (entlast))\n"
                  + chk("drawn_in_set", "(xlk-re-in-working-set-p zwt-drawn)")
                  + pick("(list zwt-host zwt-drawn)")
                  + kept("drawn_kept", "(list zwt-drawn)")
                  + CLOSE_S
                  + chk("block_has_3", "(= (zwt-xl-blk-count \"ZWT_XLD\") 3)")
                  + chk("fixture_block_kept", "(= (zwt-xl-blk-count \"ZWT_XLB\") 2)")),
        "expect": {},
    },
    {
        "id": "toggle",
        "doc": "REFLOCKOFF mid-edit keeps host objects; REFLOCKON filters the current selection at once",
        "setup": FIX,
        "input": (OPEN
                  + "REFLOCKOFF\n"
                  + chk("off", "(null *xlk-re-active*)")
                  + pick("(list zwt-host (car zwt-copies))")
                  + kept("off_both_kept", "(list zwt-host (car zwt-copies))")
                  + "REFLOCKON\n"
                  + chk("on", "(= *xlk-re-active* T)")
                  + kept("on_host_dropped", "(list (car zwt-copies))")
                  + "RFL\n"
                  + chk("rfl_toggles_off", "(null *xlk-re-active*)")
                  + "RFL\n"
                  + CLOSE_D),
        "expect": {},
        "log": [{"event": "RUN_END", "cmd": "REFLOCKOFF", "reflock_after": False, "refedit": "open"},
                {"event": "RUN_END", "cmd": "REFLOCKON", "reflock_after": True, "refedit": "open"},
                {"event": "REFLOCK_FILTERED", "count_before": 2, "dropped": 1, "count_after": 1}],
    },
    {
        "id": "refset_pause",
        "doc": "REFSET Add pauses RefLock (host objects selectable) until REFCLOSE",
        "setup": FIX,
        "input": (OPEN
                  + "(command \"_.REFSET\" \"_A\" zwt-host2 \"\")\n"
                  + "(zwt-xl-finish)\n"
                  + chk("paused", "(= *xlk-re-paused* T)")
                  + chk("state_paused", "(= (xlk-re-state-name) \"paused\")")
                  + pick("(list zwt-host (car zwt-copies))")
                  + kept("paused_both_kept", "(list zwt-host (car zwt-copies))")
                  + CLOSE_D
                  + chk("unpaused", "(null *xlk-re-paused*)")),
        "expect": {},
        "log": [{"event": "REFLOCK_PAUSED", "cmd": "REFSET"},
                {"event": "REFLOCK_CLOSED", "paused": True}],
    },
    {
        "id": "refedit_cancel",
        "doc": "-REFEDIT cancelled at its first prompt leaves no mark",
        "setup": FIX,
        "input": ("_-REFEDIT\n\x1b"
                  + chk("no_layer", "(not (xlk-re-layer-open-p))")
                  + chk("no_mark", "(null *xlk-re-mark*)")),
        "expect": {},
        "log": [{"event": "REFLOCK_MARK", "cmd": "-REFEDIT"}],
    },
    {
        "id": "second_refedit",
        "doc": "A second -REFEDIT (cancelled) during an open edit keeps the mark: copies and the "
               "drawn line stay selectable",
        "setup": FIX,
        "input": (OPEN
                  + "(setq zwt-mark0 *xlk-re-mark*)\n"
                  + "(command \"_.LINE\" \"200,0\" \"210,0\" \"\")\n"
                  + "(setq zwt-drawn (entlast))\n"
                  + "_-REFEDIT\n\x1b"
                  + chk("mark_kept", "(= *xlk-re-mark* zwt-mark0)")
                  + chk("still_open", "(= (xlk-re-state-name) \"open\")")
                  + pick("(append (list zwt-host zwt-drawn) zwt-copies)")
                  + kept("copies_and_drawn", "(cons zwt-drawn zwt-copies)")
                  + CLOSE_D),
        "expect": {},
        "log": [{"event": "REFLOCK_MARK_KEPT", "cmd": "-REFEDIT"}],
    },
    {
        "id": "xref_edit",
        "doc": "Xref in place: a DWG written with -WBLOCK and attached; -REFEDIT on it filters like a block",
        "setup": FIX + [
            "(setq zwt-xpath (strcat (getvar \"TEMPPREFIX\") \"zwt_xlk_\" (itoa (getvar \"MILLISECS\")) \".dwg\"))",
            "(setq zwt-fd (getvar \"FILEDIA\"))",
            "(setvar \"FILEDIA\" 0)",
            "(command \"_.-WBLOCK\" zwt-xpath \"ZWT_XLB\")",
            "(setvar \"FILEDIA\" zwt-fd)",
            "(setq zwt-xref (vla-AttachExternalReference (vla-get-ModelSpace (zwt-doc)) zwt-xpath "
            "\"ZWT_XLX\" (vlax-3d-point '(100.0 0.0 0.0)) 1.0 1.0 1.0 0.0 :vlax-false))",
            # last: a host line (harness source); copies are after it
            "(entmake '((0 . \"LINE\") (8 . \"0\") (10 50.0 40.0 0.0) (11 60.0 40.0 0.0)))",
            "(setq zwt-host (entlast))",
        ],
        "input": ("_-REFEDIT\n105,0\n(setq zwt-copies (zwt-xl-after zwt-host))\n"
                  + chk("xref_attached", "(xlk-xref-p (vlax-vla-object->ename zwt-xref))")
                  + chk("xref_open", "(xlk-re-edit-open-p)")
                  + chk("xref_two_lines", "(and (= (length zwt-copies) 2) (zwt-xl-lines-p zwt-copies))")
                  + chk("xref_copies_at_100", "(apply 'and (mapcar '(lambda (e) "
                        "(equal (cadr (assoc 10 (entget e))) 100.0 1e-6)) zwt-copies))")
                  + pick("(append (list zwt-host zwt-host2 (vlax-vla-object->ename zwt-xref)) zwt-copies)")
                  + kept("xref_copies_only", "zwt-copies")
                  + CLOSE_D
                  + chk("xref_closed", "(not (xlk-re-layer-open-p))")
                  + "(vl-catch-all-apply 'vla-Detach (list (vla-Item (vla-get-Blocks (zwt-doc)) \"ZWT_XLX\")))\n"
                  + "(vl-file-delete zwt-xpath)\n"),
        "expect": {},
        "timeout": 45,
    },
]


def check_log(case, events):
    """Every case["log"] entry must match one new line (event + data fields);
    ERROR lines always fail."""
    fails = ["%s %s" % (e.get("event"), e.get("data")) for e in events if e.get("level") == "ERROR"]
    exp = case.get("log")
    if not exp:
        return fails
    if not events:
        return fails + ["no new log lines (logging off, or log fell back to TEMPPREFIX?)"]
    for want in exp:
        name = want["event"]
        fields = {k: v for k, v in want.items() if k != "event"}
        cmd = fields.pop("cmd", None) if name == "RUN_END" else None

        def match(e):
            if e.get("event") != name:
                return False
            if cmd is not None and e.get("cmd") != cmd:
                return False
            d = e.get("data", {})
            return all(d.get(k) == v for k, v in fields.items())
        if not any(match(e) for e in events):
            seen = [e.get("data") for e in events if e.get("event") == name]
            fails.append("no %s matching %r (seen %r)" % (name, want, seen))
    return fails
