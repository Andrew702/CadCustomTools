;;; ==========================================================================
;;; Rooms/src/rm_room.lsp - Room data: build, calculate, number, move
;;; ==========================================================================
;;; Room data format and read/write: common/ct_room.lsp. A room keeps the
;;; inputs it was calculated with; the dialog globals (rm_state.lsp) are only
;;; the defaults for new rooms and new sections. Results (GPM, pipe sizes,
;;; sprinkler count) are always recalculated from the room's own inputs,
;;; except a GPM or count marked manual (typed in ROOMSEDIT, Recompute off).

;; --------------------------------------------------------------------------
;; Numbering (read from the drawing, no session counters)
;; --------------------------------------------------------------------------

;; Floor text check: trimmed, at most 10 characters, letters / digits /
;; space / dash / dot ("" = unassigned is valid). Returns the trimmed text or nil.
(defun rm-floor-valid (str / s ok)
  (if (= (type str) 'STR)
    (progn
      (setq s  (vl-string-trim " \t" str)
            ok (<= (strlen s) 10))
      (foreach ch (vl-string->list s)
        (if (not (or (<= 48 ch 57) (<= 65 ch 90) (<= 97 ch 122) (member ch '(32 45 46))))
          (setq ok nil))
      )
      (if ok s nil)))
)

;; T when room data is on floor (case-insensitive; "" = unassigned)
(defun rm-on-floor-p (data floor)
  (= (strcase (ct-room-floor data)) (strcase (if floor floor "")))
)

;; Next number for floor + rtype: with a start number set (rm_state.lsp)
;; that number, even when a room already has it; otherwise the highest N
;; among the rooms of that floor named "<rtype>#N" (case-insensitive) + 1, or 1
(defun rm-next-num (floor rtype)
  (rm-next-num-from floor rtype (rm-start-num-get floor rtype))
)

;; Next number for floor + rtype counted from start (nil = automatic)
(defun rm-next-num-from (floor rtype start / up mx k d)
  (if start
    start
    (progn
      (setq up (strcase rtype)
            mx 0)
      (foreach b (ct-room-all T)
        (if (and (setq d (ct-room-data b)) (rm-on-floor-p d floor))
          (progn
            (setq k (ct-room-sort-key (ct-room-get d "name")))
            (if (and (nth 1 k) (= (nth 0 k) up))
              (setq mx (max mx (nth 2 k)))
            )
          )
        )
      )
      (1+ mx)))
)

;; Number of a room name of rtype ("Clinic#5" -> 5), or nil
(defun rm-name-num (rtype name / k)
  (if (and (= (type rtype) 'STR) (= (type name) 'STR))
    (progn
      (setq k (ct-room-sort-key name))
      (if (and (nth 1 k) (= (nth 0 k) (strcase rtype))) (nth 2 k))))
)

;; Move the start number of room data's floor + type on after the room took
;; it (step 1), or back after that room was undone (step -1). Does nothing
;; when there is no start number or the name is not the number next to it.
(defun rm-start-num-step (data step / floor rtype st n)
  (setq floor (ct-room-floor data)
        rtype (ct-room-get data "type"))
  (if (and (= (type rtype) 'STR)
           (setq st (rm-start-num-get floor rtype))
           (setq n (rm-name-num rtype (ct-room-get data "name")))
           (= n (if (> step 0) st (1- st)))
           (> (+ st step) 0))
    (rm-start-num-set floor rtype (+ st step)))
)

;; NUmber at the ROOMS pick prompt: set or clear the start number of the
;; current floor + room type (saved in the drawing). Enter keeps it.
(defun rm-prompt-start-num (/ rt lbl cur n)
  (setq rt  (if (= *rm-rtype* "") "Room" *rm-rtype*)
        lbl (rm-floor-label *rm-floor* rt)
        cur (rm-start-num-get *rm-floor* rt))
  (initget 6 "Auto")
  (setq n (getint (strcat "\nStart number for " lbl "# (Auto = highest + 1) [Auto] <"
                          (if cur (itoa cur) "Auto") ">: ")))
  (if n
    (if (rm-start-num-save *rm-floor* rt (if (= n "Auto") nil n) "prompt")
      (princ (strcat "\nNext room: " (rm-next-name rt)))))
  (princ)
)

;; Name the next room of rtype on the current floor gets, as shown in
;; prompts ("GF-Office#5", "Office#5" when unassigned)
(defun rm-next-name (rtype)
  (strcat (rm-floor-label *rm-floor* rtype) "#" (itoa (rm-next-num *rm-floor* rtype)))
)

;; --------------------------------------------------------------------------
;; Calculations
;; --------------------------------------------------------------------------

;; HVAC section hv with GPM (unless manual) and pipe size recalculated for areaM2
(defun rm-hvac-calc (hv areaM2 / chw gpm)
  (setq chw (ct-room-get hv "chw_en")
        gpm (cond
              ((not chw) 0.0)
              ((ct-room-get hv "gpm_manual") (ct-room-get hv "gpm"))
              (T (rm-calc-chw areaM2 (ct-room-get hv "ton_factor") *rm-prec*))))
  (ct-room-put
    (ct-room-put hv "gpm" (float gpm))
    "pipe_size"
    (if (and chw (ct-room-get hv "pipe_en"))
      (ct-pipe-size gpm (ct-room-get hv "pipe_min_idx") (ct-room-get hv "pipe_unit"))
      ""))
)

;; New HVAC section from the dialog defaults, calculated for areaM2
(defun rm-hvac-new (areaM2 walls)
  (rm-hvac-calc
    (list (cons "chw_en"       (= *rm-chw-en* "1"))
          (cons "ton_factor"   (float *rm-ton-factor*))
          (cons "gpm"          0.0)
          (cons "gpm_manual"   nil)
          (cons "pipe_en"      (= *rm-pipe-en* "1"))
          (cons "pipe_unit"    *rm-pipe-unit*)
          (cons "pipe_min_idx" *rm-pipe-min-idx*)
          (cons "pipe_size"    "")
          (cons "walls"        walls))
    areaM2)
)

;; FF section ff with sprinkler count (unless manual) and pipe size recalculated
(defun rm-ff-calc (ff areaM2 / cnt)
  (setq cnt (if (ct-room-get ff "count_manual")
              (ct-room-get ff "spr_count")
              (rm-calc-sprinklers areaM2 (ct-room-get ff "cov_area"))))
  (ct-room-put
    (ct-room-put ff "spr_count" cnt)
    "pipe_size"
    (rm-ff-pipe-size cnt (ct-room-get ff "schedule") (ct-room-get ff "pipe_unit")))
)

;; New FF section from the dialog defaults, calculated for areaM2
(defun rm-ff-new (areaM2)
  (rm-ff-calc
    (list (cons "hazard"       *rm-hazard*)
          (cons "cov_area"     (float *rm-cov-area*))
          (cons "spr_count"    0)
          (cons "count_manual" nil)
          (cons "schedule"     (rm-ff-schedule *rm-hazard* *rm-custom-sched*))
          (cons "pipe_size"    "")
          (cons "pipe_unit"    *rm-ff-pipe-unit*))
    areaM2)
)

;; Room data with every section recalculated for its stored area
(defun rm-room-calc (data / area hv ff)
  (setq area (ct-room-get data "area")
        hv   (ct-room-get data "hvac")
        ff   (ct-room-get data "ff"))
  (if hv (setq data (ct-room-put data "hvac" (rm-hvac-calc hv area))))
  (if ff (setq data (ct-room-put data "ff" (rm-ff-calc ff area))))
  data
)

;; Room data re-measured: raw area, m2 area (drawing settings), sections
(defun rm-room-set-area (data rawArea)
  (rm-room-calc
    (ct-room-put (ct-room-put data "raw_area" (float rawArea))
                 "area" (rm-calc-area rawArea)))
)

;; New room data. withHvac / withFf create those sections (dialog defaults);
;; walls = HAP walls value or nil (HVAC only)
(defun rm-room-new-data (name rtype rawArea withHvac withFf walls / area)
  (setq area (rm-calc-area rawArea))
  (list (cons "name"     name)
        (cons "type"     rtype)
        (cons "floor"    (if *rm-floor* *rm-floor* ""))
        (cons "raw_area" (float rawArea))
        (cons "area"     area)
        (cons "hvac"     (if withHvac (rm-hvac-new area walls)))
        (cons "ff"       (if withFf (rm-ff-new area))))
)

;; Raw CAD area of boundary b, or nil
(defun rm-bndry-raw-area (b / a)
  (if (and b (entget b))
    (progn
      (setq a (vl-catch-all-apply 'vla-get-Area (list (vlax-ename->vla-object b))))
      (if (and (numberp a) (> a 0.0)) a nil)
    )
  )
)

;; --------------------------------------------------------------------------
;; Status text and log fields
;; --------------------------------------------------------------------------

;; "Cafe#3 -> 24.53 m2 | CHW 3.92 gpm, phi 25mm | 2 sprinklers (Light)"
(defun rm-room-status (data / hv ff out)
  (setq hv  (ct-room-get data "hvac")
        ff  (ct-room-get data "ff")
        out (strcat (ct-room-get data "name") " -> " (rtos (ct-room-get data "area") 2 *rm-prec*) " m2"))
  (if (and hv (ct-room-get hv "chw_en"))
    (setq out (strcat out " | CHW " (rtos (ct-room-get hv "gpm") 2 *rm-prec*) " gpm"
                      (if (ct-room-get hv "gpm_manual") " (manual)" "")
                      (if (/= (ct-room-get hv "pipe_size") "")
                        (strcat ", phi " (ct-room-get hv "pipe_size"))
                        ""))))
  (if (and hv (ct-room-get hv "walls"))
    (setq out (strcat out " | Walls: " (rm-walls-text (ct-room-get hv "walls")))))
  (if ff
    (setq out (strcat out " | " (itoa (ct-room-get ff "spr_count")) " sprinklers ("
                      (ct-room-get ff "hazard")
                      (if (ct-room-get ff "count_manual") ", manual" "")
                      ")")))
  out
)

;; Log fields describing room data (for ROOM_* events)
(defun rm-room-log-fields (data / hv ff)
  (setq hv (ct-room-get data "hvac")
        ff (ct-room-get data "ff"))
  (list (cons "room_name"    (ct-room-get data "name"))
        (cons "rtype"        (ct-room-get data "type"))
        (cons "floor"        (ct-room-floor data))
        (cons "raw_area"     (float (ct-room-get data "raw_area")))
        (cons "area_m2"      (float (ct-room-get data "area")))
        (cons "factor"       (float *rm-factor*))
        (cons "bias"         (float *rm-bias*))
        (cons "round_mode"   *rm-round-mode*)
        (cons "prec"         *rm-prec*)
        (cons "hvac"         (rm-log-bool hv))
        (cons "chw_en"       (rm-log-bool (and hv (ct-room-get hv "chw_en"))))
        (cons "ton_factor"   (if hv (float (ct-room-get hv "ton_factor")) nil))
        (cons "chw_gpm"      (if hv (float (ct-room-get hv "gpm")) nil))
        (cons "gpm_manual"   (rm-log-bool (and hv (ct-room-get hv "gpm_manual"))))
        (cons "pipe_size"    (if hv (ct-room-get hv "pipe_size") nil))
        (cons "walls"        (rm-log-bool (and hv (ct-room-get hv "walls"))))
        (cons "ff"           (rm-log-bool ff))
        (cons "hazard"       (if ff (ct-room-get ff "hazard") nil))
        (cons "cov_area"     (if ff (float (ct-room-get ff "cov_area")) nil))
        (cons "sprinklers"   (if ff (ct-room-get ff "spr_count") nil))
        (cons "count_manual" (rm-log-bool (and ff (ct-room-get ff "count_manual"))))
        (cons "ff_pipe_size" (if ff (ct-room-get ff "pipe_size") nil)))
)

;; --------------------------------------------------------------------------
;; Picking a room
;; --------------------------------------------------------------------------

;; Prompt with msg until the user picks a room's boundary or one of its views,
;; or presses Enter. Returns the picked entity (boundary or view), or nil.
(defun rm-select-room-ent (msg / sel done result)
  (while (not done)
    (setvar "ERRNO" 0)
    (setq sel (entsel msg))
    (cond
      ((and (null sel) (= (getvar "ERRNO") 7))
       (princ "\nNothing selected. Try again or press Enter to cancel."))
      ((null sel) (setq done T))
      ((ct-room-of (car sel))
       (setq result (car sel) done T))
      ((ct-view-type (car sel))
       (princ "\nThat tag has lost its room (its boundary was erased). ROOMSCHECK lists such tags."))
      (T (princ "\nThat is not a room or a room tag."))
    )
  )
  result
)

;; Same prompt; returns the room boundary, or nil
(defun rm-select-room (msg / e)
  (if (setq e (rm-select-room-ent msg)) (ct-room-of e))
)

;; Rooms in a selection set (boundaries or views; duplicates removed)
(defun rm-ss-rooms (ss / i b out)
  (setq i 0)
  (if ss
    (repeat (sslength ss)
      (if (and (setq b (ct-room-of (ssname ss i))) (not (member b out)))
        (setq out (cons b out))
      )
      (setq i (1+ i))
    )
  )
  (reverse out)
)

;; Refuse to make a room on boundary b: locked layer, already a room, or old
;; tags on it. Prints and logs ROOM_REFUSED; returns T when refused.
(defun rm-refuse-bndry (b / reason msg)
  (cond
    ((ct-bndry-locked-p b)
     (setq reason "bndry_layer_locked"
           msg    (strcat "The boundary is on locked layer " (cdr (assoc 8 (entget b))) ". Unlock it first.")))
    ((ct-room-p b)
     (setq reason "room_exists"
           msg    (strcat "Room " (ct-room-name b) " already exists here. Use ROOMSTAG to add tags, ROOMSEDIT to change it, or UPdate to re-measure it.")))
    ((ct-room-old-tags b)
     (setq reason "old_tags"
           msg    "This outline carries old HvacRoom / FireSprinkler / RoomTag tags. Run ROOMSMIGRATE to convert them; not tagged."))
  )
  (if reason
    (progn
      (princ (strcat "\n" msg))
      (rm-log-event "WARN" "ROOM_REFUSED"
        (list (cons "reason"       reason)
              (cons "bndry_handle" (rm-log-handle b))
              (cons "room_name"    (if (ct-room-p b) (ct-room-name b) nil))))
      T
    )
    nil
  )
)

;; --------------------------------------------------------------------------
;; Moving a room onto a re-measured outline (ROOMS UPdate)
;; --------------------------------------------------------------------------

;; Write data on newB and move the room's tags from oldB to it. A tool-made
;; oldB is erased; a user's own outline is kept with its ROOM_DATA removed.
;; All or nothing: on failure newB's data is removed and oldB is untouched.
;; Returns an undo record (oldB newB oldData movedTags oldErased) or nil.
(defun rm-room-move (oldB newB data / oldData tags moved made)
  (setq oldData (ct-room-data oldB)
        tags    (ct-bndry-tags oldB)
        made    (ct-bndry-made-p oldB))
  (cond
    ((not (ct-room-write newB data)) nil)
    ;; oldB loses its data first, so ct-bndry-replace may erase it
    ((not (ct-room-strip oldB))
     (ct-room-strip newB)
     nil)
    ;; ct-bndry-replace links every tag to newB (all or nothing) and erases
    ;; a tool-made oldB
    ((and tags (null (setq moved (ct-bndry-replace oldB newB))))
     (ct-room-write oldB oldData)
     (ct-room-strip newB)
     nil)
    (T
     ;; no tags to move: a tool-made oldB is erased here
     (if (and made (null tags) (entget oldB)) (entdel oldB))
     (list oldB newB oldData moved (null (entget oldB))))
  )
)

;; Undo rm-room-move: bring oldB back (entdel restores an erased entity),
;; put its data back, relink the tags, remove newB's data. newB is stripped
;; first and rewritten if oldB can't take the data, so the room is never on
;; two boundaries or on none. Returns T when the room is back on oldB.
(defun rm-room-move-undo (rec / oldB newB newData)
  (setq oldB    (nth 0 rec)
        newB    (nth 1 rec)
        newData (ct-room-data newB))
  (if (and (nth 4 rec) (not (entget oldB))) (entdel oldB))
  (cond
    ((not (entget oldB)) nil)
    ((not (ct-room-strip newB)) nil)
    ((not (ct-room-write oldB (nth 2 rec)))
     (if newData (ct-room-write newB newData))
     nil)
    (T
     (foreach tg (nth 3 rec)
       (if (entget tg) (ct-bndry-link tg oldB))
     )
     ;; T only when every tag is back (a failed relink keeps the record so
     ;; Undo can retry; the steps above are safe to repeat)
     (vl-every '(lambda (tg) (or (null (entget tg)) (member tg (ct-bndry-tags oldB))))
               (nth 3 rec)))
  )
)

(princ)
