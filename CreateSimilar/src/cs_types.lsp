;;; ==========================================================================
;;; CreateSimilar/src/cs_types.lsp - per-type runners and post-apply extras
;;;
;;; Runner  (spec "run"):  (fn spec src) starts the command and feeds what
;;;                        comes from the source; cs-run-pass then hands the
;;;                        remaining prompts to the user.
;;; Post fn (spec "post"): (fn srcObj newObj) -> (appliedNames failedNames)
;;;
;;; Phase 2 (confirmed by Andrew): TEXT/INSERT take rotation and scale from the
;;; source, the user picks only the point (two for Aligned/Fit TEXT); MTEXT box
;;; is drawn by the user; text and attribute values start empty / default;
;;; attributes match the source's look by tag; dynamic properties are copied.
;;; ==========================================================================

;; Angle for a command prompt in the current angular units. The exact WCS value
;; is set again by post-apply ("Rotation"), so units/UCS only affect the preview.
(defun cs-angle-arg (ang)
  (angtos ang (getvar "AUNITS") 8)
)

;; --------------------------------------------------------------------------
;; TEXT
;; --------------------------------------------------------------------------

;; DXF 72/73 -> TEXT Justify keyword. Left is sent explicitly too: TEXT may
;; remember the last justification used.
(setq *cs-text-just*
  '(((0 . 0) . "_Left")  ((1 . 0) . "_Center") ((2 . 0) . "_Right")
    ((3 . 0) . "_Align") ((4 . 0) . "_Middle") ((5 . 0) . "_Fit")
    ((0 . 1) . "_BL")    ((1 . 1) . "_BC")     ((2 . 1) . "_BR")
    ((0 . 2) . "_ML")    ((1 . 2) . "_MC")     ((2 . 2) . "_MR")
    ((0 . 3) . "_TL")    ((1 . 3) . "_TC")     ((2 . 3) . "_TR"))
)

(defun cs-text-just (ed / h v)
  (setq h (if (assoc 72 ed) (cdr (assoc 72 ed)) 0)
        v (if (assoc 73 ed) (cdr (assoc 73 ed)) 0)
  )
  (cdr (assoc (cons h v) *cs-text-just*))
)

;; Style with a fixed height: TEXT doesn't ask for the height.
(defun cs-style-fixed-height-p (styleName / st)
  (and (setq st (tblsearch "STYLE" styleName))
       (> (cdr (assoc 40 st)) 0.0))
)

;; The points are asked here, before TEXT starts: an Enter at TEXT's own
;; start-point prompt means "continue below the last text" and skips the
;; height/rotation prompts (found by the harness). Enter here ends CS instead.
(defun cs-run-text (spec src / ed just fixedH p1 p2 twoPts)
  (setq ed     (entget src)
        just   (cs-text-just ed)
        fixedH (cs-style-fixed-height-p (cdr (assoc 7 ed)))
        twoPts (member just '("_Align" "_Fit"))
  )
  (setq p1 (getpoint (if twoPts "\nFirst text baseline point: " "\nText point: ")))
  (if (and p1 twoPts)
    (setq p2 (getpoint p1 "\nSecond text baseline point: "))
  )
  (if (and p1 (or p2 (not twoPts)))
    (progn
      (command "_.TEXT")
      (if just (command "_J" just))
      (cond
        ((= just "_Align")             ; two points set height and angle
         (command "_non" p1 "_non" p2))
        ((= just "_Fit")               ; two points set width and angle
         (command "_non" p1 "_non" p2)
         (if (not fixedH) (command (cdr (assoc 40 ed)))))
        (T
         (command "_non" p1)
         (if (not fixedH) (command (cdr (assoc 40 ed))))
         (command (cs-angle-arg (cdr (assoc 50 ed)))))
      )
    )
  )
)

;; VLA props copied after creation; points decide size/angle for Align/Fit.
(defun cs-text-props (ed / just)
  (setq just (cs-text-just ed))
  (cond
    ((= just "_Align") '("StyleName" "ObliqueAngle" "UpsideDown" "Backward"))
    ((= just "_Fit")   '("StyleName" "Height" "ObliqueAngle" "UpsideDown" "Backward"))
    (T '("StyleName" "Height" "ScaleFactor" "ObliqueAngle" "Rotation" "UpsideDown" "Backward"))
  )
)

;; --------------------------------------------------------------------------
;; MTEXT: background mask lives in DXF 90/63/421/431/45/441
;; --------------------------------------------------------------------------

(defun cs-copy-mtext-bg (srcObj newObj / s e ed)
  (setq s (entget (vlax-vla-object->ename srcObj)))
  (if (assoc 90 s)
    (progn
      (setq e  (vlax-vla-object->ename newObj)
            ed (entget e))
      (foreach g '(90 63 421 431 45 441)
        (if (assoc g s)
          (setq ed (if (assoc g ed)
                     (subst (assoc g s) (assoc g ed) ed)
                     (append ed (list (assoc g s)))))
        )
      )
      (if (entmod ed)
        (list '("BackgroundMask(dxf)") nil)
        (list nil '("BackgroundMask(dxf)"))
      )
    )
    (list nil nil)
  )
)

;; --------------------------------------------------------------------------
;; INSERT
;; --------------------------------------------------------------------------

(defun cs-block-name (obj ed / n)
  (setq n (vl-catch-all-apply 'vla-get-EffectiveName (list obj)))
  (if (or (vl-catch-all-error-p n) (null n) (= n ""))
    (cdr (assoc 2 ed))
    n
  )
)

;; Block defined with uniform scaling: -INSERT asks one scale factor only.
;; VLA BlockScaling first; fallback BLOCK_RECORD DXF 281 (1 = uniform).
(defun cs-block-uniform-p (name / blk sc tbl rec)
  (setq blk (vl-catch-all-apply 'vla-item
              (list (vla-get-Blocks (vla-get-ActiveDocument (vlax-get-acad-object))) name)))
  (if (and (not (vl-catch-all-error-p blk))
           (not (vl-catch-all-error-p (setq sc (vl-catch-all-apply 'vla-get-BlockScaling (list blk))))))
    (= sc 1)                           ; acUniform
    (and (setq tbl (tblobjname "BLOCK" name))
         (setq rec (cdr (assoc 330 (entget tbl))))
         (= (cdr (assoc 281 (entget rec))) 1))
  )
)

;; Names -INSERT can't take: anonymous (*U12: a leading * means "explode")
;; and xref-dependent (A|B). Those blocks use the COPY fallback.
(defun cs-insertable-name-p (name)
  (and name
       (not (wcmatch name "`**"))
       (not (wcmatch name "*|*")))
)

(defun cs-run-insert (spec src / ed name)
  (setq ed   (entget src)
        name (cs-block-name (vlax-ename->vla-object src) ed)
  )
  (command "_.-INSERT" name pause)
  (if (cs-block-uniform-p name)
    (command (cdr (assoc 41 ed)))
    (command (cdr (assoc 41 ed)) (cdr (assoc 42 ed)))
  )
  (command (cs-angle-arg (cdr (assoc 50 ed))))
  ;; attribute prompts (ATTREQ 1, ATTDIA 0) are left to the user
)

(defun cs-insert-block-p (ed)
  ;; MINSERT arrays (70 columns / 71 rows > 1) have no plain INSERT equivalent
  (and (<= (if (assoc 70 ed) (cdr (assoc 70 ed)) 1) 1)
       (<= (if (assoc 71 ed) (cdr (assoc 71 ed)) 1) 1))
)

;; Dynamic block properties, by name, two passes (visibility / lookup states
;; can unlock other properties). Origin and read-only ones are skipped.
;; One dynamic property p from the source list sp.
;; Returns ("ok" . name), ("failed" . name) or nil (skipped).
(defun cs-copy-dyn-prop (p sp / nm s)
  (setq nm (vla-get-PropertyName p))
  (if (and (= (vla-get-ReadOnly p) :vlax-false)
           (/= (strcase nm) "ORIGIN")
           (setq s (vl-some '(lambda (x) (if (= (vla-get-PropertyName x) nm) x)) sp)))
    (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-put-Value (list p (vla-get-Value s))))
      (cons "failed" nm)
      (cons "ok" nm)
    )
  )
)

(defun cs-copy-dyn-props (srcObj newObj / sp np r nm ok failed)
  (if (and (vlax-property-available-p srcObj "IsDynamicBlock")
           (= (vla-get-IsDynamicBlock srcObj) :vlax-true))
    (progn
      (setq sp (vl-catch-all-apply 'vlax-invoke (list srcObj 'GetDynamicBlockProperties))
            np (vl-catch-all-apply 'vlax-invoke (list newObj 'GetDynamicBlockProperties)))
      (if (or (vl-catch-all-error-p sp) (vl-catch-all-error-p np))
        (list nil '("DynamicProps"))
        (progn
          (repeat 2
            (foreach p np
              ;; each property in its own trap: one bad read must not stop the rest
              (setq r (vl-catch-all-apply 'cs-copy-dyn-prop (list p sp)))
              (cond
                ((vl-catch-all-error-p r)
                 (setq nm (vl-catch-all-apply 'vla-get-PropertyName (list p))
                       nm (if (vl-catch-all-error-p nm) "?" nm))
                 (if (not (member nm failed)) (setq failed (cons nm failed))))
                ((= (car r) "ok")
                 (if (not (member (cdr r) ok)) (setq ok (cons (cdr r) ok))))
                ((= (car r) "failed")
                 (if (not (member (cdr r) failed)) (setq failed (cons (cdr r) failed))))
              )
            )
          )
          ;; a property that failed in pass 1 but worked in pass 2 is fine
          (setq failed (vl-remove-if '(lambda (n) (member n ok)) failed))
          (list (if ok (list (strcat "DynamicProps(" (itoa (length ok)) ")")))
                (mapcar '(lambda (n) (strcat "Dyn:" n)) failed))
        )
      )
    )
    (list nil nil)
  )
)

;; Attribute look by tag (values stay as the user entered them).
(setq *cs-attrib-props*
  '("Layer" "TrueColor" "Linetype" "Lineweight" "StyleName" "Height"
    "ScaleFactor" "ObliqueAngle" "Invisible")
)

(defun cs-match-attribs (srcObj newObj / sa na used s res n failed)
  (if (and (= (vla-get-HasAttributes srcObj) :vlax-true)
           (= (vla-get-HasAttributes newObj) :vlax-true))
    (progn
      (setq sa (vlax-invoke srcObj 'GetAttributes)
            na (vlax-invoke newObj 'GetAttributes)
            n  0)
      (foreach a na
        (setq s (vl-some '(lambda (x)
                            (if (and (not (member x used))
                                     (= (strcase (vla-get-TagString x))
                                        (strcase (vla-get-TagString a))))
                              x))
                         sa))
        (if s
          (progn
            (setq used (cons s used)
                  res  (cs-copy-props s a *cs-attrib-props*)
                  n    (1+ n))
            (foreach p (caddr res)
              (if (not (member (strcat "Attrib:" p) failed))
                (setq failed (cons (strcat "Attrib:" p) failed))))
          )
        )
      )
      (list (if (> n 0) (list (strcat "Attributes(" (itoa n) ")"))) failed)
    )
    (list nil nil)
  )
)

;; --------------------------------------------------------------------------
;; Phase 3: dimensions, LEADER, MULTILEADER (confirmed by Andrew)
;; - the user picks the points as usual; a rotated linear dim gets a normal
;;   DIMLINEAR; dim text overrides are NOT copied (new dim shows its value);
;; - the current dim style is not changed (that would drop the user's unsaved
;;   overrides): style + overrides are applied to the new object afterwards.
;; --------------------------------------------------------------------------

;; DIMENSION group 70 low 3 bits -> command
(setq *cs-dim-commands*
  '("_.DIMLINEAR" "_.DIMALIGNED" "_.DIMANGULAR" "_.DIMDIAMETER"
    "_.DIMRADIUS" "_.DIMANGULAR" "_.DIMORDINATE" "_.DIMLINEAR")
)

(defun cs-dim-command (ed / typ)
  (setq typ (cdr (assoc 0 ed)))
  (cond
    ((= typ "ARC_DIMENSION") "_.DIMARC")
    ((= typ "LARGE_RADIAL_DIMENSION") "_.DIMJOGGED")
    (T (nth (logand (cdr (assoc 70 ed)) 7) *cs-dim-commands*))
  )
)

;; Dimension / LEADER overrides live in the ACAD app XDATA (DSTYLE). The new
;; object gets exactly the source's ACAD XDATA, or none (which clears any
;; overrides the current settings put on it). The text override (group 1) is
;; not touched.
;; Overrides are spread over the ACAD app (DSTYLE) and ACAD_DSTYLE_* apps
;; (linetypes, text fill, jog, radial extension ...). All of them are synced
;; together, whatever the XDATA mode: the source's apps are written, and any
;; such app the command put on the new object (from the user's current
;; overrides) that the source lacks is removed.
(defun cs-dim-apps (e)
  (cdr (assoc -3 (entget e '("ACAD" "ACAD_DSTYLE_*"))))
)

(defun cs-copy-dim-overrides (srcObj newObj / sApps nApps e xd)
  (setq e     (vlax-vla-object->ename newObj)
        sApps (cs-dim-apps (vlax-vla-object->ename srcObj))
        nApps (cs-dim-apps e)
        xd    sApps
  )
  (foreach a nApps
    (if (not (assoc (car a) sApps))
      (setq xd (append xd (list (list (car a)))))
    )
  )
  (cond
    ((null xd) (list (list "DimOverrides(none)") nil))
    ((entmod (append (entget e) (list (cons -3 xd))))
     (vl-catch-all-apply 'vla-Update (list newObj))
     (list (list (strcat "DimOverrides(" (itoa (length sApps)) " apps)")) nil))
    (T (list nil '("DimOverrides")))
  )
)

(defun cs-mleader-style (ed / s)
  (setq s (vl-catch-all-apply 'vla-get-StyleName
            (list (vlax-ename->vla-object (cdr (assoc -1 ed))))))
  (if (vl-catch-all-error-p s) nil s)
)

;; MLEADER look; content (text / block) is left to the user.
(setq *cs-mleader-props*
  '("StyleName" "ScaleFactor" "LeaderType" "LeaderLineColor" "LeaderLineType"
    "LeaderLineWeight" "ArrowheadType" "ArrowheadSize" "EnableLanding"
    "EnableDogleg" "DoglegLength" "LandingGap" "TextStyleName" "TextHeight"
    "TextLeftAttachmentType" "TextRightAttachmentType")
)

;; --------------------------------------------------------------------------
;; Phase 4: HATCH, TABLE, WIPEOUT (confirmed by Andrew)
;; - pattern / solid hatch: -HATCH with the source's pattern, scale, angle,
;;   spacing, double and associativity preset; the user picks internal points;
;;   origin is copied afterwards. Gradient hatch: skipped (nothing created).
;; - table: same style, row/column counts, every column width and row height
;;   and merged cells; contents empty; cell-level formats not copied.
;; - wipeout: WIPEOUT, the user picks the frame points.
;; --------------------------------------------------------------------------

(defun cs-gradient-hatch-p (ed)
  (= (cdr (assoc 450 ed)) 1)
)

;; HP* presets from the hatch DXF: 2 pattern name, 76 type (0 user-defined,
;; 1 predefined, 2 custom), 41 scale/spacing, 52 angle, 77 double, 71 assoc.
(defun cs-hatch-presets (ed / typ)
  (setq typ (cdr (assoc 76 ed)))
  (append
    (list
      (list "HPNAME"  (if (= typ 0) "_USER" (cdr (assoc 2 ed))))
      (list "HPANG"   (if (assoc 52 ed) (cdr (assoc 52 ed)) 0.0))
      (list "HPASSOC" (if (= (cdr (assoc 71 ed)) 1) 1 0))
    )
    (if (= typ 0)
      (list (list "HPSPACE"  (if (assoc 41 ed) (cdr (assoc 41 ed)) 1.0))
            (list "HPDOUBLE" (if (= (cdr (assoc 77 ed)) 1) 1 0)))
      (list (list "HPSCALE"  (if (assoc 41 ed) (cdr (assoc 41 ed)) 1.0)))
    )
  )
)

;; If ZWCAD refused the HPNAME preset (custom .pat not found, "_USER" not
;; accepted) -HATCH used the current pattern: set the source's pattern on the
;; new hatch and copy the pattern props again (SetPattern resets them).
(defun cs-hatch-pattern (srcObj newObj / s n)
  (setq s (entget (vlax-vla-object->ename srcObj))
        n (entget (vlax-vla-object->ename newObj)))
  (if (and (= (strcase (cdr (assoc 2 s))) (strcase (cdr (assoc 2 n))))
           (= (cdr (assoc 76 s)) (cdr (assoc 76 n))))
    (list nil nil)
    (if (vl-catch-all-error-p
          (vl-catch-all-apply 'vla-SetPattern (list newObj (cdr (assoc 76 s)) (cdr (assoc 2 s)))))
      (list nil '("Pattern"))
      (progn
        (cs-copy-props srcObj newObj '("PatternScale" "PatternAngle" "PatternSpace" "PatternDouble"))
        (list '("Pattern") nil)
      )
    )
  )
)

;; Re-evaluate after Origin / pattern props were set, so the hatch redraws.
(defun cs-hatch-evaluate (srcObj newObj)
  (if (vl-catch-all-error-p (vl-catch-all-apply 'vla-Evaluate (list newObj)))
    (list nil '("Evaluate"))
    (list '("Evaluate") nil)
  )
)

;; Space the user is drawing in (model, or paper outside a viewport).
(defun cs-active-space (/ doc)
  (setq doc (vla-get-ActiveDocument (vlax-get-acad-object)))
  (if (or (= (getvar "TILEMODE") 1) (> (getvar "CVPORT") 1))
    (vla-get-ModelSpace doc)
    (vla-get-PaperSpace doc)
  )
)

;; Merged ranges of a table: list of (minRow maxRow minCol maxCol), unique.
(defun cs-table-merges (tbl / rows cols r c out mr xr mc xc rng)
  (setq rows (vla-get-Rows tbl) cols (vla-get-Columns tbl) r 0)
  (while (< r rows)
    (setq c 0)
    (while (< c cols)
      (if (= (vla-IsMergedCell tbl r c 'mr 'xr 'mc 'xc) :vlax-true)
        (progn
          (setq rng (list mr xr mc xc))
          (if (not (member rng out)) (setq out (cons rng out)))
        )
      )
      (setq c (1+ c))
    )
    (setq r (1+ r))
  )
  (reverse out)
)

;; TABLE has no command-line creation path: ask the point, then AddTable.
(defun cs-run-table (spec src / s pt tbl rows cols i rng)
  (setq s  (vlax-ename->vla-object src)
        pt (getpoint "\nTable insertion point: ")
  )
  (if pt
    (progn
      (setq rows (vla-get-Rows s)
            cols (vla-get-Columns s)
            tbl  (vla-AddTable (cs-active-space) (vlax-3d-point (trans pt 1 0))
                   rows cols (vla-GetRowHeight s 0) (vla-GetColumnWidth s 0)))
      (vl-catch-all-apply 'vla-put-StyleName (list tbl (vla-get-StyleName s)))
      ;; a style can add or remove title / header rows: force the counts again
      (vl-catch-all-apply 'vla-put-Rows (list tbl rows))
      (vl-catch-all-apply 'vla-put-Columns (list tbl cols))
      (setq i 0)
      (repeat cols
        (vl-catch-all-apply 'vla-SetColumnWidth (list tbl i (vla-GetColumnWidth s i)))
        (setq i (1+ i)))
      (setq i 0)
      (repeat rows
        (vl-catch-all-apply 'vla-SetRowHeight (list tbl i (vla-GetRowHeight s i)))
        (setq i (1+ i)))
      ;; empty contents: clear what the style put in (e.g. a title)
      (cs-table-clear tbl)
      ;; merges exactly as the source: drop the style's own (e.g. title row) first
      (foreach rng (cs-table-merges tbl)
        (vl-catch-all-apply 'vla-UnmergeCells (list tbl (nth 0 rng) (nth 1 rng) (nth 2 rng) (nth 3 rng)))
      )
      (foreach rng (cs-table-merges s)
        (vl-catch-all-apply 'vla-MergeCells (list tbl (nth 0 rng) (nth 1 rng) (nth 2 rng) (nth 3 rng)))
      )
    )
  )
)

(defun cs-table-clear (tbl / r c)
  (setq r 0)
  (repeat (vla-get-Rows tbl)
    (setq c 0)
    (repeat (vla-get-Columns tbl)
      (vl-catch-all-apply 'vla-SetText (list tbl r c ""))
      (setq c (1+ c)))
    (setq r (1+ r)))
)

(princ)
