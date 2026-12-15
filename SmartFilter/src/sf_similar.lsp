;;; ==========================================================================
;;; src/sf_similar.lsp - SSA (Select Similar in Area) and SSASET
;;; Match settings: which properties must equal a reference object's, stored
;;; per user with setenv under SF_SSA_MATCH as five "0"/"1" flags in the order
;;; of *sf-ssa-props* (default "11000" = Type + Layer).
;;; ==========================================================================

(setq *sf-ssa-props*   '("type" "layer" "color" "ltype" "lweight")
      *sf-ssa-default* "11000")

;; --------------------------------------------------------------------------
;; Settings
;; --------------------------------------------------------------------------

;; Valid flag string: five characters, each "0" or "1", at least one "1".
(defun sf-ssa-flags-ok-p (v)
  (and (= (type v) 'STR)
       (= (strlen v) 5)
       (wcmatch v "[01][01][01][01][01]")
       (vl-string-search "1" v))
)

;; Property names ticked in the stored flags, e.g. ("type" "layer").
(defun sf-ssa-get-match (/ v i out)
  (setq v (getenv "SF_SSA_MATCH"))
  (if (not (sf-ssa-flags-ok-p v)) (setq v *sf-ssa-default*))
  (setq i 1)
  (foreach p *sf-ssa-props*
    (if (= (substr v i 1) "1") (setq out (cons p out)))
    (setq i (1+ i))
  )
  (reverse out)
)

;; Store a list of property names. Returns T, or nil (nothing stored) when the
;; list holds none of *sf-ssa-props*.
(defun sf-ssa-set-match (props / v)
  (setq v (apply 'strcat (mapcar '(lambda (p) (if (member p props) "1" "0")) *sf-ssa-props*)))
  (if (sf-ssa-flags-ok-p v)
    (progn (setenv "SF_SSA_MATCH" v) T)
    nil
  )
)

;; --------------------------------------------------------------------------
;; Match key
;; --------------------------------------------------------------------------

;; Upper-case block name of an INSERT: the effective name, so the variants of
;; one dynamic block match; the DXF name when the effective name is unreadable.
(defun sf-ssa-block-name (ent ed / r)
  (setq r (vl-catch-all-apply 'vla-get-EffectiveName (list (vlax-ename->vla-object ent))))
  (strcase (if (and (= (type r) 'STR) (/= r "")) r (cdr (assoc 2 ed))))
)

;; Match key of ent for the given property names: a list with one item per
;; property, in *sf-ssa-props* order. Returns (key . updatedXrefCache).
(defun sf-ssa-key (ent props xrefCache / ed res key typ)
  (setq ed (entget ent))
  (foreach p *sf-ssa-props*
    (if (member p props)
      (setq key
        (cons
          (cond
            ((= p "type")
             (setq res       (sf-entity-type-label ed xrefCache)
                   xrefCache (cdr res)
                   typ       (car res))
             (if (= (cdr (assoc 0 ed)) "INSERT")
               (list typ (sf-ssa-block-name ent ed))
               (list typ))
            )
            ((= p "layer")  (strcase (cdr (assoc 8 ed))))
            ;; ACI (256 = ByLayer when absent) and true color (420) if any
            ((= p "color")  (list (if (assoc 62 ed) (cdr (assoc 62 ed)) 256)
                                  (cdr (assoc 420 ed))))
            ((= p "ltype")  (strcase (if (assoc 6 ed) (cdr (assoc 6 ed)) "BYLAYER")))
            ((= p "lweight") (if (assoc 370 ed) (cdr (assoc 370 ed)) -1))
          )
          key))
    )
  )
  (cons (reverse key) xrefCache)
)

;; Distinct match keys of the objects in ss. Returns (keys . updatedXrefCache).
(defun sf-ssa-ref-keys (ss props xrefCache / i res keys)
  (setq i 0)
  (repeat (sslength ss)
    (setq res       (sf-ssa-key (ssname ss i) props xrefCache)
          xrefCache (cdr res))
    (if (not (member (car res) keys)) (setq keys (cons (car res) keys)))
    (setq i (1+ i))
  )
  (cons (reverse keys) xrefCache)
)

;; New selection set of the objects in ss whose key is one of refKeys, or nil.
(defun sf-ssa-filter (ss refKeys props / out i e res cache)
  (setq out (ssadd) i 0)
  (if ss
    (repeat (sslength ss)
      (setq e     (ssname ss i)
            res   (sf-ssa-key e props cache)
            cache (cdr res))
      (if (member (car res) refKeys) (ssadd e out))
      (setq i (1+ i))
    )
  )
  (if (> (sslength out) 0) out nil)
)

;; --------------------------------------------------------------------------
;; Area
;; --------------------------------------------------------------------------

;; WCS vertices of a closed LWPOLYLINE or 2D POLYLINE with 3+ vertices, else nil.
;; Bulges are ignored (arc segments count as their chords). A polyline whose
;; last vertex repeats the first counts as closed.
(defun sf-ssa-boundary-pts (ent / ed typ flags pts v vd)
  (setq ed    (entget ent)
        typ   (cdr (assoc 0 ed))
        flags (cdr (assoc 70 ed)))
  (if (not (numberp flags)) (setq flags 0))
  (cond
    ((= typ "LWPOLYLINE")
     (setq pts (ct-pline-pts ent)))
    ((and (= typ "POLYLINE") (= (logand flags (+ 8 16 64)) 0))
     (setq v (entnext ent))
     (while (and v (= (cdr (assoc 0 (setq vd (entget v)))) "VERTEX"))
       ;; skip spline frame control points (VERTEX flag 16)
       (if (/= (logand (cdr (assoc 70 vd)) 16) 16)
         (setq pts (cons (trans (cdr (assoc 10 vd)) ent 0) pts))
       )
       (setq v (entnext v))
     )
     (setq pts (reverse pts)))
  )
  (if (and (> (length pts) 1) (equal (car pts) (last pts) 1e-9))
    (setq pts  (reverse (cdr (reverse pts)))
          flags (logior flags 1))
  )
  (if (and (>= (length pts) 3) (= (logand flags 1) 1)) pts nil)
)

;; Objects fully inside the closed polygon pts (WCS) via ssget "_WP", without
;; the polyline bnd itself (bnd may be nil for a clicked polygon). The view zooms to the boundary for the pick (WP only finds what is
;; on screen) and zooms back. The zoom box is taken in display coordinates, so
;; a rotated UCS or a twisted view still shows the whole boundary.
;; Returns a selection set or nil.
(defun sf-ssa-select-in-boundary (bnd pts / dcs xs ys dx dy pad z ss)
  (setq dcs (mapcar '(lambda (p) (trans p 0 2)) pts)
        xs  (mapcar 'car dcs)
        ys  (mapcar 'cadr dcs)
        dx  (- (apply 'max xs) (apply 'min xs))
        dy  (- (apply 'max ys) (apply 'min ys))
        pad (* 0.05 (max dx dy 1e-6))
        z   (caddr (car dcs)))
  (setq *sf-ssa-zoomed* T)
  (command "_.ZOOM" "_W"
    (trans (list (- (apply 'min xs) pad) (- (apply 'min ys) pad) z) 2 1)
    (trans (list (+ (apply 'max xs) pad) (+ (apply 'max ys) pad) z) 2 1))
  (setq ss (ssget "_WP" (mapcar '(lambda (p) (trans p 0 1)) pts)))
  (vla-ZoomPrevious (vlax-get-acad-object))
  (setq *sf-ssa-zoomed* nil)
  (if (and ss bnd (ssmemb bnd ss)) (ssdel bnd ss))
  (if (and ss (> (sslength ss) 0)) ss nil)
)

;; Undo the boundary zoom if a cancel hit between ZoomWindow and ZoomPrevious.
(defun sf-ssa-unzoom ()
  (if *sf-ssa-zoomed*
    (progn
      (vl-catch-all-apply 'vla-ZoomPrevious (list (vlax-get-acad-object)))
      (setq *sf-ssa-zoomed* nil)
    )
  )
)

;; Draw the clicked polygon (pts newest first, UCS): its edges, and from 3
;; corners on the closing edge back to the first corner, highlighted.
(defun sf-ssa-draw-polygon (pts)
  (redraw)
  (if (cdr pts)
    (mapcar '(lambda (a b) (grdraw a b -1 0)) (cdr pts) (reverse (cdr (reverse pts))))
  )
  (if (>= (length pts) 3)
    (grdraw (car pts) (last pts) -1 1)
  )
)

;; Click the corners of a polygon area (any shape). It closes on Enter, Space,
;; Close, or a click on the first corner (within the pick box) once it has 3
;; corners; Undo drops the last corner. Returns the WCS corners, or nil when it
;; ended before 3 corners.
(defun sf-ssa-pick-polygon (/ pts p done tol)
  (setq p (getpoint "\nFirst corner of polygon: "))
  (if p (setq pts (list p)))
  (while (and pts (not done))
    (sf-ssa-draw-polygon pts)
    (initget "Undo Close")
    (setq p (getpoint (car pts)
              (if (>= (length pts) 3)
                "\nNext corner or [Undo/Close] <Close>: "
                "\nNext corner or [Undo]: "))
          tol (* (getvar "PICKBOX")
                 (/ (getvar "VIEWSIZE") (cadr (getvar "SCREENSIZE")))))
    (cond
      ((= p "Undo")
       (setq pts (cdr pts))
       (if (null pts) (setq done T)))
      ((or (null p) (= p "Close"))
       (setq done T))
      ((and (>= (length pts) 3)
            (<= (distance (list (car p) (cadr p)) (list (car (last pts)) (cadr (last pts)))) tol))
       (setq done T))
      (T
       (setq pts (cons p pts)))
    )
  )
  (redraw)
  (if (>= (length pts) 3)
    (mapcar '(lambda (q) (trans q 1 0)) (reverse pts))
    (progn
      (if pts (princ "\nA polygon needs at least 3 corners."))
      nil
    )
  )
)

;; Ask for the area. Two clicks = window (left to right on screen) or crossing
;; (right to left); Boundary = pick a closed polyline; Polygon = click the
;; corners of any shape (fully inside, like Boundary); Enter = the full
;; selection prompt. Returns (mode ss boundaryHandle): mode is nil when the
;; user ended without giving an area (Enter at the corner or boundary prompt);
;; ss is nil when the area holds nothing.
(defun sf-ssa-get-area (/ p p2 mode ss sel bnd pts stop)
  (initget "Boundary Polygon")
  (setq p (getpoint "\nSelect area or [Boundary/Polygon] <select objects>: "))
  (cond
    ((= p "Polygon")
     (if (setq pts (sf-ssa-pick-polygon))
       (setq mode "polygon"
             ss   (sf-ssa-select-in-boundary nil pts))))
    ((= p "Boundary")
     ;; a missed click (ERRNO 7) asks again; Enter ends without an area
     (while (not (or pts stop))
       (setvar "ERRNO" 0)
       (setq sel (entsel "\nSelect closed polyline boundary: "))
       (cond
         ((and (null sel) (= (getvar "ERRNO") 7))
          (princ "\nNothing there. Try again."))
         ((null sel)
          (setq stop T))
         ((null (setq pts (sf-ssa-boundary-pts (setq bnd (car sel)))))
          (princ "\nNot a closed polyline (LWPOLYLINE or 2D POLYLINE). Try again."))
       )
     )
     (if pts
       (setq mode "boundary"
             ss   (sf-ssa-select-in-boundary bnd pts))))
    ((listp p)
     (if p
       (progn
         (setq p2 (getcorner p "\nSpecify opposite corner: "))
         (if p2
           (progn
             (setq mode (if (< (car (trans p 1 2)) (car (trans p2 1 2))) "window" "crossing")
                   ss   (ssget (if (= mode "window") "_W" "_C") p p2)))
         ))
       (progn
         (setq mode "select")
         (princ "\nSelect objects in the area: ")
         (setq ss (ssget)))))
  )
  (list mode ss (if (and bnd pts) (cdr (assoc 5 (entget bnd))) nil))
)

;; --------------------------------------------------------------------------
;; SSASET dialog
;; --------------------------------------------------------------------------

(setq *sf-ssa-tiles* '("m_type" "m_layer" "m_color" "m_ltype" "m_lweight"))

(defun sf-ssa-dlg-props (/ out)
  (mapcar '(lambda (k p) (if (= (get_tile k) "1") (setq out (cons p out))))
          *sf-ssa-tiles* *sf-ssa-props*)
  (reverse out)
)

(defun sf-ssa-dlg-accept ()
  (if (sf-ssa-dlg-props)
    (progn (setq *sf-ssa-dlg-result* (sf-ssa-dlg-props)) (done_dialog 1))
    (set_tile "error" "Tick at least one property.")
  )
)

;; Show the match settings dialog. Saves and returns the new property list,
;; or nil when cancelled or the dialog could not open.
(defun sf-ssa-settings-dialog (/ dclPath dclId cur rc before)
  ;; *sf-ssa-dcl-id*: lets SSASET's *error* unload the dialog (sf-ssa-unload-dcl)
  (setq dclPath (strcat *sf-root-dir* "src/sf_ssa.dcl")
        cur     (sf-ssa-get-match)
        *sf-ssa-dlg-result* nil)
  (cond
    ((not (findfile dclPath))
     (sf-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
     (princ (strcat "\nError: Dialog file not found at: " dclPath))
     nil)
    ((not (new_dialog "sf_ssa" (setq dclId (load_dialog dclPath))))
     (if (> dclId 0) (unload_dialog dclId))
     (sf-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
     (princ "\nError: Could not initialize the SSA settings dialog.")
     nil)
    (T
     (mapcar '(lambda (k p) (set_tile k (if (member p cur) "1" "0"))) *sf-ssa-tiles* *sf-ssa-props*)
     (action_tile "accept" "(sf-ssa-dlg-accept)")
     (action_tile "cancel" "(done_dialog 0)")
     (setq *sf-ssa-dcl-id* dclId
           rc (start_dialog))
     (sf-ssa-unload-dcl)
     (if (and (= rc 1) *sf-ssa-dlg-result*)
       (progn
         (setq before (sf-ssa-props-str cur))
         (sf-ssa-set-match *sf-ssa-dlg-result*)
         (sf-log-event "INFO" "SSA_SETTINGS"
           (list (cons "match_before" before)
                 (cons "match_after"  (sf-ssa-props-str *sf-ssa-dlg-result*))))
         *sf-ssa-dlg-result*)
       nil))
  )
)

;; Unload the SSASET dialog if it is still loaded (normal close and *error*).
(defun sf-ssa-unload-dcl ()
  (if *sf-ssa-dcl-id*
    (progn
      (vl-catch-all-apply 'unload_dialog (list *sf-ssa-dcl-id*))
      (setq *sf-ssa-dcl-id* nil)
    )
  )
)

;; "type,layer" for messages and logs
(defun sf-ssa-props-str (props / out)
  (foreach p props (setq out (if out (strcat out "," p) p)))
  (if out out "")
)

(princ)
