;;; ==========================================================================
;;; SimpleDistribution/src/sd_calc.lsp - Positions along one curve
;;; ==========================================================================
;;; Each selected curve (LINE / LWPOLYLINE / ARC / SPLINE) is one run measured
;;; along its whole length with vlax-curve-* (arcs and bulges are exact).
;;;   1. Distances: max spacing equalized (N = ceil(L/S)), count (N given),
;;;      both with half gaps at the ends: d_i = (i - 0.5) L / N; or fixed
;;;      spacing: d0, d0+S, ... while <= L.
;;;      Total count (count mode, ctotal "1", mode word "total"): the count is
;;;      split over all lines by length (sd-split-total), then each line lays
;;;      out its share like count mode. A share of 0 gives no positions.
;;;   2. Nothing fits -> one position at L/2 (fallback, logged; not for "total").
;;;   3. Corner clearance c: a position closer than c to a polyline corner
;;;      slides to corner +/- c (away from it), clamped to 0..L.
;;;   4. Poses: point on the curve (or offset to a side), rotation with the
;;;      block X axis along the curve. Side placement: block +Y points away
;;;      from the line. Centered: angle normalized to (-90, 90] degrees.
;;; All points are WCS.

(setq *sd-eps* 1e-6)

;; Curve length
(defun sd-curve-len (e)
  (vlax-curve-getDistAtParam e (vlax-curve-getEndParam e))
)

;; Mode word for XDATA / CSV / planning: "total" when count mode splits the
;; count over all lines, else the dialog mode ("max" / "count" / "fixed")
(defun sd-mode-word (cfg)
  (if (and (= (sd-cfg cfg "mode") "count") (= (sd-cfg cfg "ctotal") "1"))
    "total"
    (sd-cfg cfg "mode"))
)

;; Split total over lines by length (largest remainder). lens: line lengths in
;; order. Returns one int per length; their sum is total (all 0 when the
;; lengths sum to 0). Leftovers go to the largest fractional shares; on a tie
;; the longer line, then the earlier one.
(defun sd-split-total (lens total / sum q b out items left i it L)
  (setq sum (apply '+ (cons 0.0 lens)))
  (if (or (< sum *sd-eps*) (null total) (< total 1))
    (mapcar '(lambda (x) 0) lens)
    (progn
      (setq i 0 left total)
      (foreach L lens
        (setq q     (/ (* total L) sum)
              b     (fix (+ q 1e-9))
              out   (cons b out)
              items (cons (list i (max 0.0 (- q b)) L) items)
              left  (- left b)
              i     (1+ i))
      )
      (setq out (reverse out))
      (setq items
        (vl-sort items
          '(lambda (a c)
             (cond ((> (abs (- (cadr a) (cadr c))) 1e-9) (> (cadr a) (cadr c)))
                   ((> (abs (- (caddr a) (caddr c))) *sd-eps*) (> (caddr a) (caddr c)))
                   (T (< (car a) (car c)))))))
      (foreach it items
        (if (> left 0)
          (setq out  (sd-list-inc out (car it))
                left (1- left)))
      )
      out)
  )
)

;; lst with the element at index k increased by 1
(defun sd-list-inc (lst k / i out x)
  (setq i 0)
  (foreach x lst
    (setq out (cons (if (= i k) (1+ x) x) out)
          i   (1+ i))
  )
  (reverse out)
)

;; Raw distances for one run, or nil when nothing fits.
;; mode "count" / "total": N given ("total" with N = 0 -> nil).
(defun sd-run-dists (L mode S N d0 / out i d)
  (cond
    ((< L *sd-eps*) nil)
    ((= mode "fixed")
     (if (> S *sd-eps*)
       (progn
         (setq d d0)
         (while (<= d (+ L *sd-eps*))
           (setq out (cons (min d L) out)
                 d   (+ d S))
         )
         (reverse out)
       )
     ))
    (T
     (if (= mode "max")
       (setq N (if (> S *sd-eps*) (max 1 (ct-ceil (- (/ L S) *sd-eps*))) 0)))
     (setq i 1)
     (while (<= i N)
       (setq out (cons (* (- i 0.5) (/ L N)) out)
             i   (1+ i))
     )
     (reverse out))
  )
)

;; Spacing actually used (for XDATA / CSV): L/N for max, count and total, S
;; for fixed, 0 when no positions (a "total" share of 0)
(defun sd-spacing-used (L mode n S)
  (cond ((= mode "fixed") S)
        ((< n 1) 0.0)
        (T (/ L n)))
)

;; Angle of the curve tangent at parameter par
(defun sd-tan-ang (e par / d)
  (setq d (vlax-curve-getFirstDeriv e par))
  (angle '(0.0 0.0) (list (car d) (cadr d)))
)

;; Smallest absolute difference of two angles (0..pi)
(defun sd-ang-diff (a b / d)
  (setq d (rem (abs (- a b)) (* 2.0 pi)))
  (if (> d pi) (- (* 2.0 pi) d) d)
)

;; Distances of the corners of a polyline: interior vertices where the
;; direction turns by more than 1 degree. A closed polyline has no ends, so
;; its start vertex counts too (at 0 and at L).
(defun sd-vertex-dists (e / ed endP closed i out a b)
  (setq ed (entget e))
  (if (= (cdr (assoc 0 ed)) "LWPOLYLINE")
    (progn
      (setq endP   (fix (+ (vlax-curve-getEndParam e) 0.5))
            closed (= 1 (logand 1 (cdr (assoc 70 ed))))
            i      1)
      (while (< i endP)
        (setq a (sd-tan-ang e (- i 0.001))
              b (sd-tan-ang e (+ i 0.001)))
        (if (> (sd-ang-diff a b) (/ pi 180.0))
          (setq out (cons (vlax-curve-getDistAtParam e i) out)))
        (setq i (1+ i))
      )
      (if (and closed (> endP 1))
        (progn
          (setq a (sd-tan-ang e (- endP 0.001))
                b (sd-tan-ang e 0.001))
          (if (> (sd-ang-diff a b) (/ pi 180.0))
            (setq out (append (list 0.0 (sd-curve-len e)) out)))
        ))
      (vl-sort out '<)
    )
  )
)

;; Slide positions away from corners. Returns (dists . slidCount).
(defun sd-apply-clearance (dists vdists c L / out slid d moved)
  (setq slid 0)
  (foreach d dists
    (setq moved nil)
    (if (> c *sd-eps*)
      (foreach v vdists
        (if (< (abs (- d v)) (- c *sd-eps*))
          (setq d     (max 0.0 (min L (if (>= d v) (+ v c) (- v c))))
                moved T)
        )
      )
    )
    (if moved (setq slid (1+ slid)))
    (setq out (cons d out))
  )
  (cons (reverse out) slid)
)

;; Drop positions within 1 drawing unit of the one before (sorted); on a
;; closed curve a position at L is the same point as one at 0.
;; Returns (dists . mergedCount).
(defun sd-merge-dists (dists L closed / out d merged)
  (setq merged 0)
  (foreach d (vl-sort dists '<)
    (if (or (and out (< (- d (car out)) 1.0))
            (and closed out (> d (- L 1.0)) (< (last out) 1.0)))
      (setq merged (1+ merged))
      (setq out (cons d out)))
  )
  (cons (reverse out) merged)
)

(defun sd-closed-p (e)
  (vlax-curve-isClosed e)
)

;; Distances for one curve with fallback, clearance and merging.
;; Returns (dists L nRaw slidCount fallbackFlag spacingUsed mergedCount) or
;; nil for a zero-length curve.
(defun sd-line-dists (e cfg / L mode raw fb cl n mg)
  (setq L    (sd-curve-len e)
        mode (sd-cfg cfg "mode"))
  (if (>= L *sd-eps*)
    (progn
      (setq raw (sd-run-dists L mode (sd-cfg cfg "spacing") (sd-cfg cfg "count") (sd-cfg cfg "start")))
      ;; a "total" share of 0 means no blocks on purpose: no fallback
      (if (and (null raw) (/= mode "total")) (setq raw (list (/ L 2.0)) fb T))
      (setq n  (length raw)
            cl (sd-apply-clearance raw (sd-vertex-dists e) (sd-cfg cfg "clear") L))
      (setq mg (sd-merge-dists (car cl) L (sd-closed-p e)))
      (list (car mg) L n (cdr cl) fb
            (if fb L (sd-spacing-used L mode n (sd-cfg cfg "spacing")))
            (cdr mg))
    )
  )
)

;; Side of the curve where wpt lies: 1 = left of the drawn direction, -1 = right
(defun sd-side-sign (e wpt / q par d cr)
  (setq q   (vlax-curve-getClosestPointTo e wpt)
        par (if q (vlax-curve-getParamAtPoint e q)))
  (if (and q (null par))
    (setq par (vlax-curve-getParamAtDist e (vlax-curve-getDistAtPoint e q))))
  (if par
    (progn
      (setq d  (vlax-curve-getFirstDeriv e par)
            cr (- (* (car d) (- (cadr wpt) (cadr q))) (* (cadr d) (- (car wpt) (car q)))))
      (if (>= cr 0.0) 1 -1))
    1)
)

;; Point and tangent angle at distance d: (point angle), or nil. At the curve
;; end round-off can make getPointAtDist return nil: use the end point.
(defun sd-at-dist (e d / p par)
  (setq p   (vlax-curve-getPointAtDist e d)
        par (if p (vlax-curve-getParamAtDist e d)))
  (if (or (null p) (null par))
    (if (>= d (- (sd-curve-len e) 1e-3))
      (setq p (vlax-curve-getEndPoint e) par (vlax-curve-getEndParam e))
      (setq p nil)))
  (if p (list p (sd-tan-ang e par)))
)

;; Normalize an angle to (-pi/2, pi/2]
(defun sd-upright (a)
  (setq a (rem a (* 2.0 pi)))
  (if (<= a (- pi)) (setq a (+ a (* 2.0 pi))))
  (if (> a pi) (setq a (- a (* 2.0 pi))))
  (cond ((> a (+ (/ pi 2.0) *sd-eps*)) (- a pi))
        ((<= a (- *sd-eps* (/ pi 2.0))) (+ a pi))
        (T a))
)

;; Poses for one curve: list of (point rotation xscale yscale sideCode)
;;   posMode "center" / "side" / "both"; sideSign from sd-side-sign (side mode)
;;   sideCode 0 centered, 1 first side, 2 second side
(defun sd-poses (e dists cfg sideSign / posMode off s xr o2 out d p ang r1 pl at)
  (setq posMode (sd-cfg cfg "pos")
        off     (sd-cfg cfg "offset")
        s       (sd-cfg cfg "scale")
        xr      (* (sd-cfg cfg "xrot") (/ pi 180.0))
        o2      (sd-cfg cfg "orient2"))
  (foreach d dists
    (setq at  (sd-at-dist e d)
          p   (car at)
          ang (cadr at))
    (cond
      ((null at) nil) ; position the curve can't resolve: skipped
      ((= posMode "center")
       (setq out (cons (list p (+ (sd-upright ang) xr) s s 0) out)))
      ((= posMode "side")
       ;; +Y away from the line: rotation = ang (left) or ang - pi (right)
       (setq pl  (polar p (+ ang (* sideSign (/ pi 2.0))) off)
             out (cons (list pl (+ (if (= sideSign 1) ang (- ang pi)) xr) s s 1) out)))
      (T
       ;; first side = left of the drawn direction
       (setq r1  (+ ang xr)
             out (cons (list (polar p (+ ang (/ pi 2.0)) off) r1 s s 1) out)
             pl  (polar p (- ang (/ pi 2.0)) off))
       (setq out
         (cons
           (cond
             ((= o2 "mirror") (list pl (- (* 2.0 ang) r1) s (- s) 2)) ; reflect across the line
             ((= o2 "same")   (list pl r1 s s 2))
             (T               (list pl (+ (- ang pi) xr) s s 2)))      ; rot180: +Y away
           out)))
    )
  )
  (reverse out)
)

(princ)
