;;; ==========================================================================
;;; SimpleDistribution/src/sd_net.lsp - "Start at the line ends": network layout
;;; ==========================================================================
;;; With ends "1" (max / count / total, not fixed) the selected lines are one
;;; network (Andrew 2026-12-16):
;;;   - Vertices: line ends within 1 unit of each other are one vertex. A line
;;;     end within 1 unit of another line's middle is a T: that line is cut
;;;     there. Lines crossing without an end touching are not joined.
;;;   - Degree 1 = free end, 2 = the run goes on (lines end to end, straight or
;;;     bent), 3+ = junction (T, or 3+ ends meeting).
;;;   - Stretch = run between two vertices that are not degree 2; a run with
;;;     only degree-2 vertices is closed (closed polyline, lines in a ring).
;;;   - Blocks are forced only on free ends (at the end offset). Each stretch is
;;;     laid out on its own: a block on each free end, equal gaps, half a gap
;;;     before a junction; junction to junction = half gaps both sides. Closed:
;;;     N equal gaps from the start (polyline start / first selected line's
;;;     start), end offset ignored.
;;;   - Max: fewest gaps that keep the spacing. Count: N per stretch, free-end
;;;     blocks included. Total: one block per free end first, the rest split by
;;;     length (largest remainder); a total below the free-end count is refused
;;;     (*sd-net-short* = free-end count, no plan).
;;;   - Corner clearance: polyline corners and bends between the lines of a run.
;;; Blocks still belong to the line they sit on (plan items per line).
;;; Stretch traversal tr: list of (lineIndex from to), line-local distances,
;;; from > to when the run goes against the line's direction.

(setq *sd-net-tol* 1.0
      *sd-net-short* nil)

(defun sd-xy-dist (p q)
  (distance (list (car p) (cadr p)) (list (car q) (cadr q)))
)

;; Vertex of point p: (id . vpts), vpts = list of (id . point), newest first
(defun sd-net-vertex (p vpts / hit v)
  (foreach v vpts
    (if (and (null hit) (< (sd-xy-dist p (cdr v)) *sd-net-tol*))
      (setq hit (car v))))
  (if hit
    (cons hit vpts)
    (cons (length vpts) (cons (cons (length vpts) p) vpts)))
)

;; XY bounding box ((minX minY) (maxX maxY)) of a curve, or nil
(defun sd-net-bbox (e / mn mx r)
  (setq r (vl-catch-all-apply 'vla-GetBoundingBox (list (vlax-ename->vla-object e) 'mn 'mx)))
  (if (not (vl-catch-all-error-p r))
    (list (vlax-safearray->list mn) (vlax-safearray->list mx)))
)

;; Point within 1 unit of a box (no box: T, test the curve itself)
(defun sd-net-in-bbox (p bb)
  (or (null bb)
      (and (<= (- (car (car bb)) *sd-net-tol*) (car p) (+ (car (cadr bb)) *sd-net-tol*))
           (<= (- (cadr (car bb)) *sd-net-tol*) (cadr p) (+ (cadr (cadr bb)) *sd-net-tol*))))
)

(defun sd-net-dist-at (e q / d)
  (setq d (vl-catch-all-apply 'vlax-curve-getDistAtPoint (list e q)))
  (if (and d (not (vl-catch-all-error-p d))) d)
)

;; Graph of the lines: (segs vertexCount), segs = list of (li a b va vb):
;; line index, line-local distances a < b, vertices at a and at b
(defun sd-net-graph (lns / vpts ends li e r v0 v1 bbs splits m vv pv q d segs cuts L prevD prevV c)
  (setq li 0)
  (foreach e lns
    (setq r    (sd-net-vertex (vlax-curve-getStartPoint e) vpts)
          v0   (car r)
          vpts (cdr r)
          r    (sd-net-vertex (vlax-curve-getEndPoint e) vpts)
          v1   (car r)
          vpts (cdr r)
          ends (cons (list v0 v1) ends))
  )
  (setq ends (reverse ends)
        bbs  (mapcar 'sd-net-bbox lns))
  ;; T-points: a vertex on another line's middle cuts that line
  (foreach vv vpts
    (setq pv (cdr vv) m 0)
    (foreach e lns
      (if (and (not (member (car vv) (nth m ends)))
               (sd-net-in-bbox pv (nth m bbs))
               (setq q (vlax-curve-getClosestPointTo e pv))
               (< (sd-xy-dist pv q) *sd-net-tol*)
               (setq d (sd-net-dist-at e q))
               (> d *sd-net-tol*)
               (< d (- (sd-curve-len e) *sd-net-tol*)))
        (setq splits (cons (list m d (car vv)) splits)))
      (setq m (1+ m))
    )
  )
  ;; segments of each line, cut at its T-points (a cut on top of the one
  ;; before it is skipped)
  (setq li 0)
  (foreach e lns
    (setq L     (sd-curve-len e)
          cuts  (vl-sort (vl-remove-if-not '(lambda (s) (= (car s) li)) splits)
                         '(lambda (x y) (< (cadr x) (cadr y))))
          prevD 0.0
          prevV (car (nth li ends)))
    (foreach c cuts
      (if (> (- (cadr c) prevD) *sd-net-tol*)
        (setq segs  (cons (list li prevD (cadr c) prevV (caddr c)) segs)
              prevD (cadr c)
              prevV (caddr c)))
    )
    (setq segs (cons (list li prevD L prevV (cadr (nth li ends))) segs)
          li   (1+ li))
  )
  (list (reverse segs) (length vpts))
)

;; Incidence: alist (vertex . list of (segIndex . end)), end 0 = a, 1 = b.
;; A vertex's degree is the length of its list.
(defun sd-net-adj (segs / adj si s)
  (setq si 0)
  (foreach s segs
    (setq adj (sd-net-push (sd-net-push adj (nth 3 s) (cons si 0)) (nth 4 s) (cons si 1))
          si  (1+ si))
  )
  adj
)

(defun sd-net-push (alist key val / old)
  (if (setq old (assoc key alist))
    (subst (cons key (append (cdr old) (list val))) old alist)
    (cons (list key val) alist))
)

(defun sd-net-deg (v adj) (length (cdr (assoc v adj))))

(defun sd-net-type (v adj) (if (= (sd-net-deg v adj) 1) "free" "junction"))

;; Walk from segment si entered at end k (0 = a, 1 = b) on through degree-2
;; vertices. Returns (tr endVertex vis).
(defun sd-net-walk (si k segs adj vis / tr seg nv nxt go x)
  (setq go T)
  (while go
    (setq seg (nth si segs)
          vis (cons si vis)
          tr  (cons (if (= k 0)
                      (list (car seg) (cadr seg) (caddr seg))
                      (list (car seg) (caddr seg) (cadr seg)))
                    tr)
          nv  (if (= k 0) (nth 4 seg) (nth 3 seg))
          nxt nil)
    (if (= (sd-net-deg nv adj) 2)
      (foreach x (cdr (assoc nv adj))
        (if (and (null nxt) (not (member (car x) vis))) (setq nxt x))))
    (if nxt
      (setq si (car nxt) k (cdr nxt))
      (setq go nil))
  )
  (list (reverse tr) nv vis)
)

(defun sd-net-tr-len (tr / n s)
  (setq n 0.0)
  (foreach s tr (setq n (+ n (abs (- (caddr s) (cadr s))))))
  n
)

;; Stretches: list of (tr type0 type1 closed L), type "free" / "junction"
;; ("loop" for closed). Open stretches first, from vertices in id order.
(defun sd-net-stretches (segs adj nV / vis out v inc r si s)
  (setq v 0)
  (while (< v nV)
    (if (/= (sd-net-deg v adj) 2)
      (foreach inc (cdr (assoc v adj))
        (if (not (member (car inc) vis))
          (setq r   (sd-net-walk (car inc) (cdr inc) segs adj vis)
                vis (caddr r)
                out (cons (list (car r) (sd-net-type v adj) (sd-net-type (cadr r) adj) nil (sd-net-tr-len (car r))) out)))))
    (setq v (1+ v))
  )
  ;; rings: only degree-2 vertices left, start at the first line's start
  (setq si 0)
  (foreach s segs
    (if (not (member si vis))
      (setq r   (sd-net-walk si 0 segs adj vis)
            vis (caddr r)
            out (cons (list (car r) "loop" "loop" T (sd-net-tr-len (car r))) out)))
    (setq si (1+ si))
  )
  (reverse out)
)

;; Distances along one stretch: (dists . spacingUsed). mode "max" / "count"
;; (N given: count, or the total share); e end offset at free ends.
(defun sd-net-layout (L t0 t1 closed mode S N e / span g i out sp flip)
  (if (= mode "max")
    (setq N (cond ((<= S *sd-eps*) 0)
                  (closed (max 1 (ct-ceil (- (/ L S) *sd-eps*))))
                  ((and (= t0 "free") (= t1 "free"))
                   (if (< (- L (* 2.0 e)) 1.0) 1
                     (1+ (max 1 (ct-ceil (- (/ (- L (* 2.0 e)) S) *sd-eps*))))))
                  ((or (= t0 "free") (= t1 "free"))
                   (if (< (- L e) 1.0) 1
                     (max 1 (ct-ceil (- (+ (/ (- L e) S) 0.5) *sd-eps*)))))
                  (T (max 1 (ct-ceil (- (/ L S) *sd-eps*)))))))
  (setq sp 0.0)
  (cond
    ((or (< L *sd-eps*) (null N) (< N 1)) nil)
    (closed
     (setq i 0 sp (/ L N))
     (while (< i N) (setq out (cons (* i sp) out) i (1+ i))))
    ((and (= t0 "free") (= t1 "free"))
     (setq span (- L (* 2.0 e)))
     (if (or (= N 1) (< span 1.0))
       (setq out (list (/ L 2.0)) sp L)
       (progn
         (setq i 0 sp (/ span (1- N)))
         (while (< i N) (setq out (cons (+ e (* i sp)) out) i (1+ i))))))
    ((or (= t0 "free") (= t1 "free"))
     ;; laid out from the free end, then flipped when the free end is at L
     (setq span (- L e) flip (= t1 "free"))
     (cond
       ((< span 1.0) (setq out (list (/ L 2.0)) sp L flip nil))
       ((= N 1) (setq out (list e) sp L))
       (T
        (setq i 0 g (/ span (- N 0.5)) sp g)
        (while (< i N) (setq out (cons (+ e (* i g)) out) i (1+ i)))))
     (if flip (setq out (mapcar '(lambda (d) (- L d)) out))))
    (T
     (setq i 1 sp (/ L N))
     (while (<= i N) (setq out (cons (* (- i 0.5) sp) out) i (1+ i))))
  )
  (cons (vl-sort out '<) sp)
)

;; Direction of travel at line-local d (sign 1 with the line, -1 against)
(defun sd-net-ang (e d sgn / at)
  (setq at (sd-at-dist e d))
  (if at (if (= sgn 1) (cadr at) (+ (cadr at) pi)))
)

;; Corner distances along a stretch: polyline corners inside its segments,
;; bends between its segments, and (closed) the bend at the start (also a
;; polyline drawn back to its start without being closed)
(defun sd-net-corners (tr closed lns / out acc seg e from to sgn len c a0 aEnd aStart eps)
  (setq acc 0.0 eps 1e-6)
  (foreach seg tr
    (setq e    (nth (car seg) lns)
          from (cadr seg)
          to   (caddr seg)
          sgn  (if (>= to from) 1 -1)
          len  (abs (- to from)))
    (foreach c (sd-vertex-dists e)
      (if (<= (- (min from to) eps) c (+ (max from to) eps))
        (setq out (cons (+ acc (abs (- c from))) out))))
    (setq aStart (sd-net-ang e (+ from (* sgn (min 0.001 (/ len 2.0)))) sgn))
    (if (null a0) (setq a0 aStart))
    (if (and aEnd aStart (> (sd-ang-diff aEnd aStart) (/ pi 180.0)))
      (setq out (cons acc out)))
    (setq aEnd (sd-net-ang e (- to (* sgn (min 0.001 (/ len 2.0)))) sgn)
          acc  (+ acc len))
  )
  (if (and closed a0 aEnd (> (sd-ang-diff aEnd a0) (/ pi 180.0)))
    (setq out (append (list 0.0 acc) out)))
  (vl-sort out '<)
)

;; (lineIndex . local distance) of stretch distance s
(defun sd-net-locate (tr s / acc out seg len)
  (setq acc 0.0)
  (foreach seg tr
    (setq len (abs (- (caddr seg) (cadr seg))))
    (if (and (null out) (<= s (+ acc len 1e-6)))
      ;; clamped to the segment: round-off must not step past a line end
      (setq out (cons (car seg)
                      (max (min (cadr seg) (caddr seg))
                           (min (max (cadr seg) (caddr seg))
                                (+ (cadr seg) (* (if (>= (caddr seg) (cadr seg)) 1.0 -1.0) (max 0.0 (- s acc)))))))))
    (setq acc (+ acc len))
  )
  (if (and (null out) tr)
    (setq out (cons (car (last tr)) (caddr (last tr)))))
  out
)

(defun sd-net-handles (tr lns / seen out s h)
  (foreach s tr
    (setq h (cdr (assoc 5 (entget (nth (car s) lns)))))
    (if (not (member h seen))
      (setq seen (cons h seen)
            out  (if out (strcat out "," h) h))))
  out
)

;; Network plan: items like sd-make-plan, one per non-zero line in order.
;; A total below the free-end count: *sd-net-short* = free-end count, nil.
(defun sd-net-plan (lines cfg sidePt / lns g segs adj sts mode lmode sp0 eo cnt free freeN
                                       shares st lay corners cl mg s loc perLine lineSp
                                       li out dists sgn sp seg len best junc loops it e)
  (setq *sd-net-short* nil)
  (foreach e lines
    (if (>= (sd-curve-len e) *sd-eps*)
      (setq lns (cons e lns))
      (sd-log-event "WARN" "sd_line_skipped"
        (list (cons "handle" (sd-log-handle e)) (cons "reason" "zero_length"))))
  )
  (setq lns  (reverse lns)
        g    (sd-net-graph lns)
        segs (car g)
        adj  (sd-net-adj segs)
        sts  (sd-net-stretches segs adj (cadr g))
        mode (sd-mode-word cfg)
        sp0  (sd-cfg cfg "spacing")
        eo   (sd-cfg cfg "endoff")
        cnt  (sd-cfg cfg "count")
        free (mapcar '(lambda (st) (+ (if (= (nth 1 st) "free") 1 0) (if (= (nth 2 st) "free") 1 0))) sts)
        freeN (apply '+ (cons 0 free))
        junc 0
        loops 0)
  (foreach it adj (if (> (length (cdr it)) 2) (setq junc (1+ junc))))
  (foreach st sts (if (nth 3 st) (setq loops (1+ loops))))
  (sd-log-event "INFO" "sd_network"
    (list (cons "lines" (length lns)) (cons "stretches" (length sts))
          (cons "free_ends" freeN) (cons "junctions" junc) (cons "loops" loops)))
  (if (and (= mode "total") (< cnt freeN))
    (progn (setq *sd-net-short* freeN) nil)
    (progn
      (if (= mode "total")
        (setq shares (mapcar '+ free (sd-split-total (mapcar '(lambda (st) (nth 4 st)) sts) (- cnt freeN)))))
      (setq lmode (if (= mode "max") "max" "count"))
      (foreach st sts
        (setq lay     (sd-net-layout (nth 4 st) (nth 1 st) (nth 2 st) (nth 3 st) lmode sp0
                                     (if shares (car shares) cnt) eo)
              shares  (cdr shares)
              corners (sd-net-corners (car st) (nth 3 st) lns)
              cl      (sd-apply-clearance (car lay) corners (sd-cfg cfg "clear") (nth 4 st))
              mg      (sd-merge-dists (car cl) (nth 4 st) (nth 3 st)))
        (sd-log-event "INFO" "sd_stretch"
          (list (cons "lines"   (sd-net-handles (car st) lns))
                (cons "length"  (nth 4 st))
                (cons "ends"    (cond ((nth 3 st) "closed")
                                      ((= (nth 1 st) (nth 2 st)) (strcat (nth 1 st) "-" (nth 2 st)))
                                      (T "free-junction")))
                (cons "n"       (length (car lay)))
                (cons "slid"    (cdr cl))
                (cons "merged"  (cdr mg))
                (cons "spacing" (cdr lay))))
        (foreach s (car mg)
          (setq loc     (sd-net-locate (car st) s)
                perLine (sd-net-push perLine (car loc) (cdr loc))))
        ;; a line's spacing: the stretch holding most of it
        (foreach seg (car st)
          (setq len  (abs (- (caddr seg) (cadr seg)))
                best (assoc (car seg) lineSp))
          (if (or (null best) (> len (cadr best)))
            (setq lineSp (cons (list (car seg) len (cdr lay))
                               (if best (vl-remove best lineSp) lineSp)))))
      )
      (setq li 0)
      (foreach e lns
        (setq dists (vl-sort (cdr (assoc li perLine)) '<)
              sgn   (if (and sidePt (= (sd-cfg cfg "pos") "side")) (sd-side-sign e sidePt) 1)
              sp    (caddr (assoc li lineSp))
              out   (cons (list e (cdr (assoc 5 (entget e))) (cdr (assoc 8 (entget e)))
                                (sd-curve-len e) (length dists) 0 nil (if sp sp 0.0) 0
                                (sd-poses e dists cfg sgn))
                          out)
              li    (1+ li))
      )
      (reverse out)))
)

(princ)
