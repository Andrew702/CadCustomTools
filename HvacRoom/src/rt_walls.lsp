;;; ==========================================================================
;;; src/rt_walls.lsp - Exterior Wall Areas by Compass Exposure (Carrier HAP)
;;; ==========================================================================
;;
;; Each edge of the room boundary polyline faces one of 8 compass sectors
;; (N NE E SE S SW W NW, 45 deg each) relative to the drawing North. Edges
;; shorter than *rt-wall-min-edge* (m) are ignored as irregularities. The user
;; clicks the exterior edges; their lengths (m) x *rt-wall-height* (m) are
;; summed per sector.
;;
;; Walls value used everywhere (XDATA, export, logs):
;;   (heightM areaN areaNE areaE areaSE areaS areaSW areaW areaNW)
;;
;; North is the WCS angle (radians) of the north direction, stored in the
;; drawing with vlax-ldata ("CT_HVACROOM" / "north_angle").

(setq *rt-sector-names* '("N" "NE" "E" "SE" "S" "SW" "W" "NW"))

;; --------------------------------------------------------------------------
;; North
;; --------------------------------------------------------------------------

;; North angle (WCS radians) saved in this drawing, or nil
(defun rt-north-get (/ v)
  (setq v (vl-catch-all-apply 'vlax-ldata-get (list "CT_HVACROOM" "north_angle")))
  (cond
    ((and (not (vl-catch-all-error-p v)) (numberp v)) (float v))
    ;; Fallback only for this same drawing (in case ldata isn't available)
    ((and (listp *rt-north-ang*)
          (= (car *rt-north-ang*) (strcat (getvar "DWGPREFIX") (getvar "DWGNAME"))))
     (cadr *rt-north-ang*)
    )
    (T nil)
  )
)

;; Save North in the drawing (and in the session as a fallback)
(defun rt-north-set (ang)
  (setq *rt-north-ang* (list (strcat (getvar "DWGPREFIX") (getvar "DWGNAME")) (float ang)))
  (vl-catch-all-apply 'vlax-ldata-put (list "CT_HVACROOM" "north_angle" (float ang)))
  ang
)

;; North for display: "90.00 deg from +X (CCW)" or "not set"
(defun rt-north-text (/ ang)
  (if (setq ang (rt-north-get))
    (strcat (rtos (* ang (/ 180.0 pi)) 2 2) " deg from +X (CCW)")
    "not set"
  )
)

;; Prompt for two points along the north arrow (tail, then head).
;; Returns the new angle, or nil if cancelled with Enter.
(defun rt-pick-north (/ p1 p2 w1 w2 ang)
  (while (and (setq p1 (getpoint "\nNorth arrow: pick the tail point: "))
              (setq p2 (getpoint p1 "\nNorth arrow: pick the head (North) point: "))
              (< (distance p1 p2) 1e-9))
    (princ "\nThe two points are the same. Pick the tail and the head of the arrow.")
  )
  (if (and p1 p2)
    (progn
      (setq w1  (trans p1 1 0)
            w2  (trans p2 1 0)
            ang (angle w1 w2)
      )
      (rt-north-set ang)
      (rt-log-event "INFO" "NORTH_SET"
        (list
          (cons "p1"        (list (car w1) (cadr w1)))
          (cons "p2"        (list (car w2) (cadr w2)))
          (cons "angle_deg" (* ang (/ 180.0 pi)))
        )
      )
      (princ (strcat "\nNorth set: " (rt-north-text)))
      ang
    )
    nil
  )
)

;; North, asking for it once when it isn't set yet
(defun rt-north-ensure (/ ang)
  (if (setq ang (rt-north-get))
    ang
    (progn
      (princ "\nNorth is not set for this drawing.")
      (rt-pick-north)
    )
  )
)

;; --------------------------------------------------------------------------
;; Geometry
;; --------------------------------------------------------------------------

;; WCS 2D vertices of an LWPOLYLINE or 2D POLYLINE (arcs taken as chords),
;; closing duplicate removed. nil for other entities or < 3 vertices.
(defun rt-poly-verts (ent / ed typ nrm elev pts e vd)
  (setq ed  (entget ent)
        typ (cdr (assoc 0 ed))
        nrm (cdr (assoc 210 ed))
  )
  (if (null nrm) (setq nrm '(0.0 0.0 1.0)))
  (cond
    ((= typ "LWPOLYLINE")
     (setq elev (cdr (assoc 38 ed)))
     (if (null elev) (setq elev 0.0))
     (foreach d ed
       (if (= (car d) 10)
         (setq pts (cons (trans (list (cadr d) (caddr d) elev) nrm 0) pts))
       )
     )
    )
    ;; 2D heavy polyline only (not 3D poly 8, polyface 64 or mesh 16)
    ((and (= typ "POLYLINE")
          (= 0 (logand (cdr (assoc 70 ed)) (+ 8 16 64))))
     (setq e (entnext ent))
     (while (and e (= (cdr (assoc 0 (setq vd (entget e)))) "VERTEX"))
       ;; skip spline frame control points (flag 16)
       (if (= 0 (logand (cdr (assoc 70 vd)) 16))
         (setq pts (cons (trans (cdr (assoc 10 vd)) nrm 0) pts))
       )
       (setq e (entnext e))
     )
    )
  )
  (setq pts (reverse pts))
  (if (and (> (length pts) 2) (< (distance (car pts) (last pts)) 1e-9))
    (setq pts (reverse (cdr (reverse pts))))
  )
  (if (>= (length pts) 3)
    (mapcar '(lambda (p) (list (car p) (cadr p))) pts)
    nil
  )
)

;; Shoelace signed area (> 0 = counter-clockwise)
(defun rt-poly-signed-area (pts / s nxt)
  (setq s   0.0
        nxt (append (cdr pts) (list (car pts)))
  )
  (mapcar
    '(lambda (p q)
       (setq s (+ s (- (* (car p) (cadr q)) (* (car q) (cadr p)))))
     )
    pts nxt
  )
  (/ s 2.0)
)

;; Clockwise bearing from North (degrees, 0..360) of WCS direction dirAng
(defun rt-bearing-deg (northAng dirAng / b)
  (setq b (- northAng dirAng))
  (while (< b 0.0)          (setq b (+ b (* 2.0 pi))))
  (while (>= b (* 2.0 pi))  (setq b (- b (* 2.0 pi))))
  (* b (/ 180.0 pi))
)

;; Sector index 0..7 (N NE E SE S SW W NW) for a bearing in degrees
(defun rt-sector-idx (bearingDeg)
  (rem (fix (/ (+ bearingDeg 22.5) 45.0)) 8)
)

(defun rt-sector-name (idx) (nth idx *rt-sector-names*))

;; Edges of the polygon as (p1 p2 lenM sectorIdx), p1/p2 WCS 2D.
;; The polygon is made counter-clockwise so the outward normal of edge
;; p->q is (dy, -dx). Zero-length edges are dropped.
(defun rt-poly-edges (pts lenFactor northAng / nxt out dx dy)
  (if (< (rt-poly-signed-area pts) 0.0)
    (setq pts (reverse pts))
  )
  (setq nxt (append (cdr pts) (list (car pts))))
  (mapcar
    '(lambda (p q)
       (if (> (distance p q) 1e-9)
         (setq dx  (- (car q) (car p))
               dy  (- (cadr q) (cadr p))
               out (cons (list p q
                               (* (distance p q) lenFactor)
                               (rt-sector-idx
                                 (rt-bearing-deg northAng (angle '(0.0 0.0) (list dy (- dx))))))
                         out)
         )
       )
     )
    pts nxt
  )
  (reverse out)
)

;; Shortest distance from point p to segment a-b (2D)
(defun rt-seg-dist (p a b / dx dy l2 u)
  (setq dx (- (car b) (car a))
        dy (- (cadr b) (cadr a))
        l2 (+ (* dx dx) (* dy dy))
  )
  (if (< l2 1e-18)
    (distance (list (car p) (cadr p)) a)
    (progn
      (setq u (/ (+ (* (- (car p) (car a)) dx) (* (- (cadr p) (cadr a)) dy)) l2))
      (setq u (max 0.0 (min 1.0 u)))
      (distance (list (car p) (cadr p))
                (list (+ (car a) (* u dx)) (+ (cadr a) (* u dy))))
    )
  )
)

;; Index of the edge nearest to WCS point p
(defun rt-nearest-edge (edges p / i best bestD d)
  (setq i 0)
  (foreach e edges
    (setq d (rt-seg-dist p (nth 0 e) (nth 1 e)))
    (if (or (null bestD) (< d bestD))
      (setq bestD d
            best  i
      )
    )
    (setq i (1+ i))
  )
  best
)

;; --------------------------------------------------------------------------
;; Exterior edge picking
;; --------------------------------------------------------------------------

;; Temporary vectors: eligible edges yellow, selected edges red (highlighted).
;; bndEnt (room boundary, may be nil) is re-highlighted after the full redraw.
(defun rt-draw-edges (edges sel bndEnt / i)
  (redraw)
  (if (and bndEnt (entget bndEnt)) (redraw bndEnt 3))
  (setq i 0)
  (foreach e edges
    (grdraw (trans (list (car (nth 0 e)) (cadr (nth 0 e)) 0.0) 0 1)
            (trans (list (car (nth 1 e)) (cadr (nth 1 e)) 0.0) 0 1)
            (if (member i sel) 1 2)
            (if (member i sel) 1 0))
    (setq i (1+ i))
  )
)

;; Let the user click exterior edges. Clicking toggles the nearest edge.
;; Enter = done (no picks = interior room). Returns list of edge indices.
;; Running osnaps are suspended (a snap onto a shared corner would pick the
;; wrong edge); *rt-wall-osm* holds the saved OSMODE so c:HVACROOM's *error*
;; can restore it on Esc.
(defun rt-pick-exterior-edges (edges bndEnt / sel hist done inp idx i all)
  (setq sel           nil
        hist          nil
        done          nil
        *rt-wall-osm* (getvar "OSMODE")
  )
  (setvar "OSMODE" (logior *rt-wall-osm* 16384))
  (rt-draw-edges edges sel bndEnt)
  (while (not done)
    (initget "All Undo")
    (setq inp (getpoint (strcat "\nClick exterior walls (" (itoa (length sel)) "/"
                                (itoa (length edges)) " selected) [All/Undo] <Done>: ")))
    (cond
      ((null inp) (setq done T))
      ((= inp "All")
       (setq hist (cons sel hist)
             all  nil
             i    0
       )
       (repeat (length edges)
         (setq all (cons i all)
               i   (1+ i)
         )
       )
       (setq sel (reverse all))
      )
      ((= inp "Undo")
       (if hist
         (setq sel  (car hist)
               hist (cdr hist)
         )
         (princ "\nNothing to undo.")
       )
      )
      ((listp inp)
       (if (setq idx (rt-nearest-edge edges (trans inp 1 0)))
         (setq hist (cons sel hist)
               sel  (if (member idx sel) (vl-remove idx sel) (cons idx sel))
         )
       )
      )
    )
    (rt-draw-edges edges sel bndEnt)
  )
  (setvar "OSMODE" *rt-wall-osm*)
  (setq *rt-wall-osm* nil)
  (redraw)
  (if (and bndEnt (entget bndEnt)) (redraw bndEnt 3))
  sel
)

;; --------------------------------------------------------------------------
;; Wall areas
;; --------------------------------------------------------------------------

;; (heightM a0..a7): sum of selected edge lengths x height per sector, rounded
(defun rt-walls-sum (edges sel heightM prec roundMode / sums e k)
  (setq sums '(0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0))
  (foreach i sel
    (setq e    (nth i edges)
          k    (nth 3 e)
          sums (rt-list-add-at sums k (* (nth 2 e) heightM))
    )
  )
  (cons (float heightM)
        (mapcar '(lambda (a) (ct-round-val a prec roundMode)) sums))
)

;; Copy of lst with val added to item k
(defun rt-list-add-at (lst k val / i out)
  (setq i 0)
  (foreach x lst
    (setq out (cons (if (= i k) (+ x val) x) out)
          i   (1+ i)
    )
  )
  (reverse out)
)

;; Sector areas of a walls value as a log/JSON object (("N" . a) ...)
(defun rt-walls-alist (walls)
  (mapcar 'cons *rt-sector-names* (cdr walls))
)

;; Full per-room flow: read the boundary, ensure North, pick exterior edges,
;; sum. Returns a walls value, or nil when walls can't be computed.
(defun rt-calc-room-walls (ent / pts north edges elig sel walls extLen)
  (setq pts (if (and ent (entget ent)) (rt-poly-verts ent) nil))
  (cond
    ((null pts)
     (princ "\nWall areas skipped: the room boundary is not a polyline.")
     (rt-log-event "WARN" "WALLS_CALC"
       (list (cons "reason" "not_polyline") (cons "ent_handle" (rt-log-handle ent))))
     nil
    )
    ((null (setq north (rt-north-ensure)))
     (princ "\nWall areas skipped: North is not set.")
     (rt-log-event "WARN" "WALLS_CALC"
       (list (cons "reason" "no_north") (cons "ent_handle" (rt-log-handle ent))))
     nil
    )
    ((progn
       (setq edges (rt-poly-edges pts (sqrt *rt-factor*) north)
             elig  (vl-remove-if '(lambda (e) (< (nth 2 e) *rt-wall-min-edge*)) edges))
       (null elig))
     (princ "\nWall areas skipped: no edge is longer than Min Edge. Check the Scale Factor preset.")
     (rt-log-event "WARN" "WALLS_CALC"
       (list (cons "reason"     "no_eligible_edges")
             (cons "ent_handle" (rt-log-handle ent))
             (cons "edge_count" (length edges))
             (cons "len_factor" (sqrt *rt-factor*))
             (cons "min_edge_m" (float *rt-wall-min-edge*))))
     nil
    )
    (T
     (setq sel   (rt-pick-exterior-edges elig ent)
           walls (rt-walls-sum elig sel *rt-wall-height* *rt-prec* *rt-round-mode*)
           extLen 0.0
     )
     (foreach i sel (setq extLen (+ extLen (nth 2 (nth i elig)))))
     (rt-log-event "INFO" "WALLS_CALC"
       (list
         (cons "ent_handle"     (rt-log-handle ent))
         (cons "edge_count"     (length edges))
         (cons "eligible_count" (length elig))
         (cons "exterior_count" (length sel))
         (cons "exterior_len_m" extLen)
         (cons "height_m"       (float *rt-wall-height*))
         (cons "min_edge_m"     (float *rt-wall-min-edge*))
         (cons "north_deg"      (* north (/ 180.0 pi)))
         (cons "len_factor"     (sqrt *rt-factor*))
         (cons "areas"          (rt-walls-alist walls))
       )
     )
     walls
    )
  )
)

;; Short status text: "N 12.60 / E 9.00" (non-zero sectors) or "none"
(defun rt-walls-text (walls / out)
  (mapcar
    '(lambda (nm a)
       (if (> a 0.0)
         (setq out (if out
                     (strcat out " / " nm " " (rtos a 2 *rt-prec*))
                     (strcat nm " " (rtos a 2 *rt-prec*))))
       )
     )
    *rt-sector-names* (cdr walls)
  )
  (if out out "none")
)

(princ)
