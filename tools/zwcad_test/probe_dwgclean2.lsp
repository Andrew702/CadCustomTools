;;; ==========================================================================
;;; tools/zwcad_test/probe_dwgclean2.lsp - DwgClean probe, round 2
;;; ==========================================================================
;;; Loaded by probe_dwgclean.py --round 2 after probe_dwgclean.lsp (uses its
;;; zwt-dc-line / zwt-dc-try / zwt-dc-layer helpers). Round 1 (2026-12-17)
;;; left these open:
;;;   q1 block rename to a free name (round 1 renamed onto a taken name first)
;;;   q2 rename onto a taken name: does ZWCAD really make two records with
;;;      one name (blocks via vla, layers via vla / entmod)?
;;;   q3 one undo group inside a c: command, then a typed U
;;;   q4 an entity in paper space (Layout1), moved to another layer
;;;   q5 \U+ names: tblsearch / strcase / wcmatch on names the driver added

(defun zwt-dc-count (table name / d n)
  (setq n 0 d (tblnext table T))
  (while d
    (if (= (strcase (cdr (assoc 2 d))) (strcase name)) (setq n (1+ n)))
    (setq d (tblnext table)))
  n
)

(defun zwt-dc-mkblk (name / )
  (entmake (list '(0 . "BLOCK") (cons 2 name) '(70 . 0) '(10 0.0 0.0 0.0)))
  (entmake '((0 . "CIRCLE") (8 . "0") (10 0.0 0.0 0.0) (40 . 2.0)))
  (entmake '((0 . "ENDBLK")))
)

(defun zwt-dc-q1 (/ blks ins ins2)
  (zwt-dc-mkblk "Q1_OLD")
  (zwt-dc-mkblk "Q1_OLD2")
  (entmake '((0 . "INSERT") (2 . "Q1_OLD") (8 . "0") (10 0.0 0.0 0.0)))
  (setq ins (entlast))
  (entmake '((0 . "INSERT") (2 . "Q1_OLD2") (8 . "0") (10 10.0 0.0 0.0)))
  (setq ins2 (entlast))
  (setq blks (vla-get-Blocks (zwt-dc-doc)))
  (zwt-dc-try "q1.vla_rename" (function (lambda () (vla-put-Name (vla-Item blks "Q1_OLD") "A-FURN-CHAIR") "OK")))
  (zwt-dc-line "q1.insert" (zwt-dc-ins ins))
  (zwt-dc-line "q1.counts" (list (zwt-dc-count "BLOCK" "Q1_OLD") (zwt-dc-count "BLOCK" "A-FURN-CHAIR")))
  (zwt-dc-try "q1.entmod_rename"
    (function (lambda (/ d)
      (setq d (entget (cdr (assoc 330 (entget (tblobjname "BLOCK" "Q1_OLD2"))))))
      (zwt-dc-line "q1.record_dxf" (vl-remove-if '(lambda (x) (member (car x) '(-1 330 360 102))) d))
      (if (entmod (subst '(2 . "A-FURN-SEAT") (assoc 2 d) d)) "OK" "entmod nil"))))
  (zwt-dc-line "q1.insert2" (zwt-dc-ins ins2))
  (zwt-dc-line "q1.counts2" (list (zwt-dc-count "BLOCK" "Q1_OLD2") (zwt-dc-count "BLOCK" "A-FURN-SEAT")))
  (princ)
)

(defun zwt-dc-q2 (/ blks lays d)
  (zwt-dc-mkblk "Q2_A") (zwt-dc-mkblk "Q2_TAKEN")
  (setq blks (vla-get-Blocks (zwt-dc-doc)))
  (zwt-dc-try "q2.block_vla_onto_taken" (function (lambda () (vla-put-Name (vla-Item blks "Q2_A") "Q2_TAKEN") "OK")))
  (zwt-dc-line "q2.block_counts" (list (zwt-dc-count "BLOCK" "Q2_A") (zwt-dc-count "BLOCK" "Q2_TAKEN")))
  (zwt-dc-try "q2.block_vla_onto_taken_case" (function (lambda () (zwt-dc-mkblk "Q2_B") (vla-put-Name (vla-Item blks "Q2_B") "q2_taken") "OK")))
  (zwt-dc-line "q2.block_counts_case" (list (zwt-dc-count "BLOCK" "Q2_B") (zwt-dc-count "BLOCK" "Q2_TAKEN")))
  (zwt-dc-layer "Q2_LA") (zwt-dc-layer "Q2_LB") (zwt-dc-layer "Q2_LTAKEN")
  (setq lays (vla-get-Layers (zwt-dc-doc)))
  (zwt-dc-try "q2.layer_vla_onto_taken" (function (lambda () (vla-put-Name (vla-Item lays "Q2_LA") "Q2_LTAKEN") "OK")))
  (zwt-dc-try "q2.layer_entmod_onto_taken"
    (function (lambda ()
      (setq d (entget (tblobjname "LAYER" "Q2_LB")))
      (if (entmod (subst '(2 . "Q2_LTAKEN") (assoc 2 d) d)) "OK" "entmod nil"))))
  (zwt-dc-line "q2.layer_counts" (list (zwt-dc-count "LAYER" "Q2_LA") (zwt-dc-count "LAYER" "Q2_LB")
                                       (zwt-dc-count "LAYER" "Q2_LTAKEN")))
  (princ)
)

;; q3: the same edits as round 1 p8a, inside a c: command
(defun c:ZWTDCUNDO (/ doc e)
  (setq doc (zwt-dc-doc) e *zwt-dc-q3-e*)
  (vla-StartUndoMark doc)
  (vla-put-Layer (vlax-ename->vla-object e) "Q3_DST")
  (vla-put-Name (vla-Item (vla-get-Layers doc) "Q3_DST") "A-Q3")
  (vla-put-Name (vla-Item (vla-get-Blocks doc) "Q3_B") "A-Q3-BLK")
  (vla-Delete (vla-Item (vla-get-Layers doc) "Q3_SRC"))
  (vla-EndUndoMark doc)
  (princ)
)

;; q3b: the same edits grouped with UNDO Begin / End instead of vla marks
(defun c:ZWTDCUNDO2 (/ doc e)
  (setq doc (zwt-dc-doc) e *zwt-dc-q3-e*)
  (command "_.UNDO" "_BE")
  (vla-put-Layer (vlax-ename->vla-object e) "Q3_DST")
  (vla-put-Name (vla-Item (vla-get-Layers doc) "Q3_DST") "A-Q3")
  (vla-put-Name (vla-Item (vla-get-Blocks doc) "Q3_B") "A-Q3-BLK")
  (vla-Delete (vla-Item (vla-get-Layers doc) "Q3_SRC"))
  (command "_.UNDO" "_E")
  (princ)
)

;; q3c: no grouping at all, so we see what U does with bare vla edits in a command
(defun c:ZWTDCUNDO3 (/ doc e)
  (setq doc (zwt-dc-doc) e *zwt-dc-q3-e*)
  (vla-put-Layer (vlax-ename->vla-object e) "Q3_DST")
  (vla-put-Name (vla-Item (vla-get-Layers doc) "Q3_DST") "A-Q3")
  (vla-put-Name (vla-Item (vla-get-Blocks doc) "Q3_B") "A-Q3-BLK")
  (vla-Delete (vla-Item (vla-get-Layers doc) "Q3_SRC"))
  (princ)
)

;; Erase the q3 fixture so the next variant starts clean
(defun zwt-dc-q3-clean (/ ss i doc)
  (setq doc (zwt-dc-doc))
  (if (setq ss (ssget "_X" '((0 . "INSERT"))))
    (progn (setq i 0) (repeat (sslength ss) (entdel (ssname ss i)) (setq i (1+ i)))))
  (if (and *zwt-dc-q3-e* (entget *zwt-dc-q3-e*)) (entdel *zwt-dc-q3-e*))
  (foreach b '("Q3_B" "A-Q3-BLK")
    (if (tblsearch "BLOCK" b) (vl-catch-all-apply 'vla-Delete (list (vla-Item (vla-get-Blocks doc) b)))))
  (setvar "CLAYER" "0")
  (foreach l '("Q3_SRC" "Q3_DST" "A-Q3")
    (if (tblsearch "LAYER" l) (vl-catch-all-apply 'vla-Delete (list (vla-Item (vla-get-Layers doc) l)))))
  (princ)
)

(defun zwt-dc-q3-state (key)
  (zwt-dc-line key (list (zwt-dc-desc *zwt-dc-q3-e*)
                         (zwt-dc-count "LAYER" "Q3_SRC") (zwt-dc-count "LAYER" "Q3_DST")
                         (zwt-dc-count "LAYER" "A-Q3")
                         (zwt-dc-count "BLOCK" "Q3_B") (zwt-dc-count "BLOCK" "A-Q3-BLK")))
)

(defun zwt-dc-q3-setup ()
  (zwt-dc-layer "Q3_SRC") (zwt-dc-layer "Q3_DST")
  (setq *zwt-dc-q3-e* (zwt-dc-mkline "Q3_SRC" '(0.0 40.0 0.0) '(10.0 40.0 0.0)))
  (zwt-dc-mkblk "Q3_B")
  (entmake '((0 . "INSERT") (2 . "Q3_B") (8 . "0") (10 0.0 50.0 0.0)))
  (zwt-dc-q3-state "q3.setup")
  (princ)
)

(defun zwt-dc-q4 (/ e r lay)
  (zwt-dc-layer "Q4_SRC") (zwt-dc-layer "Q4_DST")
  (zwt-dc-line "q4.TILEMODE" (getvar "TILEMODE"))
  (zwt-dc-line "q4.layouts" (layoutlist))
  (setq lay (car (layoutlist)))
  (entmake (list '(0 . "LINE") '(67 . 1) (cons 410 lay) '(8 . "Q4_SRC") '(10 0.0 0.0 0.0) '(11 5.0 5.0 0.0)))
  (setq e (entlast))
  (zwt-dc-line "q4.entity" (list (zwt-dc-desc e) (cdr (assoc 67 (entget e))) (cdr (assoc 410 (entget e)))))
  (zwt-dc-line "q4.ssget_X_layer" (if (setq r (ssget "_X" '((8 . "Q4_SRC")))) (sslength r) 0))
  (zwt-dc-try "q4.vla_relayer" (function (lambda () (vla-put-Layer (vlax-ename->vla-object e) "Q4_DST") "OK")))
  (zwt-dc-line "q4.after" (zwt-dc-desc e))
  (princ)
)

(defun zwt-dc-q5 (/ d names)
  (setq d (tblnext "LAYER" T))
  (while d
    (if (wcmatch (cdr (assoc 2 d)) "UNI_*") (setq names (cons (cdr (assoc 2 d)) names)))
    (setq d (tblnext "LAYER")))
  (zwt-dc-line "q5.names" names)
  (zwt-dc-line "q5.strcase" (mapcar 'strcase names))
  (zwt-dc-line "q5.strcase_lower" (mapcar '(lambda (n) (strcase n T)) names))
  (zwt-dc-line "q5.tblsearch_escaped_cedilla" (if (tblsearch "LAYER" "UNI_Fa\\U+00E7ade") T nil))
  (zwt-dc-line "q5.tblsearch_escaped_lower_hex" (if (tblsearch "LAYER" "UNI_\\U+062c\\U+062f\\U+0627\\U+0631") T nil))
  (zwt-dc-line "q5.tblsearch_escaped_arabic" (if (tblsearch "LAYER" "UNI_\\U+062C\\U+062F\\U+0627\\U+0631") T nil))
  (zwt-dc-line "q5.wcmatch_star_in_escape" (mapcar '(lambda (n) (wcmatch n "*062C*")) names))
  (zwt-dc-line "q5.strlen" (mapcar 'strlen names))
  ;; make a layer from LISP with an escaped name; the driver reads it back over COM
  (zwt-dc-layer "UNI_LISP_\\U+0645\\U+0628\\U+0646\\U+0649")
  (zwt-dc-line "q5.lisp_made" (if (tblsearch "LAYER" "UNI_LISP_\\U+0645\\U+0628\\U+0646\\U+0649") T nil))
  (princ)
)
