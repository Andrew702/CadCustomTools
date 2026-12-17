;;; ==========================================================================
;;; tools/zwcad_test/probe_dwgclean.lsp - what can ZWCAD 2024 do for DwgClean?
;;; ==========================================================================
;;; Dev tooling for the DwgClean plan (step 1), loaded by probe_dwgclean.py
;;; into a blank drawing. Never loaded by a tool. Each (zwt-dc-pN) builds its
;;; own fixture and appends "key = value" lines to the report:
;;;   p1 layer rename (vla Name / entmod 2), handles kept
;;;   p2 layer merge: model / paper / inside a block, locked + frozen source,
;;;      delete of the emptied layer, delete while still used
;;;   p3 block rename, rename onto an existing name
;;;   p4 insert redirect to another block (entmod 2 / vla Name), attributes,
;;;      XDATA and handle kept, ATTSYNC
;;;   p5 EffectiveName / IsDynamicBlock on a plain insert
;;;   p6 linetype files and loading
;;;   p7 layer properties: ACI, true colour, lineweight, plot, description
;;;   p8a/p8b one undo group (p8b runs after a typed U)
;;;   p9 speed on a big drawing (entmake, walk, ssget, file write, relayer)
;;;   p10 non-ASCII layer names (layer added by the driver over COM) to file

(vl-load-com)

(defun zwt-dc-line (key val / f)
  (if *zwt-dc-report*
    (progn
      (setq f (open *zwt-dc-report* "a"))
      (write-line (strcat key " = " (if (= (type val) 'STR) val (vl-prin1-to-string val))) f)
      (close f)))
  nil
)

;; Run fn (no args); report its value or the error. Returns the value, nil on error.
(defun zwt-dc-try (key fn / r)
  (setq r (vl-catch-all-apply fn nil))
  (if (vl-catch-all-error-p r)
    (progn (zwt-dc-line key (strcat "ERROR: " (vl-catch-all-error-message r))) nil)
    (progn (zwt-dc-line key r) r))
)

(defun zwt-dc-doc () (vla-get-ActiveDocument (vlax-get-acad-object)))
(defun zwt-dc-h (e) (if e (cdr (assoc 5 (entget e)))))
(defun zwt-dc-ms () (* 86400000.0 (getvar "DATE")))

(defun zwt-dc-layer (name)
  (if (not (tblsearch "LAYER" name))
    (entmake (list '(0 . "LAYER") '(100 . "AcDbSymbolTableRecord") '(100 . "AcDbLayerTableRecord")
                   (cons 2 name) '(70 . 0) '(62 . 7) '(6 . "Continuous"))))
  name
)

(defun zwt-dc-mkline (lay p1 p2 / )
  (entmake (list '(0 . "LINE") (cons 8 lay) (cons 10 p1) (cons 11 p2)))
  (entlast)
)

;; (handle type layer) of an entity, or "erased"
(defun zwt-dc-desc (e / d)
  (if (and e (setq d (entget e)))
    (list (cdr (assoc 5 d)) (cdr (assoc 0 d)) (cdr (assoc 8 d)))
    "erased")
)

;; (handle name ((tag . value) ...) xdata) of an insert
(defun zwt-dc-ins (e / d n out)
  (setq d (entget e '("*")))
  (setq n (entnext e))
  (while (and n (= (cdr (assoc 0 (entget n))) "ATTRIB"))
    (setq out (cons (cons (cdr (assoc 2 (entget n))) (cdr (assoc 1 (entget n)))) out)
          n   (entnext n)))
  (list (cdr (assoc 5 d)) (cdr (assoc 2 d)) (reverse out) (assoc -3 d))
)

;; layers of the entities inside a block definition
(defun zwt-dc-blk (name / e out)
  (if (setq e (tblobjname "BLOCK" name)) (setq e (entnext e)))
  (while e
    (setq out (cons (zwt-dc-desc e) out)
          e   (entnext e)))
  (reverse out)
)

(defun zwt-dc-cmd-off (/ n)
  (setq n 0)
  (while (and (> (getvar "CMDACTIVE") 0) (< n 5)) (command "") (setq n (1+ n)))
  (if (> (getvar "CMDACTIVE") 0) (command))
)

(defun zwt-dc-setup (report)
  (setq *zwt-dc-report* report)
  (if (findfile report) (vl-file-delete report))
  (zwt-dc-line "setup.ACADVER" (getvar "ACADVER"))
  (zwt-dc-line "setup.PRODUCT" (vl-catch-all-apply 'getvar '("PRODUCT")))
  (zwt-dc-line "setup.INSUNITS" (getvar "INSUNITS"))
  (zwt-dc-line "setup.MILLISECS" (vl-catch-all-apply 'getvar '("MILLISECS")))
  (regapp "ZWT_DC")
  (princ)
)

;; --------------------------------------------------------------------------
;; p1 layer rename
;; --------------------------------------------------------------------------
(defun zwt-dc-p1 (/ e1 e2 lays)
  (zwt-dc-layer "OLD_A") (zwt-dc-layer "OLD_B")
  (setq e1 (zwt-dc-mkline "OLD_A" '(0.0 0.0 0.0) '(10.0 0.0 0.0))
        e2 (zwt-dc-mkline "OLD_B" '(0.0 5.0 0.0) '(10.0 5.0 0.0)))
  (setq lays (vla-get-Layers (zwt-dc-doc)))
  (zwt-dc-try "p1.vla_rename" (function (lambda () (vla-put-Name (vla-Item lays "OLD_A") "A-WALL") "OK")))
  (zwt-dc-line "p1.vla_line" (zwt-dc-desc e1))
  (zwt-dc-try "p1.entmod_rename"
    (function (lambda (/ d)
      (setq d (entget (tblobjname "LAYER" "OLD_B")))
      (entmod (subst '(2 . "A-DOOR") (assoc 2 d) d)))))
  (zwt-dc-line "p1.entmod_line" (zwt-dc-desc e2))
  (zwt-dc-line "p1.old_left" (list (tblsearch "LAYER" "OLD_A") (tblsearch "LAYER" "OLD_B")))
  ;; case-only rename (a-wall -> A-WALL style fixes)
  (zwt-dc-layer "lower_c")
  (zwt-dc-try "p1.case_rename" (function (lambda () (vla-put-Name (vla-Item lays "lower_c") "LOWER_C") "OK")))
  (zwt-dc-line "p1.case_after" (cdr (assoc 2 (tblsearch "LAYER" "LOWER_C"))))
  (princ)
)

;; --------------------------------------------------------------------------
;; p2 layer merge
;; --------------------------------------------------------------------------
(defun zwt-dc-p2 (/ lays src em ep eb ins d e r)
  (zwt-dc-layer "MRG_SRC") (zwt-dc-layer "MRG_DST")
  (setq em (zwt-dc-mkline "MRG_SRC" '(0.0 20.0 0.0) '(10.0 20.0 0.0)))
  (entmake (list '(0 . "LINE") '(67 . 1) '(8 . "MRG_SRC") '(10 0.0 0.0 0.0) '(11 5.0 5.0 0.0)))
  (setq ep (entlast))
  (entmake '((0 . "BLOCK") (2 . "ZWT_DC_MB") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "MRG_SRC") (10 0.0 0.0 0.0) (11 3.0 0.0 0.0)))
  (entmake '((0 . "ENDBLK")))
  (entmake '((0 . "INSERT") (2 . "ZWT_DC_MB") (8 . "0") (10 20.0 20.0 0.0)))
  (setq ins (entlast))
  (setq eb (entnext (tblobjname "BLOCK" "ZWT_DC_MB")))
  (zwt-dc-line "p2.paper_entity" (list (zwt-dc-desc ep) (cdr (assoc 67 (entget ep))) (cdr (assoc 410 (entget ep)))))
  (setq lays (vla-get-Layers (zwt-dc-doc))
        src  (vla-Item lays "MRG_SRC"))
  ;; lock + freeze the source (freeze needs it not current)
  (setvar "CLAYER" "0")
  (vla-put-Lock src :vlax-true)
  (vla-put-Freeze src :vlax-true)
  (zwt-dc-try "p2.vla_locked_model" (function (lambda () (vla-put-Layer (vlax-ename->vla-object em) "MRG_DST") "OK")))
  (zwt-dc-line "p2.after_vla_locked" (zwt-dc-desc em))
  (zwt-dc-try "p2.entmod_locked_model"
    (function (lambda (/ dd) (setq dd (entget em)) (if (entmod (subst '(8 . "MRG_DST") (assoc 8 dd) dd)) "OK" "entmod nil"))))
  (zwt-dc-line "p2.after_entmod_locked" (zwt-dc-desc em))
  (zwt-dc-try "p2.entmod_locked_inblock"
    (function (lambda (/ dd) (setq dd (entget eb)) (if (entmod (subst '(8 . "MRG_DST") (assoc 8 dd) dd)) "OK" "entmod nil"))))
  (zwt-dc-line "p2.after_entmod_locked_inblock" (zwt-dc-desc eb))
  ;; unlock (keep frozen) and move everything
  (vla-put-Lock src :vlax-false)
  (zwt-dc-try "p2.vla_frozen_model" (function (lambda () (vla-put-Layer (vlax-ename->vla-object em) "MRG_DST") "OK")))
  (zwt-dc-try "p2.vla_paper" (function (lambda () (vla-put-Layer (vlax-ename->vla-object ep) "MRG_DST") "OK")))
  (zwt-dc-try "p2.delete_while_used_in_block" (function (lambda () (vla-Delete src) "OK")))
  (zwt-dc-line "p2.src_exists_after_try" (if (tblsearch "LAYER" "MRG_SRC") T nil))
  (zwt-dc-try "p2.vla_inblock" (function (lambda () (vla-put-Layer (vlax-ename->vla-object eb) "MRG_DST") "OK")))
  (zwt-dc-line "p2.moved" (list (zwt-dc-desc em) (zwt-dc-desc ep) (zwt-dc-blk "ZWT_DC_MB")))
  (zwt-dc-try "p2.delete_emptied" (function (lambda () (vla-Delete (vla-Item lays "MRG_SRC")) "OK")))
  (zwt-dc-line "p2.src_exists_after_delete" (if (tblsearch "LAYER" "MRG_SRC") T nil))
  ;; current layer delete
  (zwt-dc-layer "MRG_CUR")
  (setvar "CLAYER" "MRG_CUR")
  (zwt-dc-try "p2.delete_current" (function (lambda () (vla-Delete (vla-Item lays "MRG_CUR")) "OK")))
  (setvar "CLAYER" "0")
  (princ)
)

;; --------------------------------------------------------------------------
;; p3 block rename
;; --------------------------------------------------------------------------
(defun zwt-dc-p3 (/ blks ins)
  (entmake '((0 . "BLOCK") (2 . "ZWT_DC_OLD") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake '((0 . "CIRCLE") (8 . "0") (10 0.0 0.0 0.0) (40 . 2.0)))
  (entmake '((0 . "ENDBLK")))
  (entmake '((0 . "BLOCK") (2 . "ZWT_DC_TAKEN") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "0") (10 0.0 0.0 0.0) (11 1.0 1.0 0.0)))
  (entmake '((0 . "ENDBLK")))
  (entmake '((0 . "INSERT") (2 . "ZWT_DC_OLD") (8 . "0") (10 40.0 0.0 0.0)))
  (setq ins (entlast))
  (setq blks (vla-get-Blocks (zwt-dc-doc)))
  (zwt-dc-try "p3.rename_onto_existing" (function (lambda () (vla-put-Name (vla-Item blks "ZWT_DC_OLD") "ZWT_DC_TAKEN") "OK")))
  (zwt-dc-try "p3.vla_rename" (function (lambda () (vla-put-Name (vla-Item blks "ZWT_DC_OLD") "A-FURN-CHAIR") "OK")))
  (zwt-dc-line "p3.insert_after" (zwt-dc-ins ins))
  (zwt-dc-line "p3.old_left" (if (tblsearch "BLOCK" "ZWT_DC_OLD") T nil))
  (zwt-dc-try "p3.entmod_rename"
    (function (lambda (/ d)
      (setq d (entget (cdr (assoc 330 (entget (tblobjname "BLOCK" "A-FURN-CHAIR"))))))
      (zwt-dc-line "p3.block_record_dxf" d)
      (if (entmod (subst '(2 . "A-FURN-SEAT") (assoc 2 d) d)) "OK" "entmod nil"))))
  (zwt-dc-line "p3.insert_after_entmod" (zwt-dc-ins ins))
  (princ)
)

;; --------------------------------------------------------------------------
;; p4 insert redirect + attributes
;; --------------------------------------------------------------------------
(defun zwt-dc-mkattblk (name tags / )
  (entmake (list '(0 . "BLOCK") (cons 2 name) '(70 . 2) '(10 0.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "0") (10 0.0 0.0 0.0) (11 5.0 0.0 0.0)))
  (foreach tg tags
    (entmake (list '(0 . "ATTDEF") '(8 . "0") '(10 0.0 1.0 0.0) '(40 . 1.0) '(1 . "")
                   (cons 3 (strcat tg "?")) (cons 2 tg) '(70 . 0))))
  (entmake '((0 . "ENDBLK")))
)

(defun zwt-dc-mkattins (name pt vals / )
  (entmake (list '(0 . "INSERT") '(66 . 1) (cons 2 name) '(8 . "0") (cons 10 pt)
                 '(-3 ("ZWT_DC" (1000 . "keep")))))
  (foreach tv vals
    (entmake (list '(0 . "ATTRIB") '(8 . "0") (cons 10 pt) '(40 . 1.0)
                   (cons 1 (cdr tv)) (cons 2 (car tv)) '(70 . 0))))
  (entmake '((0 . "SEQEND") (8 . "0")))
  (entlast)
)

;; the INSERT that owns the last SEQEND
(defun zwt-dc-owner (seqend) (cdr (assoc -2 (entget seqend))))

(defun zwt-dc-p4 (/ a b c r i)
  (zwt-dc-mkattblk "ZWT_DC_BA" '("TAG1" "TAG3"))
  (zwt-dc-mkattblk "ZWT_DC_BB" '("TAG1" "TAG2"))
  (zwt-dc-mkattins "ZWT_DC_BA" '(60.0 0.0 0.0) '(("TAG1" . "v1a") ("TAG3" . "v3a")))
  (setq a (ssname (ssget "_X" '((0 . "INSERT") (2 . "ZWT_DC_BA"))) 0))
  (zwt-dc-mkattins "ZWT_DC_BA" '(70.0 0.0 0.0) '(("TAG1" . "v1b") ("TAG3" . "v3b")))
  (zwt-dc-mkattins "ZWT_DC_BA" '(80.0 0.0 0.0) '(("TAG1" . "v1c") ("TAG3" . "v3c")))
  (setq r (ssget "_X" '((0 . "INSERT") (2 . "ZWT_DC_BA"))))
  (setq b nil c nil)
  (foreach i (list 0 1 2)
    (if (and (ssname r i) (not (eq (ssname r i) a)))
      (if b (setq c (ssname r i)) (setq b (ssname r i)))))
  (zwt-dc-line "p4.before" (list (zwt-dc-ins a) (zwt-dc-ins b) (zwt-dc-ins c)))
  ;; a: entmod group 2
  (zwt-dc-try "p4.entmod_redirect"
    (function (lambda (/ d) (setq d (entget a '("*")))
      (if (entmod (subst '(2 . "ZWT_DC_BB") (assoc 2 d) d)) "OK" "entmod nil"))))
  (entupd a)
  (zwt-dc-line "p4.a_after_entmod" (zwt-dc-ins a))
  ;; b: vla Name
  (zwt-dc-try "p4.vla_redirect" (function (lambda () (vla-put-Name (vlax-ename->vla-object b) "ZWT_DC_BB") "OK")))
  (zwt-dc-line "p4.b_after_vla" (zwt-dc-ins b))
  (zwt-dc-try "p4.b_vla_attributes"
    (function (lambda ()
      (mapcar '(lambda (x) (list (vla-get-TagString x) (vla-get-TextString x)))
              (vlax-invoke (vlax-ename->vla-object b) 'GetAttributes)))))
  ;; ATTSYNC on BB: are values kept by tag, TAG2 added, TAG3 dropped?
  (zwt-dc-try "p4.attsync"
    (function (lambda ()
      (command "_.ATTSYNC" "_N" "ZWT_DC_BB")
      (zwt-dc-line "p4.attsync_prompt" (vl-catch-all-apply 'getvar '("LASTPROMPT")))
      (zwt-dc-cmd-off)
      "sent")))
  (zwt-dc-line "p4.a_after_attsync" (zwt-dc-ins a))
  (zwt-dc-line "p4.b_after_attsync" (zwt-dc-ins b))
  (zwt-dc-line "p4.c_untouched" (zwt-dc-ins c))
  ;; c: entmod + delete / add ATTRIBs by hand? report if an ATTRIB tag can be changed in place
  (zwt-dc-try "p4.attrib_tag_entmod"
    (function (lambda (/ n d) (setq n (entnext c) d (entget n))
      (if (entmod (subst '(2 . "TAGX") (assoc 2 d) d)) "OK" "entmod nil"))))
  (zwt-dc-line "p4.c_after_tag_entmod" (zwt-dc-ins c))
  (princ)
)

;; --------------------------------------------------------------------------
;; p5 dynamic block properties on a plain insert
;; --------------------------------------------------------------------------
(defun zwt-dc-p5 (/ o)
  (setq o (vlax-ename->vla-object (ssname (ssget "_X" '((0 . "INSERT") (2 . "ZWT_DC_BB"))) 0)))
  (zwt-dc-line "p5.has_EffectiveName" (vlax-property-available-p o 'EffectiveName))
  (zwt-dc-try "p5.EffectiveName" (function (lambda () (vla-get-EffectiveName o))))
  (zwt-dc-line "p5.has_IsDynamicBlock" (vlax-property-available-p o 'IsDynamicBlock))
  (zwt-dc-try "p5.IsDynamicBlock" (function (lambda () (vla-get-IsDynamicBlock o))))
  (zwt-dc-try "p5.block_IsDynamicBlock"
    (function (lambda () (vla-get-IsDynamicBlock (vla-Item (vla-get-Blocks (zwt-dc-doc)) "ZWT_DC_BB")))))
  (princ)
)

;; --------------------------------------------------------------------------
;; p6 linetypes
;; --------------------------------------------------------------------------
(defun zwt-dc-p6 (/ f lts)
  (foreach n '("zwcadiso.lin" "zwcad.lin" "acadiso.lin" "acad.lin")
    (zwt-dc-line (strcat "p6.findfile." n) (findfile n)))
  (setq lts (vla-get-Linetypes (zwt-dc-doc)))
  (setq f (cond ((findfile "zwcadiso.lin")) ((findfile "zwcad.lin"))))
  (zwt-dc-line "p6.HIDDEN_before" (if (tblsearch "LTYPE" "HIDDEN") T nil))
  (if f
    (progn
      (zwt-dc-try "p6.load_HIDDEN" (function (lambda () (vla-Load lts "HIDDEN" f) "OK")))
      (zwt-dc-try "p6.load_again" (function (lambda () (vla-Load lts "HIDDEN" f) "OK")))
      (zwt-dc-try "p6.load_missing" (function (lambda () (vla-Load lts "NO_SUCH_LT" f) "OK")))))
  (zwt-dc-line "p6.HIDDEN_after" (if (tblsearch "LTYPE" "HIDDEN") T nil))
  (princ)
)

;; --------------------------------------------------------------------------
;; p7 layer properties
;; --------------------------------------------------------------------------
(defun zwt-dc-p7 (/ lay d acad tc)
  (zwt-dc-layer "PROP_L")
  (setq lay (vla-Item (vla-get-Layers (zwt-dc-doc)) "PROP_L"))
  (zwt-dc-try "p7.aci" (function (lambda () (vla-put-Color lay 3) (vla-get-Color lay))))
  (zwt-dc-try "p7.lineweight" (function (lambda () (vla-put-Lineweight lay 35) (vla-get-Lineweight lay))))
  (zwt-dc-try "p7.plottable" (function (lambda () (vla-put-Plottable lay :vlax-false) (vla-get-Plottable lay))))
  (zwt-dc-try "p7.description" (function (lambda () (vla-put-Description lay "Walls - test") (vla-get-Description lay))))
  (if (tblsearch "LTYPE" "HIDDEN")
    (zwt-dc-try "p7.linetype" (function (lambda () (vla-put-Linetype lay "HIDDEN") (vla-get-Linetype lay)))))
  ;; true colour: entmod 420 on the layer record
  (zwt-dc-try "p7.entmod_420"
    (function (lambda ()
      (setq d (entget (tblobjname "LAYER" "PROP_L")))
      (setq d (if (assoc 420 d) (subst '(420 . 16744448) (assoc 420 d) d) (append d '((420 . 16744448)))))
      (if (entmod d) "OK" "entmod nil"))))
  (zwt-dc-line "p7.dxf_after" (entget (tblobjname "LAYER" "PROP_L")))
  ;; true colour: AcCmColor object
  (setq acad (vlax-get-acad-object))
  (foreach pid '("ZWCAD.AcCmColor.24" "ZWCAD.AcCmColor" "ZwCAD.AcCmColor.2024" "AutoCAD.AcCmColor.24")
    (if (not tc)
      (setq tc (zwt-dc-try (strcat "p7.progid." pid)
                 (function (lambda () (vla-GetInterfaceObject acad pid)))))))
  (if tc
    (zwt-dc-try "p7.truecolor_obj"
      (function (lambda ()
        (vla-SetRGB tc 10 200 30)
        (vla-put-TrueColor lay tc)
        (list (vla-get-Red (vla-get-TrueColor lay)) (vla-get-Green (vla-get-TrueColor lay))
              (vla-get-Blue (vla-get-TrueColor lay)))))))
  (princ)
)

;; --------------------------------------------------------------------------
;; p8 one undo group
;; --------------------------------------------------------------------------
(defun zwt-dc-p8a (/ doc e)
  (setq doc (zwt-dc-doc))
  (zwt-dc-layer "UNDO_SRC") (zwt-dc-layer "UNDO_DST")
  (setq e (zwt-dc-mkline "UNDO_SRC" '(0.0 40.0 0.0) '(10.0 40.0 0.0)))
  (setq *zwt-dc-undo-e* e)
  (entmake '((0 . "BLOCK") (2 . "ZWT_DC_UB") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "UNDO_SRC") (10 0.0 0.0 0.0) (11 1.0 0.0 0.0)))
  (entmake '((0 . "ENDBLK")))
  (entmake '((0 . "INSERT") (2 . "ZWT_DC_UB") (8 . "0") (10 0.0 50.0 0.0)))
  ;; a typed U undoes the last command; make the fixture its own step first
  (command "_.REGEN")
  (vla-StartUndoMark doc)
  (vla-put-Layer (vlax-ename->vla-object e) "UNDO_DST")
  (vla-put-Name (vla-Item (vla-get-Layers doc) "UNDO_DST") "A-UNDO")
  (vla-put-Name (vla-Item (vla-get-Blocks doc) "ZWT_DC_UB") "A-UNDO-BLK")
  (vla-Delete (vla-Item (vla-get-Layers doc) "UNDO_SRC"))
  (vla-EndUndoMark doc)
  (zwt-dc-line "p8.after_ops" (list (zwt-dc-desc e) (if (tblsearch "LAYER" "UNDO_SRC") T nil)
                                    (if (tblsearch "BLOCK" "A-UNDO-BLK") T nil)))
  (princ)
)

(defun zwt-dc-p8b ()
  (zwt-dc-line "p8.after_U" (list (zwt-dc-desc *zwt-dc-undo-e*)
                                  (if (tblsearch "LAYER" "UNDO_SRC") T nil)
                                  (if (tblsearch "LAYER" "UNDO_DST") T nil)
                                  (if (tblsearch "BLOCK" "ZWT_DC_UB") T nil)
                                  (if (tblsearch "BLOCK" "A-UNDO-BLK") T nil)))
  (princ)
)

;; --------------------------------------------------------------------------
;; p9 speed on a big drawing
;; --------------------------------------------------------------------------
(defun zwt-dc-p9 (n path / t0 i lay e d cnt f ss k doc)
  (setq doc (zwt-dc-doc))
  (foreach l '("BIG_1" "BIG_2" "BIG_3" "BIG_4" "BIG_5" "BIG_DST") (zwt-dc-layer l))
  (setvar "CMDECHO" 0)
  (setq t0 (zwt-dc-ms) i 0)
  (repeat n
    (setq lay (strcat "BIG_" (itoa (1+ (rem i 5)))))
    (entmake (list '(0 . "LINE") (cons 8 lay)
                   (list 10 (* 1.0 (rem i 300)) (* 1.0 (/ i 300)) 0.0)
                   (list 11 (+ 0.8 (rem i 300)) (* 1.0 (/ i 300)) 0.0)))
    (setq i (1+ i)))
  (zwt-dc-line "p9.entmake_ms" (list n (- (zwt-dc-ms) t0)))
  ;; full walk: count per layer / type
  (setq t0 (zwt-dc-ms) e (entnext) cnt nil)
  (while e
    (setq d (entget e)
          k (strcat (cdr (assoc 8 d)) "|" (cdr (assoc 0 d))))
    (if (assoc k cnt)
      (setq cnt (subst (cons k (1+ (cdr (assoc k cnt)))) (assoc k cnt) cnt))
      (setq cnt (cons (cons k 1) cnt)))
    (setq e (entnext e)))
  (zwt-dc-line "p9.walk_ms" (- (zwt-dc-ms) t0))
  (zwt-dc-line "p9.walk_counts" (vl-remove-if-not '(lambda (x) (wcmatch (car x) "BIG_*")) cnt))
  ;; ssget per layer
  (setq t0 (zwt-dc-ms))
  (foreach l '("BIG_1" "BIG_2" "BIG_3" "BIG_4" "BIG_5")
    (setq ss (ssget "_X" (list (cons 8 l)))))
  (zwt-dc-line "p9.ssget_5_layers_ms" (- (zwt-dc-ms) t0))
  ;; write one SVG-like line per entity
  (setq t0 (zwt-dc-ms) f (open path "w") e (entnext))
  (while e
    (setq d (entget e))
    (if (= (cdr (assoc 0 d)) "LINE")
      (write-line (strcat "<line id=\"" (cdr (assoc 5 d)) "\" x1=\"" (rtos (cadr (assoc 10 d)) 2 3)
                          "\" y1=\"" (rtos (caddr (assoc 10 d)) 2 3) "\" x2=\"" (rtos (cadr (assoc 11 d)) 2 3)
                          "\" y2=\"" (rtos (caddr (assoc 11 d)) 2 3) "\"/>") f))
    (setq e (entnext e)))
  (close f)
  (zwt-dc-line "p9.svg_write_ms" (- (zwt-dc-ms) t0))
  ;; relayer 10000 by entmod and 10000 by vla
  (setq ss (ssget "_X" '((8 . "BIG_1"))) t0 (zwt-dc-ms) i 0)
  (repeat (min 10000 (sslength ss))
    (setq d (entget (ssname ss i)))
    (entmod (subst '(8 . "BIG_DST") (assoc 8 d) d))
    (setq i (1+ i)))
  (zwt-dc-line "p9.entmod_relayer_ms" (list i (- (zwt-dc-ms) t0)))
  (setq ss (ssget "_X" '((8 . "BIG_2"))) t0 (zwt-dc-ms) i 0)
  (repeat (min 10000 (sslength ss))
    (vla-put-Layer (vlax-ename->vla-object (ssname ss i)) "BIG_DST")
    (setq i (1+ i)))
  (zwt-dc-line "p9.vla_relayer_ms" (list i (- (zwt-dc-ms) t0)))
  (princ)
)

;; --------------------------------------------------------------------------
;; p10 non-ASCII layer names to a file
;; --------------------------------------------------------------------------
(defun zwt-dc-p10 (path8 pathd / d names f r)
  (setq d (tblnext "LAYER" T))
  (while d
    (if (wcmatch (cdr (assoc 2 d)) "UNI_*")
      (setq names (cons (cdr (assoc 2 d)) names)))
    (setq d (tblnext "LAYER")))
  (zwt-dc-line "p10.names_found" (length names))
  (zwt-dc-line "p10.codes" (mapcar 'vl-string->list names))
  (zwt-dc-line "p10.tblsearch_back" (mapcar '(lambda (n) (if (tblsearch "LAYER" n) T nil)) names))
  (zwt-dc-line "p10.wcmatch_self" (mapcar '(lambda (n) (wcmatch (strcase n) (strcase n))) names))
  (setq f (open pathd "w"))
  (foreach n names (write-line n f))
  (close f)
  (setq r (vl-catch-all-apply 'open (list path8 "w" "utf8")))
  (if (vl-catch-all-error-p r)
    (zwt-dc-line "p10.open_utf8" (strcat "ERROR: " (vl-catch-all-error-message r)))
    (progn
      (zwt-dc-line "p10.open_utf8" (if r "OK" "nil"))
      (if r (progn (foreach n names (write-line n r)) (close r)))))
  (princ)
)
