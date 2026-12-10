;;; ==========================================================================
;;; ChwNet/src/cn_branch.lsp - Branches... (CHWNET dialog): branch tie-ins with fittings
;;; ==========================================================================
;;; For a picked terminal point P (the unit's supply connection):
;;;   supply branch: P -> perpendicular foot on the picked supply header;
;;;   return branch: P + pipe spacing along the supply header direction
;;;                  (side flips with Flip) -> foot on the picked return header.
;;; When the supply's perpendicular foot falls off the header end (the unit is
;;; past the header ends), cn-end-plan (Andrew 2026-12-09): both pipes run
;;; straight out of their header ends and turn up into the unit, box on the
;;; extensions (or on the legs into the unit); with a guide, the box goes where
;;; the legs into the unit cross it, or the pipes go "90 into 90" (drops from
;;; the header ends, runs over to the unit) with the box on the drops. The tool
;;; picks the return side there (Flip has no effect); a return header that runs
;;; on past the return's turn is refused. A return alone past its header end
;;; still L-bends on its own; the pipes are then not side by side and no box
;;; is drawn (warning), and it is refused (Flip) when that leg would run
;;; through the supply's start.
;;; BTU meter box (docs/plans/chwnet-btu-box-guide-plan.md): one plain block
;;; per size, blocks/BTU-BOX-<size>-A.dwg (supply on +Y) / -B.dwg (supply on
;;; -Y), written by tools/zwcad_test/make_btu_boxes.py from blocks/box_sizes.csv
;;; (size,length,width,spacing,gap). The chosen size (*cn-box-size*) sets the
;;; pipe spacing (return offset). Block +X runs from the near header toward
;;; the box; base point = box centre, midway between the pipes. The branch
;;; polylines run straight through the box (the block holds the rectangle, GV
;;; / BM / BV and their labels, no pipe).
;;; Box position (cn-box-plan), with an optional guide polyline:
;;;   no guide          : near edge *cn-fit-start* from the header nearer the
;;;                       unit (cn-box-frame), route "no_guide";
;;;   guide between the near header and the unit : box centred where the
;;;                       branch crosses the guide, straight branches, "straight";
;;;   guide behind both headers (far side from the unit) : the header legs run
;;;                       out to the box on the guide and make nested U turns
;;;                       back to the unit legs, *cn-u-width* apart, "u";
;;;   otherwise (guide too close to a header, beyond the unit, U on an
;;;                       L-bend) : the no-guide position and a note.
;;; A box that runs past the straight part of its legs (into the unit-end
;;; arrows or a bend) is drawn with a warning.
;;; Flow arrows come from blocks/blocks.csv (svc,block,file,axis[,length_mm[,label]])
;;; rows with axis x-end (tip on the unit end, pointing at the unit) or
;;; x-end-rev (tail on the unit end, pointing back to the header); length_mm
;;; = size along the pipe, blank = *cn-fit-len*. Several x-end rows of one
;;; service follow toward the header, *cn-fit-gap* apart. The label column is
;;; no longer used. Blocks missing from the drawing are inserted from
;;; blocks/<file>.

;; Split a line on sep (no quoting: blocks.csv has none)
(defun cn-split (s sep / out pos)
  (while (setq pos (vl-string-search sep s))
    (setq out (cons (vl-string-trim " \t\r\n" (substr s 1 pos)) out)
          s   (substr s (+ pos 2)))
  )
  (reverse (cons (vl-string-trim " \t\r\n" s) out))
)

;; Flow arrows from blocks/blocks.csv: list of (svc block path axis lengthMm|nil label|nil),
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
          ((not (member (strcase (cadddr row) T) '("x-end" "x-end-rev")))
           (princ (strcat "\nblocks.csv: axis " (cadddr row)
                          " is not used any more (only x-end / x-end-rev flow arrows; the valves are in the"
                          " BTU meter box block); row skipped.")))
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
                                 ;; length_mm: size along the pipe, blank = *cn-fit-len*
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

;; Twostep (Andrew 2026-12-10): click the supply header line the branch
;; connects to. Returns the supply segment of hS nearest the click, or nil on
;; Enter / Esc (back to the terminal prompt). A click farther than a few pick
;; boxes from every supply segment is refused.
(defun cn-pick-header-seg (hS / sel wp f tol done)
  (while (not done)
    (setvar "ERRNO" 0)
    (setq sel (vl-catch-all-apply 'entsel (list "\nClick the supply header line to connect to <back>: ")))
    (cond
      ((vl-catch-all-error-p sel) (setq done T))                      ; Esc
      ((null sel)
       (if (= (getvar "ERRNO") 7) (princ "\nNothing there; click the supply header.") (setq done T)))
      (T
       ;; tolerance from the view at the click (he may zoom while picking)
       (setq tol (* 4.0 (getvar "PICKBOX") (/ (getvar "VIEWSIZE") (cadr (getvar "SCREENSIZE"))))
             wp  (cn-pt2 (trans (cadr sel) 1 0))
             f   (cn-header-foot wp hS))
       (if (or (null f) (> (distance wp (car f)) tol))
         (progn (princ "\nThat is not the supply header.") (setq f nil))
         (setq done T)))
    )
  )
  (if f (cadddr f))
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

;; Point of segment sg = (a b) nearest to p: (dist foot rawFoot unitDir sg),
;; foot clamped on the segment, rawFoot the perpendicular foot on its line
(defun cn-seg-foot (p sg / a b dx dy l2 tt raw ft)
  (setq a  (car sg) b (cadr sg)
        dx (- (car b) (car a)) dy (- (cadr b) (cadr a))
        l2 (+ (* dx dx) (* dy dy)))
  (if (> l2 1e-12)
    (progn
      (setq tt  (/ (+ (* (- (car p) (car a)) dx) (* (- (cadr p) (cadr a)) dy)) l2)
            raw (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy)))
            tt  (max 0.0 (min 1.0 tt))
            ft  (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy))))
      (list (distance p ft) ft raw (list (/ dx (sqrt l2)) (/ dy (sqrt l2))) sg))
  )
)

;; Nearest point of the header to p: (foot rawFoot unitDir seg), where foot is
;; on the header, rawFoot is the perpendicular foot on that segment's line and
;; seg the segment (a b). On a tie the first segment wins.
(defun cn-header-foot (p segs / best f)
  (foreach sg segs
    (if (and (setq f (cn-seg-foot p sg)) (or (null best) (< (car f) (car best))))
      (setq best f)
    )
  )
  (if best (cdr best) nil)
)

;; Unit direction of segment sg
(defun cn-seg-dir (sg) (cn-unit (cn-v- (cadr sg) (car sg))))

;; Return header segments paired with supply segment sSeg: parallel to it
;; (sine of the angle < 0.02) at the smallest perpendicular offset from its
;; line (collinear pieces of that run all count, within 1 mm). nil when no
;; return segment is parallel.
(defun cn-paired-segs (sSeg hR / dS nS cand best out off)
  (setq dS (cn-seg-dir sSeg)
        nS (list (- (cadr dS)) (car dS)))
  (foreach r hR
    (if (< (abs (- (* (car dS) (cadr (cn-seg-dir r))) (* (cadr dS) (car (cn-seg-dir r))))) 0.02)
      (setq off  (abs (cn-dot (cn-v- (car r) (car sSeg)) nS))
            cand (cons (cons off r) cand)
            best (if (or (null best) (< off best)) off best))))
  (foreach c cand
    (if (<= (- (car c) best) 1.0) (setq out (cons (cdr c) out))))
  (reverse out)
)

;; Supply segments of hS on the same line as sSeg (sine < 0.02, offset within
;; 1 mm): the run Andrew clicked in Twostep, so a collinear vertex or a header
;; broken at a valve doesn't count as the end of the line
(defun cn-collinear-segs (sSeg hS / dS nS out)
  (setq dS (cn-seg-dir sSeg)
        nS (list (- (cadr dS)) (car dS)))
  (foreach r hS
    (if (and (< (abs (- (* (car dS) (cadr (cn-seg-dir r))) (* (cadr dS) (car (cn-seg-dir r))))) 0.02)
             (<= (abs (cn-dot (cn-v- (car r) (car sSeg)) nS)) 1.0))
      (setq out (cons r out))))
  (reverse out)
)

;; End of the paired return run on the unit's side: the endpoint of segs with
;; the largest position along e from o. Returns (pt pt unitDir) like
;; cn-header-foot (foot = rawFoot: an end point), or nil.
(defun cn-paired-end (segs o e / best bx x)
  (foreach sg segs
    (foreach q (list (car sg) (cadr sg))     ; segments are (a b handle)
      (setq x (cn-dot (cn-v- q o) e))
      (if (or (null best) (> x bx)) (setq best (list q q (cn-seg-dir sg)) bx x))))
  best
)

;; T when segments (a b) and (c d) cross at a point inside both (touching
;; at an end doesn't count)
(defun cn-seg-cross (a b c d / r s den tt uu)
  (setq r   (cn-v- b a)
        s   (cn-v- d c)
        den (- (* (car r) (cadr s)) (* (cadr r) (car s))))
  (if (> (abs den) 1e-9)
    (progn
      (setq tt (/ (- (* (- (car c) (car a)) (cadr s)) (* (- (cadr c) (cadr a)) (car s))) den)
            uu (/ (- (* (- (car c) (car a)) (cadr r)) (* (- (cadr c) (cadr a)) (car r))) den))
      (and (> tt 1e-6) (< tt (- 1.0 1e-6)) (> uu 1e-6) (< uu (- 1.0 1e-6))))
  )
)

;; T when polyline path pts crosses any header segment of segs
(defun cn-path-crosses (pts segs / hit)
  (while (and (cdr pts) (not hit))
    (foreach sg segs
      (if (cn-seg-cross (car pts) (cadr pts) (car sg) (cadr sg)) (setq hit T)))
    (setq pts (cdr pts)))
  hit
)

;; Elbow legs at the clamped supply foot fS: the header segments that end at
;; the foot point and whose line, extended past that end, passes beside p
;; (p is outside the segment there). Sorted by the drop from p to the
;; extended line, shortest first. Each item is a cn-seg-foot result.
(defun cn-elbow-legs (p fS hS / out f)
  (foreach sg hS
    (if (and (or (< (distance (car sg) (car fS)) 1e-6) (< (distance (cadr sg) (car fS)) 1e-6))
             (setq f (cn-seg-foot p sg))
             (> (distance (cadr f) (caddr f)) 1e-6)
             ;; one leg per line (a header piece picked twice repeats its segments)
             (not (vl-some '(lambda (o) (equal (caddr o) (caddr f) 1e-6)) out)))
      (setq out (cons f out))))
  (vl-sort out '(lambda (a b) (< (distance p (caddr a)) (distance p (caddr b)))))
)

;; Branch vertices from the terminal end to the header: (P foot) or (P Q foot)
(defun cn-branch-path (p hf / ft raw)
  (setq ft (car hf) raw (cadr hf))
  (if (< (distance ft raw) 1e-6)
    (list p ft)
    (list p (list (+ (car p) (- (car ft) (car raw))) (+ (cadr p) (- (cadr ft) (cadr raw)))) ft)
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

;; Layer of the BTU meter box inserts ("" / <Current> = current layer)
(defun cn-vtag-lay ()
  (if (or (= *cn-vtag-layer* "") (= *cn-vtag-layer* "<Current>")) (getvar "CLAYER") *cn-vtag-layer*)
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

;; --------------------------------------------------------------------------
;; Vectors (WCS 2D)
;; --------------------------------------------------------------------------
(defun cn-dot (a b) (+ (* (car a) (car b)) (* (cadr a) (cadr b))))
(defun cn-v- (a b) (list (- (car a) (car b)) (- (cadr a) (cadr b))))
(defun cn-v+ (a b) (list (+ (car a) (car b)) (+ (cadr a) (cadr b))))
(defun cn-v* (a k) (list (* k (car a)) (* k (cadr a))))
(defun cn-unit (a / l) (setq l (distance '(0.0 0.0) a)) (if (> l 1e-12) (cn-v* a (/ 1.0 l)) a))

;; Point a across (along tv) and u along (along n, u measured from the header
;; line; p itself sits at u = uP) from terminal p
(defun cn-pt-au (p n tv a u uP)
  (list (+ (car p) (* a (car tv)) (* (- u uP) (car n)))
        (+ (cadr p) (* a (cadr tv)) (* (- u uP) (cadr n))))
)

;; Distance s along unit vector d from point b to where the line b + s d
;; crosses a segment of segs, the crossing nearest b (smallest |s|), or nil
(defun cn-line-cross (b d segs / best p q ex ey den s tt)
  (foreach sg segs
    (setq p   (car sg)
          q   (cadr sg)
          ex  (- (car q) (car p))
          ey  (- (cadr q) (cadr p))
          den (- (* (car d) ey) (* (cadr d) ex)))
    (if (> (abs den) 1e-9)
      (progn
        (setq s  (/ (- (* (- (car p) (car b)) ey) (* (- (cadr p) (cadr b)) ex)) den)
              tt (/ (- (* (- (car p) (car b)) (cadr d)) (* (- (cadr p) (cadr b)) (car d))) den))
        (if (and (>= tt -1e-9) (<= tt (+ 1.0 1e-9)) (or (null best) (< (abs s) (abs best))))
          (setq best s))
      )
    )
  )
  best
)

;; --------------------------------------------------------------------------
;; BTU meter box sizes and block
;; --------------------------------------------------------------------------

;; Box sizes from blocks/box_sizes.csv: list of (size length width spacing gap)
(defun cn-load-box-sizes (/ path f ln row out first)
  (setq path  (strcat *cn-root-dir* "blocks/box_sizes.csv")
        first T)
  (if (setq f (open path "r"))
    (progn
      (while (setq ln (read-line f))
        (setq row (cn-split ln ","))
        (cond
          (first nil)
          ((and (= (length row) 1) (= (car row) "")) nil)
          ((or (/= (length row) 5) (not (vl-every 'ct-valid-number-p (cdr row))))
           (princ (strcat "\nbox_sizes.csv: row skipped (needs size,length,width,spacing,gap): " ln)))
          ((not (and (> (atof (nth 1 row)) (* 3.0 (atof (nth 4 row)))) (> (atof (nth 3 row)) 0.0)
                     (< (atof (nth 3 row)) (atof (nth 2 row)))))
           (princ (strcat "\nbox_sizes.csv: row skipped (length must exceed 3 gaps, 0 < spacing < width): " ln)))
          (T (setq out (cons (cons (car row) (mapcar 'atof (cdr row))) out)))
        )
        (setq first nil)
      )
      (close f)
    )
  )
  (reverse out)
)

;; Size row (size length width spacing gap) of *cn-box-size*, else the first
;; row of box_sizes.csv, else nil
(defun cn-box-row (/ rows)
  (setq rows (cn-load-box-sizes))
  (cond ((assoc *cn-box-size* rows)) (T (car rows)))
)

;; Block name of size row brow, variant "A" / "B"
(defun cn-box-name (brow variant) (strcat "BTU-BOX-" (car brow) "-" variant))

;; Variant of a box with X along ang whose supply pipe is offset ofs (a WCS
;; vector) from its centre: "A" when the supply is on the block's +Y side
(defun cn-box-variant (ang ofs)
  (if (> (cn-dot ofs (list (- (sin ang)) (cos ang))) 0.0) "A" "B")
)

;; Insert the box (centre ang variant) of size row brow on the box layer and
;; add it to *cn-pending*. Returns the ename, or a warning string.
(defun cn-box-insert (brow box / name o)
  (setq name (cn-box-name brow (caddr box)))
  (cond
    ((not (cn-ensure-block name (strcat *cn-root-dir* "blocks/" name ".dwg")))
     (strcat "block " name " not found (make it with tools/zwcad_test/make_btu_boxes.py); "))
    ((vl-catch-all-error-p
       (setq o (vl-catch-all-apply 'vla-InsertBlock
                 (list (cn-ms) (vlax-3d-point (list (car (car box)) (cadr (car box)) 0.0))
                       name 1.0 1.0 1.0 (cadr box)))))
     (strcat "insert " name " failed; "))
    (T
     (vl-catch-all-apply 'vla-put-Layer (list o (cn-vtag-lay)))
     (setq *cn-pending* (cons (vlax-vla-object->ename o) *cn-pending*))
     (car *cn-pending*))
  )
)

;; Box (centre ang variant) with no guide: X along the supply branch's header
;; leg, near edge *cn-fit-start* from whichever header is nearer the unit,
;; centred between the pipes. paths = (sPath rPath), L = box length.
(defun cn-box-frame (paths L / hpS hpR ang ca sa uR vR u0 c)
  (setq hpS (last (car paths))
        hpR (last (cadr paths))
        ang (angle hpS (nth (- (length (car paths)) 2) (car paths)))
        ca  (cos ang)
        sa  (sin ang)
        uR  (+ (* (- (car hpR) (car hpS)) ca) (* (- (cadr hpR) (cadr hpS)) sa))
        vR  (- (* (- (cadr hpR) (cadr hpS)) ca) (* (- (car hpR) (car hpS)) sa))
        u0  (+ (max 0.0 uR) *cn-fit-start*)
        c   (list (- (+ (car hpS) (* (+ u0 (* 0.5 L)) ca)) (* 0.5 vR sa))
                  (+ (cadr hpS) (* (+ u0 (* 0.5 L)) sa) (* 0.5 vR ca))))
  ;; supply at v = 0, the centre at vR / 2: supply offset -vR / 2 along +Y
  (list c ang (if (< vR 0.0) "A" "B"))
)

;; Box position for planned paths (sPath rPath), unit end first (see the
;; file header). brow = size row, guide = guide segments or nil, side = 1 /
;; -1, dir = supply header direction at the foot. The box sits on the header
;; legs (the last leg of each path), which must run side by side one spacing
;; apart. Returns (sPath rPath box route note warn): box = (centre ang
;; variant) or nil (no box); route "no_guide" / "straight" / "u" / "no_box";
;; note = why the guide wasn't used, or ""; warn = "" or why the box doesn't
;; fit on its legs.
(defun cn-box-plan (paths brow guide hS hR side dir / L sp d sPath rPath p hpS hpR n tv uP uR uNear
                      uFar uTop across mid0 s0 s1 aS aR uIn uOut fS fR box route note far)
  (setq L     (nth 1 brow)
        sp    (nth 3 brow)
        d     *cn-u-width*
        sPath (car paths)
        rPath (cadr paths)
        p     (car sPath)
        hpS   (last sPath)
        hpR   (last rPath)
        tv    (list (* side (car dir)) (* side (cadr dir)))
        n     (list (- (cadr dir)) (car dir)))
  (if (< (cn-dot (cn-v- p hpS) n) 0.0) (setq n (cn-v* n -1.0)))
  (setq uP     (cn-dot (cn-v- p hpS) n)
        uR     (cn-dot (cn-v- hpR hpS) n)
        uNear  (max 0.0 uR)
        uFar   (min 0.0 uR)
        ;; top of the straight header legs (their other end)
        uTop   (min (cn-dot (cn-v- (nth (- (length sPath) 2) sPath) hpS) n)
                    (cn-dot (cn-v- (nth (- (length rPath) 2) rPath) hpS) n))
        across (cn-dot (cn-v- hpR hpS) dir)
        mid0   (cn-v+ hpS (cn-v* dir (* 0.5 across)))
        s0     (if guide (cn-line-cross mid0 n guide)))
  (cond
    ;; the header legs must run side by side, one spacing apart
    ((> (abs (- (abs across) sp)) 5.0)
     (setq route "no_box"
           note  ""))
    ((null guide) (setq box (cn-box-frame paths L) route "no_guide" note ""))
    ((null s0) (setq box (cn-box-frame paths L) route "no_guide" note "the branch doesn't cross the guide"))
    ;; guide between the near header and the top of the legs: box on the guide
    ((and (>= (- s0 (* 0.5 L)) uNear) (<= (+ s0 (* 0.5 L)) uTop))
     (setq box   (list (cn-v+ mid0 (cn-v* n s0)) (angle '(0.0 0.0) n)
                       (cn-box-variant (angle '(0.0 0.0) n) (cn-v- hpS mid0)))
           route "straight"
           note  ""))
    ;; guide behind both headers: nested U's (straight branches only). Box
    ;; legs at aR (return, inner U) and aS (supply, outer U), d past the unit legs.
    ((and (<= (+ s0 (* 0.5 L)) uFar) (or (> (length sPath) 2) (> (length rPath) 2)))
     (setq box (cn-box-frame paths L) route "no_guide" note "the U is only made on straight branches, not L-bends"))
    ((<= (+ s0 (* 0.5 L)) uFar)
     (setq aR (+ sp d)
           aS (+ sp sp d)
           s1 (cn-line-cross (cn-pt-au p n tv (+ (* 1.5 sp) d) 0.0 uP) n guide))
     (cond
       ((null s1)
        (setq box (cn-box-frame paths L) route "no_guide" note "the guide doesn't reach the U's box legs"))
       ((> (+ s1 (* 0.5 L)) uFar)
        (setq box (cn-box-frame paths L) route "no_guide" note "the guide is too close to the headers at the U's box legs"))
       (T
        (setq uIn  (- s1 (* 0.5 L) (* 0.5 d))
              uOut (- uIn (* 0.5 d))
              fS   (cn-header-foot (cn-pt-au p n tv aS uOut uP) hS)
              fR   (cn-header-foot (cn-pt-au p n tv aR uIn uP) hR))
        (if (and fS fR (< (distance (car fS) (cadr fS)) 1e-6) (< (distance (car fR) (cadr fR)) 1e-6))
          (setq sPath (list p (cn-pt-au p n tv 0.0 uOut uP) (cn-pt-au p n tv aS uOut uP) (car fS))
                rPath (list (car rPath) (cn-pt-au p n tv sp uIn uP) (cn-pt-au p n tv aR uIn uP) (car fR))
                box   (list (cn-pt-au p n tv (+ (* 1.5 sp) d) s1 uP)
                            (angle '(0.0 0.0) (cn-v* n -1.0))
                            ;; supply leg at aS, the centre at 1.5 sp + d
                            (cn-box-variant (angle '(0.0 0.0) (cn-v* n -1.0)) (cn-v* tv (* 0.5 sp))))
                route "u"
                note  "")
          (setq box (cn-box-frame paths L) route "no_guide" note "the U legs would run past a header end"))
       )
     ))
    (T (setq box (cn-box-frame paths L) route "no_guide"
             note "the guide is too close to a header, or beyond the unit, for this box"))
  )
  ;; does the box fit on the straight legs (clear of the unit-end arrows on a
  ;; straight branch)? The U's box legs always reach past the box.
  (setq far (if (and box (/= route "u")) (+ (cn-dot (cn-v- (car box) hpS) n) (* 0.5 L))))
  (list sPath rPath box route (if (= note "") "" (strcat "guide not used, " note))
        (cond
          ((= route "no_box")
           "the supply and return legs aren't side by side here, so no BTU box (place it by hand); ")
          ((and far (> far (- uTop (if (and (= (length sPath) 2) (= (length rPath) 2)) *cn-fit-len* 0.0))))
           (strcat "the BTU box (" (car brow) ") runs past the straight part of the branch; "))
          (T "")))
)

;; Plan with the return refused (it would cut across the supply): paths for
;; the preview only, route "refused", note = why
(defun cn-plan-refused (sPath pR hR why / fR)
  (setq fR (cn-header-foot pR hR))
  (list sPath (if fR (cn-branch-path pR fR) (list pR pR)) nil "refused" why "")
)

;; Point x along e and u along n from o
(defun cn-xu (o e n x u) (cn-v+ o (cn-v+ (cn-v* e x) (cn-v* n u))))

;; pts without consecutive repeats (closer than 1e-6)
(defun cn-path-clean (pts / out)
  (foreach q pts
    (if (or (null out) (> (distance q (car out)) 1e-6)) (setq out (cons q out)))
  )
  (reverse out)
)

;; Unit past the supply header end (Andrew 2026-12-09). fS = the supply foot
;; (clamped on the header end), hR = return header, brow = box size row,
;; guide = guide segments or nil. Frame: o = the supply header line under the
;; unit, x along e (out past the header end), u along n (toward the unit); the
;; supply terminal p is at (0, uP). The pipe from the header nearer the unit
;; (N) turns up first: the return is at x = -sp when it is N, else at +sp
;; (Flip has no effect here). Routes:
;;   "ext"       both pipes run straight out of their header ends, then turn
;;               up into the unit; box on the extensions, near edge
;;               *cn-fit-start* past the farther header end;
;;   "ext_legs"  same pipes, box on the legs into the unit (headers not one
;;               spacing apart, or extensions too short), *cn-fit-start* from
;;               the header line nearer the unit;
;;   "ext_guide" same pipes, box where the legs into the unit cross the guide;
;;   "ll_guide"  "90 into 90": drops at x1 (N) and x1 + sp (F) up to runs at
;;               uP (N) and uP - sp (F), then over to the unit; box where the
;;               drops cross the guide. Used when the legs into the unit don't
;;               cross the guide where the box fits.
;; Returns (sPath rPath box route note warn), route "refused" when it can't be
;; drawn.
(defun cn-end-plan (p fS hS hR brow guide / sp L o e n uP xS fR dR xR uR uN uF cR pR sExt rExt
                      retN xNe xFe cN cF x1 x2 h2 s ftN ftF tN tF pN pF sPath rPath box route
                      note warn xFar x0 u0 res)
  (setq sp   (nth 3 brow)
        L    (nth 1 brow)
        o    (cadr fS)
        e    (cn-unit (cn-v- o (car fS)))
        uP   (distance p o)
        note "past the header ends, the tool sets the return side so the pipes don't cross (Flip has no effect)"
        warn "")
  (if (> uP 1.0)
    (setq n  (cn-unit (cn-v- p o))
          xS (cn-dot (cn-v- (car fS) o) e)
          ;; the return header end on the unit's side: the end of the return run
          ;; paired with this supply segment (parallel, nearest), farthest out
          ;; along e: at an elbow its own elbow vertex (Andrew 2026-12-10)
          fR (cn-paired-end (cn-paired-segs (cadddr fS) hR) o e)))
  (cond
    ((<= uP 1.0)
     (list (list p (car fS)) (list p p) nil "refused" "the unit is on the supply header's line" ""))
    ((null fR)
     (list (list p o (car fS)) (list p p) nil "refused"
           "no return header line runs parallel to this supply line; draw this one by hand" ""))
    ((> (abs (- (* (car e) (cadr (setq dR (caddr fR)))) (* (cadr e) (car dR)))) 0.02)
     (list (list p o (car fS)) (list (car fR) (car fR)) nil "refused"
           "the return header isn't parallel to the supply header at its end; draw this one by hand" ""))
    (T
     (setq xR   (cn-dot (cn-v- (car fR) o) e)
           uR   (cn-dot (cn-v- (car fR) o) n)
           retN (> uR 0.0)
           uN   (max 0.0 uR)
           uF   (min 0.0 uR)
           cR   (if retN (- sp) sp)
           pR   (cn-xu o e n cR uP)
           sExt (cn-path-clean (list p o (car fS)))
           rExt (cn-path-clean (list pR (cn-xu o e n cR uR) (car fR))))
     (cond
       ((< (abs uR) 1.0)
        (list sExt rExt nil "refused" "the supply and return headers overlap here" ""))
       ((>= uR (- uP 1.0))
        (list sExt rExt nil "refused" "the unit isn't beyond both headers; draw this one by hand" ""))
       ((> xR (+ cR 1.0))
        (list sExt rExt nil "refused"
              "the return header runs on past where the return turns up to the unit; draw this one by hand" ""))
       (T
        (setq sPath sExt rPath rExt)
        ;; guide across the legs into the unit
        (if guide (setq s (cn-line-cross (cn-xu o e n (* 0.5 cR) 0.0) n guide)))
        (cond
          ((and s (>= (- s (* 0.5 L)) uN) (<= (+ s (* 0.5 L)) uP))
           (setq box   (list (cn-xu o e n (* 0.5 cR) s) (angle '(0.0 0.0) n)
                             (cn-box-variant (angle '(0.0 0.0) n) (cn-v* e (* -0.5 cR))))
                 route "ext_guide")
           (if (> (+ s (* 0.5 L)) (- uP *cn-fit-len*))
             (setq warn (strcat "the BTU box (" (car brow) ") runs past the straight part of the branch; "))))
          ;; "90 into 90" on the guide
          ((and guide
                (setq xNe (if retN xR xS)
                      xFe (if retN xS xR)
                      cN  (min 0.0 cR)
                      cF  (max 0.0 cR)
                      x1  (max xNe (- xFe sp))
                      x2  (+ x1 sp)
                      h2  (- uP sp)
                      s   (if (> cN (+ x1 1.0)) (cn-line-cross (cn-xu o e n (+ x1 (* 0.5 sp)) 0.0) n guide)))
                (>= (- s (* 0.5 L)) uN)
                (<= (+ s (* 0.5 L)) h2))
           (setq ftN   (if retN (car fR) (car fS))
                 ftF   (if retN (car fS) (car fR))
                 tN    (if retN pR p)
                 tF    (if retN p pR)
                 pN    (cn-path-clean (list tN (cn-xu o e n x1 uP) (cn-xu o e n x1 uN) ftN))
                 pF    (cn-path-clean (list tF (cn-xu o e n cF h2) (cn-xu o e n x2 h2) (cn-xu o e n x2 uF) ftF))
                 sPath (if retN pF pN)
                 rPath (if retN pN pF)
                 box   (list (cn-xu o e n (+ x1 (* 0.5 sp)) s) (angle '(0.0 0.0) n)
                             ;; supply drop at x1 (N) or x2 (F)
                             (cn-box-variant (angle '(0.0 0.0) n) (cn-v* e (if retN (* 0.5 sp) (* -0.5 sp)))))
                 route "ll_guide"))
          (T
           (if guide (setq note (strcat note "; guide not used, the branch doesn't cross the guide where the box fits")))
           (setq xFar (max xS xR)
                 x0   (+ xFar *cn-fit-start*))
           (cond
             ((and (<= (abs (- (abs uR) sp)) 5.0) (<= (+ x0 L) (min 0.0 cR)))
              (setq box   (list (cn-xu o e n (+ x0 (* 0.5 L)) (* 0.5 uR)) (angle '(0.0 0.0) e)
                                (cn-box-variant (angle '(0.0 0.0) e) (cn-v* n (* -0.5 uR))))
                    route "ext"))
             (T
              (setq note  (strcat note
                                  (if (> (abs (- (abs uR) sp)) 5.0)
                                    "; the headers aren't one return offset apart"
                                    "; the header extensions are too short for the box")
                                  ", so the box is on the legs into the unit")
                    u0    (+ uN *cn-fit-start*)
                    box   (list (cn-xu o e n (* 0.5 cR) (+ u0 (* 0.5 L))) (angle '(0.0 0.0) n)
                                (cn-box-variant (angle '(0.0 0.0) n) (cn-v* e (* -0.5 cR))))
                    route "ext_legs")
              (if (> (+ u0 L) (- uP *cn-fit-len*))
                (setq warn (strcat "the BTU box (" (car brow) ") runs past the straight part of the branch; "))))
           )
          )
        )
        ;; inside a bend a pipe can only reach the unit across the other
        ;; header (allowed, Andrew 2026-12-10: separate layers, the network
        ;; ignores it); say so in the note
        (if (or (cn-path-crosses rPath hS) (cn-path-crosses sPath hR))
          (setq note (strcat note "; a pipe crosses the other header in plan (inside the bend)")))
        (list sPath rPath box route note warn))
     ))
  )
)

;; Plan both branches and the box for terminal p. side = 1 / -1 picks the
;; return side, brow = box size row, guide = guide segments or nil.
;; sSeg (Twostep, Andrew 2026-12-10) = the supply header segment Andrew
;; clicked, or nil for the nearest one; with sSeg the return uses the return
;; run paired with it (cn-paired-segs) instead of the nearest return line.
;; A foot clamped on a header end or elbow vertex goes to cn-end-plan; at an
;; elbow (two legs end there and the unit is beside both extensions) the leg
;; with the shorter drop is extended, Flip (side -1) extends the other one.
;; Returns (sPath rPath box route note warn elbow) (cn-box-plan; route
;; "refused" when the branch can't be drawn this way), or nil when p lies on
;; a header.
(defun cn-branch-plan (p hS hR side brow guide sSeg / fS dir sp pR fR sPath legs elbow hRuse hSuse plan)
  (setq hSuse (if sSeg (cn-collinear-segs sSeg hS) hS)
        fS    (cn-header-foot p hSuse)
        sp    (nth 3 brow)
        hRuse (if sSeg (cn-paired-segs sSeg hR) hR))
  (if (and fS (> (distance p (car fS)) 1.0))
    (progn
      (setq dir   (caddr fS)
            pR    (list (+ (car p) (* side sp (car dir)))
                        (+ (cadr p) (* side sp (cadr dir))))
            sPath (cn-branch-path p fS))
      (setq plan
        (cond
          ((> (length sPath) 2)
           ;; the unit is past the supply header end (Andrew 2026-12-09), or
           ;; outside an elbow (2026-12-10): pick the leg to extend
           (if (and (null sSeg) (> (length (setq legs (cn-elbow-legs p fS hS))) 1))
             (setq elbow T
                   fS    (cdr (if (= side -1) (cadr legs) (car legs)))))
           (cn-end-plan p fS hS hR brow guide))
          ((null hRuse)
           (cn-plan-refused sPath pR hR "no return header line runs parallel to this supply line"))
          (T
           (setq fR (cn-header-foot pR hRuse))
           (cond
             ((not (and fR (> (distance pR (car fR)) 1.0))) nil)
             ;; the return alone L-bends toward its header end: refused when its
             ;; parallel leg would run through the supply's start point
             ((and (> (distance (car fR) (cadr fR)) 1e-6)
                   (> (cn-dot (cn-v- p pR) (cn-unit (cn-v- (car fR) (cadr fR)))) 0.0))
              (cn-plan-refused sPath pR hRuse "the return would run through the supply here: Flip this one"))
             (T (cn-box-plan (list sPath (cn-branch-path pR fR)) brow guide hSuse hRuse side dir))
           ))
        ))
      (if plan
        (progn
          (if elbow
            (setq plan (list (nth 0 plan) (nth 1 plan) (nth 2 plan) (nth 3 plan)
                             (strcat (vl-string-subst "Flip extends the other leg of the elbow" "Flip has no effect"
                                                      (nth 4 plan))
                                     (if (= (nth 3 plan) "refused") "; Flip tries the other leg of the elbow" ""))
                             (nth 5 plan))))
          (append plan (list elbow))))
    )
    nil
  )
)

;; Preview of a plan: supply green, return red, box outline yellow (if any)
(defun cn-preview-plan (plan brow)
  (cn-draw-path (car plan) 3)
  (cn-draw-path (cadr plan) 1)
  (if (caddr plan)
    (cn-draw-poly (cn-rect-pts (car (caddr plan)) (cadr (caddr plan))
                               (* 0.5 (nth 1 brow)) (* 0.5 (nth 2 brow)))
                  2)
  )
)

;; --------------------------------------------------------------------------
;; Flow arrows
;; --------------------------------------------------------------------------

;; Geometry of arrow row ft: (ext scale blkLen), or a warning string when the
;; block can't be loaded or has no length along X
(defun cn-fit-geom (ft / ext blkLen)
  (cond
    ((not (cn-ensure-block (cadr ft) (caddr ft)))
     (strcat "block " (cadr ft) " not found; "))
    (T
     (setq ext    (cn-block-ext (cadr ft))
           blkLen (- (caddr ext) (car ext)))
     (if (<= blkLen 1e-9)
       (strcat "block " (cadr ft) " has no measurable length; ")
       (list ext (/ (if (nth 4 ft) (nth 4 ft) *cn-fit-len*) blkLen) blkLen)))
  )
)

;; Insert svc's flow arrows on the leg at the unit end of path (unit end
;; first): x-end = tip on the unit end pointing at the unit, x-end-rev = tail
;; on the unit end pointing back to the header; further rows follow toward the
;; header, *cn-fit-gap* apart. Each insert is added to *cn-pending*.
;; Returns (enames warning).
(defun cn-place-fittings (svc path layer fits / tp tn angEnd endUsed endStart out warn g ext s rev
                            rot ins o)
  (setq tp      (car path)
        tn      (cadr path)
        angEnd  (angle tn tp)
        endUsed 0.0
        warn    "")
  (foreach ft fits
    (if (= (car ft) svc)
      (if (not (listp (setq g (cn-fit-geom ft))))
        (setq warn (strcat warn g))
        (progn
          (setq ext      (car g)
                s        (cadr g)
                rev      (wcmatch (cadddr ft) "*-rev")
                endStart (if (> endUsed 0.0) (+ endUsed *cn-fit-gap*) 0.0)
                rot      (if rev (+ angEnd pi) angEnd)
                ins      (if rev
                           (polar tp angEnd (- (* s (car ext)) endStart))
                           (polar tp angEnd (- (+ endStart (* s (caddr ext))))))
                endUsed  (+ endStart (* s (caddr g)))
                o        (vl-catch-all-apply 'vla-InsertBlock
                           (list (cn-ms) (vlax-3d-point (list (car ins) (cadr ins) 0.0))
                                 (cadr ft) s s s rot)))
          (if (vl-catch-all-error-p o)
            (setq warn (strcat warn "insert " (cadr ft) " failed; "))
            (progn
              (vl-catch-all-apply 'vla-put-Layer (list o layer))
              (setq out          (cons (vlax-vla-object->ename o) out)
                    *cn-pending* (cons (car out) *cn-pending*)))   ; rolled back on error
          )
        )
      )
    )
  )
  (if (> endUsed (+ (distance tp tn) 1e-6))
    (setq warn (strcat warn svc " flow arrows run past the first bend ("
                       (rtos (distance tp tn) 2 0) " long); "))
  )
  (list (reverse out) warn)
)

;; Closed outline through pts drawn with grdraw (preview only)
(defun cn-draw-poly (pts color)
  (cn-draw-path (append pts (list (car pts))) color)
)

(princ)
