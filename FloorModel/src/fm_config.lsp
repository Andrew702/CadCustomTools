;;; ==========================================================================
;;; FloorModel/src/fm_config.lsp - FMCONFIG: Floor Config outline + dialog
;;; ==========================================================================
;;; The outline is a closed polyline on FM-FLOOR carrying FMCONFIG_DATA (see
;;; fm_model.lsp) and a linked MTEXT label at its top-left (plan items 37, 39).

;; Draw a polyline with PLINE and close it. Returns it, or nil when fewer than
;; 3 vertices were drawn (anything drawn is then erased).
(defun fm-draw-pline (/ prev e ed)
  (setq prev (entlast))
  (princ "\nDraw the outline (it is closed for you).")
  (command "_.PLINE")
  (while (> (getvar "CMDACTIVE") 0) (command pause))
  (setq e (entlast))
  (cond
    ((or (null e) (equal e prev)) nil)
    ((/= (cdr (assoc 0 (setq ed (entget e)))) "LWPOLYLINE") (entdel e) nil)
    ((< (cdr (assoc 90 ed)) 3) (entdel e) (princ "\nAn outline needs at least 3 points.") nil)
    (T
     (if (/= 1 (logand 1 (cdr (assoc 70 ed))))
       (entmod (subst (cons 70 (logior 1 (cdr (assoc 70 ed)))) (assoc 70 ed) ed)))
     e)
  )
)

;; Dialog values in, (level units ftf ceil beam typ plant) out, or nil on Cancel.
;; vals: starting values (any may be nil = blank). info: line shown at the top.
(defun fm-config-dialog (vals info / dclPath dclId rc plants plantLabels result)
  ;; ZWCAD's nth raises "consp nil" on nil, so a first Floor Config (no
  ;; starting values) gets a list of seven blanks
  (if (null vals) (setq vals (list nil nil nil nil nil nil nil)))
  (setq dclPath (strcat *fm-root-dir* "src/fm_config.dcl")
        dclId   (load_dialog dclPath)
        *fm-dlg-id* dclId
        ;; a first Floor Config has no plant yet: offer "(choose)"
        plants  (if (nth 6 vals) *fm-plants* (cons "" *fm-plants*))
        plantLabels (mapcar '(lambda (p) (if (= p "") "(choose)" (fm-cap p))) plants))
  (if (not (new_dialog "fmconfig_dlg" dclId))
    (progn
      (if (> dclId 0) (unload_dialog dclId))
      (setq *fm-dlg-id* nil)
      (fm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
      (princ "\nError: Could not open the Floor Config dialog.")
      nil
    )
    (progn
      (set_tile "info" info)
      (set_tile "level" (if (nth 0 vals) (nth 0 vals) ""))
      (ct-dlg-fill-list "units" *fm-units*)
      (set_tile "units" (itoa (ct-dlg-list-index (if (nth 1 vals) (nth 1 vals) "mm") *fm-units*)))
      (set_tile "ftf"     (if (nth 2 vals) (ct-num-str (nth 2 vals)) ""))
      (set_tile "ceiling" (if (nth 3 vals) (ct-num-str (nth 3 vals)) ""))
      (set_tile "beam"    (if (nth 4 vals) (ct-num-str (nth 4 vals)) ""))
      (set_tile "typical" (if (nth 5 vals) (itoa (nth 5 vals)) ""))
      (ct-dlg-fill-list "plant" plantLabels)
      (set_tile "plant" (itoa (if (nth 6 vals) (ct-dlg-list-index (nth 6 vals) plants) 0)))
      (setq *fm-cfg-plants* plants)
      (action_tile "accept" "(if (fm-config-accept) (done_dialog 1))")
      (action_tile "cancel" "(done_dialog 0)")
      (setq rc (start_dialog))
      (unload_dialog dclId)
      (setq *fm-dlg-id* nil
            result      (if (= rc 1) *fm-cfg-result* nil)
            *fm-cfg-result* nil
            *fm-cfg-plants* nil)
      result
    )
  )
)

;; Number from a tile, or nil when it isn't one
(defun fm-tile-num (key / s)
  (setq s (vl-string-trim " " (get_tile key)))
  (if (ct-valid-number-p s) (atof s) nil)
)

;; OK: validate, keep the values in *fm-cfg-result*. Returns T when valid.
;; An error inside is shown in the dialog and logged with the raw tile values
;; (CONFIG_ACCEPT_ERROR) instead of leaving the dialog stuck.
(defun fm-config-accept (/ res tiles)
  (setq res (vl-catch-all-apply 'fm-config-accept-1 nil))
  (if (vl-catch-all-error-p res)
    (progn
      (setq tiles (mapcar '(lambda (k) (cons k (get_tile k)))
                          '("level" "units" "plant" "typical" "ftf" "ceiling" "beam")))
      (set_tile "error" (strcat "Error: " (vl-catch-all-error-message res)))
      (fm-log-event "ERROR" "CONFIG_ACCEPT_ERROR"
        (append (list (cons "message" (vl-catch-all-error-message res))
                      (cons "plants" (vl-princ-to-string *fm-cfg-plants*)))
                tiles))
      nil)
    res
  )
)

(defun fm-config-accept-1 (/ typS vals msg)
  (setq typS (vl-string-trim " " (get_tile "typical"))
        vals (list (vl-string-trim " " (get_tile "level"))
                   (nth (atoi (get_tile "units")) *fm-units*)
                   (fm-tile-num "ftf")
                   (fm-tile-num "ceiling")
                   (fm-tile-num "beam")
                   (if (ct-valid-uint-p typS) (atoi typS) nil)
                   (nth (atoi (get_tile "plant")) *fm-cfg-plants*))
        msg  (apply 'fm-config-check-vals vals))
  (if msg
    (progn (set_tile "error" msg) nil)
    (progn (setq *fm-cfg-result* vals) T)
  )
)

;; FMCONFIG body. Returns the outcome string for RUN_END.
(defun fm-config-run (/ settings sel e s mode owned cfg start info vals f height ok lab)
  (setq settings (fm-ini-settings))
  (initget "Draw")
  (setvar "ERRNO" 0)
  (setq sel (entsel "\nSelect a closed polyline for the floor outline, or a Floor Config to edit [Draw] <Draw>: "))
  (cond
    ((or (= sel "Draw") (and (null sel) (/= (getvar "ERRNO") 7)))
     (if (setq e (fm-draw-pline)) (setq mode "new" owned T)))
    ((null sel) (princ "\nNothing selected."))
    (T
     (setq e (car sel))
     (if (setq s (fm-label-shape e)) (setq e s))
     (cond
       ((ct-xdata-items e "FMCONFIG_DATA") (setq mode "edit"))
       ((ct-xdata-items e "FMROLE_DATA") (setq e nil) (princ "\nThat is an FM-ROLE shape, not a floor outline."))
       ((/= (cdr (assoc 0 (entget e))) "LWPOLYLINE") (setq e nil) (princ "\nThe floor outline must be a polyline."))
       ((/= 1 (logand 1 (cdr (assoc 70 (entget e))))) (setq e nil) (princ "\nThe polyline must be closed."))
       ((ct-bndry-tags e) (setq e nil) (princ "\nThat is a room boundary, not a floor outline."))
       (T (setq mode "new"))
     ))
  )
  (if (null e)
    "nothing"
    (progn
      (redraw e 3)
      (if (= mode "edit")
        (setq cfg   (fm-config-read e settings)
              start (fm-get cfg "vals")
              info  (strcat "Editing Floor Config " (fm-config-level cfg) "."))
        (setq cfg   (fm-config-newest settings)
              start (if cfg (fm-get cfg "vals") nil)
              info  (if cfg (strcat "New Floor Config (values from " (fm-config-level cfg) ").")
                            "New Floor Config.")))
      (setq vals (fm-config-dialog start info))
      (redraw e 4)
      (cond
        ((null vals)
         (if owned (entdel e))
         (fm-log-event "INFO" "CONFIG_CANCELLED" (list (cons "mode" mode)))
         "cancelled")
        (T
         (setq f      (fm-units-factor (nth 1 vals))
               height (/ (fm-setting settings "label_height_m") f))
         (ct-undo-begin)
         (fm-ensure-layer *fm-floor-layer* 6)
         (setq ok  (not (vl-catch-all-error-p
                          (vl-catch-all-apply 'vla-put-Layer (list (vlax-ename->vla-object e) *fm-floor-layer*))))
               ok  (and (fm-label-put e "FMCONFIG_DATA" (apply 'fm-config-items vals) (fm-config-label vals)
                          (polar (fm-top-left (ct-pline-pts e)) (/ pi 2.0) (* 0.5 height))
                          7 *fm-floor-layer* height)
                        ok)
               lab (fm-label-of e "FMCONFIG_DATA"))
         (ct-undo-end)
         (princ (if ok
                  (strcat "\nFloor Config " (nth 0 vals) " saved.")
                  "\nWarning: the Floor Config could not be fully written (locked FM-FLOOR layer?)."))
         (fm-log-event (if ok "INFO" "WARN") "CONFIG_SAVED"
           (list (cons "mode" mode) (cons "config_handle" (fm-log-handle e)) (cons "label_handle" (fm-log-handle lab))
                 (cons "level_name" (nth 0 vals)) (cons "units" (nth 1 vals))
                 (cons "ftf" (nth 2 vals)) (cons "ceiling" (nth 3 vals)) (cons "beam" (nth 4 vals))
                 (cons "typical" (nth 5 vals)) (cons "plant" (nth 6 vals)) (cons "success" (fm-log-bool ok))))
         (if ok "saved" "partial"))
      )
    )
  )
)

(princ)
