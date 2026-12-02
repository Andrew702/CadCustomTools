;;; ==========================================================================
;;; common/ct_cad.lsp - Local layers, boundary/area detection & preview (shared, ct- namespace)
;;; ==========================================================================

;; Return sorted list of local drawing layer names (excludes Xref "|" layers),
;; prefixed with "<Current>" so the user can always follow CLAYER.
(defun ct-get-local-layers (/ lay name names)
  (setq lay (tblnext "LAYER" T))
  (while lay
    (setq name (cdr (assoc 2 lay)))
    (if (and name (not (vl-string-search "|" name)))
      (setq names (cons name names))
    )
    (setq lay (tblnext "LAYER"))
  )
  (cons "<Current>" (vl-sort names '(lambda (a b) (< (strcase a) (strcase b)))))
)

;; Resolve a layer choice ("<Current>" or explicit name) to an actual layer name
;; (returns nil if "<Current>" or if the layer does not exist in this drawing).
(defun ct-resolve-layer (layerChoice)
  (if (and layerChoice
           (/= layerChoice "")
           (/= layerChoice "<Current>")
           (tblsearch "LAYER" layerChoice))
    layerChoice
    nil
  )
)

;; Detect closed boundary at picked point (Xref-compatible).
;; When skipIslands is non-nil, disables Island Detection (Nearest ray cast)
;; for faster boundary tracing on dense floorplans.
;; Deletes any inner island boundaries and returns (list maxArea maxEnt),
;; leaving maxEnt alive so the caller can display a polyline preview and
;; later clean it up with ct-clear-preview. Returns nil on failure.
(defun ct-get-area-at (pt skipIslands / lastEnt e ents maxArea maxEnt a obj)
  (setq lastEnt (entlast))
  (if skipIslands
    (command "_.-boundary" "_A" "_I" "_N" "_N" "" "_non" pt "")
    (command "_.-boundary" "_non" pt "")
  )
  (while (> (getvar "CMDACTIVE") 0)
    (command "")
  )
  (setq e (if lastEnt (entnext lastEnt) (entnext)))
  (while e
    (setq ents (cons e ents))
    (setq e (entnext e))
  )
  (setq maxArea nil
        maxEnt  nil
  )
  (foreach ent ents
    (setq obj (vlax-ename->vla-object ent))
    (setq a (vl-catch-all-apply 'vla-get-Area (list obj)))
    (if (and (not (vl-catch-all-error-p a)) (numberp a))
      (if (or (null maxArea) (> a maxArea))
        (setq maxArea a
              maxEnt  ent
        )
      )
    )
  )
  ;; Remove any secondary/inner boundary entities immediately
  (foreach ent ents
    (if (not (equal ent maxEnt))
      (entdel ent)
    )
  )
  (if (and maxArea maxEnt)
    (list maxArea maxEnt)
    nil
  )
)

;; Instantly read area and bounding-box center (in UCS) from an existing
;; closed polyline, circle, ellipse, region, or hatch. Returns (list area pt) or nil.
(defun ct-get-area-from-ent (ent / obj a minPt maxPt p1 p2 mid)
  (if (and ent (entget ent))
    (progn
      (setq obj (vlax-ename->vla-object ent))
      (setq a (vl-catch-all-apply 'vla-get-Area (list obj)))
      (if (and (not (vl-catch-all-error-p a)) (numberp a) (> a 0.0))
        (progn
          (if (not (vl-catch-all-error-p
                     (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt))))
            (progn
              (setq p1  (vlax-safearray->list minPt)
                    p2  (vlax-safearray->list maxPt)
                    mid (list (/ (+ (car p1) (car p2)) 2.0)
                              (/ (+ (cadr p1) (cadr p2)) 2.0)
                              0.0)
              )
              (list a (trans mid 0 1))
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

;; Highlight the detected boundary polyline in bright green as a quick preview
(defun ct-show-preview (ent / obj)
  (if (and ent (entget ent))
    (progn
      (setq obj (vlax-ename->vla-object ent))
      (vl-catch-all-apply 'vla-put-Color (list obj 3)) ; ACI 3 = Green
      (vl-catch-all-apply 'vla-Update (list obj))
      (redraw ent 3) ; Highlight
    )
  )
)

;; Clear the preview polyline:
;; - If owned is nil (pre-existing selected object): only unhighlight it.
;; - If owned is non-nil and keepBoundary is non-nil: assign targetLayer, ByLayer, unhighlight.
;; - If owned is non-nil and keepBoundary is nil: delete temporary boundary.
(defun ct-clear-preview (ent keepBoundary bndryLayer owned / obj resolvedLayer)
  (if (and ent (entget ent))
    (cond
      ((not owned)
       (redraw ent 4) ; Unhighlight existing object only
      )
      (keepBoundary
       (setq obj           (vlax-ename->vla-object ent)
             resolvedLayer (ct-resolve-layer bndryLayer)
       )
       (if resolvedLayer
         (vl-catch-all-apply 'vla-put-Layer (list obj resolvedLayer))
       )
       (vl-catch-all-apply 'vla-put-Color (list obj 256)) ; ByLayer
       (vl-catch-all-apply 'vla-Update (list obj))
       (redraw ent 4) ; Unhighlight
      )
      (T
       (entdel ent)
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Linked tags (one tool's tag placed next to another tool's tag)
;; --------------------------------------------------------------------------

;; Replace appName's XDATA on ent with xdApp ("APPNAME" (code . val) ...),
;; keeping every other app's XDATA. Returns entmod's result (nil on failure).
(defun ct-replace-xdata-app (ent xdApp / appUp edata oldXd otherXd newXd)
  (regapp (car xdApp))
  (setq appUp   (strcase (car xdApp))
        edata   (entget ent '("*"))
        oldXd   (cdr (assoc -3 edata))
        otherXd (vl-remove-if '(lambda (x) (= (strcase (car x)) appUp)) oldXd)
        newXd   (cons -3 (append otherXd (list xdApp)))
  )
  (if (assoc -3 edata)
    (entmod (subst newXd (assoc -3 edata) edata))
    (entmod (append edata (list newXd)))
  )
)

;; Create a tag MTEXT with XDATA attached.
;;   pt: insertion point (UCS); attach: MTEXT attachment (5 = Middle-Center,
;;   8 = Bottom-Center); mtextLayer: layer choice for ct-resolve-layer
;;   ("<Current>" = CLAYER); xdApp: ("APPNAME" (code . val) ...).
;; Returns the new MTEXT ename, or nil on failure.
(defun ct-create-tag-mtext (pt height labelStr attach mtextLayer xdApp / resolvedLayer dxf)
  (regapp (car xdApp))
  (setq resolvedLayer (ct-resolve-layer mtextLayer))
  (setq dxf
    (append
      (list
        '(0 . "MTEXT")
        '(100 . "AcDbEntity")
      )
      (if resolvedLayer
        (list (cons 8 resolvedLayer))
        nil
      )
      (list
        '(100 . "AcDbMText")
        (cons 10 (trans pt 1 0))
        (cons 40 (float height))
        (cons 71 attach)
        (cons 1 labelStr)
        (list -3 xdApp)
      )
    )
  )
  (if (entmake dxf)
    (entlast)
    nil
  )
)

;; Prompt with msg until the user picks an MTEXT carrying appName XDATA, or
;; presses Enter. Tags that also carry refuseApp XDATA (nil = none refused)
;; are rejected with refuseMsg; other objects with notTagMsg. ename or nil.
(defun ct-select-tag (msg appName refuseApp notTagMsg refuseMsg / sel ent xdList done result)
  (while (not done)
    (setvar "ERRNO" 0)
    (setq sel (entsel msg))
    (cond
      ((and (null sel) (= (getvar "ERRNO") 7))
       (princ "\nNothing selected. Try again or press Enter to cancel.")
      )
      ((null sel) (setq done T))
      (T
       (setq ent    (car sel)
             xdList (cdr (assoc -3 (entget ent (if refuseApp (list appName refuseApp) (list appName)))))
       )
       (cond
         ((or (/= (cdr (assoc 0 (entget ent))) "MTEXT")
              (not (assoc appName xdList)))
          (princ notTagMsg)
         )
         ((and refuseApp (assoc refuseApp xdList))
          (princ refuseMsg)
         )
         (T (setq result ent done T))
       )
      )
    )
  )
  result
)

;; Put a rewritten tag back: XDATA app oldXdApp, text oldText, layer oldLayer.
;; Returns T when everything was restored, 'XDATA when only the XDATA (the
;; tag's identity) was, nil when nothing could be (erased tag, locked layer).
(defun ct-restore-tag (ent oldText oldXdApp oldLayer / obj)
  (cond
    ((not (and ent (entget ent))) nil)
    ((not (ct-replace-xdata-app ent oldXdApp)) nil)
    ((progn
       (setq obj (vlax-ename->vla-object ent))
       (and (not (vl-catch-all-error-p
                   (vl-catch-all-apply 'vla-put-TextString (list obj oldText))))
            (not (vl-catch-all-error-p
                   (vl-catch-all-apply 'vla-put-Layer (list obj oldLayer))))))
     T)
    (T 'XDATA)
  )
)

;; 1005 link handle stored in ent's appName XDATA, or nil
(defun ct-xdata-link-handle (ent appName)
  (cdr (assoc 1005 (cdr (assoc appName (cdr (assoc -3 (entget ent (list appName))))))))
)

;; Rewrite an existing tag in place: XDATA first (exports read it, so it must
;; never lag the text), then the label text, then the layer (layerChoice via
;; ct-resolve-layer; "<Current>" moves it to CLAYER). Position and height kept.
;; Returns T on success, nil if any step failed (e.g. locked layer).
(defun ct-update-tag (ent xdApp labelStr layerChoice / obj lay)
  (setq obj (vlax-ename->vla-object ent)
        lay (ct-resolve-layer layerChoice)
  )
  (if (null lay) (setq lay (getvar "CLAYER")))
  (and (entget ent)
       (ct-replace-xdata-app ent xdApp)
       (not (vl-catch-all-error-p
              (vl-catch-all-apply 'vla-put-TextString (list obj labelStr))))
       (not (vl-catch-all-error-p
              (vl-catch-all-apply 'vla-put-Layer (list obj lay))))
  )
)

;; T when ent's appName XDATA links (1005) to an entity that still exists
(defun ct-xdata-link-alive-p (ent appName / h e)
  (and (setq h (ct-xdata-link-handle ent appName))
       (setq e (handent h))
       (entget e)
       T)
)

;; All MTEXT whose appName XDATA carries a 1005 link:
;; list of (UPPER_SOURCE_HANDLE . ename)
(defun ct-linked-tag-map (appName / ss i e h out)
  (setq ss (ssget "_X" (list '(0 . "MTEXT") (list -3 (list appName))))
        i  0
  )
  (if ss
    (repeat (sslength ss)
      (setq e (ssname ss i)
            h (ct-xdata-link-handle e appName)
      )
      (if h (setq out (cons (cons (strcase h) e) out)))
      (setq i (1+ i))
    )
  )
  out
)

;; Insertion point (UCS) next to a tag, from its WCS bounding box:
;;   side "below": bbox bottom-centre minus half a text height (use attach 2 Top-Center)
;;   side "above": bbox top-centre plus half a text height (use attach 8 Bottom-Center)
;; Returns nil if the bounding box can't be read.
(defun ct-point-next-to-tag (obj height side / res minPt maxPt p1 p2)
  (setq res (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt)))
  (if (vl-catch-all-error-p res)
    nil
    (progn
      (setq p1 (vlax-safearray->list minPt)
            p2 (vlax-safearray->list maxPt)
      )
      (trans
        (list (/ (+ (car p1) (car p2)) 2.0)
              (if (= side "above")
                (+ (cadr p2) (* 0.5 height))
                (- (cadr p1) (* 0.5 height)))
              (caddr p1))
        0 1
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Undo grouping for batch edits. *ct-undo-open* is common's own flag so a
;; tool's *error* handler can close a group left open by a cancel/error.
;; --------------------------------------------------------------------------
(defun ct-undo-begin ()
  (ct-undo-end) ; close a stale group left open by an earlier failed run
  (vla-StartUndoMark (vla-get-ActiveDocument (vlax-get-acad-object)))
  (setq *ct-undo-open* T)
)

(defun ct-undo-end ()
  (if *ct-undo-open*
    (progn
      (vla-EndUndoMark (vla-get-ActiveDocument (vlax-get-acad-object)))
      (setq *ct-undo-open* nil)
    )
  )
)

(princ)
