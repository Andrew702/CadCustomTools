;;; ==========================================================================
;;; Rooms/src/rm_mass.lsp - ROOMSMASS: change many rooms at once
;;; ==========================================================================
;;; One dialog (rm_mass.dcl) where every field has a Change tick; only ticked
;;; fields are written. The dialog returns a change spec (alist, below), and
;;; rm-mass-apply applies it to one room (tests call it directly).
;;; Tile readers shared with the ROOMS dialog (same keys): rm-dlg-hazard,
;;; rm-dlg-custom-sched, rm-dlg-pipe-unit, rm-dlg-ff-pipe-unit, rm-dlg-set-hazard.
;;;
;;; Change spec keys (a key that is missing = not changed):
;;;   "floor" s, "floor_only_unassigned" T/nil, "type" s,
;;;   "hvac_en" T/nil, "chw_en" T/nil, "ton_factor" r,
;;;   "gpm" r (typed, manual) or 'RECOMPUTE, "pipe" (pipeEn unit minIdx),
;;;   "ff_en" T/nil, "hazard" (hazard covArea schedule), "ff_pipe_unit" s,
;;;   "spr_recompute" T,
;;;   "tags" (areaOn hvacOn ffOn), "show_floor" / "multiline" / "show_area" T/nil,
;;;   "extra" s
;;; Rules (plan docs/plans/rooms-floor-mass-plan.md A10-A16): a new room type
;;; keeps each room's number; a section switched off while its tag stays is
;;; refused for that room (skipped, reason hvac_tag_shown / ff_tag_shown);
;;; a section needed by a ticked tag or switched on is made from the
;;; dialog defaults, then the spec's values go on top; removed tags are
;;; erased, added tags stack under the room's tags.

;; Value of key in spec, and T when the spec has the key
(defun rm-mass-has (spec key) (and (assoc key spec) T))
(defun rm-mass-val (spec key) (cdr (assoc key spec)))

;; --------------------------------------------------------------------------
;; Apply to one room
;; --------------------------------------------------------------------------

;; Room data with the spec's room and section fields applied (not written).
;; want = (areaOn hvacOn ffOn) the tags the room will show; b = the room's
;; boundary. A new HVAC section gets no wall areas (picking exterior edges
;; prompts per room, which a batch edit must not do). Returns (newData nil)
;; or (nil reason) when the room must be skipped.
(defun rm-mass-data (b data spec want / new area k hv ff g p hz)
  (setq new  data
        area (ct-room-get data "area"))
  ;; floor
  (if (and (rm-mass-has spec "floor")
           (or (not (rm-mass-val spec "floor_only_unassigned")) (= (ct-room-floor data) "")))
    (setq new (ct-room-put new "floor" (rm-mass-val spec "floor"))))
  ;; type: name keeps its number ("Office#5" -> "Clinic#5"); a name without
  ;; a number is kept as it is
  (if (rm-mass-has spec "type")
    (progn
      (setq k (ct-room-sort-key (ct-room-get data "name")))
      (setq new (ct-room-put new "type" (rm-mass-val spec "type")))
      (if (nth 1 k)
        (setq new (ct-room-put new "name" (strcat (rm-mass-val spec "type") "#" (itoa (nth 2 k))))))))
  ;; sections on / off; a shown tag needs its section
  (setq hv (ct-room-get new "hvac")
        ff (ct-room-get new "ff"))
  ;; switched off explicitly: stays off (refused below when its tag stays)
  (cond
    ((and (rm-mass-has spec "hvac_en") (not (rm-mass-val spec "hvac_en"))) (setq hv nil))
    ((and (null hv) (or (rm-mass-val spec "hvac_en") (cadr want)))
     (setq hv (rm-hvac-new area nil))))
  (cond
    ((and (rm-mass-has spec "ff_en") (not (rm-mass-val spec "ff_en"))) (setq ff nil))
    ((and (null ff) (or (rm-mass-val spec "ff_en") (caddr want)))
     (setq ff (rm-ff-new area))))
  ;; HVAC values
  (if hv
    (progn
      (if (rm-mass-has spec "chw_en") (setq hv (ct-room-put hv "chw_en" (rm-mass-val spec "chw_en"))))
      (if (rm-mass-has spec "ton_factor") (setq hv (ct-room-put hv "ton_factor" (rm-mass-val spec "ton_factor"))))
      (if (rm-mass-has spec "gpm")
        (if (eq (setq g (rm-mass-val spec "gpm")) 'RECOMPUTE)
          (setq hv (ct-room-put hv "gpm_manual" nil))
          (setq hv (ct-room-put (ct-room-put hv "gpm" (float g)) "gpm_manual" T))))
      (if (setq p (rm-mass-val spec "pipe"))
        (setq hv (ct-room-put (ct-room-put (ct-room-put hv "pipe_en" (nth 0 p))
                                           "pipe_unit" (nth 1 p))
                              "pipe_min_idx" (nth 2 p))))))
  ;; FF values
  (if ff
    (progn
      (if (setq hz (rm-mass-val spec "hazard"))
        (setq ff (ct-room-put (ct-room-put (ct-room-put ff "hazard" (nth 0 hz))
                                           "cov_area" (float (nth 1 hz)))
                              "schedule" (nth 2 hz))))
      (if (rm-mass-has spec "ff_pipe_unit") (setq ff (ct-room-put ff "pipe_unit" (rm-mass-val spec "ff_pipe_unit"))))
      (if (rm-mass-val spec "spr_recompute") (setq ff (ct-room-put ff "count_manual" nil)))))
  (setq new (ct-room-put (ct-room-put new "hvac" hv) "ff" ff))
  (cond
    ((and (null hv) (cadr want))  (list nil "hvac_tag_shown"))
    ((and (null ff) (caddr want)) (list nil "ff_tag_shown"))
    (T (list (rm-room-calc new) nil)))
)

;; View data vd with the spec's tag options applied
(defun rm-mass-vd (vd spec)
  (foreach k '("show_floor" "multiline" "show_area" "extra")
    (if (rm-mass-has spec k) (setq vd (ct-room-put vd k (rm-mass-val spec k))))
  )
  vd
)

;; Apply spec to room b. Returns (result reason added removed newData):
;; result "changed" / "unchanged" / "skipped" / "failed"; reason nil or
;; "bad_data" / "locked" / "hvac_tag_shown" / "ff_tag_shown" /
;; "write_failed" / "tags_failed". Nothing is written when nothing would
;; change; a room with a tag on a locked layer is skipped before any write.
(defun rm-mass-apply (b spec / data cur want res new added removed bad vd nvd pa i optChanged)
  (setq data    (ct-room-data b)
        added   0
        removed 0
        bad     0)
  (cond
    ((null data) (list "skipped" "bad_data" 0 0 nil))
    ((ct-bndry-locked-p b) (list "skipped" "locked" 0 0 data))
    (T
     (setq cur  (mapcar '(lambda (vt) (if (ct-room-view b vt) T nil)) *ct-view-types*)
           want (if (rm-mass-has spec "tags") (rm-mass-val spec "tags") cur)
           res  (rm-mass-data b data spec want)
           new  (car res))
     (foreach tg (ct-room-views b)
       (if (and (setq vd (ct-view-data tg)) (not (equal vd (rm-mass-vd vd spec)))) (setq optChanged T)))
     ;; a synced copy (ROOMSSYNC) takes tag changes only: its data comes from
     ;; the master. rm-mass-data recalculates with this drawing's settings, so
     ;; "no data change" means new = data recalculated here; the master's data
     ;; is then kept as it is.
     (if (and new (ct-room-synced-p data) (equal new (rm-room-calc data) 1e-9))
       (setq new data))
     (cond
       ((null new) (list "skipped" (cadr res) 0 0 data))
       ((and (equal new data 1e-9) (equal cur want) (not optChanged)) (list "unchanged" nil 0 0 data))
       ((and (ct-room-synced-p data) (not (equal new data 1e-9))) (list "skipped" "synced" 0 0 data))
       ((vl-some 'ct-bndry-locked-p (ct-room-views b)) (list "skipped" "locked" 0 0 data))
       ((not (ct-room-write b new)) (list "failed" "write_failed" 0 0 data))
       (T
        ;; tags: remove the unticked, then add the missing (stacked)
        (setq i 0)
        (foreach vt *ct-view-types*
          (if (and (nth i cur) (not (nth i want)))
            (if (rm-tag-remove (ct-room-view b vt)) (setq removed (1+ removed)) (setq bad (1+ bad))))
          (setq i (1+ i))
        )
        (setq i 0)
        (foreach vt *ct-view-types*
          (if (and (nth i want) (not (nth i cur)))
            (if (and (setq pa (rm-view-stack-point b)) (rm-view-create b new vt (car pa) (cadr pa)))
              (setq added (1+ added))
              (setq bad (1+ bad))))
          (setq i (1+ i))
        )
        ;; every tag: spec options, text rebuilt from the new data
        (foreach tg (ct-room-views b)
          (setq vd  (ct-view-data tg)
                nvd (if vd (rm-mass-vd vd spec)))
          (if (not (and nvd (rm-view-write tg new nvd)))
            (setq bad (1+ bad))
          )
        )
        (list (if (> bad 0) "failed" "changed")
              (if (> bad 0) "tags_failed" nil)
              added removed new)
       )
     )
    )
  )
)

;; --------------------------------------------------------------------------
;; Dialog
;; --------------------------------------------------------------------------

;; Value tiles of each Change tick
(setq *rm-mass-groups*
  '(("c_floor"     "floor" "floor_unassigned")
    ("c_rtype"     "rtype")
    ("c_tags"      "show_area_v" "show_hvac_v" "show_ff_v")
    ("c_prefix"    "show_floor")
    ("c_multiline" "multiline")
    ("c_extra"     "extra")
    ("c_show_area" "show_area")
    ("c_hvac_en"   "hvac_en")
    ("c_chw"       "chw_en")
    ("c_tonfactor" "tonfactor")
    ("c_gpm"       "gpm_recompute" "gpm")
    ("c_pipe"      "pipe_en" "pipe_u_mm" "pipe_u_in" "min_pipe")
    ("c_ff_en"     "ff_en")
    ("c_hazard"    "h_light" "h_ord" "h_extra" "h_custom" "cov_area" "custom_sched")
    ("c_ff_pipe"   "ff_pu_inch" "ff_pu_mm")
    ("c_spr"       "spr_recompute")))

;; T when the Change tick c is on
(defun rm-mass-on (c) (= (get_tile c) "1"))

;; Enable the value tiles of ticked groups only
(defun rm-mass-modes ()
  (foreach g *rm-mass-groups*
    (foreach k (cdr g) (mode_tile k (if (rm-mass-on (car g)) 0 1)))
  )
  (if (rm-mass-on "c_gpm")
    (mode_tile "gpm" (if (= (get_tile "gpm_recompute") "1") 1 0)))
  (if (rm-mass-on "c_hazard")
    (mode_tile "custom_sched" (if (= (rm-dlg-hazard) "Custom") 0 1)))
)

(defun rm-mass-on-hazard (haz)
  (cond
    ((= haz "Light")    (set_tile "cov_area" "18.6"))
    ((= haz "Ordinary") (set_tile "cov_area" "12.1"))
    ((= haz "Extra")    (set_tile "cov_area" "9.3"))
  )
  (rm-mass-modes)
)

(defun rm-mass-on-pipe-unit (/ curIdx)
  (setq curIdx (atoi (get_tile "min_pipe")))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (rm-dlg-pipe-unit)))
  (set_tile "min_pipe" (itoa curIdx))
)

(defun rm-mass-fail (field msg)
  (set_tile "error" msg)
  (rm-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" (get_tile field))))
  nil
)

;; Read the ticked fields into a change spec. Returns the spec, or nil after
;; showing an error (invalid value, or nothing ticked).
(defun rm-mass-read (/ spec floor rt tfStr gStr cStr hz)
  (set_tile "error" "")
  (setq floor (rm-floor-valid (get_tile "floor"))
        rt    (ct-dlg-rtype-get "rtype" *rm-mass-rtypes*)
        tfStr (vl-string-trim " \t" (get_tile "tonfactor"))
        gStr  (vl-string-trim " \t" (get_tile "gpm"))
        cStr  (vl-string-trim " \t" (get_tile "cov_area")))
  (cond
    ((not (vl-some '(lambda (g) (rm-mass-on (car g))) *rm-mass-groups*))
     (set_tile "error" "Tick Change next to at least one field.") nil)
    ((and (rm-mass-on "c_floor") (null floor))
     (rm-mass-fail "floor" "Floor: at most 10 letters, digits, spaces, dashes or dots (blank = unassigned)."))
    ((and (rm-mass-on "c_rtype") (not (ct-rtype-allowed-p rt *rm-mass-rtype-rows*)))
     (rm-mass-fail "rtype" "Pick a Room Type from the list (common/room_types.csv)."))
    ((and (rm-mass-on "c_extra") (> (strlen (get_tile "extra")) 200))
     (rm-mass-fail "extra" "Constant Text can be at most 200 characters."))
    ((and (rm-mass-on "c_tonfactor") (not (and (ct-valid-number-p tfStr) (> (atof tfStr) 0.0))))
     (rm-mass-fail "tonfactor" "Area Ton Factor must be a number greater than 0."))
    ((and (rm-mass-on "c_gpm") (/= (get_tile "gpm_recompute") "1")
          (not (and (ct-valid-number-p gStr) (>= (atof gStr) 0.0))))
     (rm-mass-fail "gpm" "GPM must be a number >= 0 (or tick Recompute GPM)."))
    ((and (rm-mass-on "c_hazard") (not (and (ct-valid-number-p cStr) (> (atof cStr) 0.0))))
     (rm-mass-fail "cov_area" "Area per Sprinkler must be a number greater than 0."))
    (T
     (if (rm-mass-on "c_floor")
       (setq spec (append spec (list (cons "floor" floor)
                                     (cons "floor_only_unassigned" (= (get_tile "floor_unassigned") "1"))))))
     (if (rm-mass-on "c_rtype") (setq spec (append spec (list (cons "type" rt)))))
     (if (rm-mass-on "c_tags")
       (setq spec (append spec (list (cons "tags" (mapcar '(lambda (k) (= (get_tile k) "1"))
                                                          '("show_area_v" "show_hvac_v" "show_ff_v")))))))
     (if (rm-mass-on "c_prefix")    (setq spec (append spec (list (cons "show_floor" (= (get_tile "show_floor") "1"))))))
     (if (rm-mass-on "c_multiline") (setq spec (append spec (list (cons "multiline" (= (get_tile "multiline") "1"))))))
     (if (rm-mass-on "c_extra")     (setq spec (append spec (list (cons "extra" (get_tile "extra"))))))
     (if (rm-mass-on "c_show_area") (setq spec (append spec (list (cons "show_area" (= (get_tile "show_area") "1"))))))
     (if (rm-mass-on "c_hvac_en")   (setq spec (append spec (list (cons "hvac_en" (= (get_tile "hvac_en") "1"))))))
     (if (rm-mass-on "c_chw")       (setq spec (append spec (list (cons "chw_en" (= (get_tile "chw_en") "1"))))))
     (if (rm-mass-on "c_tonfactor") (setq spec (append spec (list (cons "ton_factor" (atof tfStr))))))
     (if (rm-mass-on "c_gpm")
       (setq spec (append spec (list (cons "gpm" (if (= (get_tile "gpm_recompute") "1") 'RECOMPUTE (atof gStr)))))))
     (if (rm-mass-on "c_pipe")
       (setq spec (append spec (list (cons "pipe" (list (= (get_tile "pipe_en") "1") (rm-dlg-pipe-unit)
                                                        (atoi (get_tile "min_pipe"))))))))
     (if (rm-mass-on "c_ff_en")     (setq spec (append spec (list (cons "ff_en" (= (get_tile "ff_en") "1"))))))
     (if (rm-mass-on "c_hazard")
       (setq hz   (rm-dlg-hazard)
             spec (append spec (list (cons "hazard" (list hz (atof cStr)
                                                          (rm-ff-schedule hz (rm-dlg-custom-sched))))))))
     (if (rm-mass-on "c_ff_pipe")   (setq spec (append spec (list (cons "ff_pipe_unit" (rm-dlg-ff-pipe-unit))))))
     (if (and (rm-mass-on "c_spr") (= (get_tile "spr_recompute") "1"))
       (setq spec (append spec (list (cons "spr_recompute" T)))))
     spec
    )
  )
)

;; OK: read the spec into *rm-mass-result*; T when the dialog may close
(defun rm-mass-accept (/ spec)
  (if (setq spec (rm-mass-read))
    (progn (setq *rm-mass-result* spec) T)
    nil)
)

;; Open the dialog for n rooms (all = T when Enter picked every room).
;; Returns the change spec, or nil on Cancel.
(defun rm-mass-dialog (n all / dclPath dclId rc)
  (setq dclPath (strcat *rm-root-dir* "src/rm_mass.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      nil
    )
    (progn
      (setq dclId            (load_dialog dclPath)
            *rm-mass-dlg-id* dclId   ; unloaded by c:ROOMSMASS's *error* if a callback fails
            *rm-mass-result* nil)
      (if (not (new_dialog "roomsmass_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *rm-mass-dlg-id* nil)
          (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the ROOMSMASS dialog.")
          nil
        )
        (progn
          (set_tile "count_txt" (strcat (if all "ALL rooms in the drawing (" "") (itoa n) " room(s)"
                                        (if all ")" " selected") ". Only ticked fields change."))
          (setq *rm-mass-rtype-rows* (ct-rtypes-load)
                *rm-mass-rtypes*     (ct-dlg-rtype-fill "rtype" *rm-rtype* *rm-mass-rtype-rows*))
          ;; values start from the ROOMS dialog defaults
          (set_tile "floor"            *rm-floor*)
          (set_tile "floor_unassigned" "1")
          (set_tile "show_area_v"      *rm-show-area-v*)
          (set_tile "show_hvac_v"      *rm-show-hvac-v*)
          (set_tile "show_ff_v"        *rm-show-ff-v*)
          (set_tile "show_floor"       *rm-show-floor*)
          (set_tile "multiline"        *rm-multiline*)
          (set_tile "extra"            *rm-extra*)
          (set_tile "show_area"        *rm-show-area*)
          (set_tile "hvac_en"          "1")
          (set_tile "chw_en"           *rm-chw-en*)
          (set_tile "tonfactor"        (ct-num-str *rm-ton-factor*))
          (set_tile "gpm_recompute"    "1")
          (set_tile "gpm"              "0")
          (set_tile "pipe_en"          *rm-pipe-en*)
          (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels *rm-pipe-unit*))
          (set_tile "min_pipe"         (itoa *rm-pipe-min-idx*))
          (set_tile (if (= *rm-pipe-unit* "inch") "pipe_u_in" "pipe_u_mm") "1")
          (set_tile "ff_en"            "1")
          (rm-dlg-set-hazard           *rm-hazard*)
          (set_tile "cov_area"         *rm-cov-str*)
          (ct-dlg-fill-list "custom_sched" *rm-sched-names*)
          (set_tile "custom_sched"     (itoa (ct-dlg-list-index *rm-custom-sched* *rm-sched-names*)))
          (set_tile (if (= *rm-ff-pipe-unit* "mm") "ff_pu_mm" "ff_pu_inch") "1")
          (set_tile "spr_recompute"    "1")
          (rm-mass-modes)
          (foreach g *rm-mass-groups* (action_tile (car g) "(rm-mass-modes)"))
          (action_tile "gpm_recompute" "(rm-mass-modes)")
          (action_tile "pipe_u_mm"     "(rm-mass-on-pipe-unit)")
          (action_tile "pipe_u_in"     "(rm-mass-on-pipe-unit)")
          (action_tile "h_light"       "(rm-mass-on-hazard \"Light\")")
          (action_tile "h_ord"         "(rm-mass-on-hazard \"Ordinary\")")
          (action_tile "h_extra"       "(rm-mass-on-hazard \"Extra\")")
          (action_tile "h_custom"      "(rm-mass-on-hazard \"Custom\")")
          (action_tile "accept"        "(if (rm-mass-accept) (done_dialog 1))")
          (action_tile "cancel"        "(done_dialog 0)")
          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *rm-mass-dlg-id* nil)
          (if (= rc 1) *rm-mass-result* nil)
        )
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Run
;; --------------------------------------------------------------------------

;; Apply spec to every room in rooms (one undo group), log MASS_ROOM per
;; room and MASS_COMPLETE. Returns (changed unchanged skipped failed).
(defun rm-mass-run (rooms spec / res counts r)
  (setq counts (list 0 0 0 0))
  (ct-undo-begin)
  (foreach b rooms
    (setq res (rm-mass-apply b spec)
          r   (car res))
    (setq counts (list (+ (nth 0 counts) (if (= r "changed") 1 0))
                       (+ (nth 1 counts) (if (= r "unchanged") 1 0))
                       (+ (nth 2 counts) (if (= r "skipped") 1 0))
                       (+ (nth 3 counts) (if (= r "failed") 1 0))))
    (if (member r '("skipped" "failed"))
      (princ (strcat "\n  " (if (nth 4 res) (ct-room-full-name (nth 4 res)) "?") ": " r " (" (nth 1 res) ")")))
    (rm-log-event (if (member r '("skipped" "failed")) "WARN" "INFO") "MASS_ROOM"
      (append
        (list (cons "bndry_handle" (rm-log-handle b))
              (cons "result"       r)
              (cons "reason"       (nth 1 res))
              (cons "tags_added"   (nth 2 res))
              (cons "tags_removed" (nth 3 res)))
        (if (nth 4 res) (rm-room-log-fields (nth 4 res)))))
  )
  (ct-undo-end)
  (rm-log-event "INFO" "MASS_COMPLETE"
    (list (cons "room_count" (length rooms))
          (cons "fields"     (mapcar 'car spec))
          (cons "changed"    (nth 0 counts))
          (cons "unchanged"  (nth 1 counts))
          (cons "skipped"    (nth 2 counts))
          (cons "failed"     (nth 3 counts))))
  (princ (strcat "\nROOMSMASS: " (itoa (nth 0 counts)) " changed, " (itoa (nth 1 counts)) " unchanged, "
                 (itoa (nth 2 counts)) " skipped, " (itoa (nth 3 counts)) " failed (one U undoes it)."))
  counts
)

(princ)
