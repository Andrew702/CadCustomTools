;;; ==========================================================================
;;; common/ct_room.lsp - Rooms V2.0 room data and tag views (shared, ct- namespace)
;;; ==========================================================================
;;; A room is a closed boundary carrying the XDATA app ROOM_DATA. Its tags are
;;; views: MTEXT carrying ROOMVIEW_DATA, linked to the boundary with the
;;; two-way TAGBNDRY_DATA / BNDRYTAGS_DATA link of common/ct_bndry.lsp.
;;; The format is defined here once (parse + build) so Rooms, ChwNet and
;;; FloorModel all read it the same way. Plan: docs/plans/rooms-v2-plan.md.
;;;
;;; ROOM_DATA (sections in this order; a section that is present = enabled):
;;;   header: (1070 . 3) (1000 . name) (1000 . type) (1000 . floor)
;;;           (1040 . rawArea) (1040 . areaM2)        floor "" = unassigned
;;;           version 2 (no floor item) is still read, with floor ""
;;;   HVAC:   (1000 . "HVAC") (1070 . chwEn) (1040 . tonFactor) (1040 . gpm)
;;;           (1070 . gpmManual) (1070 . pipeEn) (1000 . pipeUnit)
;;;           (1070 . pipeMinIdx) (1000 . pipeSize)
;;;           [(1000 . "WALLS") (1040 . heightM) 8 x (1040 . m2) N NE E SE S SW W NW]
;;;   FF:     (1000 . "FF") (1000 . hazard) (1040 . covArea) (1070 . sprCount)
;;;           (1070 . countManual) (1000 . schedule) (1000 . pipeSize) (1000 . pipeUnit)
;;; Sections are read in sequence with fixed lengths, so a room named "HVAC"
;;; or "FF" can never be taken for a section marker.
;;;
;;; ROOMVIEW_DATA: (1000 . "AREA"|"HVAC"|"FF") (1070 . multiline) (1000 . extra)
;;;                (1070 . showArea) (1070 . showFloor)
;;;   showArea is used by AREA views only; showFloor = floor prefix on the
;;;   name ("GF-Office#5"); a view without the 5th item reads as 0
;;;
;;; Parsed room data is an alist:
;;;   ("name" . s) ("type" . s) ("floor" . s) ("raw_area" . r) ("area" . r)
;;;   ("hvac" . alist-or-nil) ("ff" . alist-or-nil)
;;;   hvac: ("chw_en" . T/nil) ("ton_factor" . r) ("gpm" . r) ("gpm_manual" . T/nil)
;;;         ("pipe_en" . T/nil) ("pipe_unit" . s) ("pipe_min_idx" . i)
;;;         ("pipe_size" . s) ("walls" . (heightM a0..a7) or nil)
;;;   ff:   ("hazard" . s) ("cov_area" . r) ("spr_count" . i) ("count_manual" . T/nil)
;;;         ("schedule" . s) ("pipe_size" . s) ("pipe_unit" . s)

(setq *ct-room-app* "ROOM_DATA"
      *ct-view-app* "ROOMVIEW_DATA"
      *ct-view-types* '("AREA" "HVAC" "FF"))

;; --------------------------------------------------------------------------
;; Alist helpers
;; --------------------------------------------------------------------------

;; Value of key in alist data, or nil
(defun ct-room-get (data key) (cdr (assoc key data)))

;; Floor of room data ("" when unassigned or missing)
(defun ct-room-floor (data / f)
  (setq f (ct-room-get data "floor"))
  (if (= (type f) 'STR) f "")
)

;; Name with the floor prefix ("GF-Office#5"), or the name when unassigned
(defun ct-room-full-name (data / f)
  (setq f (ct-room-floor data))
  (if (= f "") (ct-room-get data "name") (strcat f "-" (ct-room-get data "name")))
)

;; Copy of alist data with key set to val (added at the end when missing)
(defun ct-room-put (data key val / pair)
  (if (setq pair (assoc key data))
    (subst (cons key val) pair data)
    (append data (list (cons key val)))
  )
)

;; lst without its first n items
(defun ct-room-drop (lst n)
  (repeat n (setq lst (cdr lst)))
  lst
)

;; T when item is (code . value) with that code and a value of type typ
;; ('STR, 'INT, or 'NUM for INT or REAL)
(defun ct-room-item-p (item code typ)
  (and (= (car item) code)
       (if (eq typ 'NUM) (numberp (cdr item)) (eq (type (cdr item)) typ)))
)

;; --------------------------------------------------------------------------
;; ROOM_DATA parse / build
;; --------------------------------------------------------------------------

;; Parse ROOM_DATA items into room data, or nil when the header or a present
;; section is malformed (unknown version, wrong types, too short)
(defun ct-room-parse (items / rest hv ff walls ok n floor)
  (setq ok T
        n  (if (equal (car items) '(1070 . 3)) 6 5))  ; header length; v3 adds the floor
  (if (and (>= (length items) n)
           (or (equal (car items) '(1070 . 2))
               (and (= n 6) (ct-room-item-p (nth 3 items) 1000 'STR)))
           (ct-room-item-p (nth 1 items) 1000 'STR)
           (ct-room-item-p (nth 2 items) 1000 'STR)
           (ct-room-item-p (nth (- n 2) items) 1040 'NUM)
           (ct-room-item-p (nth (- n 1) items) 1040 'NUM))
    (progn
      (setq floor (if (= n 6) (cdr (nth 3 items)) "")
            rest  (ct-room-drop items n))
      ;; HVAC section: marker + 8 items, then an optional WALLS block
      (if (equal (car rest) '(1000 . "HVAC"))
        (if (and (>= (length rest) 9)
                 (ct-room-item-p (nth 1 rest) 1070 'INT)
                 (ct-room-item-p (nth 2 rest) 1040 'NUM)
                 (ct-room-item-p (nth 3 rest) 1040 'NUM)
                 (ct-room-item-p (nth 4 rest) 1070 'INT)
                 (ct-room-item-p (nth 5 rest) 1070 'INT)
                 (ct-room-item-p (nth 6 rest) 1000 'STR)
                 (ct-room-item-p (nth 7 rest) 1070 'INT)
                 (ct-room-item-p (nth 8 rest) 1000 'STR))
          (progn
            (setq hv   (list (cons "chw_en"       (= (cdr (nth 1 rest)) 1))
                             (cons "ton_factor"   (float (cdr (nth 2 rest))))
                             (cons "gpm"          (float (cdr (nth 3 rest))))
                             (cons "gpm_manual"   (= (cdr (nth 4 rest)) 1))
                             (cons "pipe_en"      (= (cdr (nth 5 rest)) 1))
                             (cons "pipe_unit"    (cdr (nth 6 rest)))
                             (cons "pipe_min_idx" (cdr (nth 7 rest)))
                             (cons "pipe_size"    (cdr (nth 8 rest))))
                  rest (ct-room-drop rest 9))
            (if (equal (car rest) '(1000 . "WALLS"))
              (if (and (>= (length rest) 10)
                       (vl-every '(lambda (it) (ct-room-item-p it 1040 'NUM))
                                 (cdr (ct-room-firstn rest 10))))
                (setq walls (mapcar '(lambda (it) (float (cdr it))) (cdr (ct-room-firstn rest 10)))
                      rest  (ct-room-drop rest 10))
                (setq ok nil)
              )
            )
            (setq hv (append hv (list (cons "walls" walls))))
          )
          (setq ok nil)
        )
      )
      ;; FF section: marker + 7 items
      (if (and ok (equal (car rest) '(1000 . "FF")))
        (if (and (>= (length rest) 8)
                 (ct-room-item-p (nth 1 rest) 1000 'STR)
                 (ct-room-item-p (nth 2 rest) 1040 'NUM)
                 (ct-room-item-p (nth 3 rest) 1070 'INT)
                 (ct-room-item-p (nth 4 rest) 1070 'INT)
                 (ct-room-item-p (nth 5 rest) 1000 'STR)
                 (ct-room-item-p (nth 6 rest) 1000 'STR)
                 (ct-room-item-p (nth 7 rest) 1000 'STR))
          (setq ff   (list (cons "hazard"       (cdr (nth 1 rest)))
                           (cons "cov_area"     (float (cdr (nth 2 rest))))
                           (cons "spr_count"    (cdr (nth 3 rest)))
                           (cons "count_manual" (= (cdr (nth 4 rest)) 1))
                           (cons "schedule"     (cdr (nth 5 rest)))
                           (cons "pipe_size"    (cdr (nth 6 rest)))
                           (cons "pipe_unit"    (cdr (nth 7 rest))))
                rest (ct-room-drop rest 8))
          (setq ok nil)
        )
      )
      (if ok
        (list (cons "name"     (cdr (nth 1 items)))
              (cons "type"     (cdr (nth 2 items)))
              (cons "floor"    floor)
              (cons "raw_area" (float (cdr (nth (- n 2) items))))
              (cons "area"     (float (cdr (nth (- n 1) items))))
              (cons "hvac"     hv)
              (cons "ff"       ff))
        nil
      )
    )
    nil
  )
)

;; First n items of lst
(defun ct-room-firstn (lst n / out)
  (repeat n
    (if lst (setq out (cons (car lst) out) lst (cdr lst)))
  )
  (reverse out)
)

;; Build the ROOM_DATA app list ("ROOM_DATA" items...) from room data
(defun ct-room-xdata (data / hv ff walls)
  (setq hv    (ct-room-get data "hvac")
        ff    (ct-room-get data "ff")
        walls (ct-room-get hv "walls"))
  (append
    (list *ct-room-app*
          '(1070 . 3)
          (cons 1000 (ct-room-get data "name"))
          (cons 1000 (ct-room-get data "type"))
          (cons 1000 (ct-room-floor data))
          (cons 1040 (float (ct-room-get data "raw_area")))
          (cons 1040 (float (ct-room-get data "area"))))
    (if hv
      (append
        (list '(1000 . "HVAC")
              (cons 1070 (if (ct-room-get hv "chw_en") 1 0))
              (cons 1040 (float (ct-room-get hv "ton_factor")))
              (cons 1040 (float (ct-room-get hv "gpm")))
              (cons 1070 (if (ct-room-get hv "gpm_manual") 1 0))
              (cons 1070 (if (ct-room-get hv "pipe_en") 1 0))
              (cons 1000 (ct-room-get hv "pipe_unit"))
              (cons 1070 (fix (ct-room-get hv "pipe_min_idx")))
              (cons 1000 (ct-room-get hv "pipe_size")))
        (if walls
          (cons '(1000 . "WALLS") (mapcar '(lambda (v) (cons 1040 (float v))) walls))
        )
      )
    )
    (if ff
      (list '(1000 . "FF")
            (cons 1000 (ct-room-get ff "hazard"))
            (cons 1040 (float (ct-room-get ff "cov_area")))
            (cons 1070 (fix (ct-room-get ff "spr_count")))
            (cons 1070 (if (ct-room-get ff "count_manual") 1 0))
            (cons 1000 (ct-room-get ff "schedule"))
            (cons 1000 (ct-room-get ff "pipe_size"))
            (cons 1000 (ct-room-get ff "pipe_unit")))
    )
  )
)

;; --------------------------------------------------------------------------
;; Rooms on entities
;; --------------------------------------------------------------------------

;; T when ent carries ROOM_DATA (readable or not: ct-room-data tells)
(defun ct-room-p (ent) (ct-bndry-room-p ent))

;; Parsed room data of boundary b, or nil (not a room, or unreadable data)
(defun ct-room-data (b)
  (if (ct-room-p b) (ct-room-parse (ct-xdata-items b *ct-room-app*)))
)

;; Write room data onto boundary b (other XDATA apps kept). Returns T on success.
(defun ct-room-write (b data)
  (regapp *ct-room-app*)
  (if (and b (entget b) (ct-replace-xdata-app b (ct-room-xdata data))) T nil)
)

;; Remove ROOM_DATA from b (the outline itself stays). Returns T on success.
(defun ct-room-strip (b)
  (if (and b (entget b) (ct-xdata-items b *ct-room-app*))
    (if (ct-replace-xdata-app b (list *ct-room-app*)) T nil)
    T
  )
)

;; Room name of boundary b, or "?"
(defun ct-room-name (b / d)
  (if (and (setq d (ct-room-data b)) (/= (ct-room-get d "name") ""))
    (ct-room-get d "name")
    "?"
  )
)

;; Room boundaries carrying ROOM_DATA: in the current space (allSpaces nil)
;; or in the whole drawing. List of enames.
(defun ct-room-all (allSpaces / ss i out)
  (setq ss (ssget "_X" (append (if allSpaces nil (list (cons 410 (ct-bndry-space))))
                               (list (list -3 (list *ct-room-app*)))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq out (cons (ssname ss i) out)
            i   (1+ i))
    )
  )
  (reverse out)
)

;; --------------------------------------------------------------------------
;; Views (tags)
;; --------------------------------------------------------------------------

;; Parse ROOMVIEW_DATA items into ("type" "multiline" "extra" "show_area"), or nil
(defun ct-view-parse (items)
  (if (and items
           (ct-room-item-p (car items) 1000 'STR)
           (member (cdr (car items)) *ct-view-types*))
    (list (cons "type"      (cdr (car items)))
          (cons "multiline" (and (nth 1 items) (equal (nth 1 items) '(1070 . 1))))
          (cons "extra"     (if (and (nth 2 items) (ct-room-item-p (nth 2 items) 1000 'STR))
                              (cdr (nth 2 items))
                              ""))
          (cons "show_area" (not (equal (nth 3 items) '(1070 . 0))))
          (cons "show_floor" (equal (nth 4 items) '(1070 . 1))))
    nil
  )
)

;; Build the ROOMVIEW_DATA app list
(defun ct-view-xdata (vtype multiline extra showArea showFloor)
  (list *ct-view-app*
        (cons 1000 vtype)
        (cons 1070 (if multiline 1 0))
        (cons 1000 (if extra extra ""))
        (cons 1070 (if showArea 1 0))
        (cons 1070 (if showFloor 1 0)))
)

;; Parsed view data of a tag, or nil
(defun ct-view-data (tag)
  (if (and tag (entget tag)) (ct-view-parse (ct-xdata-items tag *ct-view-app*)))
)

;; View type of a tag ("AREA" / "HVAC" / "FF"), or nil when it isn't a view
(defun ct-view-type (tag / v)
  (if (setq v (ct-view-data tag)) (ct-room-get v "type"))
)

;; Room boundary of ent: ent itself when it carries ROOM_DATA, the linked
;; boundary when ent is a view of a room (both link sides agree), else nil
(defun ct-room-of (ent / b)
  (cond
    ((not (and ent (entget ent))) nil)
    ((ct-room-p ent) ent)
    ((and (ct-view-type ent) (setq b (ct-tag-bndry ent)) (ct-room-p b)) b)
    (T nil)
  )
)

;; Views linked to room boundary b (old-format tags on b are skipped)
(defun ct-room-views (b)
  (vl-remove-if-not 'ct-view-type (ct-bndry-tags b))
)

;; View of type vtype on room boundary b, or nil
(defun ct-room-view (b vtype / found)
  (foreach tg (ct-room-views b)
    (if (and (null found) (= (ct-view-type tg) vtype)) (setq found tg))
  )
  found
)

;; Tags on b that are not views (old-format tags of the removed HvacRoom /
;; FireSprinkler / RoomTag tools)
(defun ct-room-old-tags (b)
  (vl-remove-if 'ct-view-type (ct-bndry-tags b))
)

;; CHW flow of the room of ent (a room boundary or one of its views):
;; GPM, 0.0 when the room has no HVAC section or CHW is off, nil when ent
;; is not part of a room or its data is unreadable
(defun ct-room-hvac-gpm (ent / b d hv)
  (cond
    ((null (setq b (ct-room-of ent))) nil)
    ((null (setq d (ct-room-data b))) nil)
    ((and (setq hv (ct-room-get d "hvac")) (ct-room-get hv "chw_en"))
     (ct-room-get hv "gpm"))
    (T 0.0)
  )
)

(princ)
