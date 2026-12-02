;;; ==========================================================================
;;; tools/zwcad_test/zwt.lsp - ZWCAD-side helpers for the test harness
;;; Loaded only into the harness's blank test drawing by zwtest.py; never by a
;;; tool. Test-only namespace zwt- / *zwt-*.
;;; Values in the JSON dumps are always strings (numbers via rtos) so DIMZIN
;;; can't produce invalid JSON; zwtest.py converts them.
;;; ==========================================================================

(vl-load-com)

;; DXF groups dumped for every entity
(setq *zwt-groups*
  '(8 62 420 430 6 48 370 440 39 43 38 70 210 10
    1 2 3 7 40 41 42 44 50 51 52 71 72 73 76 77 90 63 450)
)

;; Sysvars snapshotted before a case and compared after it
(setq *zwt-sysvars*
  '("CLAYER" "CECOLOR" "CELTYPE" "CELTSCALE" "CELWEIGHT" "CETRANSPARENCY"
    "THICKNESS" "PLINEWID" "PLINEGEN" "CMDECHO" "HPNAME" "HPSCALE" "HPANG"
    "HPSPACE" "HPDOUBLE" "HPASSOC")
)

;; Name of the harness drawing; zwtest.py sets it right after loading this file.
;; Every VLA call goes through zwt-doc, which only ever returns that drawing
;; (never ActiveDocument), so switching tabs during a run can't touch a real drawing.
(setq *zwt-test-dwg* nil
      *zwt-errors*   nil)

(defun zwt-abort (msg)
  (princ (strcat "\nzwt: " msg))
  (exit)
)

;; Records a setup problem; zwt-dump reports it and the case fails.
(defun zwt-fail (msg)
  (setq *zwt-errors* (append *zwt-errors* (list msg)))
  (princ (strcat "\nzwt: " msg))
)

;; VLA properties dumped as "vla_<Name>" when available and readable as a number
;; or string (overrides that don't show in plain DXF groups).
(setq *zwt-vla-props*
  '("StyleName" "ArrowheadSize" "DimensionLineColor" "TextHeight" "LandingGap"
    "DoglegLength" "ExtensionLineColor" "TextColor" "PatternScale" "PatternAngle"
    "Rows" "Columns")
)

(defun zwt-doc (/ found)
  (if (or (null *zwt-test-dwg*)
          (/= (strcase (getvar "DWGNAME")) (strcase *zwt-test-dwg*)))
    (zwt-abort "not the harness test drawing; refusing to touch it")
  )
  (vlax-for d (vla-get-Documents (vlax-get-acad-object))
    (if (= (strcase (vla-get-Name d)) (strcase *zwt-test-dwg*))
      (setq found d)
    )
  )
  (if found found (zwt-abort "harness test drawing not found"))
)

;; --------------------------------------------------------------------------
;; JSON
;; --------------------------------------------------------------------------

(defun zwt-hex4 (n / h)
  (setq h "")
  (repeat 4
    (setq h (strcat (substr "0123456789ABCDEF" (1+ (rem n 16)) 1) h)
          n (/ n 16))
  )
  h
)

;; JSON string escaping; output is pure ASCII (control and non-ASCII bytes -> \uXXXX).
(defun zwt-esc (s / out i c n)
  (setq out "" i 1)
  (while (<= i (strlen s))
    (setq c   (substr s i 1)
          n   (ascii c)
          out (strcat out
                (cond ((= c "\\") "\\\\")
                      ((= c "\"") "\\\"")
                      ((or (< n 32) (> n 126)) (strcat "\\u" (zwt-hex4 n)))
                      (T c)))
          i   (1+ i)
    )
  )
  out
)

(defun zwt-join (lst sep / out first)
  (setq out "" first T)
  (foreach s lst
    (setq out   (if first s (strcat out sep s))
          first nil
    )
  )
  out
)

(defun zwt-num (x) (if (numberp x) (rtos x 2 10) (vl-princ-to-string x)))

(defun zwt-val (v)
  (cond
    ((null v) "null")
    ((= (type v) 'STR)  (strcat "\"" (zwt-esc v) "\""))
    ((= (type v) 'INT)  (strcat "\"" (itoa v) "\""))
    ((= (type v) 'REAL) (strcat "\"" (rtos v 2 10) "\""))
    ((listp v)          (strcat "\"" (zwt-join (mapcar 'zwt-num v) " ") "\""))
    (T                  (strcat "\"" (zwt-esc (vl-princ-to-string v)) "\""))
  )
)

(defun zwt-ent-json (e / ed parts)
  (setq ed    (entget e '("*"))
        parts (list (strcat "\"handle\":" (zwt-val (cdr (assoc 5 ed))))
                    (strcat "\"type\":"   (zwt-val (cdr (assoc 0 ed)))))
  )
  (foreach g *zwt-groups*
    (if (assoc g ed)
      (setq parts (append parts
                    (list (strcat "\"" (itoa g) "\":" (zwt-val (cdr (assoc g ed)))))))
    )
  )
  (setq parts (append parts
                (list (strcat "\"xdata_apps\":["
                              (zwt-join (mapcar 'zwt-val (mapcar 'car (cdr (assoc -3 ed)))) ",")
                              "]"))))
  (foreach p (zwt-vla-json e)
    (setq parts (append parts (list p)))
  )
  ;; contents of ACAD / ACAD_* apps (dim overrides), so payloads can be compared
  (foreach a (cdr (assoc -3 ed))
    (if (wcmatch (strcase (car a)) "ACAD,ACAD_*")
      (setq parts (append parts
                    (list (strcat "\"xd_" (car a) "\":" (zwt-val (cdr a))))))
    )
  )
  (if (= (cdr (assoc 0 ed)) "ACAD_TABLE")
    (setq parts (append parts (zwt-table-json e)))
  )
  (if (and (= (cdr (assoc 0 ed)) "INSERT") (= (cdr (assoc 66 ed)) 1))
    (setq parts (append parts
                  (list (strcat "\"attribs\":[" (zwt-join (zwt-attribs-json e) ",") "]"))))
  )
  (strcat "{" (zwt-join parts ",") "}")
)

(defun zwt-vla-json (e / o out v)
  (setq o (vlax-ename->vla-object e))
  (foreach p *zwt-vla-props*
    (if (vlax-property-available-p o p)
      (progn
        (setq v (vl-catch-all-apply 'vlax-get-property (list o p)))
        (if (and (not (vl-catch-all-error-p v)) (member (type v) '(STR INT REAL)))
          (setq out (cons (strcat "\"vla_" p "\":" (zwt-val v)) out))
        )
      )
    )
  )
  (reverse out)
)

;; ATTRIBs following an INSERT, as JSON objects (tag in "2").
(defun zwt-attribs-json (e / out ed)
  (setq e (entnext e))
  (while (and e (= (cdr (assoc 0 (setq ed (entget e)))) "ATTRIB"))
    (setq out (cons (zwt-ent-json e) out)
          e   (entnext e))
  )
  (reverse out)
)

(defun zwt-sysvars-json (/ parts)
  (foreach n *zwt-sysvars*
    (setq parts (cons (strcat "\"" n "\":" (zwt-val (getvar n))) parts))
  )
  (strcat "{" (zwt-join (reverse parts) ",") "}")
)

(defun zwt-layers-json (/ parts)
  (vlax-for l (vla-get-Layers (zwt-doc))
    (setq parts (cons (strcat "\"" (zwt-esc (vla-get-Name l)) "\":"
                              (if (= (vla-get-Lock l) :vlax-true) "true" "false"))
                      parts))
  )
  (strcat "{" (zwt-join (reverse parts) ",") "}")
)

(defun zwt-write (path text / f)
  (if (setq f (open path "w"))
    (progn (write-line text f) (close f))
    (princ (strcat "\nzwt: cannot write " path))
  )
)

;; --------------------------------------------------------------------------
;; Case lifecycle
;; --------------------------------------------------------------------------

;; Empty model space (unlocks every layer first), forget case state.
(defun zwt-reset (/ objs)
  (vlax-for l (vla-get-Layers (zwt-doc))
    (vl-catch-all-apply 'vla-put-Lock (list l :vlax-false))
  )
  (vlax-for o (vla-get-ModelSpace (zwt-doc))
    (setq objs (cons o objs))
  )
  (foreach o objs (vl-catch-all-apply 'vla-Delete (list o)))
  ;; fixed baseline so one case's leaked sysvar can't contaminate the next
  (foreach p '(("CLAYER" . "0") ("CECOLOR" . "BYLAYER") ("CELTYPE" . "ByLayer")
               ("CELTSCALE" . 1.0) ("CELWEIGHT" . -1) ("CETRANSPARENCY" . "ByLayer")
               ("THICKNESS" . 0.0) ("PLINEWID" . 0.0) ("PLINEGEN" . 0))
    (if (getvar (car p))
      (vl-catch-all-apply 'setvar (list (car p) (cdr p)))
    )
  )
  (setq *zwt-src* nil *zwt-marker* nil *zwt-snap* nil *zwt-errors* nil)
  (princ)
)

;; Layer with ACI color; lock = T locks it.
(defun zwt-layer (name color lock / l)
  (setq l (vla-Add (vla-get-Layers (zwt-doc)) name))
  (vl-catch-all-apply 'vla-put-Color (list l color))
  (vla-put-Lock l (if lock :vlax-true :vlax-false))
  (princ)
)

;; Deterministic dashed linetype (no .lin file needed).
(defun zwt-ltype-dash ()
  (if (not (tblsearch "LTYPE" "ZWT_DASH"))
    (entmake '((0 . "LTYPE") (100 . "AcDbSymbolTableRecord")
               (100 . "AcDbLinetypeTableRecord") (2 . "ZWT_DASH") (70 . 0)
               (3 . "zwt dash") (72 . 65) (73 . 2) (40 . 1.0)
               (49 . 0.5) (74 . 0) (49 . -0.5) (74 . 0)))
  )
  (if (not (tblsearch "LTYPE" "ZWT_DASH"))
    (zwt-fail "could not create linetype ZWT_DASH")
  )
  (princ)
)

;; Set DXF group g of the last entity (fixtures made with a command); records a
;; setup error if ZWCAD refuses the value, so the case fails instead of passing.
(defun zwt-set (g v / e ed)
  (if (null (setq e (entlast)))
    (zwt-fail (strcat "zwt-set " (itoa g) ": no entity"))
    (progn
      (setq ed (entget e))
      (entmod (if (assoc g ed)
                (subst (cons g v) (assoc g ed) ed)
                (append ed (list (cons g v)))))
      (if (not (equal (assoc g (entget e)) (cons g v) 1e-9))
        (zwt-fail (strcat "zwt-set " (itoa g) ": value refused"))
      )
    )
  )
  (princ)
)

;; Make block name use uniform scaling (records a setup error if refused).
(defun zwt-block-uniform (name / r)
  (setq r (vl-catch-all-apply 'vla-put-BlockScaling
            (list (vla-item (vla-get-Blocks (zwt-doc)) name) 1)))
  (if (vl-catch-all-error-p r)
    (zwt-fail (strcat "BlockScaling refused: " (vl-catch-all-error-message r)))
  )
  (princ)
)

;; Multileader style name (copy of Standard) with arrow size 5; recorded as a
;; setup error if ZWCAD refuses.
(defun zwt-mleader-style (name / d st)
  (setq d (vl-catch-all-apply 'vla-item
            (list (vla-get-Dictionaries (zwt-doc)) "ACAD_MLEADERSTYLE")))
  (if (vl-catch-all-error-p d)
    (zwt-fail "no ACAD_MLEADERSTYLE dictionary")
    (progn
      (setq st (vl-catch-all-apply 'vla-item (list d name)))
      (if (vl-catch-all-error-p st)
        (setq st (vl-catch-all-apply 'vla-AddObject (list d name "AcDbMLeaderStyle"))))
      (if (vl-catch-all-error-p st)
        (zwt-fail (strcat "AddObject mleader style: " (vl-catch-all-error-message st)))
        (progn
          (vl-catch-all-apply 'vla-put-ArrowSize (list st 5.0))
          ;; a style made by AddObject has no text style (real ones always do);
          ;; ZWCAD 2024 refuses TextStyle here, so cases allow TextStyleName to fail
          (vl-catch-all-apply 'vla-put-TextStyle (list st "Standard"))
        )
      )
    )
  )
  (princ)
)

;; Multileader from (0,0) to (10,5) via VLA, text "SRC", arrow size 4;
;; style = name (nil keeps the current one).
(defun zwt-mleader (style / pts sa o)
  (setq pts '(0.0 0.0 0.0 10.0 5.0 0.0)
        sa  (vlax-make-safearray vlax-vbDouble (cons 0 (1- (length pts)))))
  (vlax-safearray-fill sa pts)
  (setq o (vl-catch-all-apply 'vla-AddMLeader
            ;; LeaderIndex is an output argument: pass a symbol
            (list (vla-get-ModelSpace (zwt-doc)) (vlax-make-variant sa) 'zwt-mleader-idx)))
  (if (vl-catch-all-error-p o)
    (zwt-fail (strcat "AddMLeader: " (vl-catch-all-error-message o)))
    (progn
      (vl-catch-all-apply 'vla-put-TextString (list o "SRC"))
      (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-put-ArrowheadSize (list o 4.0)))
        (zwt-fail "ArrowheadSize refused"))
      (vla-put-Layer o "ZWT_B")
      (if (and style (vl-catch-all-error-p (vl-catch-all-apply 'vla-put-StyleName (list o style))))
        (zwt-fail "mleader StyleName refused"))
      (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-put-ArrowheadSize (list o 4.0)))
        (zwt-fail "ArrowheadSize refused"))
    )
  )
  (princ)
)

;; Table structure: column widths, row heights, merged ranges, any text.
(defun zwt-table-json (e / t1 rows cols i r c w h m txt mr xr mc xc)
  (setq t1 (vlax-ename->vla-object e)
        rows (vla-get-Rows t1) cols (vla-get-Columns t1) i 0)
  (repeat cols (setq w (cons (vla-GetColumnWidth t1 i) w) i (1+ i)))
  (setq i 0)
  (repeat rows (setq h (cons (vla-GetRowHeight t1 i) h) i (1+ i)))
  (setq r 0)
  (repeat rows
    (setq c 0)
    (repeat cols
      (if (= (vla-IsMergedCell t1 r c 'mr 'xr 'mc 'xc) :vlax-true)
        (if (not (member (list mr xr mc xc) m)) (setq m (cons (list mr xr mc xc) m))))
      (if (/= (vla-GetText t1 r c) "") (setq txt T))
      (setq c (1+ c)))
    (setq r (1+ r)))
  (list (strcat "\"tbl_widths\":" (zwt-val (reverse w)))
        (strcat "\"tbl_heights\":" (zwt-val (reverse h)))
        (strcat "\"tbl_merged\":"
                (zwt-val (zwt-join (mapcar '(lambda (x) (zwt-join (mapcar 'itoa x) ":"))
                                           (vl-sort m '(lambda (a b) (< (car a) (car b)))))
                                   " ")))
        (strcat "\"tbl_has_text\":" (zwt-val (if txt "yes" "no"))))
)

;; 3 rows x 2 columns table at (0,0), widths 20/30, row heights 8/6/6,
;; second row cells merged, text in a few cells.
(defun zwt-table (/ t1)
  (setq t1 (vl-catch-all-apply 'vla-AddTable
             (list (vla-get-ModelSpace (zwt-doc)) (vlax-3d-point '(0.0 0.0 0.0)) 3 2 6.0 20.0)))
  (if (vl-catch-all-error-p t1)
    (zwt-fail (strcat "AddTable: " (vl-catch-all-error-message t1)))
    (progn
      (vla-SetColumnWidth t1 1 30.0)
      (vla-SetRowHeight t1 0 8.0)
      (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-MergeCells (list t1 1 1 0 1)))
        (zwt-fail "MergeCells refused"))
      (vl-catch-all-apply 'vla-SetText (list t1 2 0 "A"))
      (vla-put-Layer t1 "ZWT_B")
    )
  )
  (princ)
)

;; Pattern hatch via VLA inside the closed polyline that is the last entity
;; (more reliable as a fixture than -HATCH); scale and angle (radians) set.
(defun zwt-hatch (pat scale ang / ms bnd arr h)
  (setq ms  (vla-get-ModelSpace (zwt-doc))
        bnd (vlax-ename->vla-object (entlast))
        h   (vl-catch-all-apply 'vla-AddHatch (list ms 1 pat :vlax-true 0)))
  (if (vl-catch-all-error-p h)
    (zwt-fail (strcat "AddHatch " pat ": " (vl-catch-all-error-message h)))
    (progn
      (setq arr (vlax-make-safearray vlax-vbObject '(0 . 0)))
      (vlax-safearray-put-element arr 0 bnd)
      (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-AppendOuterLoop (list h arr)))
        (zwt-fail "AppendOuterLoop refused"))
      (vl-catch-all-apply 'vla-put-PatternScale (list h scale))
      (vl-catch-all-apply 'vla-put-PatternAngle (list h ang))
      (vl-catch-all-apply 'vla-Evaluate (list h))
      (setq *zwt-src* (vlax-vla-object->ename h))
    )
  )
  (princ)
)

;; Unmerge row 0 (the title) of the last table: source without a title merge.
(defun zwt-table-unmerge-title (/ t1)
  (setq t1 (vlax-ename->vla-object (entlast)))
  (if (vl-catch-all-error-p
        (vl-catch-all-apply 'vla-UnmergeCells (list t1 0 0 0 (1- (vla-get-Columns t1)))))
    (zwt-fail "UnmergeCells refused"))
  (princ)
)

;; User-defined hatch (spacing 2, double, angle 0.3) in the last entity.
(defun zwt-hatch-user (/ ms bnd arr h)
  (setq ms  (vla-get-ModelSpace (zwt-doc))
        bnd (vlax-ename->vla-object (entlast))
        h   (vl-catch-all-apply 'vla-AddHatch (list ms 0 "_USER" :vlax-true 0)))
  (if (vl-catch-all-error-p h)
    (zwt-fail (strcat "AddHatch _USER: " (vl-catch-all-error-message h)))
    (progn
      (setq arr (vlax-make-safearray vlax-vbObject '(0 . 0)))
      (vlax-safearray-put-element arr 0 bnd)
      (vl-catch-all-apply 'vla-AppendOuterLoop (list h arr))
      (vl-catch-all-apply 'vla-put-PatternSpace (list h 2.0))
      (vl-catch-all-apply 'vla-put-PatternDouble (list h :vlax-true))
      (vl-catch-all-apply 'vla-put-PatternAngle (list h 0.3))
      (vl-catch-all-apply 'vla-Evaluate (list h))
      (setq *zwt-src* (vlax-vla-object->ename h))
    )
  )
  (princ)
)

;; Gradient hatch in a circle at (0,0) r5 (ZWCAD -HATCH can't make one).
(defun zwt-gradient (/ ms cir arr h)
  (setq ms  (vla-get-ModelSpace (zwt-doc))
        cir (vla-AddCircle ms (vlax-3d-point '(0.0 0.0 0.0)) 5.0)
        h   (vl-catch-all-apply 'vla-AddHatch (list ms 0 "LINEAR" :vlax-true 1)))
  (if (vl-catch-all-error-p h)
    (zwt-fail (strcat "AddHatch gradient: " (vl-catch-all-error-message h)))
    (progn
      (setq arr (vlax-make-safearray vlax-vbObject '(0 . 0)))
      (vlax-safearray-put-element arr 0 cir)
      (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-AppendOuterLoop (list h arr)))
        (zwt-fail "AppendOuterLoop refused")
        (vl-catch-all-apply 'vla-Evaluate (list h)))
      (setq *zwt-src* (vlax-vla-object->ename h))
    )
  )
  (princ)
)

;; Source = last entity, unless the setup already picked one.
(defun zwt-src-last ()
  (if (null *zwt-src*) (setq *zwt-src* (entlast)))
  (if (null *zwt-src*) (zwt-fail "setup made no source entity"))
  (princ)
)
(defun zwt-zoom () (command "_.ZOOM" "_E") (princ))
(defun zwt-snap () (setq *zwt-snap* (zwt-sysvars-json)) (princ))
(defun zwt-mark () (setq *zwt-marker* (entlast)) (princ))

;; Top-level entities created after zwt-mark.
(defun zwt-new-ents (/ e out)
  (setq e (if *zwt-marker* (entnext *zwt-marker*) (entnext)))
  (while e
    (if (not (member (cdr (assoc 0 (entget e))) '("VERTEX" "SEQEND" "ATTRIB")))
      (setq out (cons e out))
    )
    (setq e (entnext e))
  )
  (reverse out)
)

;; getenv values of keys as JSON.
(defun zwt-env-json (keys / parts)
  (foreach k keys
    (setq parts (cons (strcat "\"" k "\":" (zwt-val (getenv k))) parts))
  )
  (strcat "{" (zwt-join (reverse parts) ",") "}")
)

(defun zwt-env-write (path keys)
  (zwt-write path (zwt-env-json keys))
  (princ)
)

;; Everything the driver compares for one case.
(defun zwt-dump (path envKeys)
  (zwt-write path
    (strcat "{\"source\":"
            (if (and *zwt-src* (entget *zwt-src*)) (zwt-ent-json *zwt-src*) "null")
            ",\"new\":[" (zwt-join (mapcar 'zwt-ent-json (zwt-new-ents)) ",") "]"
            ",\"sysvars_before\":" (if *zwt-snap* *zwt-snap* "null")
            ",\"sysvars_after\":" (zwt-sysvars-json)
            ",\"layers_locked\":" (zwt-layers-json)
            ",\"env\":" (zwt-env-json envKeys)
            ",\"cmdactive\":" (zwt-val (getvar "CMDACTIVE"))
            ",\"errors\":[" (zwt-join (mapcar 'zwt-val *zwt-errors*) ",") "]"
            "}"))
  (princ)
)

(princ "\nzwt.lsp test helpers loaded.")
(princ)
