;;; ==========================================================================
;;; DwgClean/src/dcl_flags.lsp - Geometry flags (shown only, never acted on)
;;; ==========================================================================
;;; Confirmed 2026-12-17; lengths in mm, scaled from drawing units (INSUNITS):
;;;   wall       parallel line / polyline segments 100-400 mm apart that
;;;              overlap over >= 500 mm
;;;   door       ARC of 60-120 deg, radius 600-1200, with a line from its
;;;              centre whose length is the radius (1%); also inserts whose
;;;              block holds one
;;;   window     2-4 parallel segments of one length (1%), 300-3000 long,
;;;              ends aligned, outer pair 100-400 apart (the "inside a wall
;;;              gap" part is not checked); also inserts whose block holds one
;;;   annotation text / dimensions / leaders on a layer that is mostly not
;;;              annotation (< 50%)
;;;   furniture  the same block >= 5 times, or the same closed shape (area and
;;;              vertex count within 1%) >= 5 times
;;; Each flag: (name count sampleHandles), at most 10 handles.

(setq *dcl-flag-max-samples* 10)

;; mm per drawing unit (unitless and unknown units count as mm)
(defun dcl-mm-per-unit (/ u)
  (setq u (getvar "INSUNITS"))
  (cond ((= u 1) 25.4) ((= u 2) 304.8) ((= u 5) 10.0) ((= u 6) 1000.0) ((= u 14) 100.0) (T 1.0))
)

(defun dcl-ocs-x (d x) (if (and (assoc 210 d) (< (cadddr (assoc 210 d)) 0)) (- x) x))
(defun dcl-pt2 (d p) (list (dcl-ocs-x d (car p)) (cadr p)))

;; Straight segments of LINE / LWPOLYLINE as ((x1 y1) (x2 y2) handle)
(defun dcl-segments (d / typ pts b out closed i)
  (setq typ (cdr (assoc 0 d)))
  (cond
    ;; LINE points are WCS (only LWPOLYLINE / ARC points are OCS)
    ((= typ "LINE")
     (list (list (list (cadr (assoc 10 d)) (caddr (assoc 10 d))) (list (cadr (assoc 11 d)) (caddr (assoc 11 d))) (cdr (assoc 5 d)))))
    ((= typ "LWPOLYLINE")
     (foreach p d
       (cond
         ((= (car p) 10) (setq pts (cons (list (dcl-pt2 d (cdr p)) 0.0) pts)))
         ((and (= (car p) 42) pts) (setq pts (cons (list (car (car pts)) (cdr p)) (cdr pts))))))
     (setq pts (reverse pts) closed (= 1 (logand 1 (cdr (assoc 70 d)))))
     (setq i 0)
     (while (< i (if closed (length pts) (1- (length pts))))
       (setq b (nth i pts))
       (if (equal (cadr b) 0.0 1e-9)
         (setq out (cons (list (car b) (car (nth (rem (1+ i) (length pts)) pts)) (cdr (assoc 5 d))) out)))
       (setq i (1+ i)))
     out)
    (T nil))
)

;; Segment -> (angle0..pi len offset start end handle): offset along the
;; normal, start / end along the direction
(defun dcl-seg-info (s / p q a ux uy len)
  (setq p (car s) q (cadr s) len (distance p q))
  (if (> len 1e-9)
    (progn
      (setq a (angle p q))
      (if (>= a pi) (setq a (- a pi)))
      (if (>= a (- pi 1e-9)) (setq a 0.0))
      (setq ux (cos a) uy (sin a))
      (list a len
            (- (* uy (car p)) (* ux (cadr p)))
            (min (+ (* ux (car p)) (* uy (cadr p))) (+ (* ux (car q)) (* uy (cadr q))))
            (max (+ (* ux (car p)) (* uy (cadr p))) (+ (* ux (car q)) (* uy (cadr q))))
            (caddr s))))
)

(defun dcl-add-sample (h lst) (if (and h (< (length lst) *dcl-flag-max-samples*) (not (member h lst))) (cons h lst) lst))

;; Segment infos of dxf lists, built with loops: (apply 'append ...) on a big
;; layer passes thousands of arguments and overflows ZWCAD's LISP stack
(defun dcl-seg-infos (dl / out i)
  (foreach d dl
    (foreach sg (dcl-segments d)
      (if (setq i (dcl-seg-info sg)) (setq out (cons i out)))))
  (reverse out)
)

;; Segment infos grouped by 1-degree direction bucket, each sorted by offset:
;; ((k info ...) ...). One sort over (bucket, offset); each info is tagged with
;; its index so vl-sort keeps repeats.
(defun dcl-seg-buckets (infos / i out cur grp)
  (setq i 0)
  (foreach x (reverse
               (vl-sort (mapcar '(lambda (x) (list (fix (/ (* 180.0 (car x)) pi)) (setq i (1+ i)) x)) infos)
                        '(lambda (a b) (or (< (car a) (car b))
                                           (and (= (car a) (car b)) (< (caddr (caddr a)) (caddr (caddr b))))))))
    (if (and grp (/= (car x) cur))
      (setq out (cons (cons cur grp) out) grp nil))
    (setq cur (car x) grp (cons (caddr x) grp)))
  (if grp (setq out (cons (cons cur grp) out)))
  out
)

(defun dcl-parallel-p (a b) (< (abs (- (car a) (car b))) 0.01745))

;; Sorted-by-offset list of infos of bucket k and the next bucket, each info
;; tagged (own . info) where own is T for bucket k's segments
(defun dcl-bucket-pair (bk k / own nxt)
  (setq own (mapcar '(lambda (i) (cons T i)) (cdr (assoc k bk)))
        nxt (mapcar '(lambda (i) (cons nil i)) (cdr (assoc (1+ k) bk))))
  (vl-sort (append own nxt) '(lambda (a b) (< (caddr (cdr a)) (caddr (cdr b)))))
)

;; wall pairs: count and samples. Segments shorter than the minimum overlap
;; can't make a pair, so they are dropped first (exploded dashed lines). For
;; each segment the walk starts at the first one >= 100 mm away (a pointer that
;; only moves forward) and stops at 400 mm, so collinear pieces are never
;; compared with each other.
(defun dcl-flag-wall (bk mm / lo hi minOv n smp lst tail ptr a b rest ov)
  (setq lo (/ 100.0 mm) hi (/ 400.0 mm) minOv (/ 500.0 mm) n 0)
  (foreach g bk
    (setq lst (vl-remove-if '(lambda (x) (< (cadr (cdr x)) (- minOv 1e-9))) (dcl-bucket-pair bk (car g)))
          tail lst ptr lst)
    (while tail
      (setq a (car tail))
      (while (and ptr (< (- (caddr (cdar ptr)) (caddr (cdr a))) lo)) (setq ptr (cdr ptr)))
      (setq rest ptr)
      (while (and rest (<= (- (caddr (cdar rest)) (caddr (cdr a))) hi))
        (setq b (car rest))
        ;; count a pair once: k+1 / k+1 pairs belong to bucket k+1's own walk
        (if (and (or (car a) (car b)) (dcl-parallel-p (cdr a) (cdr b)))
          (progn
            (setq ov (- (min (nth 4 (cdr a)) (nth 4 (cdr b))) (max (nth 3 (cdr a)) (nth 3 (cdr b)))))
            (if (>= ov minOv)
              (setq n (1+ n) smp (dcl-add-sample (nth 5 (cdr a)) (dcl-add-sample (nth 5 (cdr b)) smp))))))
        (setq rest (cdr rest)))
      (setq tail (cdr tail))))
  (list "wall" n (reverse smp))
)

;; Same length (1%) and same start along the direction (1% of the length)
(defun dcl-twin-p (a b)
  (and (< (abs (- (cadr b) (cadr a))) (* 0.01 (cadr a)))
       (< (abs (- (nth 3 b) (nth 3 a))) (* 0.01 (cadr a))))
)

;; window groups: count and samples. a is the lowest line of its group.
;; Twins (same length and start, dcl-twin-p) are looked for only near each
;; other: lines go into cells by their start along the direction (a cell is
;; wider than any twin tolerance, so twins share a cell or sit in neighbours;
;; each line also has a "ghost" copy in the next cell), and inside a cell,
;; sorted by offset, only the 400 mm window is walked. Collinear pieces and
;; stacks of aligned pieces stay cheap. Per bucket:
;;   ord     position in offset order (the order the rule is defined on)
;;   recs    (ordA ordC offC) for each twin-p a c within 400 mm
;;   a counts when its twins above within 400 mm make a group of 2-4 lines
;;   whose outer pair is >= 100 mm apart, and no twin lies below within 400 mm
(defun dcl-flag-window (bk mm / lo hi minL maxL n smp i lst cell ents recs x y tail rest
                          a grp top below r k)
  (setq lo (/ 100.0 mm) hi (/ 400.0 mm) minL (/ 300.0 mm) maxL (/ 3000.0 mm) n 0
        cell (/ (* 0.01 1.01 maxL) 0.99))
  (foreach g bk
    (setq i 0 recs nil ents nil
          lst (mapcar '(lambda (x) (cons (setq i (1+ i)) x))
                      (vl-remove-if-not '(lambda (x) (and (> (cadr x) (* 0.99 minL)) (< (cadr x) (* 1.01 maxL))))
                                        (cdr g))))
    ;; (cell ghost (ord . info)), sorted by cell then offset
    (foreach x lst
      (setq k (fix (/ (nth 3 (cdr x)) cell))
            ents (cons (list k nil x) (cons (list (1+ k) T x) ents))))
    (setq ents (vl-sort ents '(lambda (p q) (or (< (car p) (car q))
                                                (and (= (car p) (car q)) (< (caddr (cdr (caddr p))) (caddr (cdr (caddr q)))))))))
    ;; twin pairs: same cell, within 400 mm, not both ghosts (each pair once)
    (setq tail ents)
    (while tail
      (setq x (car tail) rest (cdr tail))
      (while (and rest (= (car (car rest)) (car x))
                  (<= (- (caddr (cdr (caddr (car rest)))) (caddr (cdr (caddr x)))) hi))
        (setq y (car rest))
        (if (not (and (cadr x) (cadr y)))
          (progn
            (if (dcl-twin-p (cdr (caddr x)) (cdr (caddr y)))
              (setq recs (cons (list (car (caddr x)) (car (caddr y)) (caddr (cdr (caddr y)))) recs)))
            (if (dcl-twin-p (cdr (caddr y)) (cdr (caddr x)))
              (setq recs (cons (list (car (caddr y)) (car (caddr x)) (caddr (cdr (caddr x)))) recs)))))
        (setq rest (cdr rest)))
      (setq tail (cdr tail)))
    (setq recs (vl-sort recs '(lambda (p q) (or (< (car p) (car q)) (and (= (car p) (car q)) (< (cadr p) (cadr q)))))))
    ;; walk the lines in offset order with the twin records
    (foreach a lst
      (setq grp 1 top (caddr (cdr a)) below nil)
      (while (and recs (< (caar recs) (car a))) (setq recs (cdr recs)))
      (while (and recs (= (caar recs) (car a)))
        (setq r (car recs) recs (cdr recs))
        (cond
          ((and (> (cadr r) (car a)) (<= (- (caddr r) (caddr (cdr a))) hi))
           (setq grp (1+ grp) top (max top (caddr r))))
          ((and (< (cadr r) (car a)) (< (- (caddr (cdr a)) (caddr r)) hi))
           (setq below T))))
      (if (and (>= (cadr (cdr a)) minL) (<= (cadr (cdr a)) maxL)
               (<= 2 grp 4) (>= (- top (caddr (cdr a))) lo) (not below))
        (setq n (1+ n) smp (dcl-add-sample (nth 5 (cdr a)) smp)))))
  (list "window" n (reverse smp))
)

;; doors among dxf lists (arcs + lines): count and samples. Leaf ends are
;; matched to arc centres with one sweep over x (sorted ends, sorted arcs).
(defun dcl-flag-door (dl mm / arcs ends n smp c r sw lmin lmax tol i ptr q hit)
  (setq n 0 i 0 lmin (/ 600.0 mm 1.02) lmax (/ 1200.0 mm 0.98) tol (/ (* 0.01001 1200.0) mm))
  (foreach d dl
    (if (= (cdr (assoc 0 d)) "ARC")
      (progn
        (setq r (cdr (assoc 40 d)) sw (- (cdr (assoc 51 d)) (cdr (assoc 50 d))))
        (if (< sw 0) (setq sw (+ sw (* 2 pi))))
        (if (and (>= (* r mm) 600.0) (<= (* r mm) 1200.0)
                 (>= sw (* pi (/ 60.0 180.0))) (<= sw (* pi (/ 120.0 180.0))))
          (setq arcs (cons (list (dcl-pt2 d (cdr (assoc 10 d))) r (cdr (assoc 5 d)) (setq i (1+ i))) arcs))))
      (foreach sg (dcl-segments d)
        (setq r (distance (car sg) (cadr sg)))
        (if (<= lmin r lmax)
          (setq ends (cons (list (car sg) r (setq i (1+ i))) (cons (list (cadr sg) r (setq i (1+ i))) ends)))))))
  (setq ends (vl-sort ends '(lambda (p q) (< (car (car p)) (car (car q)))))
        arcs (vl-sort arcs '(lambda (p q) (< (car (car p)) (car (car q)))))
        ptr ends)
  (foreach a arcs
    (setq c (car a) r (cadr a) hit nil)
    (while (and ptr (< (car (car (car ptr))) (- (car c) tol))) (setq ptr (cdr ptr)))
    (setq q ptr)
    (while (and q (not hit) (<= (car (car (car q))) (+ (car c) tol)))
      (if (and (< (abs (- (cadr (car q)) r)) (* 0.01 r))
               (< (distance (car (car q)) c) (* 0.01 r)))
        (setq hit T))
      (setq q (cdr q)))
    (if hit (setq n (1+ n) smp (dcl-add-sample (caddr a) smp))))
  (list "door" n (reverse smp))
)

;; Block contents hold a door / window (cached per block name in *dcl-blk-kind*)
(defun dcl-block-kind (name mm / dl bk k)
  (if (setq k (assoc (strcase name) *dcl-blk-kind*))
    (cdr k)
    (progn
      (setq dl (mapcar 'entget (dcl-block-ents name)))
      (setq bk (dcl-seg-buckets (dcl-seg-infos dl)))
      (setq k (cond ((> (cadr (dcl-flag-door dl mm)) 0) "door")
                    ((> (cadr (dcl-flag-window bk mm)) 0) "window")
                    (T nil)))
      (setq *dcl-blk-kind* (cons (cons (strcase name) k) *dcl-blk-kind*))
      k))
)

;; Flags of one layer. ents: (ename . dxf) of the layer's space objects.
(defun dcl-layer-flags (ents / mm dl bk wall win door annot nAnnot ins blkCnt shapes k n smpA smpF nF
                         kind smpD smpW nD nW rep)
  (setq mm (dcl-mm-per-unit) dl (mapcar 'cdr ents) nAnnot 0 nD 0 nW 0 nF 0)
  (setq bk   (dcl-seg-buckets (dcl-seg-infos dl))
        wall (dcl-flag-wall bk mm)
        win  (dcl-flag-window bk mm)
        door (dcl-flag-door dl mm))
  (foreach d dl
    (cond
      ((member (cdr (assoc 0 d)) *dcl-cat-annot*)
       (setq nAnnot (1+ nAnnot) smpA (dcl-add-sample (cdr (assoc 5 d)) smpA)))
      ((= (cdr (assoc 0 d)) "INSERT")
       (setq k (dcl-ins-name (cdr (assoc -1 d))))
       (setq blkCnt (dcl-bump (strcase k) 1 blkCnt))
       (setq kind (dcl-block-kind k mm))
       (cond ((= kind "door") (setq nD (1+ nD) smpD (dcl-add-sample (cdr (assoc 5 d)) smpD)))
             ((= kind "window") (setq nW (1+ nW) smpW (dcl-add-sample (cdr (assoc 5 d)) smpW)))))
      ((or (= (cdr (assoc 0 d)) "CIRCLE")
           (and (= (cdr (assoc 0 d)) "LWPOLYLINE") (= 1 (logand 1 (cdr (assoc 70 d))))))
       (setq k (dcl-shape-key d))
       (if k (setq shapes (cons (cons k (cdr (assoc 5 d))) shapes))))))
  ;; furniture: blocks used >= 5 times, closed shapes repeated >= 5 times
  (foreach b blkCnt
    (if (>= (cdr b) 5) (setq nF (+ nF (cdr b)))))
  (foreach d dl
    (if (and (= (cdr (assoc 0 d)) "INSERT")
             (>= (dcl-cnt-of (dcl-ins-name (cdr (assoc -1 d))) blkCnt) 5))
      (setq smpF (dcl-add-sample (cdr (assoc 5 d)) smpF))))
  (setq rep nil)
  (foreach s (dcl-group-count (mapcar 'car shapes))
    (if (>= (cdr s) 5) (setq nF (+ nF (cdr s)) rep (cons (car s) rep))))
  ;; samples: one pass, stops at the sample limit
  (setq k shapes)
  (while (and rep k (< (length smpF) *dcl-flag-max-samples*))
    (if (member (car (car k)) rep) (setq smpF (dcl-add-sample (cdr (car k)) smpF)))
    (setq k (cdr k)))
  (vl-remove-if '(lambda (f) (= (cadr f) 0))
    (list wall
          (list "door" (+ (cadr door) nD) (append (caddr door) (reverse smpD)))
          (list "window" (+ (cadr win) nW) (append (caddr win) (reverse smpW)))
          (if (and (> nAnnot 0) (< (* 2 nAnnot) (length dl))) (list "annotation" nAnnot (reverse smpA)) (list "annotation" 0 nil))
          (list "furniture" nF (reverse smpF))))
)

;; Closed shape key: (vertexCount areaBucket) with 1% area buckets
(defun dcl-shape-key (d / a nv)
  (setq a (if (= (cdr (assoc 0 d)) "CIRCLE")
            (* pi (expt (cdr (assoc 40 d)) 2))
            (vl-catch-all-apply 'vla-get-Area (list (vlax-ename->vla-object (cdr (assoc -1 d)))))))
  (setq nv (if (= (cdr (assoc 0 d)) "CIRCLE") 0 (length (vl-remove-if-not '(lambda (p) (= (car p) 10)) d))))
  (if (and (numberp a) (> a 1e-9))
    (list nv (fix (/ (log a) (log 1.01)))))
)

;; ((key . count) ...) of a list of (nVertices areaBucket) keys, one sort
;; (keys tagged with their index so vl-sort keeps repeats)
(defun dcl-group-count (lst / i out cur cnt)
  (setq i 0)
  (foreach p (vl-sort (mapcar '(lambda (k) (cons k (setq i (1+ i)))) lst)
                      '(lambda (a b) (or (< (car (car a)) (car (car b)))
                                         (and (= (car (car a)) (car (car b))) (< (cadr (car a)) (cadr (car b)))))))
    (if (and cnt (equal (car p) cur))
      (setq cnt (1+ cnt))
      (progn (if cnt (setq out (cons (cons cur cnt) out))) (setq cur (car p) cnt 1))))
  (if cnt (setq out (cons (cons cur cnt) out)))
  out
)

(princ)
