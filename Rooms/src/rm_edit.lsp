;;; ==========================================================================
;;; Rooms/src/rm_edit.lsp - ROOMSEDIT: edit a whole room in one dialog
;;; ==========================================================================
;;; Pick any tag of a room or its boundary. The dialog shows the room's name,
;;; type and area, its HVAC and FF sections (each with an enable box, inputs
;;; and results) and the picked tag's options. OK writes ROOM_DATA and rewrites
;;; every tag of the room. Results are recalculated from the inputs unless
;;; Recompute is off (the typed GPM / count is then kept, marked manual).
;;; The area is measured, not typed: re-measure with ROOMS UPdate.
;;; Tile readers shared with the ROOMS dialog (same keys): rm-dlg-hazard,
;;; rm-dlg-custom-sched, rm-dlg-pipe-unit, rm-dlg-ff-pipe-unit, rm-dlg-set-hazard.
;;; *rm-edit-ctx* = (boundary oldData pickedViewType-or-nil) while the dialog is open.

;; Enable / disable dependent tiles
(defun rm-edit-modes (/ hv chw pipe ff vt)
  (setq hv   (= (get_tile "hvac_en") "1")
        chw  (and hv (= (get_tile "chw_en") "1"))
        pipe (and chw (= (get_tile "pipe_en") "1"))
        ff   (= (get_tile "ff_en") "1")
        vt   (nth 2 *rm-edit-ctx*))
  (mode_tile "chw_en"        (if hv 0 1))
  (mode_tile "tonfactor"     (if chw 0 1))
  (mode_tile "gpm_recompute" (if chw 0 1))
  (mode_tile "gpm"           (if (and chw (/= (get_tile "gpm_recompute") "1")) 0 1))
  (mode_tile "pipe_en"       (if chw 0 1))
  (foreach k '("pipe_u_mm" "pipe_u_in" "min_pipe") (mode_tile k (if pipe 0 1)))
  (foreach k '("h_light" "h_ord" "h_extra" "h_custom" "cov_area" "ff_pu_inch" "ff_pu_mm" "cnt_recompute")
    (mode_tile k (if ff 0 1)))
  (mode_tile "custom_sched"  (if (and ff (= (rm-dlg-hazard) "Custom")) 0 1))
  (mode_tile "spr_count"     (if (and ff (/= (get_tile "cnt_recompute") "1")) 0 1))
  (foreach k '("extra" "multiline" "show_floor") (mode_tile k (if vt 0 1)))
  (mode_tile "show_area"     (if (= vt "AREA") 0 1))
)

;; Read the dialog into (data vd) - new room data (recalculated) and the
;; picked tag's view data (nil when the boundary was picked) - or
;; (nil message field) when a value is invalid
(defun rm-edit-read (/ old area name floor tfStr gStr cStr kStr chw manual hv ff vt vd err oldHv)
  (setq old   (nth 1 *rm-edit-ctx*)
        area  (ct-room-get old "area")
        oldHv (ct-room-get old "hvac")
        vt    (nth 2 *rm-edit-ctx*)
        name  (vl-string-trim " \t" (get_tile "name"))
        floor (rm-floor-valid (get_tile "floor"))
        tfStr (vl-string-trim " \t" (get_tile "tonfactor"))
        gStr  (vl-string-trim " \t" (get_tile "gpm"))
        cStr  (vl-string-trim " \t" (get_tile "cov_area"))
        kStr  (vl-string-trim " \t" (get_tile "spr_count")))
  (cond
    ((= name "") (setq err (list "Room name can't be empty." "name")))
    ((null floor) (setq err (list "Floor: at most 10 letters, digits, spaces, dashes or dots (blank = unassigned)." "floor")))
    ;; XDATA strings hold at most 255 characters
    ((> (strlen name) 200) (setq err (list "Room name can be at most 200 characters." "name")))
    ((> (strlen (get_tile "extra")) 200) (setq err (list "Constant Text can be at most 200 characters." "extra")))
    ((= (get_tile "hvac_en") "1")
     (setq chw    (= (get_tile "chw_en") "1")
           manual (and chw (/= (get_tile "gpm_recompute") "1")))
     (cond
       ((and chw (not (and (ct-valid-number-p tfStr) (> (atof tfStr) 0.0))))
        (setq err (list "Area Ton Factor must be a number greater than 0." "tonfactor")))
       ((and manual (not (and (ct-valid-number-p gStr) (>= (atof gStr) 0.0))))
        (setq err (list "GPM must be a number >= 0 (or turn Recompute on)." "gpm")))
       (T
        (setq hv (rm-hvac-calc
                   (list (cons "chw_en"       chw)
                         (cons "ton_factor"   (if (and (ct-valid-number-p tfStr) (> (atof tfStr) 0.0))
                                                (atof tfStr)
                                                (if oldHv (ct-room-get oldHv "ton_factor") *rm-ton-factor*)))
                         (cons "gpm"          (if manual (atof gStr) 0.0))
                         (cons "gpm_manual"   manual)
                         (cons "pipe_en"      (= (get_tile "pipe_en") "1"))
                         (cons "pipe_unit"    (rm-dlg-pipe-unit))
                         (cons "pipe_min_idx" (atoi (get_tile "min_pipe")))
                         (cons "pipe_size"    "")
                         (cons "walls"        (if oldHv (ct-room-get oldHv "walls"))))
                   area)))
     ))
  )
  (if (and (null err) (= (get_tile "ff_en") "1"))
    (cond
      ((not (and (ct-valid-number-p cStr) (> (atof cStr) 0.0)))
       (setq err (list "Area per Sprinkler must be a number greater than 0." "cov_area")))
      ((and (/= (get_tile "cnt_recompute") "1")
            (not (and (ct-valid-uint-p kStr) (<= (strlen kStr) 5) (<= (atoi kStr) 32767))))
       (setq err (list "Sprinklers must be a whole number from 0 to 32767 (or turn Recompute on)." "spr_count")))
      (T
       (setq ff (rm-ff-calc
                  (list (cons "hazard"       (rm-dlg-hazard))
                        (cons "cov_area"     (atof cStr))
                        (cons "spr_count"    (if (ct-valid-uint-p kStr) (atoi kStr) 0))
                        (cons "count_manual" (/= (get_tile "cnt_recompute") "1"))
                        (cons "schedule"     (rm-ff-schedule (rm-dlg-hazard) (rm-dlg-custom-sched)))
                        (cons "pipe_size"    "")
                        (cons "pipe_unit"    (rm-dlg-ff-pipe-unit)))
                  area)))
    )
  )
  ;; a section can't be turned off while its tag is shown
  (cond
    (err nil)
    ((and (/= (get_tile "hvac_en") "1") (ct-room-view (car *rm-edit-ctx*) "HVAC"))
     (setq err (list "This room shows an HVAC tag: remove it with ROOMSTAG before turning HVAC data off." "hvac_en")))
    ((and (/= (get_tile "ff_en") "1") (ct-room-view (car *rm-edit-ctx*) "FF"))
     (setq err (list "This room shows an FF tag: remove it with ROOMSTAG before turning FF data off." "ff_en")))
  )
  (if vt
    (setq vd (list (cons "type"      vt)
                   (cons "multiline" (= (get_tile "multiline") "1"))
                   (cons "extra"     (get_tile "extra"))
                   (cons "show_area" (= (get_tile "show_area") "1"))
                   (cons "show_floor" (= (get_tile "show_floor") "1"))))
  )
  (if err
    (cons nil err)
    (list (ct-room-put
            (ct-room-put
              (ct-room-put (ct-room-put (ct-room-put old "name" name) "floor" floor)
                           "type" (ct-dlg-rtype-get "rtype" *rm-edit-rtypes*))
              "hvac" hv)
            "ff" ff)
          vd)
  )
)

;; Modes + preview of the picked tag (the AREA label when the boundary was picked)
(defun rm-edit-sync (/ res vd)
  (rm-edit-modes)
  (setq res (rm-edit-read))
  (if (car res)
    (progn
      (setq vd (if (cadr res)
                 (cadr res)
                 (list (cons "type" "AREA") (cons "multiline" nil) (cons "extra" "") (cons "show_area" T))))
      (set_tile "preview" (rm-view-label (car res) vd T))
      ;; show the recalculated results in their (disabled) boxes
      (if (and (ct-room-get (car res) "hvac") (= (get_tile "gpm_recompute") "1"))
        (set_tile "gpm" (rtos (ct-room-get (ct-room-get (car res) "hvac") "gpm") 2 *rm-prec*)))
      (if (and (ct-room-get (car res) "ff") (= (get_tile "cnt_recompute") "1"))
        (set_tile "spr_count" (itoa (ct-room-get (ct-room-get (car res) "ff") "spr_count"))))
    )
    (set_tile "preview" "")
  )
)

(defun rm-edit-on-hazard (haz)
  (cond
    ((= haz "Light")    (set_tile "cov_area" "18.6"))
    ((= haz "Ordinary") (set_tile "cov_area" "12.1"))
    ((= haz "Extra")    (set_tile "cov_area" "9.3"))
  )
  (rm-edit-sync)
)

(defun rm-edit-on-pipe-unit (/ curIdx)
  (setq curIdx (atoi (get_tile "min_pipe")))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (rm-dlg-pipe-unit)))
  (set_tile "min_pipe" (itoa curIdx))
  (rm-edit-sync)
)

;; OK: validate; on success the result goes to *rm-edit-result*
(defun rm-edit-accept (/ res)
  (set_tile "error" "")
  (setq res (rm-edit-read))
  (if (car res)
    (progn (setq *rm-edit-result* res) T)
    (progn
      (set_tile "error" (nth 1 res))
      (rm-log-event "WARN" "DIALOG_VALIDATION_FAIL"
        (list (cons "field" (nth 2 res)) (cons "value" (get_tile (nth 2 res)))))
      nil
    )
  )
)

;; Fill the tiles from room data and the picked view
(defun rm-edit-fill (data view / hv ff vd)
  (setq hv (ct-room-get data "hvac")
        ff (ct-room-get data "ff")
        vd (if view (ct-view-data view)))
  (set_tile "name"     (ct-room-get data "name"))
  (set_tile "floor"    (ct-room-floor data))
  (setq *rm-edit-rtypes* (ct-dlg-rtype-fill "rtype" (ct-room-get data "type") (ct-rtypes-load)))
  (set_tile "area_txt" (strcat "Area: " (rtos (ct-room-get data "area") 2 *rm-prec*)
                               " m2 (re-measure with ROOMS UPdate)"))
  (set_tile "bndry"    "Boundary: highlighted")
  ;; HVAC (dialog defaults when the room has no HVAC data yet)
  (set_tile "hvac_en"       (if hv "1" "0"))
  (set_tile "chw_en"        (if (if hv (ct-room-get hv "chw_en") (= *rm-chw-en* "1")) "1" "0"))
  (set_tile "tonfactor"     (ct-num-str (if hv (ct-room-get hv "ton_factor") *rm-ton-factor*)))
  (set_tile "gpm_recompute" (if (and hv (ct-room-get hv "gpm_manual")) "0" "1"))
  (set_tile "gpm"           (rtos (if hv (ct-room-get hv "gpm") 0.0) 2 *rm-prec*))
  (set_tile "pipe_en"       (if (if hv (ct-room-get hv "pipe_en") (= *rm-pipe-en* "1")) "1" "0"))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (if hv (ct-room-get hv "pipe_unit") *rm-pipe-unit*)))
  (set_tile "min_pipe"      (itoa (if hv (ct-room-get hv "pipe_min_idx") *rm-pipe-min-idx*)))
  (set_tile (if (= (if hv (ct-room-get hv "pipe_unit") *rm-pipe-unit*) "inch") "pipe_u_in" "pipe_u_mm") "1")
  (set_tile "walls_txt"     (strcat "Walls: "
                                    (if (and hv (ct-room-get hv "walls"))
                                      (rm-walls-text (ct-room-get hv "walls"))
                                      "none (picked by ROOMS when Wall Areas is on)")))
  ;; FF
  (ct-dlg-fill-list "custom_sched" *rm-sched-names*)
  (set_tile "ff_en"         (if ff "1" "0"))
  (rm-dlg-set-hazard        (if ff (ct-room-get ff "hazard") *rm-hazard*))
  (set_tile "cov_area"      (ct-num-str (if ff (ct-room-get ff "cov_area") *rm-cov-area*)))
  (set_tile "custom_sched"  (itoa (ct-dlg-list-index (if ff (ct-room-get ff "schedule") *rm-custom-sched*)
                                                     *rm-sched-names*)))
  (set_tile (if (= (if ff (ct-room-get ff "pipe_unit") *rm-ff-pipe-unit*) "mm") "ff_pu_mm" "ff_pu_inch") "1")
  (set_tile "cnt_recompute" (if (and ff (ct-room-get ff "count_manual")) "0" "1"))
  (set_tile "spr_count"     (itoa (if ff (ct-room-get ff "spr_count") 0)))
  ;; picked tag
  (if vd
    (progn
      (set_tile "view_txt"  (strcat "Picked tag: " (ct-room-get vd "type")))
      (set_tile "extra"     (ct-room-get vd "extra"))
      (set_tile "multiline" (if (ct-room-get vd "multiline") "1" "0"))
      (set_tile "show_area" (if (ct-room-get vd "show_area") "1" "0"))
      (set_tile "show_floor" (if (ct-room-get vd "show_floor") "1" "0")))
    (set_tile "view_txt" "Picked: the boundary (no tag options)")
  )
)

;; Open the dialog. Returns (newData newVd) or nil on Cancel.
(defun rm-edit-dialog (b data view / dclPath dclId rc)
  (setq dclPath (strcat *rm-root-dir* "src/rm_edit.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      nil
    )
    (progn
      (setq dclId            (load_dialog dclPath)
            *rm-edit-dlg-id* dclId
            *rm-edit-result* nil
            *rm-edit-ctx*    (list b data (if view (ct-view-type view))))
      (if (not (new_dialog "roomsedit_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *rm-edit-dlg-id* nil)
          (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the ROOMSEDIT dialog.")
          nil
        )
        (progn
          (rm-edit-fill data view)
          (rm-edit-sync)
          (foreach k '("name" "rtype" "floor" "show_floor" "hvac_en" "chw_en" "tonfactor" "gpm_recompute" "gpm" "pipe_en"
                       "min_pipe" "ff_en" "cov_area" "custom_sched" "ff_pu_inch" "ff_pu_mm"
                       "cnt_recompute" "spr_count" "extra" "multiline" "show_area")
            (action_tile k "(rm-edit-sync)"))
          (action_tile "pipe_u_mm" "(rm-edit-on-pipe-unit)")
          (action_tile "pipe_u_in" "(rm-edit-on-pipe-unit)")
          (action_tile "h_light"   "(rm-edit-on-hazard \"Light\")")
          (action_tile "h_ord"     "(rm-edit-on-hazard \"Ordinary\")")
          (action_tile "h_extra"   "(rm-edit-on-hazard \"Extra\")")
          (action_tile "h_custom"  "(rm-edit-on-hazard \"Custom\")")
          (action_tile "accept"    "(if (rm-edit-accept) (done_dialog 1))")
          (action_tile "cancel"    "(done_dialog 0)")
          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *rm-edit-dlg-id* nil)
          (if (= rc 1) *rm-edit-result* nil)
        )
      )
    )
  )
)

;; Edit the room of ent (a view or the boundary). Returns T when rewritten.
(defun rm-edit-room (ent / b view data res newData newVd ok)
  (setq b    (ct-room-of ent)
        view (if (ct-view-type ent) ent)
        data (ct-room-data b))
  (cond
    ((null data)
     (princ "\nThis room's data is unreadable (ROOMSCHECK). Nothing changed.")
     (rm-log-event "WARN" "ROOM_EDITED"
       (list (cons "bndry_handle" (rm-log-handle b)) (cons "success" (rm-log-bool nil))
             (cons "reason" "bad_data")))
     nil)
    ((rm-synced-refuse b data "ROOMSEDIT")
     (princ "\nIts tags can still be added or removed with ROOMSTAG, and their options changed with ROOMSMASS.")
     nil)
    (T
     (redraw b 3)
     (setq *rm-edit-bndry* b
           res             (rm-edit-dialog b data view))
     (if (entget b) (redraw b 4))
     (setq *rm-edit-bndry* nil)
     (if res
       (progn
         (setq newData (car res)
               newVd   (cadr res))
         (ct-undo-begin)
         (setq ok (ct-room-write b newData))
         (if ok
           (progn
             (if (and view newVd) (rm-view-write view newData newVd))
             (if (> (rm-views-refresh b newData) 0)
               (princ "\nWarning: some tags could not be rewritten (locked layer?). ROOMSCHECK lists them."))
           )
         )
         (ct-undo-end)
         (if ok
           (princ (strcat "\nEdited: " (rm-room-status newData)))
           (princ "\nCould not write the room data (locked layer?). Nothing changed."))
         (rm-log-event (if ok "INFO" "ERROR") "ROOM_EDITED"
           (append
             (list (cons "bndry_handle" (rm-log-handle b))
                   (cons "view_handle"  (rm-log-handle view))
                   (cons "old_name"     (ct-room-get data "name"))
                   (cons "success"      (rm-log-bool ok)))
             (rm-room-log-fields newData)))
         ok
       )
       nil
     )
    )
  )
)

(princ)
