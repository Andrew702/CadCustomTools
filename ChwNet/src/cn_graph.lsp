;;; ==========================================================================
;;; ChwNet/src/cn_graph.lsp - Pipe network graph from single-line pipes
;;; ==========================================================================
;;; Reads LINE / LWPOLYLINE on one pipe layer (model space) and builds an
;;; in-memory graph. Drawing geometry is never modified.
;;;   1. Endpoints within *cn-snap-tol* are one node.
;;;   2. An endpoint on another segment's interior is a tee (segment split).
;;;   3. Gap bridging (gapTol): two open ends facing each other (pipe broken
;;;      at an inline symbol) are joined by a virtual edge; an open end near
;;;      another segment becomes a tee through a virtual edge.
;;;   4. Remaining open ends are leaves (terminal branches) or dangling pipe.
;;; Points are 2D WCS (x y). Edge = (nodeA nodeB length handle virtualFlag).

;; Escape wildcard characters for an ssget layer filter
(defun cn-wc-escape (s / i ch out)
  (setq i 1 out "")
  (while (<= i (strlen s))
    (setq ch (substr s i 1))
    (if (vl-string-search ch "#@.*?~[]-,`")
      (setq out (strcat out "`" ch))
      (setq out (strcat out ch))
    )
    (setq i (1+ i))
  )
  out
)

(defun cn-pt2 (p) (list (float (car p)) (float (cadr p))))

(defun cn-add-seg (out a b h)
  (setq a (cn-pt2 a) b (cn-pt2 b))
  (if (> (distance a b) 1e-6) (cons (list a b h) out) out)
)

;; Segments of one LINE / LWPOLYLINE (arcs as chords), prepended to out
;; (reversed order; callers reverse once)
(defun cn-ent-segs (e out / ed pts elev)
  (setq ed (entget e))
  (cond
    ((= (cdr (assoc 0 ed)) "LINE")
     (setq out (cn-add-seg out (cdr (assoc 10 ed)) (cdr (assoc 11 ed)) (cdr (assoc 5 ed)))))
    ((= (cdr (assoc 0 ed)) "LWPOLYLINE")
     (setq elev (if (assoc 38 ed) (cdr (assoc 38 ed)) 0.0))
     (foreach g ed
       (if (= (car g) 10)
         ;; LWPOLYLINE vertices are OCS: convert to WCS
         (setq pts (cons (trans (list (cadr g) (caddr g) elev) e 0) pts))
       )
     )
     (setq pts (reverse pts))
     (if (and pts (= 1 (logand 1 (cdr (assoc 70 ed)))))
       (setq pts (append pts (list (car pts))))
     )
     (while (cdr pts)
       (setq out (cn-add-seg out (car pts) (cadr pts) (cdr (assoc 5 ed)))
             pts (cdr pts))
     ))
  )
  out
)

;; Segments on layer in model space: list of (p1 p2 handle)
(defun cn-collect-segs (layer / ss i out)
  (setq ss (ssget "_X" (list '(-4 . "<OR") '(0 . "LINE") '(0 . "LWPOLYLINE") '(-4 . "OR>")
                             (cons 8 (cn-wc-escape layer)) '(410 . "Model")))
        i  0)
  (if ss
    (repeat (sslength ss)
      ;; ChwNet markers (CHWNET_MARK) are never pipe, whatever their layer
      (if (not (assoc -3 (entget (ssname ss i) '("CHWNET_MARK"))))
        (setq out (cn-ent-segs (ssname ss i) out)))
      (setq i (1+ i))
    )
  )
  (reverse out)
)

;; Closest point on segment a-b to p: (t foot), t clamped to 0..1
(defun cn-foot (p a b / dx dy l2 tt)
  (setq dx (- (car b) (car a))
        dy (- (cadr b) (cadr a))
        l2 (+ (* dx dx) (* dy dy)))
  (if (< l2 1e-12)
    (list 0.0 a)
    (progn
      (setq tt (/ (+ (* (- (car p) (car a)) dx) (* (- (cadr p) (cadr a)) dy)) l2)
            tt (max 0.0 (min 1.0 tt)))
      (list tt (list (+ (car a) (* tt dx)) (+ (cadr a) (* tt dy))))
    )
  )
)

;; Cluster points within tol (sweep over x). Returns (ids . count):
;; ids = cluster id per point, in input order.
(defun cn-cluster (pts tol / sorted k rest cur q ids cid assigned)
  ;; sorted: (x y index) by x, so the sweep never calls nth
  (setq k 0)
  (foreach p pts
    (setq sorted (cons (list (float (car p)) (float (cadr p)) k) sorted) k (1+ k))
  )
  (setq sorted (mapcar '(lambda (i) (nth i sorted))
                       (vl-sort-i sorted '(lambda (a b) (< (car a) (car b)))))
        rest   sorted
        cid    0)
  (while rest
    (setq cur (car rest))
    (if (not (member (caddr cur) assigned))
      (progn
        (setq ids      (cons (cons (caddr cur) cid) ids)
              assigned (cons (caddr cur) assigned)
              q        (cdr rest))
        (while (and q (<= (- (car (car q)) (car cur)) tol))
          (if (and (not (member (caddr (car q)) assigned))
                   (<= (distance (list (car cur) (cadr cur)) (list (car (car q)) (cadr (car q)))) tol))
            (setq ids      (cons (cons (caddr (car q)) cid) ids)
                  assigned (cons (caddr (car q)) assigned))
          )
          (setq q (cdr q))
        )
        (setq cid (1+ cid))
      )
    )
    (setq rest (cdr rest))
  )
  ;; (index . cid) pairs have unique index, so vl-sort drops nothing
  (cons (mapcar 'cdr (vl-sort ids '(lambda (a b) (< (car a) (car b))))) cid)
)

;; Unit direction of an open end: from the segment's other end toward this end
(defun cn-end-dir (seg endFlag / a b d)
  (if (= endFlag 0) (setq a (cadr seg) b (car seg)) (setq a (car seg) b (cadr seg)))
  (setq d (distance a b))
  (list (/ (- (car b) (car a)) d) (/ (- (cadr b) (cadr a)) d))
)

;; Cosine of the angle between unit direction dir and the vector p->q
(defun cn-cos-to (dir p q / d)
  (setq d (distance p q))
  (if (< d 1e-9)
    1.0
    (/ (+ (* (car dir) (- (car q) (car p))) (* (cadr dir) (- (cadr q) (cadr p)))) d)
  )
)

;; Cheap reject: p farther than tol from the segment's bounding box (bb = minx miny maxx maxy)
(defun cn-bb-near-p (p bb tol)
  (and (>= (car p) (- (car bb) tol)) (<= (car p) (+ (caddr bb) tol))
       (>= (cadr p) (- (cadr bb) tol)) (<= (cadr p) (+ (cadddr bb) tol)))
)

;; Group 0..count-1 ids: list (index = cluster id) of member indices
(defun cn-group-ids (ids count / ord out grp c)
  ;; sort unique (id . index) pairs so no sort implementation can drop equal ids
  (setq c 0)
  (foreach x ids (setq ord (cons (cons x c) ord) c (1+ c)))
  (setq ord (mapcar 'cdr (vl-sort ord '(lambda (a b) (if (= (car a) (car b)) (< (cdr a) (cdr b)) (< (car a) (car b))))))
        c   0)
  (repeat count
    (setq grp nil)
    (while (and ord (= (nth (car ord) ids) c))
      (setq grp (cons (car ord) grp) ord (cdr ord))
    )
    (setq out (cons (reverse grp) out) c (1+ c))
  )
  (reverse out)
)

;; Build the graph. Returns
;;   (nodes edges stats)
;;   nodes: list of (x y), index = node id
;;   edges: list of (nA nB len handle virtual)
;;   stats: alist for the log
;; Gap bridging only joins open ends that face their target (within ~15 deg for
;; end-to-end, ~30 deg for end-to-pipe) and never onto a segment that shares a
;; node with the end's own segment, so short end stubs and terminal ends stay leaves.
(defun cn-build-graph (segs snapTol gapTol / ends endPts bbs sbs ids2 cl ids nCl groups segsIn
                         p k j sg ft free splits teeCnt cands used bridges pairCnt teeGapCnt
                         dangling best d dirA dirB ownSeg otherCid edges ts tsorted pa pb
                         allPts nodeCl nodeIds nodes n i nA nB out nodeAl seen key dupCnt
                         cosPair cosTee)
  (setq cosPair (cos (/ pi 12.0))   ; 15 deg
        cosTee  (cos (/ pi 6.0)))   ; 30 deg
  ;; 1. endpoints (segIdx endFlag point); endpoint of segment j, end f = index 2j+f
  (setq k 0)
  (foreach sg segs
    (setq ends (cons (list k 1 (cadr sg)) (cons (list k 0 (car sg)) ends))
          bbs  (cons (list (min (car (car sg)) (car (cadr sg))) (min (cadr (car sg)) (cadr (cadr sg)))
                           (max (car (car sg)) (car (cadr sg))) (max (cadr (car sg)) (cadr (cadr sg))))
                     bbs)
          k    (1+ k))
  )
  (setq ends   (reverse ends)
        bbs    (reverse bbs)
        endPts (mapcar 'caddr ends)
        cl     (cn-cluster endPts snapTol)
        ids    (car cl)
        nCl    (cdr cl)
        groups (cn-group-ids ids nCl)
        teeCnt 0
        k      0)
  ;; per segment: (seg bbox cidStart cidEnd), walked in parallel with the index
  (setq ids2 ids)
  (foreach sg segs
    (setq sbs  (cons (list sg (nth k bbs) (car ids2) (cadr ids2)) sbs)
          ids2 (cddr ids2)
          k    (1+ k))
  )
  (setq sbs (reverse sbs))

  ;; 2. every endpoint cluster (also crosses: 2+ branch ends meeting on a
  ;;    header's interior) is tested against the interior of every segment
  ;;    that doesn't own one of its endpoints
  (foreach members groups
    (setq p      (caddr (nth (car members) ends))
          segsIn (mapcar '(lambda (m) (car (nth m ends))) members)
          ft     nil
          j      0)
    (foreach sb sbs
      (if (and (not (member j segsIn)) (cn-bb-near-p p (cadr sb) snapTol))
        (progn
          (setq sg   (car sb)
                best (cn-foot p (car sg) (cadr sg)))
          (if (and (<= (distance p (cadr best)) snapTol)
                   (> (car best) 1e-9) (< (car best) (- 1.0 1e-9)))
            (setq splits (cons (cons j (car best)) splits) ft T)
          )
        )
      )
      (setq j (1+ j))
    )
    (cond
      (ft (setq teeCnt (1+ teeCnt)))
      ((= (length members) 1) (setq free (cons (nth (car members) ends) free)))
    )
  )
  (setq free (reverse free))

  ;; 3a. bridge open ends facing each other on one line (pipe broken at an
  ;;     inline symbol); nearest pairs first
  (setq i 0)
  (foreach a free
    (setq j 0
          dirA (cn-end-dir (nth (car a) segs) (cadr a)))
    (foreach b free
      (if (and (< i j) (/= (car a) (car b))
               (<= (setq d (distance (caddr a) (caddr b))) gapTol))
        (progn
          (setq dirB (cn-end-dir (nth (car b) segs) (cadr b)))
          (if (and (>= (cn-cos-to dirA (caddr a) (caddr b)) cosPair)
                   (>= (cn-cos-to dirB (caddr b) (caddr a)) cosPair))
            (setq cands (cons (list d i j) cands))
          )
        )
      )
      (setq j (1+ j))
    )
    (setq i (1+ i))
  )
  (setq cands   (mapcar '(lambda (x) (nth x cands))
                        (vl-sort-i cands '(lambda (x y) (< (car x) (car y)))))
        pairCnt 0)
  (foreach c cands
    (if (and (not (member (cadr c) used)) (not (member (caddr c) used)))
      (setq used    (cons (cadr c) (cons (caddr c) used))
            bridges (cons (list (caddr (nth (cadr c) free)) (caddr (nth (caddr c) free))) bridges)
            pairCnt (1+ pairCnt))
    )
  )

  ;; 3b. remaining open ends pointing at a nearby pipe -> tee through a virtual
  ;;     edge. Segments touching the end's own segment are skipped.
  (setq i 0 teeGapCnt 0 dangling 0)
  (foreach a free
    (if (not (member i used))
      (progn
        (setq ownSeg   (car a)
              otherCid (nth (+ (* 2 ownSeg) (- 1 (cadr a))) ids)
              dirA     (cn-end-dir (nth ownSeg segs) (cadr a))
              j        0
              best     nil)
        (foreach sb sbs
          (if (and (/= j ownSeg)
                   (/= (caddr sb) otherCid)
                   (/= (cadddr sb) otherCid)
                   (cn-bb-near-p (caddr a) (cadr sb) gapTol))
            (progn
              (setq sg (car sb)
                    ft (cn-foot (caddr a) (car sg) (cadr sg))
                    d  (distance (caddr a) (cadr ft)))
              (if (and (<= d gapTol)
                       (>= (cn-cos-to dirA (caddr a) (cadr ft)) cosTee)
                       (or (null best) (< d (car best))))
                (setq best (list d j (car ft) (cadr ft)))
              )
            )
          )
          (setq j (1+ j))
        )
        (if best
          (progn
            (if (and (> (caddr best) 1e-9) (< (caddr best) (- 1.0 1e-9)))
              (setq splits (cons (cons (cadr best) (caddr best)) splits))
            )
            (setq bridges   (cons (list (caddr a) (cadddr best)) bridges)
                  teeGapCnt (1+ teeGapCnt))
          )
          (setq dangling (1+ dangling))
        )
      )
    )
    (setq i (1+ i))
  )

  ;; 4. split segments at tee points -> real edges
  (setq j 0)
  (foreach sg segs
    (setq ts nil)
    (foreach s splits (if (= (car s) j) (setq ts (cons (cdr s) ts))))
    (setq tsorted (vl-sort (append (list 0.0 1.0) ts) '<) pa nil)
    (foreach tt tsorted
      (setq pb (list (+ (car (car sg)) (* tt (- (car (cadr sg)) (car (car sg)))))
                     (+ (cadr (car sg)) (* tt (- (cadr (cadr sg)) (cadr (car sg)))))))
      (if (and pa (> (distance pa pb) 1e-6))
        (setq edges (cons (list pa pb (caddr sg) nil) edges))
      )
      (setq pa pb)
    )
    (setq j (1+ j))
  )
  (foreach br bridges
    (if (> (distance (car br) (cadr br)) 1e-6)
      (setq edges (cons (list (car br) (cadr br) nil T) edges))
    )
  )
  (setq edges (reverse edges))

  ;; 5. nodes = clusters of edge endpoints
  (foreach ed edges (setq allPts (cons (cadr ed) (cons (car ed) allPts))))
  (setq allPts  (reverse allPts)
        nodeCl  (cn-cluster allPts snapTol)
        nodeIds (car nodeCl)
        n       (cdr nodeCl)
        i       0)
  (foreach q allPts
    (if (not (assoc (nth i nodeIds) nodeAl))
      (setq nodeAl (cons (cons (nth i nodeIds) q) nodeAl))
    )
    (setq i (1+ i))
  )
  (setq i 0)
  (repeat n
    (setq nodes (cons (cdr (assoc i nodeAl)) nodes) i (1+ i))
  )
  ;; edges; a pipe drawn twice (parallel edge between the same nodes) is dropped
  (setq nodes (reverse nodes) i 0 dupCnt 0)
  (foreach ed edges
    (setq nA  (nth (* 2 i) nodeIds)
          nB  (nth (1+ (* 2 i)) nodeIds)
          key (strcat (itoa (min nA nB)) "," (itoa (max nA nB))))
    (cond
      ((= nA nB) nil)
      ((member key seen) (setq dupCnt (1+ dupCnt)))
      (T
       (setq seen (cons key seen)
             out  (cons (list nA nB (distance (car ed) (cadr ed)) (caddr ed) (cadddr ed)) out)))
    )
    (setq i (1+ i))
  )
  (list nodes
        (reverse out)
        (list (cons "segments"      (length segs))
              (cons "tees"          teeCnt)
              (cons "bridged_pairs" pairCnt)
              (cons "bridged_tees"  teeGapCnt)
              (cons "open_ends"     dangling)
              (cons "duplicates"    dupCnt)
              (cons "edges"         (length out))
              (cons "nodes"         n)))
)

;; Adjacency per node: list (index = node) of ((edgeIdx . otherNode) ...)
(defun cn-adjacency (n edges / items k ord out cur grp node)
  (setq k 0)
  (foreach e edges
    (setq items (cons (list (car e) k (cadr e)) (cons (list (cadr e) k (car e)) items))
          k     (1+ k))
  )
  (setq ord  (mapcar '(lambda (i) (nth i items))
                     (vl-sort-i items '(lambda (a b) (< (car a) (car b)))))
        node 0)
  (repeat n
    (setq grp nil)
    (while (and ord (= (car (car ord)) node))
      (setq grp (cons (cons (cadr (car ord)) (caddr (car ord))) grp)
            ord (cdr ord))
    )
    (setq out  (cons (reverse grp) out)
          node (1+ node))
  )
  (reverse out)
)

;; Nearest node to pt: (nodeIdx . distance), or nil when there are no nodes
(defun cn-nearest-node (nodes pt / i best d)
  (setq i 0 pt (cn-pt2 pt))
  (foreach p nodes
    (setq d (distance p pt))
    (if (or (null best) (< d (cdr best))) (setq best (cons i d)))
    (setq i (1+ i))
  )
  best
)

;; Breadth-first tree from root. Returns (order parents loops)
;;   order:   reached nodes in BFS order (root first)
;;   parents: alist (node parentNode edgeIdx)
;;   loops:   edge indices closing a loop (not in the tree)
(defun cn-tree (adj root / queue visited order parents loops u pe nb)
  (setq queue (list root) visited (list root))
  (while queue
    (setq u     (car queue)
          queue (cdr queue)
          order (cons u order)
          pe    (caddr (assoc u parents)))
    (foreach nb (nth u adj)
      (cond
        ((and pe (= (car nb) pe)) nil)          ; the edge we came in on
        ((member (cdr nb) visited)
         (if (not (member (car nb) loops)) (setq loops (cons (car nb) loops)))
        )
        (T
         (setq visited (cons (cdr nb) visited)
               parents (cons (list (cdr nb) u (car nb)) parents)
               queue   (append queue (list (cdr nb))))
        )
      )
    )
  )
  ;; a loop edge is seen from both ends; keep each once
  (list (reverse order) parents loops)
)

(princ)
