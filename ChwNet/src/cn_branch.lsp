;;; ==========================================================================
;;; ChwNet/src/cn_branch.lsp - Branches... (CHWNET dialog): branch tie-ins with fittings
;;; ==========================================================================
;;; For a picked terminal point P (the unit's supply connection):
;;;   supply branch: P -> perpendicular foot on the picked supply header;
;;;   return branch: P + *cn-ret-offset* along the supply header direction
;;;                  (side flips with Flip) -> foot on the picked return header.
;;; When the perpendicular foot falls off the header the branch gets an L-bend:
;;; it runs parallel to the header first, then drops onto the header's end.
;;; Fittings come from blocks/blocks.csv (svc,block,file,axis[,length_mm[,label]]),
;;; in file order. length_mm = size along the pipe; blank = *cn-fit-len* (200 mm)
;;; * *cn-fit-scale*, the same length for every such fitting (valves).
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
;;; Labels sit on the outer side of the supply/return pair (supply labels away
;;; from the return pipe and vice versa), all at one distance from the pipe
;;; axis (cn-label-offset), whatever each symbol's width. With
;;; BTU meter box (*cn-box* = "1", Andrew 2026-12-08): the box is the master.
;;; A closed rectangle on the label layer, *cn-box-len* long (along the supply
;;; branch's header leg) and *cn-box-wid* wide (across, centred between the
;;; supply and return pipes). Its near edge is *cn-fit-start* from whichever
;;; header is nearer the unit (cn-box-frame). The x-center valves of both
;;; pipes go inside it, ignoring each header's own distance: all the same
;;; length, (box length - (n + 1) x *cn-fit-gap*) / n for the pipe with the
;;; most valves (n), each pipe's group centred on the box's middle
;;; (cn-box-valve-len). *cn-fit-scale* / length_mm then size only the other
;;; fittings (flow arrows). Valve label height 0 = box width / 8 (cn-vtag-h).
;;; Valves or labels reaching outside the box: drawn anyway, with a warning.
;;; Box off: valves are placed from each header (*cn-fit-start*) as before.
;;; The Accept/Flip/Skip preview shows the valve and label outlines and the
;;; box (cn-place-fittings with doInsert nil, cn-preview-fittings).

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
                                 ;; length_mm: size along the pipe, blank = *cn-fit-len* * *cn-fit-scale*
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

;; Layer for valve labels and the valve box ("" / <Current> = current layer)
(defun cn-vtag-lay ()
  (if (or (= *cn-vtag-layer* "") (= *cn-vtag-layer* "<Current>")) (getvar "CLAYER") *cn-vtag-layer*)
)

;; Block point p (block units) -> WCS for an insert at ins, scale s, rotation rot
(defun cn-xform (p ins s rot)
  (list (+ (car ins) (* s (- (* (car p) (cos rot)) (* (cadr p) (sin rot)))))
        (+ (cadr ins) (* s (+ (* (car p) (sin rot)) (* (cadr p) (cos rot))))))
)

;; Corners of a rectangle centred on c, half sizes hu along ang and hv across it
(defun cn-rect-pts (c ang hu hv / a b)
  (setq a (list (* hu (cos ang)) (* hu (sin ang)))
        b (list (* hv (- (sin ang))) (* hv (cos ang))))
  (mapcar '(lambda (su sv)
             (list (+ (car c) (* su (car a)) (* sv (car b)))
                   (+ (cadr c) (* su (cadr a)) (* sv (cadr b)))))
          '(-1.0 1.0 1.0 -1.0) '(-1.0 -1.0 1.0 1.0))
)

;; Geometry of fitting row ft: (ext scale blkLen), or a warning string when the
;; block can't be loaded or has no length along its axis. vlen non-nil (the
;; BTU meter box is on): an x-center valve is vlen long along the pipe.
(defun cn-fit-geom (ft vlen / ext blkLen)
  (cond
    ((not (cn-ensure-block (cadr ft) (caddr ft)))
     (strcat "block " (cadr ft) " not found; "))
    (T
     (setq ext    (cn-block-ext (cadr ft))
           blkLen (if (wcmatch (cadddr ft) "y-*") (cadddr ext) (- (caddr ext) (car ext))))
     (if (<= blkLen 1e-9)
       (strcat "block " (cadr ft) " has no measurable length; ")
       ;; length_mm set: that exact length along the pipe; blank: every such
       ;; fitting is *cn-fit-len* long at scale 1, times *cn-fit-scale*, so the
       ;; valves come out the same size whatever their drawn length
       (list ext
             (cond
               ((and vlen (wcmatch (cadddr ft) "x-center*")) (/ vlen blkLen))
               ((nth 4 ft) (/ (nth 4 ft) blkLen))
               (T (/ (* *cn-fit-len* *cn-fit-scale*) blkLen)))
             blkLen)))
  )
)

;; Half the placed symbol's thickness across the pipe
(defun cn-fit-halfw (ft g / ext)
  (setq ext (car g))
  (* (cadr g) (if (wcmatch (cadddr ft) "y-*")
                (max (abs (car ext)) (abs (caddr ext)))
                (max (abs (cadr ext)) (abs (cadddr ext)))))
)

;; Valve label height: *cn-vtag-height*, or box width / 8 when it is 0
(defun cn-vtag-h ()
  (if (> *cn-vtag-height* 0.0) (float *cn-vtag-height*) (/ (float *cn-box-wid*) 8.0))
)

;; Number of x-center valves of svc in fits
(defun cn-valve-count (fits svc)
  (length (vl-remove-if-not '(lambda (ft) (and (= (car ft) svc) (wcmatch (cadddr ft) "x-center*"))) fits))
)

;; Valve length inside the BTU meter box: (length - (n + 1) x gap) / n for the
;; pipe with the most valves (n). nil when the box is off or there are no
;; valves; <= 0 when the box is too short for them (the caller refuses).
(defun cn-box-valve-len (fits / n)
  (setq n (max (cn-valve-count fits "S") (cn-valve-count fits "R")))
  (if (and (= *cn-box* "1") (> n 0))
    (/ (- *cn-box-len* (* (1+ n) *cn-fit-gap*)) n)
    nil
  )
)

;; One label distance from the pipe axis for every labelled fitting:
;; the widest labelled symbol's half thickness + one label height.
(defun cn-label-offset (fits vlen / g best)
  (setq best 0.0)
  (foreach ft fits
    (if (and (nth 5 ft) (listp (setq g (cn-fit-geom ft vlen))))
      (setq best (max best (cn-fit-halfw ft g)))
    )
  )
  (+ best (cn-vtag-h))
)

;; Where a label beside a fitting goes: reading along the pipe (angle legAng,
;; kept readable), centred off the pipe axis by off on the side facing outAng
;; (away from the other pipe of the pair). Returns (point angle corners);
;; corners = the text's outline (for the box and the preview).
(defun cn-label-geom (text ctr legAng off outAng / ang side pt tb hu)
  (setq ang legAng)
  (if (and (> ang (+ (* 0.5 pi) 1e-6)) (<= ang (+ (* 1.5 pi) 1e-6))) (setq ang (- ang pi)))
  (if (< ang 0.0) (setq ang (+ ang (* 2.0 pi))))
  (setq side (+ ang (* 0.5 pi)))
  (if (< (cos (- side outAng)) 0.0) (setq side (- ang (* 0.5 pi))))
  (setq pt (polar ctr side off)
        tb (textbox (list (cons 1 text) (cons 40 (cn-vtag-h))
                          (cons 7 (getvar "TEXTSTYLE"))))
        hu (if tb
             (* 0.5 (- (car (cadr tb)) (car (car tb))))
             (* 0.4 (cn-vtag-h) (strlen text))))
  (list pt ang (cn-rect-pts pt ang hu (* 0.5 (cn-vtag-h))))
)

;; Label beside a fitting: MTEXT on *cn-vtag-layer*, height cn-vtag-h,
;; placed by cn-label-geom. Returns (ename corners) or nil.
(defun cn-make-label (text ctr legAng off outAng / lg)
  (setq lg (cn-label-geom text ctr legAng off outAng))
  (if (entmake
        (list '(0 . "MTEXT") '(100 . "AcDbEntity") (cons 8 (cn-vtag-lay)) '(100 . "AcDbMText")
              (list 10 (car (car lg)) (cadr (car lg)) 0.0)
              (cons 40 (cn-vtag-h))
              '(71 . 5)
              (cons 1 text)
              (cons 50 (cadr lg))))
    (list (entlast) (caddr lg))
    nil
  )
)

;; BTU meter box of a planned branch pair (sPath rPath): its frame is the
;; supply branch's header leg (ang, from the header toward the unit). The near
;; edge is *cn-fit-start* from whichever header is nearer the unit; the box is
;; *cn-box-len* along ang and *cn-box-wid* across, centred between the pipes.
;; Returns (corners centre ang nearS nearR): nearS / nearR = distance from the
;; supply / return header, along its pipe, to the box's near edge.
(defun cn-box-frame (plan / hpS hpR ang ca sa uR vR u0 c)
  (setq hpS (last (car plan))
        hpR (last (cadr plan))
        ang (angle hpS (nth (- (length (car plan)) 2) (car plan)))
        ca  (cos ang)
        sa  (sin ang)
        uR  (+ (* (- (car hpR) (car hpS)) ca) (* (- (cadr hpR) (cadr hpS)) sa))
        vR  (- (* (- (cadr hpR) (cadr hpS)) ca) (* (- (car hpR) (car hpS)) sa))
        u0  (+ (max 0.0 uR) *cn-fit-start*)
        c   (list (- (+ (car hpS) (* (+ u0 (* 0.5 *cn-box-len*)) ca)) (* 0.5 vR sa))
                  (+ (cadr hpS) (* (+ u0 (* 0.5 *cn-box-len*)) sa) (* 0.5 vR ca))))
  (list (cn-rect-pts c ang (* 0.5 *cn-box-len*) (* 0.5 *cn-box-wid*)) c ang u0 (- u0 uR))
)

;; T when every point of pts lies inside the box frame (cn-box-frame result)
(defun cn-box-fits-p (pts frame / c ang ca sa hu hv ok u v)
  (setq c   (cadr frame)
        ang (caddr frame)
        ca  (cos ang)
        sa  (sin ang)
        hu  (+ (* 0.5 *cn-box-len*) 1e-6)
        hv  (+ (* 0.5 *cn-box-wid*) 1e-6)
        ok  T)
  (foreach p pts
    (setq u (+ (* (- (car p) (car c)) ca) (* (- (cadr p) (cadr c)) sa))
          v (- (* (- (cadr p) (cadr c)) ca) (* (- (car p) (car c)) sa)))
    (if (or (> (abs u) hu) (> (abs v) hv)) (setq ok nil))
  )
  ok
)

;; Closed 4-vertex polyline on the label layer through corners. Returns the
;; ename or nil.
(defun cn-make-box (corners)
  (if (entmake
        (append
          (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") (cons 8 (cn-vtag-lay))
                '(100 . "AcDbPolyline") '(90 . 4) '(70 . 1))
          (mapcar '(lambda (q) (list 10 (car q) (cadr q))) corners)))
    (entlast)
    nil
  )
)

;; Closed outline through pts drawn with grdraw (preview only)
(defun cn-draw-poly (pts color)
  (cn-draw-path (append pts (list (car pts))) color)
)

;; Preview of the BTU meter box of a planned branch pair, when the box is on:
;; the outline of every valve and label it holds (white) and the box
;; (yellow), where cn-place-fittings and cn-box-frame will put them. vlen =
;; cn-box-valve-len. Nothing is added to the drawing (the blocks are loaded
;; before the loop).
(defun cn-preview-fittings (plan fits labelOff vlen / frame fS fR)
  ;; vlen nil (box off, or no valves in blocks.csv): no box, as when drawing
  (if (and (= *cn-box* "1") vlen)
    (progn
      (setq frame (cn-box-frame plan)
            fS    (cn-place-fittings "S" (car plan) nil fits labelOff
                    (angle (last (cadr plan)) (last (car plan))) nil
                    (list (nth 3 frame) vlen))
            fR    (cn-place-fittings "R" (cadr plan) nil fits labelOff
                    (angle (last (car plan)) (last (cadr plan))) nil
                    (list (nth 4 frame) vlen)))
      (foreach q (append (cadddr fS) (cadddr fR)) (cn-draw-poly q 7))
      (cn-draw-poly (car frame) 2)
    )
  )
)

;; Insert svc's fittings. Header-side fittings go along the first leg from the
;; header; x-end / x-end-rev fittings go on the leg at the unit end.
;; Size: the row's length_mm when given (length along the pipe, so scale =
;; length / block length), else *cn-fit-len* * *cn-fit-scale*. Labels sit labelOff off the
;; pipe axis (cn-label-offset), on the side facing outAng (the outer side of
;; the supply/return pair, so the valves sit between the labels).
;; doInsert nil (the preview): nothing is inserted or labelled, only where
;; they would go is worked out. boxSpec (nearEdge vlen) when the BTU meter box
;; is on: the x-center valves are vlen long and sit in the box, whose near
;; edge is nearEdge from this pipe's header, the group centred on its middle;
;; nil: they go from *cn-fit-start* as before.
;; Returns (enames warning boxPts outlines): warning is "" or why a fitting
;; didn't fit / load; boxPts = outline points of the header-side fittings and
;; their labels; outlines = their corner lists, one per fitting / label (preview).
(defun cn-place-fittings (svc path layer fits labelOff outAng doInsert boxSpec / hp np ang legLen
                            cursor out warn s ext axis rev blkLen start width ins rot o tp tn angEnd
                            endUsed endStart lbl g boxPts ctr lAng base corners outlines vlen nV kV
                            grpStart)
  (setq hp      (last path)
        np      (nth (- (length path) 2) path)
        ang     (angle hp np)
        legLen  (distance hp np)
        tp      (car path)                ; unit end
        tn      (cadr path)
        angEnd  (angle tn tp)             ; direction pointing at the unit
        cursor  0.0
        endUsed 0.0
        warn    ""
        vlen    (cadr boxSpec)
        nV      (cn-valve-count fits svc)
        kV      0)
  ;; BTU meter box: this pipe's valve group (nV valves, gaps between) centred
  ;; on the box's middle
  (if (and boxSpec vlen)
    (setq grpStart (+ (car boxSpec)
                      (* 0.5 (- *cn-box-len* (+ (* nV vlen) (* (max 0 (1- nV)) *cn-fit-gap*))))))
  )
  (foreach ft fits
    ;; valve slot in the box: every valve row counts, loaded or not, so a
    ;; missing block leaves its slot empty instead of shifting the others
    (if (and (= (car ft) svc) (wcmatch (cadddr ft) "x-center*")) (setq kV (1+ kV)))
    (if (= (car ft) svc)
      (if (not (listp (setq g (cn-fit-geom ft vlen))))
        (setq warn (strcat warn g))
        (progn
          (setq ext    (car g)
                s      (cadr g)
                blkLen (caddr g)
                axis   (cadddr ft)
                rev    (wcmatch axis "*-rev")
                width  (* s blkLen))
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
            ;; at max(cursor, *cn-fit-start*), or its slot in the BTU meter box.
            ;; -rev: rotated 180 deg.
            (T
             (setq start  (cond
                            ((wcmatch axis "x-head*") cursor)
                            ((and boxSpec vlen)
                             (+ grpStart (* (1- kV) (+ vlen *cn-fit-gap*))))
                            (T (max cursor *cn-fit-start*)))
                   ins    (polar hp ang (+ start (* s (if rev (caddr ext) (- (car ext))))))
                   rot    (if rev (+ ang pi) ang)
                   cursor (+ start width *cn-fit-gap*)))
          )
          (setq o (if doInsert
                    (vl-catch-all-apply 'vla-InsertBlock
                      (list (cn-ms) (vlax-3d-point (list (car ins) (cadr ins) 0.0))
                            (cadr ft) s s s rot))))
          (if (and doInsert (vl-catch-all-error-p o))
            (setq warn (strcat warn "insert " (cadr ft) " failed; "))
            (progn
              (if doInsert
                (progn
                  (vl-catch-all-apply 'vla-put-Layer (list o layer))
                  (setq out          (cons (vlax-vla-object->ename o) out)
                        *cn-pending* (cons (car out) *cn-pending*)))   ; rolled back on error
              )
              (setq corners (mapcar '(lambda (p) (cn-xform p ins s rot))
                                    (list (list (car ext) (cadr ext)) (list (caddr ext) (cadr ext))
                                          (list (caddr ext) (cadddr ext)) (list (car ext) (cadddr ext)))))
              (if (not (wcmatch axis "x-end*"))
                (setq boxPts   (append corners boxPts)
                      outlines (cons corners outlines))
              )
              (if (nth 5 ft)
                (progn
                  ;; symbol centre from the block extents (attributes don't shift
                  ;; it), projected onto the pipe axis so labelOff is measured
                  ;; from the pipe even for a symbol drawn off-centre
                  (setq ctr  (cn-xform (list (* 0.5 (+ (car ext) (caddr ext)))
                                             (* 0.5 (+ (cadr ext) (cadddr ext))))
                                       ins s rot)
                        lAng (if (wcmatch axis "x-end*") angEnd ang)
                        base (if (wcmatch axis "x-end*") tp hp)
                        ctr  (polar base lAng
                                    (+ (* (- (car ctr) (car base)) (cos lAng))
                                       (* (- (cadr ctr) (cadr base)) (sin lAng))))
                        lbl  (if doInsert
                               (cn-make-label (nth 5 ft) ctr lAng labelOff outAng)
                               (list nil (caddr (cn-label-geom (nth 5 ft) ctr lAng labelOff outAng)))))
                  (if lbl
                    (progn
                      (if (car lbl)
                        (setq out          (cons (car lbl) out)
                              *cn-pending* (cons (car lbl) *cn-pending*)))
                      (if (not (wcmatch axis "x-end*"))
                        (setq boxPts   (append (cadr lbl) boxPts)
                              outlines (cons (cadr lbl) outlines)))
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
  (list (reverse out) warn boxPts outlines)
)

(princ)
