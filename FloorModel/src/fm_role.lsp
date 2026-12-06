;;; ==========================================================================
;;; FloorModel/src/fm_role.lsp - FMROLE: role shapes on FM-ROLE (plan item 40)
;;; ==========================================================================
;;; A role shape is a closed polyline on FM-ROLE carrying
;;;   FMROLE_DATA (1070 . 1) (1000 . role) (1000 . source) [(1005 . labelHandle)]
;;; source: "drawn", "pick:<handle>" (a polyline of this drawing) or
;;; "xref:<name>" / "block:<name>" (a polyline inside an xref or block, copied).
;;; Picked polylines are copied; consultant objects are never changed.

;; Apply a nentsel model-to-world matrix (4 rows of 3) to 2D point p
(defun fm-nent-apply (mx p)
  (list (+ (* (car p) (car (nth 0 mx))) (* (cadr p) (car (nth 1 mx))) (car (nth 3 mx)))
        (+ (* (car p) (cadr (nth 0 mx))) (* (cadr p) (cadr (nth 1 mx))) (cadr (nth 3 mx))))
)

;; Name of the outermost block a nentsel pick sits in, and whether it is an xref
(defun fm-nent-owner (sel / outer blk)
  (setq outer (last (nth 3 sel)))
  (if (and outer (setq blk (tblsearch "BLOCK" (cdr (assoc 2 (entget outer))))))
    (cons (cdr (assoc 2 (entget outer))) (= 4 (logand 4 (cdr (assoc 70 blk)))))
    nil
  )
)

;; Choose a role in a list. Returns the role or nil on Cancel.
(defun fm-role-dialog (current info / dclPath dclId rc)
  (setq dclPath (strcat *fm-root-dir* "src/fm_role.dcl")
        dclId   (load_dialog dclPath)
        *fm-dlg-id* dclId
        *fm-role-pick* nil)
  (if (not (new_dialog "fmrole_dlg" dclId))
    (progn
      (if (> dclId 0) (unload_dialog dclId))
      (setq *fm-dlg-id* nil)
      (fm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
      (princ "\nError: Could not open the FloorModel Role dialog.")
      nil
    )
    (progn
      (set_tile "info" info)
      (ct-dlg-fill-list "role" *fm-roles*)
      (set_tile "role" (itoa (if current (ct-dlg-list-index current *fm-roles*) 0)))
      (action_tile "role" "(if (= $reason 4) (progn (setq *fm-role-pick* (nth (atoi $value) *fm-roles*)) (done_dialog 1)))")
      (action_tile "accept" "(setq *fm-role-pick* (nth (atoi (get_tile \"role\")) *fm-roles*)) (done_dialog 1)")
      (action_tile "cancel" "(done_dialog 0)")
      (setq rc (start_dialog))
      (unload_dialog dclId)
      (setq *fm-dlg-id* nil)
      (if (= rc 1) *fm-role-pick* nil)
    )
  )
)

;; Make a closed LWPOLYLINE on layer through WCS points. Returns it or nil.
(defun fm-make-pline (pts layer)
  (if (entmake (append (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") (cons 8 layer)
                             '(100 . "AcDbPolyline") (cons 90 (length pts)) '(70 . 1) '(38 . 0.0))
                       (mapcar '(lambda (p) (cons 10 (list (car p) (cadr p)))) pts)
                       (list '(210 0.0 0.0 1.0))))
    (entlast)
    nil
  )
)

;; Label height in drawing units: from the newest Floor Config's units, else mm
(defun fm-role-label-height (settings / cfg f)
  (setq cfg (fm-config-newest settings)
        f   (if cfg (fm-get cfg "factor") 0.001))
  (/ (fm-setting settings "label_height_m") f)
)

;; FMROLE body. Returns the outcome string for RUN_END.
(defun fm-role-run (/ settings sel e s ed mode src pts own shape items role oldRole ok height sh cfg segDU)
  (setq settings (fm-ini-settings)
        cfg      (fm-config-newest settings)
        segDU    (/ (fm-setting settings "arc_seg_max_m") (if cfg (fm-get cfg "factor") 0.001)))
  (initget "Draw")
  (setvar "ERRNO" 0)
  (setq sel (nentsel "\nSelect a closed polyline (yours or inside an xref) or an FM-ROLE shape [Draw] <Draw>: "))
  (cond
    ((or (= sel "Draw") (and (null sel) (/= (getvar "ERRNO") 7)))
     (if (setq e (fm-draw-pline)) (setq mode "drawn" src "drawn")))
    ((null sel) (princ "\nNothing selected."))
    (T
     (setq e  (car sel)
           ed (entget e))
     (cond
       ;; nested in an xref or block: copy its outline
       ((cddr sel)
        (cond
          ((/= (cdr (assoc 0 ed)) "LWPOLYLINE") (setq e nil) (princ "\nPick a polyline (this is not one)."))
          ((not (car (setq sh (fm-lwpoly-shape e segDU))))
           (setq e nil) (princ "\nThe polyline must be closed."))
          (T
           (setq own  (fm-nent-owner sel)
                 pts  (mapcar '(lambda (p) (fm-nent-apply (nth 2 sel) p)) (cdr sh))
                 mode "copy"
                 src  (if own (strcat (if (cdr own) "xref:" "block:") (car own)) "block:?")))))
       ;; FM-ROLE shape or its label: change its role
       ((ct-xdata-items e "FMROLE_DATA") (setq mode "rerole"))
       ((and (setq s (fm-label-shape e)) (ct-xdata-items s "FMROLE_DATA")) (setq e s mode "rerole"))
       ((ct-xdata-items e "FMCONFIG_DATA") (setq e nil) (princ "\nThat is a Floor Config outline."))
       ((/= (cdr (assoc 0 ed)) "LWPOLYLINE") (setq e nil) (princ "\nPick a polyline (this is not one)."))
       ((/= 1 (logand 1 (cdr (assoc 70 ed)))) (setq e nil) (princ "\nThe polyline must be closed."))
       (T
        (setq pts  (cdr (fm-lwpoly-shape e segDU))
              mode "copy"
              src  (strcat "pick:" (ct-bndry-handle e))))
     ))
  )
  (if (null e)
    "nothing"
    (progn
      (setq oldRole (if (= mode "rerole") (cdr (nth 1 (fm-shape-items e "FMROLE_DATA"))) nil))
      (if (/= mode "copy") (redraw e 3))
      (setq role (fm-role-dialog (if oldRole oldRole *fm-last-role*)
                   (cond ((= mode "rerole") (strcat "Change the role of this FM-ROLE shape (now: " oldRole ")."))
                         ((= mode "drawn") "Role of the drawn shape:")
                         (T (strcat "A copy of the picked outline goes on " *fm-role-layer* " (" src ").")))))
      (if (/= mode "copy") (redraw e 4))
      (cond
        ((null role)
         (if (= mode "drawn") (entdel e))
         (fm-log-event "INFO" "ROLE_CANCELLED" (list (cons "mode" mode)))
         "cancelled")
        (T
         (setq *fm-last-role* role
               height        (fm-role-label-height settings))
         (ct-undo-begin)
         (fm-ensure-layer *fm-role-layer* 4)
         (setq shape (cond
                       ((= mode "copy") (fm-make-pline pts *fm-role-layer*))
                       (T (vl-catch-all-apply 'vla-put-Layer (list (vlax-ename->vla-object e) *fm-role-layer*)) e))
               items (if (= mode "rerole")
                       (list (cons 1070 1) (cons 1000 role) (nth 2 (fm-shape-items e "FMROLE_DATA")))
                       (list (cons 1070 1) (cons 1000 role) (cons 1000 src)))
               ok    (and shape
                          (fm-label-put shape "FMROLE_DATA" items (strcase role)
                            (fm-bbox-mid (fm-bbox (ct-pline-pts shape))) 5 *fm-role-layer* height)))
         (ct-undo-end)
         (princ (if ok
                  (strcat "\nRole " role " set (" *fm-role-layer* ").")
                  "\nWarning: the role shape could not be fully written (locked FM-ROLE layer?)."))
         (fm-log-event (if ok "INFO" "WARN") "ROLE_SET"
           (list (cons "mode" mode) (cons "role" role) (cons "old_role" oldRole) (cons "source" (if (= mode "rerole") (cdr (nth 2 items)) src))
                 (cons "shape_handle" (fm-log-handle shape)) (cons "success" (fm-log-bool ok))))
         (if ok "set" "partial"))
      )
    )
  )
)

(if (not (boundp '*fm-last-role*)) (setq *fm-last-role* nil))

(princ)
