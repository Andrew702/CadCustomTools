;;; ==========================================================================
;;; FloorModel/src/fm_geom.lsp - 2D geometry: polygons, arcs, entity outlines,
;;; block transforms and the xref / block walk
;;; ==========================================================================
;;; Points are 2D lists (x y) in drawing units (WCS). A polygon is a list of
;;; points with the closing edge implied. Tolerances are in drawing units.

(defun fm-pt2 (p) (list (float (car p)) (float (cadr p))))

;; --------------------------------------------------------------------------
;; Polygon basics
;; --------------------------------------------------------------------------

;; Area of a polygon (shoelace), always >= 0
(defun fm-poly-area (pts / a p)
  (setq a 0.0
        p (last pts))
  (foreach q pts
    (setq a (+ a (- (* (car p) (cadr q)) (* (car q) (cadr p))))
          p q)
  )
  (abs (/ a 2.0))
)

;; ((minX minY) (maxX maxY)) of points
(defun fm-bbox (pts / minx miny maxx maxy)
  (setq minx (car (car pts))  maxx minx
        miny (cadr (car pts)) maxy miny)
  (foreach p (cdr pts)
    (setq minx (min minx (car p))  maxx (max maxx (car p))
          miny (min miny (cadr p)) maxy (max maxy (cadr p)))
  )
  (list (list minx miny) (list maxx maxy))
)

;; T when two bboxes overlap, each grown by tol
(defun fm-bbox-overlap-p (b1 b2 tol)
  (and (<= (- (car (car b1)) tol)  (+ (car (cadr b2)) tol))
       (<= (- (car (car b2)) tol)  (+ (car (cadr b1)) tol))
       (<= (- (cadr (car b1)) tol) (+ (cadr (cadr b2)) tol))
       (<= (- (cadr (car b2)) tol) (+ (cadr (cadr b1)) tol)))
)

;; Centre of a bbox
(defun fm-bbox-mid (bb)
  (list (/ (+ (car (car bb)) (car (cadr bb))) 2.0) (/ (+ (cadr (car bb)) (cadr (cadr bb))) 2.0))
)

;; Drop consecutive vertices closer than tol (and a last one equal to the first)
(defun fm-merge-pts (pts tol / out)
  (foreach p pts
    (if (or (null out) (> (distance p (car out)) tol))
      (setq out (cons p out))
    )
  )
  (if (and (cdr out) (<= (distance (car out) (last out)) tol))
    (setq out (cdr out))
  )
  (reverse out)
)

;; Distance from point p to segment a-b
(defun fm-dist-pt-seg (p a b / dx dy len2 tt)
  (setq dx   (- (car b) (car a))
        dy   (- (cadr b) (cadr a))
        len2 (+ (* dx dx) (* dy dy)))
  (if (< len2 1e-18)
    (distance (fm-pt2 p) (fm-pt2 a))
    (progn
      (setq tt (/ (+ (* (- (car p) (car a)) dx) (* (- (cadr p) (cadr a)) dy)) len2)
            tt (max 0.0 (min 1.0 tt)))
      (distance (fm-pt2 p) (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy))))
    )
  )
)

;; Distance from point p to the outline of polygon pts
(defun fm-dist-pt-poly (p pts / d a dd)
  (setq a (last pts))
  (foreach b pts
    (setq dd (fm-dist-pt-seg p a b)
          d  (if d (min d dd) dd)
          a  b)
  )
  d
)

;; Inside polygon, or within tol of its outline
(defun fm-pt-in-or-on-p (p pts tol)
  (or (ct-pt-in-poly-p p pts) (<= (fm-dist-pt-poly p pts) tol))
)

;; Strictly inside: inside and farther than tol from the outline
(defun fm-pt-strict-in-p (p pts tol)
  (and (ct-pt-in-poly-p p pts) (> (fm-dist-pt-poly p pts) tol))
)

;; Cross product (a - o) x (b - o)
(defun fm-cross (o a b)
  (- (* (- (car a) (car o)) (- (cadr b) (cadr o))) (* (- (cadr a) (cadr o)) (- (car b) (car o))))
)

;; T when segments p1-p2 and q1-q2 cross at a point inside both; touching,
;; collinear or end-on contact within tol doesn't count
(defun fm-seg-cross-p (p1 p2 q1 q2 tol / lq lp d1 d2 d3 d4)
  (setq lq (distance (fm-pt2 q1) (fm-pt2 q2))
        lp (distance (fm-pt2 p1) (fm-pt2 p2)))
  (if (or (< lq 1e-12) (< lp 1e-12))
    nil
    (progn
      (setq d1 (/ (fm-cross q1 q2 p1) lq)
            d2 (/ (fm-cross q1 q2 p2) lq)
            d3 (/ (fm-cross p1 p2 q1) lp)
            d4 (/ (fm-cross p1 p2 q2) lp))
      (and (or (and (> d1 tol) (< d2 (- tol))) (and (< d1 (- tol)) (> d2 tol)))
           (or (and (> d3 tol) (< d4 (- tol))) (and (< d3 (- tol)) (> d4 tol))))
    )
  )
)

;; T when segment a-b crosses an edge of polygon pts
(defun fm-seg-cross-poly-p (a b pts tol / p hit)
  (setq p (last pts))
  (foreach q pts
    (if (and (not hit) (fm-seg-cross-p a b p q tol)) (setq hit T))
    (setq p q)
  )
  hit
)

;; Edge midpoints of polygon pts
(defun fm-edge-mids (pts / p out)
  (setq p (last pts))
  (foreach q pts
    (setq out (cons (list (/ (+ (car p) (car q)) 2.0) (/ (+ (cadr p) (cadr q)) 2.0)) out)
          p   q)
  )
  out
)

;; T when every point of pts lies within tol of polygon other's outline
(defun fm-all-on-p (pts other tol / ok)
  (setq ok T)
  (foreach v pts
    (if (and ok (> (fm-dist-pt-poly v other) tol)) (setq ok nil))
  )
  ok
)

;; T when polygons A and B share area (nested, crossing or the same outline).
;; Touching along an edge doesn't count. bbA / bbB are their bboxes.
(defun fm-polys-overlap-p (A bbA B bbB tol / hit p)
  (if (fm-bbox-overlap-p bbA bbB (- tol))
    (progn
      (foreach v (append A (fm-edge-mids A))
        (if (and (not hit) (fm-pt-strict-in-p v B tol)) (setq hit T)))
      (foreach v (append B (fm-edge-mids B))
        (if (and (not hit) (fm-pt-strict-in-p v A tol)) (setq hit T)))
      (if (not hit)
        (progn
          (setq p (last A))
          (foreach q A
            (if (and (not hit) (fm-seg-cross-poly-p p q B tol)) (setq hit T))
            (setq p q))))
      (if (and (not hit) (fm-all-on-p A B tol) (fm-all-on-p B A tol))
        (setq hit T))
      hit
    )
    nil
  )
)

;; Position of polygon pts against outline: 'in (every vertex inside or on),
;; 'out (none inside and no edge crossing), 'cross otherwise
(defun fm-poly-vs-outline (pts outline tol / nIn nOut p cross)
  (setq nIn 0 nOut 0)
  (foreach v pts
    (if (fm-pt-in-or-on-p v outline tol) (setq nIn (1+ nIn)) (setq nOut (1+ nOut)))
  )
  (cond
    ((= nOut 0) 'in)
    ((> nIn 0) 'cross)
    (T
     (setq p (last pts))
     (foreach q pts
       (if (and (not cross) (fm-seg-cross-poly-p p q outline tol)) (setq cross T))
       (setq p q))
     (if cross 'cross 'out))
  )
)

;; --------------------------------------------------------------------------
;; Arcs
;; --------------------------------------------------------------------------

;; Points on an arc after its start: centre c, radius r, start angle a1,
;; signed sweep sw (radians, + = counter-clockwise). The end point is
;; included; segments are at most segMax long (at most 720 of them).
(defun fm-arc-pts (c r a1 sw segMax / n i out)
  (setq n (fix (+ 0.999999 (/ (abs (* r sw)) (max segMax 1e-9))))
        ;; at least 8 segments per full turn, so a small circle stays round
        n (max 1 n (fix (+ 0.999999 (* 8.0 (/ (abs sw) (* 2.0 pi))))))
        n (min 720 n)
        i 1)
  (repeat n
    (setq out (cons (fm-pt2 (polar (fm-pt2 c) (+ a1 (* sw (/ i (float n)))) r)) out)
          i   (1+ i))
  )
  (reverse out)
)

;; Points strictly between p and q along a bulge arc (bulge b)
(defun fm-bulge-pts (p q b segMax / th d r c)
  (setq th (* 4.0 (atan b))
        d  (distance (fm-pt2 p) (fm-pt2 q)))
  (if (or (< d 1e-12) (< (abs th) 1e-9))
    nil
    (progn
      (setq r (/ d (* 2.0 (sin (/ th 2.0))))
            c (polar (fm-pt2 p) (+ (angle (fm-pt2 p) (fm-pt2 q)) (/ pi 2.0) (- (/ th 2.0))) r))
      (reverse (cdr (reverse (fm-arc-pts c (abs r) (angle c (fm-pt2 p)) th segMax))))
    )
  )
)

;; Vertices and bulges in OCS -> points with arcs split. closed = T joins the
;; last vertex back to the first through its bulge.
(defun fm-verts-bulges->pts (verts bulges closed segMax / n i p q b out)
  (setq n (length verts)
        i 0)
  (repeat n
    (setq p (nth i verts)
          b (nth i bulges)
          q (cond ((< (1+ i) n) (nth (1+ i) verts)) (closed (car verts)) (T nil)))
    (setq out (cons p out))
    (if (and q b (/= b 0.0))
      (foreach a (fm-bulge-pts p q b segMax) (setq out (cons a out)))
    )
    (setq i (1+ i))
  )
  (reverse out)
)

;; OCS points (x y) of entity e at elevation z -> WCS 2D (skips trans when the
;; normal is the world Z axis)
(defun fm-ocs->wcs (pts e z / nrm)
  (setq nrm (cdr (assoc 210 (entget e))))
  (if (or (null nrm) (equal nrm '(0.0 0.0 1.0) 1e-9))
    pts
    (mapcar '(lambda (p) (fm-pt2 (trans (list (car p) (cadr p) z) e 0))) pts)
  )
)

;; --------------------------------------------------------------------------
;; Entity outlines (in the entity's own space: WCS, or the block definition's)
;; Each returns (closed . pts) or nil.
;; --------------------------------------------------------------------------

(defun fm-lwpoly-shape (e segMax / ed z closed verts bulges)
  (setq ed     (entget e)
        z      (if (assoc 38 ed) (cdr (assoc 38 ed)) 0.0)
        closed (= 1 (logand 1 (cdr (assoc 70 ed)))))
  (foreach it ed
    (cond
      ((= (car it) 10) (setq verts (cons (list (cadr it) (caddr it)) verts) bulges (cons 0.0 bulges)))
      ((and (= (car it) 42) bulges) (setq bulges (cons (cdr it) (cdr bulges))))
    )
  )
  (if (cdr verts)
    (cons closed (fm-ocs->wcs (fm-verts-bulges->pts (reverse verts) (reverse bulges) closed segMax) e z))
    nil
  )
)

(defun fm-circle-shape (e segMax / ed c)
  (setq ed (entget e)
        c  (cdr (assoc 10 ed)))
  (cons T (fm-ocs->wcs (fm-arc-pts c (cdr (assoc 40 ed)) 0.0 (* 2.0 pi) segMax) e (caddr c)))
)

(defun fm-arc-shape (e segMax / ed c r a1 a2 sw)
  (setq ed (entget e)
        c  (cdr (assoc 10 ed))
        r  (cdr (assoc 40 ed))
        a1 (cdr (assoc 50 ed))
        a2 (cdr (assoc 51 ed))
        sw (- a2 a1))
  (while (<= sw 0.0) (setq sw (+ sw (* 2.0 pi))))
  (cons nil (fm-ocs->wcs (cons (fm-pt2 (polar (fm-pt2 c) a1 r)) (fm-arc-pts c r a1 sw segMax)) e (caddr c)))
)

;; Old-style 2D POLYLINE (VERTEX sub-entities, bulges). 3D polylines and
;; meshes (flags 8 / 16 / 64) return nil.
(defun fm-oldpoly-shape (e segMax / ed flags z closed v vd verts bulges)
  (setq ed     (entget e)
        flags  (cdr (assoc 70 ed))
        z      (caddr (cdr (assoc 10 ed)))
        closed (= 1 (logand 1 flags)))
  (if (= 0 (logand 88 flags))
    (progn
      (setq v (entnext e))
      (while (and v (= (cdr (assoc 0 (setq vd (entget v)))) "VERTEX"))
        ;; skip spline-fit control points (flag 16)
        (if (/= 16 (logand 16 (cdr (assoc 70 vd))))
          (setq verts  (cons (list (cadr (assoc 10 vd)) (caddr (assoc 10 vd))) verts)
                bulges (cons (if (assoc 42 vd) (cdr (assoc 42 vd)) 0.0) bulges)))
        (setq v (entnext v))
      )
      (if (cdr verts)
        (cons closed (fm-ocs->wcs (fm-verts-bulges->pts (reverse verts) (reverse bulges) closed segMax) e z))
        nil
      )
    )
    nil
  )
)

;; SOLID fill: corners 1 2 4 3 in drawing order (a triangle when 3 = 4)
(defun fm-solid-shape (e / ed z pts)
  (setq ed  (entget e)
        z   (caddr (cdr (assoc 10 ed)))
        pts (list (cdr (assoc 10 ed)) (cdr (assoc 11 ed)) (cdr (assoc 13 ed)) (cdr (assoc 12 ed))))
  (if (equal (nth 2 pts) (nth 3 pts) 1e-9) (setq pts (list (nth 0 pts) (nth 1 pts) (nth 3 pts))))
  (cons T (fm-ocs->wcs (mapcar 'fm-pt2 pts) e z))
)

;; T when loop b lies inside loop a (hatch loops never cross, so one vertex
;; of b clearly inside a is enough; vertices on a's edge are skipped)
(defun fm-loop-in-p (b a tol / hit)
  (foreach v b
    (if (and (not hit) (fm-pt-strict-in-p v a tol)) (setq hit T)))
  hit
)

;; Group hatch loops into ((outer holes) ...) by nesting depth (the number of
;; loops around a loop) and the hatch style (group 75):
;;   0 Normal: even depth = outer, odd depth = hole of its direct parent
;;   1 Outer:  depth 0 = outer, depth 1 = hole, deeper loops ignored
;;   2 Ignore: depth 0 = outer, inner loops are filled (no holes)
(defun fm-group-loops (loops style tol / recs r parents depth parent outers out)
  ;; recs: (loop area depth parentLoop)
  (foreach lp loops
    (setq parents nil)
    (foreach o loops
      (if (and (not (eq o lp)) (> (fm-poly-area o) (fm-poly-area lp)) (fm-loop-in-p lp o tol))
        (setq parents (cons o parents))))
    (setq parent nil)
    (foreach o parents
      (if (or (null parent) (< (fm-poly-area o) (fm-poly-area parent))) (setq parent o)))
    (setq recs (cons (list lp (length parents) parent) recs))
  )
  (foreach r recs
    (setq depth (nth 1 r))
    (if (or (= depth 0) (and (= style 0) (= 0 (rem depth 2))))
      (setq outers (cons (car r) outers)))
  )
  (foreach o outers
    (setq out (cons (list o
                          (if (/= style 2)
                            (mapcar 'car
                              (vl-remove-if-not
                                '(lambda (r) (and (eq (nth 2 r) o) (= 1 (rem (nth 1 r) 2))
                                                  (or (= style 0) (= (nth 1 r) 1))))
                                recs))))
                    out))
  )
  out
)

(defun fm-line-shape (e / ed)
  (setq ed (entget e))
  (cons nil (list (fm-pt2 (cdr (assoc 10 ed))) (fm-pt2 (cdr (assoc 11 ed)))))
)

;; (value . rest-after-it) of the first group with code in lst, or nil
(defun fm-take (code lst / g)
  (if (setq g (assoc code lst)) (cons (cdr g) (cdr (member g lst))))
)

;; Boundary loops of a HATCH in WCS: (loops . ok). Polyline loops (with
;; bulges), line and arc edges are read; an ellipse or spline edge stops the
;; read and ok is nil (the hatch counts as unreadable).
(defun fm-hatch-loops (e segMax / ed cur z r nLoops flags hb nv ne typ verts bulges
                                  pts c rad a1 a2 ccw sw loops ok k p1)
  (setq ed  (entget e)
        z   (caddr (cdr (assoc 10 ed)))
        cur (cdr (member (assoc 91 ed) ed))
        nLoops (cdr (assoc 91 ed))
        ok  (and nLoops cur))
  (if ok
    (repeat nLoops
      (if ok
        (progn
          (setq r (fm-take 92 cur) flags (car r) cur (cdr r) pts nil)
          (if (null r) (setq ok nil))
          (cond
            ((not ok) nil)
            ((= 2 (logand 2 flags))
             ;; polyline loop: 72 has-bulge, 73 closed, 93 count, then 10 [42]
             (setq r (fm-take 72 cur) hb (car r) cur (cdr r)
                   r (fm-take 93 cur) nv (car r) cur (cdr r)
                   verts nil bulges nil)
             (if (not (and (numberp hb) (numberp nv))) (setq ok nil nv 0))
             (repeat nv
               (setq r (fm-take 10 cur) verts (cons (list (car (car r)) (cadr (car r))) verts) cur (cdr r))
               (if (/= hb 0)
                 (setq r (fm-take 42 cur) bulges (cons (car r) bulges) cur (cdr r))
                 (setq bulges (cons 0.0 bulges)))
             )
             (setq pts (fm-verts-bulges->pts (reverse verts) (reverse bulges) T segMax)))
            (T
             ;; edge loop: 93 count, then per edge 72 type
             (setq r (fm-take 93 cur) ne (car r) cur (cdr r) k 0)
             (if (not (numberp ne)) (setq ok nil ne 0))
             (while (and ok (< k ne))
               (setq r (fm-take 72 cur) typ (car r) cur (cdr r) k (1+ k))
               (cond
                 ((= typ 1)
                  (setq r (fm-take 10 cur) p1 (car r) cur (cdr r)
                        r (fm-take 11 cur) cur (cdr r)
                        pts (cons (list (car p1) (cadr p1)) pts)))
                 ((= typ 2)
                  (setq r (fm-take 10 cur) c (car r) cur (cdr r)
                        r (fm-take 40 cur) rad (car r) cur (cdr r)
                        r (fm-take 50 cur) a1 (* pi (/ (car r) 180.0)) cur (cdr r)
                        r (fm-take 51 cur) a2 (* pi (/ (car r) 180.0)) cur (cdr r)
                        r (fm-take 73 cur) ccw (car r) cur (cdr r))
                  ;; clockwise arc edges store mirrored angles
                  (if (= ccw 0) (setq a1 (- a1) a2 (- a2)))
                  (setq sw (- a2 a1))
                  (if (= ccw 0)
                    (while (>= sw 0.0) (setq sw (- sw (* 2.0 pi))))
                    (while (<= sw 0.0) (setq sw (+ sw (* 2.0 pi)))))
                  (setq pts (cons (fm-pt2 (polar (fm-pt2 c) a1 rad)) pts))
                  (foreach a (reverse (cdr (reverse (fm-arc-pts c rad a1 sw segMax))))
                    (setq pts (cons a pts))))
                 (T (setq ok nil))
               )
             )
             (setq pts (reverse pts)))
          )
          (if (and ok (cddr pts))
            (setq loops (cons (fm-ocs->wcs pts e z) loops)))
        )
      )
    )
  )
  (cons (reverse loops) ok)
)

;; --------------------------------------------------------------------------
;; Block transforms: affine 2D matrix (a b c d e f): x' = ax+by+c, y' = dx+ey+f
;; --------------------------------------------------------------------------

(setq *fm-identity* '(1.0 0.0 0.0 0.0 1.0 0.0))

;; m after n (apply n first)
(defun fm-mat-mul (m n)
  (list (+ (* (nth 0 m) (nth 0 n)) (* (nth 1 m) (nth 3 n)))
        (+ (* (nth 0 m) (nth 1 n)) (* (nth 1 m) (nth 4 n)))
        (+ (* (nth 0 m) (nth 2 n)) (* (nth 1 m) (nth 5 n)) (nth 2 m))
        (+ (* (nth 3 m) (nth 0 n)) (* (nth 4 m) (nth 3 n)))
        (+ (* (nth 3 m) (nth 1 n)) (* (nth 4 m) (nth 4 n)))
        (+ (* (nth 3 m) (nth 2 n)) (* (nth 4 m) (nth 5 n)) (nth 5 m)))
)

(defun fm-mat-apply (m p)
  (list (+ (* (nth 0 m) (car p)) (* (nth 1 m) (cadr p)) (nth 2 m))
        (+ (* (nth 3 m) (car p)) (* (nth 4 m) (cadr p)) (nth 5 m)))
)

;; Length scale of a matrix (sqrt of |determinant|), so a length in block
;; units times this is a length in drawing units
(defun fm-mat-scale (m)
  (sqrt (max 1e-18 (abs (- (* (nth 0 m) (nth 4 m)) (* (nth 1 m) (nth 3 m))))))
)

(defun fm-mat-identity-p (m tol / ok i)
  (setq ok T i 0)
  (foreach v m
    (if (> (abs (- v (nth i *fm-identity*))) tol) (setq ok nil))
    (setq i (1+ i))
  )
  ok
)

;; Matrix of an INSERT (its block space -> its owner's space), or nil when its
;; normal isn't +Z or -Z (not supported). Uses the block's base point.
(defun fm-insert-mat (ed / blk base ins rot sx sy co si a b d e nrm m)
  (setq blk  (tblsearch "BLOCK" (cdr (assoc 2 ed)))
        base (if (and blk (assoc 10 blk)) (cdr (assoc 10 blk)) '(0.0 0.0 0.0))
        ins  (cdr (assoc 10 ed))
        rot  (if (assoc 50 ed) (cdr (assoc 50 ed)) 0.0)
        sx   (if (assoc 41 ed) (cdr (assoc 41 ed)) 1.0)
        sy   (if (assoc 42 ed) (cdr (assoc 42 ed)) 1.0)
        nrm  (if (assoc 210 ed) (cdr (assoc 210 ed)) '(0.0 0.0 1.0))
        co   (cos rot)
        si   (sin rot)
        a    (* sx co)
        b    (- (* sy si))
        d    (* sx si)
        e    (* sy co)
        m    (list a b (- (car ins) (+ (* a (car base)) (* b (cadr base))))
                   d e (- (cadr ins) (+ (* d (car base)) (* e (cadr base))))))
  (cond
    ((equal nrm '(0.0 0.0 1.0) 1e-9) m)
    ;; OCS of a -Z normal: x is mirrored
    ((equal nrm '(0.0 0.0 -1.0) 1e-9) (fm-mat-mul '(-1.0 0.0 0.0 0.0 1.0 0.0) m))
    (T nil)
  )
)

;; --------------------------------------------------------------------------
;; Walk: every entity in model space and, at any depth, inside block inserts
;; and xrefs. fn is called as (fn ename effectiveLayer matrix origin) where
;; effectiveLayer is the full layer name (an entity on layer 0 inside a block
;; takes its insert's layer), matrix maps the entity's space to WCS and
;; origin is the top-level xref name, or nil for the drawing's own objects.
;; skipLayers: upper-case layer names (no xref prefix) whose objects are
;; skipped. Inserts are always walked: an xref on the tag layer (often 0)
;; still has its own layers read.
;; Sub-entities and attribute definitions are never passed to fn.
;; Returns (inserts . unsupportedNormals): top-level xref inserts as
;; (ename name matrix) and the count of inserts skipped for their normal.
;; --------------------------------------------------------------------------

(setq *fm-walk-ignore* '("VERTEX" "SEQEND" "ATTRIB" "ATTDEF" "ENDBLK"))

(defun fm-walk-model (fn skipLayers / ss i e ed lay xrefs badN blk res)
  (setq ss   (ssget "_X" '((410 . "Model")))
        i    0
        badN 0)
  (if ss
    (repeat (sslength ss)
      (setq e   (ssname ss i)
            i   (1+ i)
            ed  (entget e)
            lay (cdr (assoc 8 ed)))
      (cond
        ((= (cdr (assoc 0 ed)) "INSERT")
         (setq blk (tblsearch "BLOCK" (cdr (assoc 2 ed))))
         (setq res (fm-walk-insert ed *fm-identity* lay
                     (if (and blk (= 4 (logand 4 (cdr (assoc 70 blk))))) (cdr (assoc 2 ed)) nil)
                     fn skipLayers 0))
         (setq badN (+ badN (cdr res)))
         (if (and blk (= 4 (logand 4 (cdr (assoc 70 blk)))) (car res))
           (setq xrefs (cons (list e (cdr (assoc 2 ed)) (car res)) xrefs))))
        ((member (cdr (assoc 0 ed)) *fm-walk-ignore*) nil)
        ((member (strcase lay) skipLayers) nil)
        (T (apply fn (list e lay *fm-identity* nil)))
      )
    )
  )
  (cons (reverse xrefs) badN)
)

;; Walk one INSERT (entity data ed) whose owner space maps to WCS by parent.
;; Returns (matrix . unsupportedNormals); matrix nil when it was skipped.
(defun fm-walk-insert (ed parent insLayer origin fn skipLayers depth / m e sub lay badN res)
  (setq m    (fm-insert-mat ed)
        badN 0)
  (cond
    ((null m) (cons nil 1))
    ((> depth 16) (cons nil 0))
    (T
     (setq m (fm-mat-mul parent m)
           e (tblobjname "BLOCK" (cdr (assoc 2 ed))))
     (while (and e (setq e (entnext e)) (/= (cdr (assoc 0 (setq sub (entget e)))) "ENDBLK"))
       (setq lay (cdr (assoc 8 sub)))
       (if (= lay "0") (setq lay insLayer))
       (cond
         ((= (cdr (assoc 0 sub)) "INSERT")
          (setq res  (fm-walk-insert sub m lay origin fn skipLayers (1+ depth))
                badN (+ badN (cdr res))))
         ((member (cdr (assoc 0 sub)) *fm-walk-ignore*) nil)
         ((member (strcase (fm-strip-xref lay)) skipLayers) nil)
         (T (apply fn (list e lay m origin)))
       )
     )
     (cons m badN))
  )
)

(princ)
