;;; ==========================================================================
;;; ChwNet/src/cn_branch.lsp - CHWBRANCH: branch tie-ins with fittings
;;; ==========================================================================
;;; For a picked terminal point P (the unit's supply connection):
;;;   supply branch: P -> perpendicular foot on the picked supply header;
;;;   return branch: P + *cn-ret-offset* along the supply header direction
;;;                  (side flips with Flip) -> foot on the picked return header.
;;; When the perpendicular foot falls off the header the branch gets an L-bend:
;;; it runs parallel to the header first, then drops onto the header's end.
;;; Fittings come from blocks/blocks.csv (svc,block,file,axis[,length_mm[,label]]),
;;; in file order. length_mm = size along the pipe; blank = *cn-fit-scale*.
;;; label = text placed beside the fitting on *cn-vtag-layer* (e.g. GV, BM, BV).
;;;   axis y-base   : base point on the header, symbol along local +Y, pointing
;;;                   away from the header (for symbols drawn vertically)
;;;   axis y-tip    : the same kind of symbol reversed: its +Y end (tip) on the
;;;                   header, pointing into it (return flow arrow)
;;;   axis x-end    : drawn along +X, tip on the unit end of the branch, pointing
;;;                   at the unit (supply flow arrow CHW-FLOW-ARROW)
;;;   axis x-end-rev : tail on the unit end, pointing back to the header (return arrow)
;;;   axis x-head   : drawn along +X, near edge on the header (-rev: rotated 180 deg)
;;;   axis x-center : centred on the pipe, drawn along X (Gate Valve, BTU Meter,
;;;                   Balancing Valve); near edge at *cn-fit-start* from the header
;;;                   or after the previous fitting, whichever is further
;;;   (x-center-rev is allowed too.) *cn-fit-gap* is the clear gap after each fitting.
;;; Blocks missing from the drawing are inserted from blocks/<file>.

;; Split a line on sep (no quoting: blocks.csv has none)
(defun cn-split (s sep / out pos)
  (while (setq pos (vl-string-search sep s))
    (setq out (cons (vl-string-trim " \t\r\n" (substr s 1 pos)) out)
          s   (substr s (+ pos 2)))
  )
  (reverse (cons (vl-string-trim " \t\r\n" s) out))
)

;; Fittings from blocks/blocks.csv: list of (svc block path axis lengthMm|nil label|nil),
;; header row skipped
(defun cn-load-fittings (/ path f ln row out first)
  (setq path  (strcat *cn-root-dir* "blocks/blocks.csv")
        first T)
  (if (setq f (open path "r"))
    (progn
      (while (setq ln (read-line f))
        (setq row (cn-split ln ","))
        (cond
          (first nil)
          ((and (= (length row) 1) (= (car row) "")) nil)          ; blank line
          ((or (< (length row) 4) (> (length row) 6) (not (member (strcase (car row)) '("S" "R"))))
           (princ (strcat "\nblocks.csv: row skipped (needs svc S/R and 4-6 columns): " ln)))
          ((not (member (strcase (cadddr row) T)
                        '("x-center" "x-center-rev" "x-head" "x-head-rev" "x-end" "x-end-rev" "y-base" "y-tip")))
           (princ (strcat "\nblocks.csv: unknown axis " (cadddr row) "; row skipped.")))
          ((and (nth 4 row) (/= (nth 4 row) "")
                (or (not (ct-valid-number-p (nth 4 row))) (<= (atof (nth 4 row)) 0.0)))
           (princ (strcat "\nblocks.csv: length_mm " (nth 4 row) " for " (cadr row)
                          " is not a number > 0; row skipped.")))
          ;; a library .dwg defines a block named after the file
          ((/= (strcase (vl-filename-base (caddr row))) (strcase (cadr row)))
           (princ (strcat "\nblocks.csv: block " (cadr row) " must be in a file named "
                          (cadr row) ".dwg (got " (caddr row) "); row skipped.")))
          (T
           (setq out (cons (list (strcase (car row)) (cadr row)
                                 (strcat *cn-root-dir* "blocks/" (caddr row))
                                 (strcase (cadddr row) T)
                                 ;; length_mm: size along the pipe, blank = *cn-fit-scale*
                                 (if (and (nth 4 row) (> (atof (nth 4 row)) 0.0))
                                   (atof (nth 4 row))
                                   nil)
                                 ;; label: text placed beside the fitting, blank = none
                                 (if (and (nth 5 row) (/= (nth 5 row) "")) (nth 5 row) nil))
                           out)))
        )
        (setq first nil)
      )
      (close f)
    )
  )
  (reverse out)
)

(defun cn-ms () (vla-get-ModelSpace (vla-get-ActiveDocument (vlax-get-acad-object))))

;; Block defined in the drawing? If not, define it from the library file
;; (temporary insert on layer 0, deleted again).
(defun cn-ensure-block (name path / o)
  (cond
    ((tblsearch "BLOCK" name) T)
    ((not (findfile path)) nil)
    (T
     (setq o (vl-catch-all-apply 'vla-InsertBlock
               (list (cn-ms) (vlax-3d-point '(0.0 0.0 0.0)) path 1.0 1.0 1.0 0.0)))
     (if (not (vl-catch-all-error-p o))
       (progn
         (vl-catch-all-apply 'vla-put-Layer (list o "0"))
         (vl-catch-all-apply 'vla-Delete (list o))
       )
     )
     (if (tblsearch "BLOCK" name) T nil))
  )
)

;; Extents of a block definition relative to its base point: (minX minY maxX maxY).
;; Attribute definitions are left out (tag text isn't part of the symbol).
(defun cn-block-ext (name / blk base e ed r x1 y1 x2 y2)
  (setq blk  (tblobjname "BLOCK" name)
        base (if blk (cdr (assoc 10 (entget blk))) '(0.0 0.0 0.0))
        e    (if blk (entnext blk)))
  (while (and e (setq ed (entget e)) (/= (cdr (assoc 0 ed)) "ENDBLK"))
    (if (/= (cdr (assoc 0 ed)) "ATTDEF")
      (progn
        (setq r (vl-catch-all-apply
                  '(lambda (en / mn mx)
                     (vla-GetBoundingBox (vlax-ename->vla-object en) 'mn 'mx)
                     (list (vlax-safearray->list mn) (vlax-safearray->list mx)))
                  (list e)))
        (if (not (vl-catch-all-error-p r))
          (setq x1 (if x1 (min x1 (car (car r))) (car (car r)))
                y1 (if y1 (min y1 (cadr (car r))) (cadr (car r)))
                x2 (if x2 (max x2 (car (cadr r))) (car (cadr r)))
                y2 (if y2 (max y2 (cadr (cadr r))) (cadr (cadr r))))
        )
      )
    )
    (setq e (entnext e))
  )
  (if x1
    (list (- x1 (car base)) (- y1 (cadr base)) (- x2 (car base)) (- y2 (cadr base)))
    (list 0.0 0.0 0.0 0.0)
  )
)

;; Select a header: one or more pipes on layer (a header broken at valves is
;; several pieces), Enter when done. Returns the segments, or nil if none.
(defun cn-pick-header (label layer / sel ed segs more done n)
  (setq n 0)
  (while (not done)
    (setvar "ERRNO" 0)
    (setq sel (entsel (if segs
                        (strcat "\nSelect more " label " header pieces <done>: ")
                        (strcat "\nSelect the " label " header (layer " layer "): "))))
    (cond
      ((and (null sel) (= (getvar "ERRNO") 7)) (princ "\nNothing selected."))
      ((null sel) (setq done T))
      ((not (member (cdr (assoc 0 (setq ed (entget (car sel))))) '("LINE" "LWPOLYLINE")))
       (princ "\nPick a LINE or polyline."))
      ((/= (strcase (cdr (assoc 8 ed))) (strcase layer))
       (princ (strcat "\nThat pipe is on layer " (cdr (assoc 8 ed)) ", not " layer ".")))
      ((null (setq more (cn-ent-segs (car sel) nil)))
       (princ "\nThat pipe has no length."))
      (T
       (setq segs (append segs (reverse more)) n (1+ n))
       (redraw (car sel) 3)                          ; highlight while picking
       (setq *cn-hilite* (cons (car sel) *cn-hilite*)))
    )
  )
  (if segs
    (cn-log-event "INFO" "HEADER_SET"
      (list (cons "svc" label) (cons "pieces" n) (cons "segments" (length segs))))
  )
  segs
)

;; Un-highlight the header pieces picked by cn-pick-header
(defun cn-unhilite ()
  (foreach e *cn-hilite* (if (entget e) (redraw e 4)))
  (setq *cn-hilite* nil)
)

;; Create layer name if it doesn't exist ("" / "<Current>" mean the current layer)
(defun cn-ensure-layer (name)
  (if (and name (/= name "") (/= name "<Current>") (not (tblsearch "LAYER" name)))
    (vl-catch-all-apply 'vla-Add
      (list (vla-get-Layers (vla-get-ActiveDocument (vlax-get-acad-object))) name))
  )
  name
)

;; T when the two branch paths share a stretch: both L-bends whose parallel
;; legs lie on one line and overlap (parallel headers ending together).
(defun cn-paths-overlap-p (sPath rPath / a b c d u lenAB t1 t2)
  (if (and (= (length sPath) 3) (= (length rPath) 3))
    (progn
      (setq a (car sPath) b (cadr sPath) c (car rPath) d (cadr rPath)
            lenAB (distance a b))
      (if (> lenAB 1e-6)
        (progn
          (setq u (list (/ (- (car b) (car a)) lenAB) (/ (- (cadr b) (cadr a)) lenAB)))
          ;; c and d on line a-b, and their projections overlap [0, lenAB]
          (if (and (< (abs (- (* (car u) (- (cadr c) (cadr a))) (* (cadr u) (- (car c) (car a))))) 1.0)
                   (< (abs (- (* (car u) (- (cadr d) (cadr a))) (* (cadr u) (- (car d) (car a))))) 1.0))
            (progn
              (setq t1 (+ (* (car u) (- (car c) (car a))) (* (cadr u) (- (cadr c) (cadr a))))
                    t2 (+ (* (car u) (- (car d) (car a))) (* (cadr u) (- (cadr d) (cadr a)))))
              (and (> (max t1 t2) 1.0) (< (min t1 t2) (- lenAB 1.0)))
            )
            nil
          )
        )
        nil
      )
    )
    nil
  )
)

;; Nearest point of the header to p: (foot rawFoot unitDir), where foot is on
;; the header and rawFoot is the perpendicular foot on that segment's line.
(defun cn-header-foot (p segs / best a b dx dy l2 tt raw ft d)
  (foreach sg segs
    (setq a  (car sg) b (cadr sg)
          dx (- (car b) (car a)) dy (- (cadr b) (cadr a))
          l2 (+ (* dx dx) (* dy dy))
          tt (/ (+ (* (- (car p) (car a)) dx) (* (- (cadr p) (cadr a)) dy)) l2)
          raw (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy)))
          tt (max 0.0 (min 1.0 tt))
          ft (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy)))
          d  (distance p ft))
    (if (or (null best) (< d (car best)))
      (setq best (list d ft raw (list (/ dx (sqrt l2)) (/ dy (sqrt l2)))))
    )
  )
  (if best (cdr best) nil)
)

;; Branch vertices from the terminal end to the header: (P foot) or (P Q foot)
(defun cn-branch-path (p hf / ft raw)
  (setq ft (car hf) raw (cadr hf))
  (if (< (distance ft raw) 1e-6)
    (list p ft)
    (list p (list (+ (car p) (- (car ft) (car raw))) (+ (cadr p) (- (cadr ft) (cadr raw)))) ft)
  )
)

;; Plan both branches for terminal p. side = 1 / -1 picks the return side.
;; Returns (sPath rPath) or nil when p lies on a header.
(defun cn-branch-plan (p hS hR side / fS dir pR fR)
  (setq fS (cn-header-foot p hS))
  (if (and fS (> (distance p (car fS)) 1.0))
    (progn
      (setq dir (caddr fS)
            pR  (list (+ (car p) (* side *cn-ret-offset* (car dir)))
                      (+ (cadr p) (* side *cn-ret-offset* (cadr dir))))
            fR  (cn-header-foot pR hR))
      (if (and fR (> (distance pR (car fR)) 1.0))
        (list (cn-branch-path p fS) (cn-branch-path pR fR))
        nil
      )
    )
    nil
  )
)

(defun cn-draw-path (pts color)
  (while (cdr pts)
    (grdraw (trans (list (car (car pts)) (cadr (car pts)) 0.0) 0 1)
            (trans (list (car (cadr pts)) (cadr (cadr pts)) 0.0) 0 1) color 1)
    (setq pts (cdr pts))
  )
)

(defun cn-make-pline (pts layer)
  (if (entmake
        (append
          (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") (cons 8 layer)
                '(100 . "AcDbPolyline") (cons 90 (length pts)) '(70 . 0))
          (mapcar '(lambda (q) (list 10 (car q) (cadr q))) pts)))
    (entlast)
    nil
  )
)

;; Label beside a fitting: MTEXT on *cn-vtag-layer*, height *cn-vtag-height*,
;; reading along the pipe (angle legAng), centred halfW + one text height off
;; the pipe axis. Returns the ename or nil.
(defun cn-make-label (text ctr legAng halfW / ang pt lay)
  (setq ang legAng)
  (if (and (> ang (+ (* 0.5 pi) 1e-6)) (<= ang (+ (* 1.5 pi) 1e-6))) (setq ang (- ang pi)))
  (if (< ang 0.0) (setq ang (+ ang (* 2.0 pi))))
  (setq pt  (polar ctr (+ ang (* 0.5 pi)) (+ halfW *cn-vtag-height*))
        lay (if (or (= *cn-vtag-layer* "") (= *cn-vtag-layer* "<Current>")) (getvar "CLAYER") *cn-vtag-layer*))
  (if (entmake
        (list '(0 . "MTEXT") '(100 . "AcDbEntity") (cons 8 lay) '(100 . "AcDbMText")
              (list 10 (car pt) (cadr pt) 0.0)
              (cons 40 (float *cn-vtag-height*))
              '(71 . 5)
              (cons 1 text)
              (cons 50 ang)))
    (entlast)
    nil
  )
)

;; Insert svc's fittings. Header-side fittings go along the first leg from the
;; header; x-end / x-end-rev fittings go on the leg at the unit end.
;; Size: the row's length_mm when given (length along the pipe, so scale =
;; length / block length), else *cn-fit-scale*.
;; Returns (enames warning) - warning is "" or why a fitting didn't fit / load.
(defun cn-place-fittings (svc path layer fits / hp np ang legLen cursor out warn s ext
                            axis rev blkLen start width ins rot o tp tn angEnd endUsed
                            endStart lbl ctrL)
  (setq hp      (last path)
        np      (nth (- (length path) 2) path)
        ang     (angle hp np)
        legLen  (distance hp np)
        tp      (car path)                ; unit end
        tn      (cadr path)
        angEnd  (angle tn tp)             ; direction pointing at the unit
        cursor  0.0
        endUsed 0.0
        warn    "")
  (foreach ft fits
    (if (= (car ft) svc)
      (if (not (cn-ensure-block (cadr ft) (caddr ft)))
        (setq warn (strcat warn "block " (cadr ft) " not found; "))
        (progn
          (setq ext    (cn-block-ext (cadr ft))
                axis   (cadddr ft)
                rev    (wcmatch axis "*-rev")
                blkLen (if (wcmatch axis "y-*") (cadddr ext) (- (caddr ext) (car ext))))
          (if (<= blkLen 1e-9)
            (setq warn (strcat warn "block " (cadr ft) " has no measurable length; "))
            (progn
              (setq s     (if (nth 4 ft) (/ (nth 4 ft) blkLen) *cn-fit-scale*)
                    width (* s blkLen))
              (cond
                ;; y-base / y-tip: vertical symbol, base (or +Y tip) on the header
                ((wcmatch axis "y-*")
                 (setq ins    (if (= axis "y-tip") (polar hp ang width) hp)
                       rot    (if (= axis "y-tip") (+ ang (* 0.5 pi)) (- ang (* 0.5 pi)))
                       cursor (max cursor (+ width *cn-fit-gap*))))
                ;; x-end: tip (maxX) at the unit end, pointing at the unit;
                ;; x-end-rev: tail (minX) at the unit end, pointing back to the header.
                ;; Further x-end rows follow toward the header, *cn-fit-gap* apart.
                ((wcmatch axis "x-end*")
                 (setq endStart (if (> endUsed 0.0) (+ endUsed *cn-fit-gap*) 0.0)
                       rot      (if rev (+ angEnd pi) angEnd)
                       ins      (if rev
                                  (polar tp angEnd (- (* s (car ext)) endStart))
                                  (polar tp angEnd (- (+ endStart (* s (caddr ext))))))
                       endUsed  (+ endStart width)))
                ;; x-head: near edge at the cursor (0 = header); x-center: near edge
                ;; at max(cursor, *cn-fit-start*). -rev: rotated 180 deg.
                (T
                 (setq start  (if (wcmatch axis "x-head*") cursor (max cursor *cn-fit-start*))
                       ins    (polar hp ang (+ start (* s (if rev (caddr ext) (- (car ext))))))
                       rot    (if rev (+ ang pi) ang)
                       cursor (+ start width *cn-fit-gap*)))
              )
              (setq o (vl-catch-all-apply 'vla-InsertBlock
                        (list (cn-ms) (vlax-3d-point (list (car ins) (cadr ins) 0.0))
                              (cadr ft) s s s rot)))
              (if (vl-catch-all-error-p o)
                (setq warn (strcat warn "insert " (cadr ft) " failed; "))
                (progn
                  (vl-catch-all-apply 'vla-put-Layer (list o layer))
                  (setq out (cons (vlax-vla-object->ename o) out))
                  (if (nth 5 ft)
                    (progn
                      ;; symbol centre from the block extents (attributes don't shift it)
                      (setq ctrL (list (* 0.5 s (+ (car ext) (caddr ext)))
                                       (* 0.5 s (+ (cadr ext) (cadddr ext))))
                            ctrL (list (+ (car ins) (- (* (car ctrL) (cos rot)) (* (cadr ctrL) (sin rot))))
                                       (+ (cadr ins) (+ (* (car ctrL) (sin rot)) (* (cadr ctrL) (cos rot)))))
                            lbl  (cn-make-label (nth 5 ft) ctrL
                                   (cond ((wcmatch axis "x-end*") angEnd) (T ang))
                                   ;; half the symbol's thickness across the pipe
                                   (* s (if (wcmatch axis "y-*")
                                          (max (abs (car ext)) (abs (caddr ext)))
                                          (max (abs (cadr ext)) (abs (cadddr ext)))))))
                      (if lbl (setq out (cons lbl out)))
                    )
                  )
                )
              )
            )
          )
        )
      )
    )
  )
  ;; header-side fittings must fit on the first leg; on a straight branch they
  ;; share it with the unit-end fittings. On an L-bend the unit-end fittings
  ;; must fit on the unit-end leg.
  (if (> (+ (- cursor *cn-fit-gap*)
            (if (and (= (length path) 2) (> endUsed 0.0)) (+ endUsed *cn-fit-gap*) 0.0))
         legLen)
    (setq warn (strcat warn svc " fittings don't fit on the branch ("
                       (rtos legLen 2 0) " long); "))
  )
  (if (and (> (length path) 2) (> endUsed (distance tp tn)))
    (setq warn (strcat warn svc " unit-end fittings run past the bend ("
                       (rtos (distance tp tn) 2 0) " long); "))
  )
  (list (reverse out) warn)
)

(princ)
