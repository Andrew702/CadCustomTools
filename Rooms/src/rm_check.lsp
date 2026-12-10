;;; ==========================================================================
;;; Rooms/src/rm_check.lsp - ROOMSREFRESH, ROOMSCHECK, ROOMSDELETE
;;; ==========================================================================
;;; No reactors: a boundary stretched with grips keeps its old area until
;;; ROOMSREFRESH re-reads it. ROOMSCHECK reports what is out of date or
;;; broken and leaves those objects selected; it changes nothing.

;; --------------------------------------------------------------------------
;; Refresh
;; --------------------------------------------------------------------------

;; --------------------------------------------------------------------------
;; Room IDs (ROOM_DATA "id", common/ct_room.lsp)
;; --------------------------------------------------------------------------

;; Handle string h as a number (hex), for ordering rooms oldest first
(defun rm-handle-num (h / n c)
  (setq n 0.0)
  (foreach c (vl-string->list (strcase h))
    (setq n (+ (* n 16.0) (if (<= c 57) (- c 48) (- c 55)))))
  n
)

;; Ordering for rm-id-dups: rooms with linked tags first (a COPY of a boundary
;; never has any: the tags still link to the original), then the oldest handle.
;; recs = (hasViews handleNum ename).
(defun rm-id-dup-order (a c)
  (if (eq (car a) (car c))
    (< (cadr a) (cadr c))
    (car a))
)

;; Boundaries of rooms whose ID another room already has: COPY of a room
;; boundary copies its ID too. The real room keeps the ID (the one with tags,
;; else the oldest handle: ROOMS UPdate moves a room onto a newer outline, so
;; age alone would pick the copy); these get a new one on ROOMSREFRESH.
;; rooms = every room in the drawing.
(defun rm-id-dups (rooms / id seen out recs)
  (setq recs (mapcar '(lambda (b) (list (if (ct-room-views b) T nil)
                                        (rm-handle-num (cdr (assoc 5 (entget b)))) b))
                     rooms))
  (foreach b (mapcar 'caddr (vl-sort recs 'rm-id-dup-order))
    (setq id (ct-room-id (ct-room-data b)))
    (if (/= id "")
      (if (member id seen) (setq out (cons b out)) (setq seen (cons id seen))))
  )
  out
)

;; Re-read room b's area from its outline, recalculate, write when anything
;; changed, and rewrite its tags. A room with no ID, or in dups (rm-id-dups),
;; gets a new one; a re-issued copy of a synced room becomes a local room.
;; Returns "updated", "unchanged", "bad_data", "no_area" or "failed".
(defun rm-refresh-room (b dups / data raw newData changed ok result newId)
  (setq data  (ct-room-data b)
        raw   (rm-bndry-raw-area b)
        newId (and data (or (= (ct-room-id data) "") (member b dups))))
  (cond
    ((null data) (setq result "bad_data"))
    ;; a synced copy keeps the master's values: only its tags are rewritten
    ;; (unless it is an extra COPY of one: it becomes a local room below)
    ((and (ct-room-synced-p data) (not newId))
     (setq result (if (= 0 (rm-views-refresh b data)) "unchanged" "failed")))
    ((null raw)  (setq result "no_area"))
    (T
     (setq newData (rm-room-set-area data raw))
     (if newId
       (setq newData (ct-room-put (ct-room-put newData "id" "") "synced" nil)))
     (setq changed (or newId (not (equal newData data 1e-9)))
           ok      (if changed (rm-room-save b newData) (= 0 (rm-views-refresh b data)))
           result  (cond ((not ok) "failed") (changed "updated") (T "unchanged")))
    )
  )
  (rm-log-event (if (member result '("updated" "unchanged")) "INFO" "WARN") "ROOM_REFRESHED"
    (append
      (list (cons "bndry_handle" (rm-log-handle b))
            (cons "result"       result)
            (cons "old_area_m2"  (if data (float (ct-room-get data "area")) nil))
            (cons "new_id"       (rm-log-bool newId)))
      (if newData (rm-room-log-fields newData))))
  result
)

;; Refresh a list of rooms in one undo group. Returns (updated unchanged problems).
(defun rm-refresh-rooms (rooms / r upd same bad dups)
  (setq upd 0 same 0 bad 0
        dups (rm-id-dups (ct-room-all T)))
  (ct-undo-begin)
  (foreach b rooms
    (setq r (rm-refresh-room b dups))
    (cond ((= r "updated")   (setq upd (1+ upd)))
          ((= r "unchanged") (setq same (1+ same)))
          (T (setq bad (1+ bad))
             (princ (strcat "\n" (ct-room-name b) ": "
                            (cond ((= r "bad_data") "room data unreadable")
                                  ((= r "no_area")  "boundary has no area")
                                  (T "could not be rewritten (locked layer?)")))))))
  (ct-undo-end)
  (rm-log-event "INFO" "REFRESH_COMPLETE"
    (list (cons "room_count" (length rooms)) (cons "updated" upd)
          (cons "unchanged" same) (cons "problems" bad)))
  (princ (strcat "\nRooms refreshed: " (itoa upd) " updated, " (itoa same) " unchanged"
                 (if (> bad 0) (strcat ", " (itoa bad) " with problems.") ".")))
  (list upd same bad)
)

;; --------------------------------------------------------------------------
;; Check
;; --------------------------------------------------------------------------

;; Record one issue: print it, log CHECK_ISSUE, return ent for the selection
(defun rm-check-issue (kind ent name detail)
  (princ (strcat "\n  " kind ": " (if name name "?") (if detail (strcat " - " detail) "")))
  (rm-log-event (if (member kind '("manual_gpm" "manual_count")) "INFO" "WARN") "CHECK_ISSUE"
    (list (cons "kind" kind) (cons "handle" (rm-log-handle ent))
          (cons "room_name" name) (cons "detail" detail)))
  ent
)

;; Check every room and view in the drawing. Returns the number of issues.
(defun rm-check-all (/ rooms ss i tg raw data calc name names seen vt types ents n
                       hv ff chv cff key dups stale)
  (setq rooms (ct-room-all T)
        dups  (rm-id-dups rooms)
        n     0)
  (princ (strcat "\nChecking " (itoa (length rooms)) " rooms..."))
  ;; synced rooms: the master was saved after the last ROOMSSYNC
  (if (setq stale (ct-sync-stale))
    (setq ents (cons (rm-check-issue "stale_sync" nil (strcat (vl-filename-base stale) ".dwg")
                       "the master was saved after the last ROOMSSYNC: run ROOMSSYNC") ents)))
  (foreach b rooms
    (setq data (ct-room-data b)
          name (if data (ct-room-get data "name") nil))
    (cond
      ((null data)
       (setq ents (cons (rm-check-issue "bad_data" b nil "ROOM_DATA unreadable") ents)))
      (T
       ;; duplicate names on one floor (a COPY of a room boundary copies its data too)
       (setq key (strcat (strcase (ct-room-floor data)) "|" (strcase name)))
       (if (member key names)
         (setq ents (cons (rm-check-issue "duplicate_name" b (ct-room-full-name data) nil) ents))
         (setq names (cons key names)))
       ;; room ID: none yet (made before IDs, ROOM_DATA v3), or copied from an older room
       (cond
         ((= (ct-room-id data) "")
          (setq ents (cons (rm-check-issue "missing_id" b (ct-room-full-name data) "no room ID yet") ents)))
         ((member b dups)
          (setq ents (cons (rm-check-issue "duplicate_id" b (ct-room-full-name data)
                             "same room ID as an older room (a copy)") ents))))
       ;; area and results against a fresh calculation (not for a synced copy:
       ;; the master computed its values, with the master's area settings)
       (setq raw (rm-bndry-raw-area b))
       (cond
         ((ct-room-synced-p data) nil)
         ((null raw)
          (setq ents (cons (rm-check-issue "no_area" b name "boundary has no area") ents)))
         (T
          (setq calc (rm-room-set-area data raw))
          (if (not (equal (ct-room-get calc "area") (ct-room-get data "area") 1e-9))
            (setq ents (cons (rm-check-issue "stale_area" b name
                               (strcat (rtos (ct-room-get data "area") 2 *rm-prec*) " stored, "
                                       (rtos (ct-room-get calc "area") 2 *rm-prec*) " measured"))
                             ents))))
       )
       (setq hv  (ct-room-get data "hvac")
             ff  (ct-room-get data "ff")
             chv (if (and hv (not (ct-room-synced-p data))) (rm-hvac-calc hv (ct-room-get data "area")) hv)
             cff (if (and ff (not (ct-room-synced-p data))) (rm-ff-calc ff (ct-room-get data "area")) ff))
       (if (and hv (not (equal chv hv 1e-9)))
         (setq ents (cons (rm-check-issue "stale_hvac" b name "GPM / pipe don't match the inputs") ents)))
       (if (and ff (not (equal cff ff 1e-9)))
         (setq ents (cons (rm-check-issue "stale_ff" b name "sprinklers / pipe don't match the inputs") ents)))
       (if (and hv (ct-room-get hv "gpm_manual"))
         (rm-check-issue "manual_gpm" b name (rtos (ct-room-get hv "gpm") 2 *rm-prec*)))
       (if (and ff (ct-room-get ff "count_manual"))
         (rm-check-issue "manual_count" b name (itoa (ct-room-get ff "spr_count"))))
       ;; views: text out of date, two of one type
       (setq types nil)
       (foreach v (ct-room-views b)
         (setq vt (ct-view-type v))
         (if (member vt types)
           (setq ents (cons (rm-check-issue "duplicate_view" v name vt) ents))
           (setq types (cons vt types)))
         (if (/= (ct-tag-raw-text v) (rm-view-label data (ct-view-data v) nil))
           (setq ents (cons (rm-check-issue "view_text" v name (strcat vt " tag text is out of date")) ents)))
       )
       (if (ct-room-old-tags b)
         (setq ents (cons (rm-check-issue "old_tags" b name "old-format tags still linked") ents)))
      )
    )
  )
  ;; views whose room is gone
  (setq ss (ssget "_X" '((0 . "MTEXT") (-3 ("ROOMVIEW_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq tg (ssname ss i)
            i  (1+ i))
      (if (null (ct-room-of tg))
        (setq ents (cons (rm-check-issue "orphan_view" tg (ct-view-type tg) "its room boundary is gone") ents)))
    )
  )
  (setq n (length ents))
  (rm-log-event "INFO" "CHECK_COMPLETE"
    (list (cons "room_count" (length rooms)) (cons "issue_count" n)))
  (if (> n 0)
    (progn
      (setq ss (ssadd))
      (foreach e ents (if (and e (entget e)) (ssadd e ss)))
      (if (> (sslength ss) 0) (sssetfirst nil ss))
      (princ (strcat "\n" (itoa n) " issue(s)" (if (> (sslength ss) 0) "; those objects are selected" "")
                     ". ROOMSREFRESH fixes stale areas, values, tag text and room IDs."))
    )
    (princ "\nNo issues found.")
  )
  n
)

;; --------------------------------------------------------------------------
;; Delete
;; --------------------------------------------------------------------------

;; Delete room b with its tags: a tool-made boundary is erased, a user's own
;; outline is kept with its room data and links removed. Returns T on success.
(defun rm-delete-room (b / name views ok h locked)
  (setq name   (ct-room-name b)
        views  (ct-bndry-tags b)
        h      (rm-log-handle b)
        ;; refused whole when the outline or a tag is on a locked layer, so
        ;; no tag is left unlinked from a half-deleted room
        locked (or (ct-bndry-locked-p b) (vl-some 'ct-bndry-locked-p views)))
  (if locked
    (princ (strcat "\n" name ": the boundary or a tag is on a locked layer. Not deleted."))
    (progn
      (foreach v views
        (if (entget v) (progn (ct-bndry-unlink v) (entdel v)))
      )
      (if (ct-bndry-made-p b)
        (entdel b)
        (progn
          (ct-room-strip b)
          (if (ct-xdata-items b "BNDRYTAGS_DATA") (ct-replace-xdata-app b (list "BNDRYTAGS_DATA")))
        )
      )
    )
  )
  (setq ok (and (not locked)
                (vl-every '(lambda (v) (null (entget v))) views)
                (or (null (entget b)) (not (ct-room-p b)))))
  (rm-log-event (if ok "INFO" "WARN") "ROOM_DELETED"
    (list (cons "bndry_handle" h) (cons "room_name" name)
          (cons "view_count" (length views)) (cons "bndry_erased" (rm-log-bool (null (entget b))))
          (cons "success" (rm-log-bool ok))))
  ok
)

(princ)
