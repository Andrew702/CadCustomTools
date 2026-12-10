;;; ==========================================================================
;;; Rooms/src/rm_view.lsp - Tag views: labels, placement, refresh, ROOMSTAG
;;; ==========================================================================
;;; A view is an MTEXT carrying ROOMVIEW_DATA (common/ct_room.lsp), linked to
;;; its room boundary. Its text is always rebuilt from the room's data; the
;;; view itself stores only its type and options (multi-line, constant text,
;;; Show Area, floor prefix). Position, height and layer are the MTEXT's own.

;; AREA label: name [sep "Area: x m2"] [sep extra]  (same format as RoomTag)
(defun rm-area-label (roomName areaM2 prec extra sep showArea / out)
  (setq out roomName)
  (if showArea
    (setq out (strcat out sep "Area: " (rtos areaM2 2 prec) "m2"))
  )
  (if (and extra (/= extra ""))
    (setq out (strcat out sep extra))
  )
  out
)

;; Label of view data vd for room data. preview non-nil: dialog preview
;; (ASCII "phi", parts joined by " | " when multi-line). With the view's
;; floor prefix on, the name is "<floor>-<name>" (unassigned floor: name).
(defun rm-view-label (data vd preview / ml sep name area extra hv ff vt)
  (setq ml    (ct-room-get vd "multiline")
        sep   (cond ((and preview ml) " | ") (ml "\\P") (T " "))
        name  (if (ct-room-get vd "show_floor") (ct-room-full-name data) (ct-room-get data "name"))
        area  (ct-room-get data "area")
        extra (ct-room-get vd "extra")
        hv    (ct-room-get data "hvac")
        ff    (ct-room-get data "ff")
        vt    (ct-room-get vd "type"))
  (cond
    ((= vt "HVAC")
     (if (and hv (ct-room-get hv "chw_en"))
       (rm-hvac-label name area *rm-prec* extra sep T (ct-room-get hv "gpm")
                      (if (ct-room-get hv "pipe_en") (ct-room-get hv "pipe_size") nil)
                      preview)
       (rm-hvac-label name area *rm-prec* extra sep nil 0.0 nil preview)))
    ((and (= vt "FF") ff)
     (rm-ff-label name area *rm-prec* (ct-room-get ff "spr_count")
                  (ct-room-get ff "pipe_size") extra sep preview))
    ;; AREA, or an FF view whose room has no FF data
    (T (rm-area-label name area *rm-prec* extra sep
                      (or (/= vt "AREA") (ct-room-get vd "show_area"))))
  )
)

;; View data for a new view of vtype from the dialog defaults
(defun rm-view-new-data (vtype)
  (list (cons "type"      vtype)
        (cons "multiline" (= *rm-multiline* "1"))
        (cons "extra"     *rm-extra*)
        (cons "show_area" (= *rm-show-area* "1"))
        (cons "show_floor" (= *rm-show-floor* "1")))
)

;; Layer choice for new views of vtype
(defun rm-view-layer (vtype)
  (cond ((= vtype "HVAC") *rm-layer-hvac*)
        ((= vtype "FF")   *rm-layer-ff*)
        (T                *rm-layer-area*))
)

;; Create a view of vtype for room b at UCS point pt (attach: 5 middle-centre,
;; 2 top-centre) and link it. Returns the view, or nil (an unlinkable view is
;; erased so no orphan is left).
(defun rm-view-create (b data vtype pt attach / vd ent)
  (setq vd  (rm-view-new-data vtype)
        ent (ct-create-tag-mtext pt *rm-height* (rm-view-label data vd nil) attach
                                 (rm-view-layer vtype)
                                 (ct-view-xdata vtype (ct-room-get vd "multiline")
                                                (ct-room-get vd "extra") (ct-room-get vd "show_area")
                                                (ct-room-get vd "show_floor")))
  )
  (if (and ent (not (ct-bndry-link-new "Rooms" ent b)))
    (progn (entdel ent) (setq ent nil))
  )
  (rm-log-event (if ent "INFO" "WARN") "VIEW_CREATED"
    (list (cons "view_type"    vtype)
          (cons "view_handle"  (rm-log-handle ent))
          (cons "bndry_handle" (rm-log-handle b))
          (cons "room_name"    (ct-room-get data "name"))
          (cons "layer"        (rm-view-layer vtype))
          (cons "success"      (rm-log-bool ent))))
  ent
)

;; Place views of vtypes (in that order) stacked from UCS point pt: the first
;; centred on pt, each next one under the previous. Returns the created views.
(defun rm-views-place (b data pt vtypes / out prev ent p)
  (foreach vt vtypes
    (setq p (if prev
              (ct-point-next-to-tag (vlax-ename->vla-object prev) *rm-height* "below")
              pt))
    (if (and p (setq ent (rm-view-create b data vt p (if prev 2 5))))
      (setq out  (cons ent out)
            prev ent)
    )
  )
  (reverse out)
)

;; Rewrite view tag from room data with view data vd (its options); its
;; position, height and layer are kept. Returns T on success.
(defun rm-view-write (tag data vd)
  (and tag (entget tag)
       (ct-update-tag tag
         (ct-view-xdata (ct-room-get vd "type") (ct-room-get vd "multiline")
                        (ct-room-get vd "extra") (ct-room-get vd "show_area")
                        (ct-room-get vd "show_floor"))
         (rm-view-label data vd nil)
         (cdr (assoc 8 (entget tag)))))
)

;; Rewrite every view of room b from data. Returns the number that failed.
(defun rm-views-refresh (b data / failed vd)
  (setq failed 0)
  (foreach tg (ct-room-views b)
    (if (not (and (setq vd (ct-view-data tg)) (rm-view-write tg data vd)))
      (setq failed (1+ failed))
    )
  )
  failed
)

;; Write data on room b and refresh its views. Returns T when the data was
;; written (a view that couldn't be rewritten, e.g. locked layer, is reported).
(defun rm-room-save (b data / failed)
  (if (ct-room-write b data)
    (progn
      (if (> (setq failed (rm-views-refresh b data)) 0)
        (princ (strcat "\nWarning: " (itoa failed) " tag(s) of " (ct-room-get data "name")
                       " could not be rewritten (locked layer?)."))
      )
      T
    )
    nil
  )
)

;; --------------------------------------------------------------------------
;; ROOMSTAG: add or remove views on a room
;; --------------------------------------------------------------------------

;; Point and attachment for a new view of room b when the user presses Enter:
;; under its lowest view, or the boundary centre when it has none
(defun rm-view-stack-point (b / low lowY obj res minPt maxPt c)
  (foreach tg (ct-room-views b)
    (setq obj (vlax-ename->vla-object tg)
          res (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt)))
    (if (and (not (vl-catch-all-error-p res))
             (or (null lowY) (< (cadr (vlax-safearray->list minPt)) lowY)))
      (setq lowY (cadr (vlax-safearray->list minPt))
            low  tg)
    )
  )
  (cond
    ((and low (setq c (ct-point-next-to-tag (vlax-ename->vla-object low)
                                            (cdr (assoc 40 (entget low))) "below")))
     (list c 2))
    ((setq c (ct-get-area-from-ent b)) (list (cadr c) 5))
    (T nil)
  )
)

;; Names of the views room b shows, e.g. "AREA, HVAC" or "none"
(defun rm-views-text (b / out)
  (foreach vt *ct-view-types*
    (if (ct-room-view b vt)
      (setq out (if out (strcat out ", " vt) vt))
    )
  )
  (if out out "none")
)

;; Add a view of vtype to room b. The room gets that section from the dialog
;; defaults first when it has none (HVAC also picks walls when Wall Areas is
;; on). Returns the new view, or nil.
(defun rm-tag-add (b vtype / data pt pa key)
  (setq data (ct-room-data b)
        key  (cond ((= vtype "HVAC") "hvac") ((= vtype "FF") "ff")))
  (cond
    ((null data)
     (princ "\nThis room's data is unreadable (ROOMSCHECK). Nothing added.")
     nil)
    ((ct-bndry-locked-p b)
     (princ "\nThe room's boundary is on a locked layer. Unlock it to add tags.")
     nil)
    ((and key (null (ct-room-get data key)) (ct-room-synced-p data))
     (princ (strcat "\n" (ct-room-full-name data) " has no " vtype " data. It comes from " (rm-sync-master-name)
                    ": add the " vtype " section there (ROOMSEDIT), then run ROOMSSYNC here."))
     nil)
    (T
     (if (and key (null (ct-room-get data key)))
       (progn
         (setq data (ct-room-put data key
                      (if (= key "hvac")
                        (rm-hvac-new (ct-room-get data "area")
                                     (if (= *rm-wall-en* "1") (rm-calc-room-walls b) nil))
                        (rm-ff-new (ct-room-get data "area")))))
         (if (rm-room-save b data)
           (rm-log-event "INFO" "SECTION_ADDED"
             (append (list (cons "section" key) (cons "bndry_handle" (rm-log-handle b)))
                     (rm-room-log-fields data)))
           (setq data nil)
         )
       )
     )
     (if data
       (progn
         (setq pt (getpoint (strcat "\nInsertion point for the " vtype " tag <stack under the room's tags>: ")))
         (setq pa (if pt (list pt 5) (rm-view-stack-point b)))
         (if pa
           (rm-view-create b data vtype (car pa) (cadr pa))
           (progn (princ "\nCould not find where to place the tag.") nil)
         )
       )
       (progn (princ "\nCould not write the room data (locked layer?).") nil)
     )
    )
  )
)

;; Remove view tag (its room keeps its data). A tag on a locked layer is
;; refused before anything changes. Returns T when erased.
(defun rm-tag-remove (tag / b vt h ok)
  (setq b  (ct-tag-bndry tag)
        vt (ct-view-type tag)
        h  (rm-log-handle tag))
  (if (not (ct-bndry-locked-p tag))
    (progn
      (ct-bndry-unlink tag)
      (entdel tag)
      (setq ok (null (entget tag)))
      ;; not erased after all: link it back so it isn't left an orphan
      (if (and (not ok) b) (ct-bndry-link tag b))
    )
  )
  (rm-log-event (if ok "INFO" "WARN") "VIEW_REMOVED"
    (list (cons "view_type"    vt)
          (cons "view_handle"  h)
          (cons "bndry_handle" (rm-log-handle b))
          (cons "success"      (rm-log-bool ok))))
  ok
)

;; ROOMSTAG loop for one room: each keyword toggles that tag (adds it when
;; missing, removes it when shown). Returns (added removed).
(defun rm-tag-room (b / kw vt added removed tag done)
  (setq added 0 removed 0)
  (while (not done)
    (princ (strcat "\nRoom " (ct-room-name b) " shows: " (rm-views-text b)))
    (initget "Area Hvac Ff")
    (setq kw (getkword "\nToggle a tag [Area/Hvac/Ff] <next room>: "))
    (if (null kw)
      (setq done T)
      (progn
        (setq vt (cond ((= kw "Area") "AREA") ((= kw "Hvac") "HVAC") (T "FF")))
        (if (setq tag (ct-room-view b vt))
          (if (rm-tag-remove tag)
            (progn (setq removed (1+ removed)) (princ (strcat "\n" vt " tag removed (the room keeps its data).")))
            (princ "\nCould not erase the tag (locked layer?).")
          )
          (if (rm-tag-add b vt)
            (setq added (1+ added))
          )
        )
      )
    )
  )
  (list added removed)
)

(princ)
