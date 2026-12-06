;;; ==========================================================================
;;; FloorModel/src/fm_check.lsp - Build the picked floors, log their issues,
;;; and show them in a list with Zoom (FMCHECK, FMEXPORT)
;;; ==========================================================================

;; Build a model for each config record in cfgs. Logs FLOOR_BUILT and one
;; CHECK_ISSUE per issue. Returns the models.
(defun fm-run-floors (cfgs settings / allCfgs rtypes layerMap models m issues nErr)
  (setq allCfgs  (mapcar '(lambda (e) (fm-config-read e settings)) (fm-config-ents))
        rtypes   (ct-rtypes-load)
        layerMap (fm-layer-map-load))
  (if (null rtypes)
    (fm-log-event "WARN" "RTYPES_MISSING" (list (cons "path" (ct-rtypes-path)))))
  (foreach cfg cfgs
    (princ (strcat "\nReading floor " (fm-config-level cfg) "..."))
    (setq m (fm-build-floor cfg allCfgs settings rtypes layerMap))
    ;; layer map problems belong to every floor (only when the floor itself reads)
    (if (not (fm-get (fm-get m "config") "bad"))
      (setq m (subst (cons "issues" (append (fm-get m "issues") (fm-layer-map-issues layerMap)))
                     (assoc "issues" m) m)))
    (setq issues (fm-get m "issues")
          nErr   (length (fm-issue-errors issues)))
    (foreach is issues
      (fm-log-event (fm-get is "level") "CHECK_ISSUE"
        (list (cons "level_name" (fm-config-level cfg))
              (cons "code"       (fm-get is "code"))
              (cons "message"    (fm-get is "msg"))
              (cons "handles"    (mapcar 'fm-log-handle (fm-get is "ents"))))))
    (fm-log-event (if (> nErr 0) "WARN" "INFO") "FLOOR_BUILT"
      (append
        (list (cons "level_name"    (fm-config-level cfg))
              (cons "config_handle" (fm-get cfg "handle"))
              (cons "errors"        nErr)
              (cons "warnings"      (- (length issues) nErr))
              (cons "layer_map"     (if layerMap (length layerMap) 0)))
        (fm-get m "stats")))
    (setq models (cons m models))
  )
  (reverse models)
)

;; Warnings about the layer map itself: none found, or rows with a bad role
(defun fm-layer-map-issues (layerMap)
  (append
    (if (null layerMap)
      (list (fm-issue "WARN" "no_layer_map"
              (strcat "No layer map (" (if (fm-layer-map-path) (fm-layer-map-path) "save the drawing first")
                      "): no walls, columns or other elements are read. Run FMLAYERS.")
              nil nil)))
    (if *fm-layermap-bad*
      (list (fm-issue "WARN" "layermap_bad_role"
              (strcat "Layer map rows with an unknown role are ignored: " (fm-join *fm-layermap-bad* ", ") ".")
              nil nil)))
  )
)

;; List line of an issue
(defun fm-issue-line (level is)
  (strcat (if (= (fm-get is "level") "ERROR") "ERROR " "warn  ") " " level "  " (fm-get is "msg"))
)

;; Zoom to an issue's entities (or its point) and select them
(defun fm-zoom-issue (is / ents ss minPt maxPt res lo hi p r)
  (setq ents (vl-remove-if-not '(lambda (e) (and e (entget e))) (fm-get is "ents")))
  (foreach e ents
    (setq res (vl-catch-all-apply 'vla-GetBoundingBox (list (vlax-ename->vla-object e) 'minPt 'maxPt)))
    (if (not (vl-catch-all-error-p res))
      (setq lo (if lo (mapcar 'min lo (vlax-safearray->list minPt)) (vlax-safearray->list minPt))
            hi (if hi (mapcar 'max hi (vlax-safearray->list maxPt)) (vlax-safearray->list maxPt))))
  )
  (if (and (null lo) (setq p (fm-get is "pt")))
    (setq r  (* 0.02 (max 1.0 (getvar "VIEWSIZE")))
          lo (list (- (car p) r) (- (cadr p) r) 0.0)
          hi (list (+ (car p) r) (+ (cadr p) r) 0.0)))
  (if lo
    (progn
      (setq r  (* 0.25 (max (- (car hi) (car lo)) (- (cadr hi) (cadr lo)) 1e-6))
            lo (list (- (car lo) r) (- (cadr lo) r) 0.0)
            hi (list (+ (car hi) r) (+ (cadr hi) r) 0.0))
      (command "_.ZOOM" "_W" "_non" (trans lo 0 1) "_non" (trans hi 0 1))
      (if ents
        (progn
          (setq ss (ssadd))
          (foreach e ents (ssadd e ss))
          (sssetfirst nil ss)))
      T
    )
    (progn (princ "\nThis problem has no place to zoom to.") nil)
  )
)

;; Show rows ((levelName . issue) ...) in the check dialog until Close.
;; summary = the line above the list.
(defun fm-check-dialog (rows summary / dclPath dclId rc sel is)
  (setq dclPath (strcat *fm-root-dir* "src/fm_check.dcl")
        sel     "0"
        rc      2)
  (while (= rc 2)
    (setq dclId      (load_dialog dclPath)
          *fm-dlg-id* dclId)
    (if (not (new_dialog "fmcheck_dlg" dclId))
      (progn
        (if (> dclId 0) (unload_dialog dclId))
        (setq *fm-dlg-id* nil rc 0)
        (fm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
        (princ "\nError: Could not open the FloorModel Check dialog.")
      )
      (progn
        (set_tile "summary" summary)
        (ct-dlg-fill-list "issues" (mapcar '(lambda (r) (fm-issue-line (car r) (cdr r))) rows))
        (if rows (set_tile "issues" sel))
        (if (null rows) (mode_tile "zoom" 1))
        (action_tile "issues" "(setq sel $value)")
        (action_tile "zoom" "(setq sel (get_tile \"issues\")) (done_dialog 2)")
        (action_tile "accept" "(done_dialog 0)")
        (setq rc (start_dialog))
        (unload_dialog dclId)
        (setq *fm-dlg-id* nil)
        (if (and (= rc 2) (/= sel "") (setq is (cdr (nth (atoi sel) rows))))
          (progn
            (fm-log-event "INFO" "CHECK_ZOOM" (list (cons "code" (fm-get is "code"))))
            (fm-zoom-issue is)
            (princ (strcat "\n" (fm-get is "msg")))
            (getstring "\nPress Enter to return to the list: ")
            (sssetfirst nil nil)))
      )
    )
  )
)

;; Rows for fm-check-dialog from models, errors first
(defun fm-check-rows (models / errs warns lvl)
  (foreach m models
    (setq lvl (fm-config-level (fm-get m "config")))
    (foreach is (fm-get m "issues")
      (if (= (fm-get is "level") "ERROR")
        (setq errs (cons (cons lvl is) errs))
        (setq warns (cons (cons lvl is) warns))))
  )
  (append (reverse errs) (reverse warns))
)

(princ)
