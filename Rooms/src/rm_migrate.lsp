;;; ==========================================================================
;;; Rooms/src/rm_migrate.lsp - ROOMSMIGRATE: old HvacRoom tags -> Rooms rooms
;;; ==========================================================================
;;; Converts the current space's old HvacRoom tags (MTEXT with ROOMTAG_DATA)
;;; that are linked to a room boundary into Rooms rooms with an HVAC view.
;;; Decisions in docs/plans/rooms-v2-plan.md (Phase 2, scope cut 2026-12-06):
;;; only linked HVAC tags are migrated; FireSprinkler / RoomTag tags are not
;;; considered; unlinked HVAC tags are listed and left.
;;;   1. collect the old HVAC tags; unlinked ones are listed and selected;
;;;   2. group the linked ones by boundary;
;;;   3. per boundary, stop on unreadable data, two HVAC tags or a locked
;;      layer; else build
;;;      the room: area re-measured, HVAC inputs from the tag, a hand-typed
;;;      GPM kept as manual (B6), pipe unit / Min Dia from the stored size (B11);
;;;   4. write ROOM_DATA and convert the tag in place into an HVAC view
;;;      (handle, position, height, layer kept; ROOMTAG_DATA removed; Constant
;;;      Text recovered, B10). All or nothing per room.
;;; Report mode runs steps 1-3 only and changes nothing.

(setq *rm-mig-app* "ROOMTAG_DATA")

;; --------------------------------------------------------------------------
;; Reading old tags
;; --------------------------------------------------------------------------

;; Old HVAC tags: MTEXT in the current space with ROOMTAG_DATA, no
;; ROOMVIEW_DATA and no FireSprinkler / RoomTag app (old in-place appended
;; tags are not considered and are left alone), in drawing order
(defun rm-mig-collect (/ ss i e out)
  (if (setq ss (ssget "_X" (list '(0 . "MTEXT") (cons 410 (ct-bndry-space)) (list -3 (list *rm-mig-app*)))))
    (progn
      (setq i 0)
      (repeat (sslength ss)
        (setq e (ssname ss i)
              i (1+ i))
        (if (not (or (ct-xdata-items e *ct-view-app*)
                     (ct-xdata-items e "FFSPRINKLER_DATA")
                     (ct-xdata-items e "ROOMAREA_DATA")))
          (setq out (cons e out)))
      )
    )
  )
  (reverse out)
)

;; Info alist of an old HVAC tag:
;;   ("tag" . e) ("hv" . rm-mt-hvac-parse or nil = unreadable)
;;   ("vd" . view data it becomes) ("old_link" . T when an old 1005 item is on it)
(defun rm-mig-tag-info (tag / items hv raw sep vd)
  (setq items (ct-xdata-items tag *rm-mig-app*)
        hv    (rm-mt-hvac-parse items))
  (if hv
    (setq raw (ct-tag-raw-text tag)
          sep (if (vl-string-search "\\P" raw) "\\P" " ")
          vd  (list (cons "type"      "HVAC")
                    (cons "multiline" (= sep "\\P"))
                    (cons "extra"     (rm-mt-hvac-extra raw sep hv))
                    (cons "show_area" T)))
  )
  (list (cons "tag" tag) (cons "hv" hv) (cons "vd" vd)
        (cons "old_link" (and (assoc 1005 items) T)))
)

;; --------------------------------------------------------------------------
;; Building the room (B6, B11)
;; --------------------------------------------------------------------------

;; Hand-typed GPM (B6): CHW on and no precision 0..6 rebuilds the stored GPM
;; from the stored area and ton factor. A tag with CHW on and no ton factor
;; can't be checked: its GPM is kept as manual too.
(defun rm-mig-gpm-manual-p (hv / ton p found)
  (setq ton (nth 5 hv)
        p   0)
  (cond
    ((not (nth 3 hv)) nil)
    ((null ton) T)
    (T
     (while (and (<= p 6) (not found))
       (if (equal (rm-calc-chw (nth 2 hv) ton p) (nth 4 hv) 1e-6) (setq found T))
       (setq p (1+ p)))
     (not found))
  )
)

;; T when stored areaM2 is rawArea under the drawing settings at some
;; precision 0..6 (the old tool's precision isn't stored)
(defun rm-mig-area-same-p (stored rawArea / p found)
  (setq p 0)
  (while (and (<= p 6) (not found))
    (if (equal (ct-calc-area rawArea *rm-factor* *rm-bias* p *rm-round-mode*) stored 1e-6) (setq found T))
    (setq p (1+ p)))
  found
)

;; Pipe unit of a size label: "mm", "inch" (inch mark), or dflt
(defun rm-mig-size-unit (size dflt)
  (cond
    ((or (null size) (= size "")) dflt)
    ((vl-string-search "mm" size) "mm")
    ((vl-string-search "\"" size) "inch")
    (T dflt)
  )
)

;; HVAC section (not yet calculated) from hv = rm-mt-hvac-parse. B11: unit
;; from the stored size; Min Dia = the stored size when it is bigger than the
;; table gives for the stored GPM (picked by hand), else the smallest.
;; Returns (section notes).
(defun rm-mig-hvac-section (hv / manual unit sIdx tIdx minIdx notes)
  (setq manual (rm-mig-gpm-manual-p hv)
        unit   (rm-mig-size-unit (if (nth 6 hv) (nth 7 hv)) *rm-pipe-unit*)
        minIdx 0)
  (if (nth 6 hv)
    (progn
      (setq sIdx (vl-position (nth 7 hv) (ct-pipe-size-labels unit))
            tIdx (ct-pipe-index (nth 4 hv) 0))
      (cond
        ((null sIdx)
         (setq notes (cons (strcat "pipe " (nth 7 hv) " is not in the table: recalculated") notes)))
        ((and tIdx (> sIdx tIdx))
         (setq minIdx sIdx
               notes  (cons (strcat "pipe " (nth 7 hv) " picked by hand: kept as Min Dia") notes)))
      )
    )
  )
  (cond
    ((and (nth 3 hv) (null (nth 5 hv)))
     (setq notes (cons (strcat "no ton factor on the tag: GPM " (rtos (nth 4 hv) 2 *rm-prec*)
                               " kept as manual, ton factor " (rtos *rm-ton-factor* 2 2))
                       notes)))
    (manual
     (setq notes (cons (strcat "GPM " (rtos (nth 4 hv) 2 *rm-prec*) " kept as manual") notes)))
  )
  (list
    (list (cons "chw_en"       (nth 3 hv))
          (cons "ton_factor"   (if (nth 5 hv) (nth 5 hv) (float *rm-ton-factor*)))
          (cons "gpm"          (nth 4 hv))
          (cons "gpm_manual"   manual)
          (cons "pipe_en"      (nth 6 hv))
          (cons "pipe_unit"    unit)
          (cons "pipe_min_idx" minIdx)
          (cons "pipe_size"    "")
          (cons "walls"        (nth 8 hv)))
    (reverse notes))
)

;; Plan the migration of boundary b with its linked old HVAC tags (infos =
;; rm-mig-tag-info of each). Changes nothing. Returns an alist:
;;   ("result" . "migrate" / "stopped") ("reason" . code) ("text" . why stopped)
;;   ("name" . s) ("data" . room data to write) ("old_data" . room data before,
;;   existing room) ("existing" . T when b already is a room)
;;   ("section_added" . T when an existing room gets its HVAC section) ("notes" . (str ...))
(defun rm-mig-plan (b infos / info hv existing old raw data sec notes added reason text name)
  (setq info     (car infos)
        hv       (ct-room-get info "hv")
        name     (if hv (nth 0 hv) "?")
        existing (ct-room-p b)
        old      (if existing (ct-room-data b)))
  (cond
    ((cdr infos)
     (setq reason "duplicate_hvac" text "two HVAC tags on one outline"))
    ((null hv)
     (setq reason "unreadable" text "the tag's ROOMTAG_DATA can't be read"))
    ((or (ct-bndry-locked-p b) (ct-bndry-locked-p (ct-room-get info "tag")))
     (setq reason "locked" text "the tag or the outline is on a locked layer"))
    ((and existing (null old))
     (setq reason "room_unreadable" text "the outline is a Rooms room whose data can't be read"))
    ((and existing (ct-room-synced-p old))
     (setq reason "synced" text "the outline is a room synced from the master drawing (ROOMSSYNC)"))
    ((and existing (or (/= (nth 0 hv) (ct-room-get old "name")) (/= (nth 1 hv) (ct-room-get old "type"))))
     (setq reason "room_conflict"
           text   (strcat "the outline is already room " (ct-room-get old "name") " ("
                          (ct-room-get old "type") ")")))
    ((and existing (ct-room-view b "HVAC"))
     (setq reason "room_conflict"
           text   (strcat "room " (ct-room-get old "name") " already shows an HVAC tag")))
    ((and (not existing) (null (setq raw (rm-bndry-raw-area b))))
     (setq reason "no_area" text "the outline has no area"))
    (T
     (if existing
       ;; the room's data is kept; old values are not merged in. A room with
       ;; no HVAC section gets it from the tag (A3: showing a view enables
       ;; its discipline)
       (progn
         (setq data old)
         (if (null (ct-room-get data "hvac"))
           (setq sec   (rm-mig-hvac-section hv)
                 data  (ct-room-put data "hvac" (rm-hvac-calc (car sec) (ct-room-get data "area")))
                 notes (cadr sec)
                 added T))
         (setq notes (cons (strcat "joins existing room " (ct-room-get data "name")) notes))
       )
       (progn
         (setq sec   (rm-mig-hvac-section hv)
               notes (cadr sec)
               data  (rm-room-calc
                       (list (cons "name"     (nth 0 hv))
                             (cons "type"     (nth 1 hv))
                             (cons "raw_area" (float raw))
                             (cons "area"     (rm-calc-area raw))
                             (cons "hvac"     (car sec))
                             (cons "ff"       nil))))
       )
     )
     ;; area differences (stored vs measured) don't block (B1)
     (if (not (rm-mig-area-same-p (nth 2 hv) (ct-room-get data "raw_area")))
       (setq notes (append notes
                     (list (strcat "tag area " (rtos (nth 2 hv) 2 *rm-prec*) " m2, measured "
                                   (rtos (ct-room-get data "area") 2 *rm-prec*) " m2")))))
     (if (and (nth 6 hv) (not existing)
              (/= (nth 7 hv) (ct-room-get (ct-room-get data "hvac") "pipe_size")))
       (setq notes (append notes
                     (list (strcat "pipe " (nth 7 hv) " -> " (ct-room-get (ct-room-get data "hvac") "pipe_size"))))))
     (if (ct-room-get info "old_link")
       (setq notes (append notes (list "old tag-to-tag link dropped"))))
    )
  )
  (list (cons "result"        (if reason "stopped" "migrate"))
        (cons "reason"        reason)
        (cons "text"          text)
        (cons "name"          name)
        (cons "data"          data)
        (cons "old_data"      old)
        (cons "existing"      existing)
        (cons "section_added" added)
        (cons "notes"         notes))
)

;; --------------------------------------------------------------------------
;; Converting (all or nothing per room)
;; --------------------------------------------------------------------------

;; Turn old tag into a view of room data with view data vd: ROOMVIEW_DATA and
;; the rebuilt text first (rm-view-write keeps position, height and layer),
;; then ROOMTAG_DATA goes. T when it is an HVAC view with no ROOMTAG_DATA.
(defun rm-mig-convert-tag (tag data vd)
  (and (rm-view-write tag data vd)
       (ct-replace-xdata-app tag (list *rm-mig-app*))
       (null (ct-xdata-items tag *rm-mig-app*))
       (= (ct-view-type tag) "HVAC"))
)

;; Put an old tag back: ROOMVIEW_DATA removed, ROOMTAG_DATA items and raw
;; text written back. T when everything was restored.
(defun rm-mig-tag-restore (tag items rawText / ok)
  (if (and tag (entget tag))
    (progn
      (setq ok (and (ct-replace-xdata-app tag (list *ct-view-app*))
                    (ct-replace-xdata-app tag (cons *rm-mig-app* items))
                    T))
      (if (vl-catch-all-error-p
            (vl-catch-all-apply 'vla-put-TextString (list (vlax-ename->vla-object tag) rawText)))
        (setq ok nil))
      ok
    )
    nil
  )
)

;; Write plan for boundary b and convert its tag. A locked tag or outline is
;; refused before anything changes; a later failure puts everything back.
;; Returns (ok reason).
(defun rm-mig-apply (b plan info / tag items rawText existing ok)
  (setq tag      (ct-room-get info "tag")
        existing (ct-room-get plan "existing"))
  (cond
    ((or (ct-bndry-locked-p b) (ct-bndry-locked-p tag))
     (list nil "locked"))
    (T
     (setq items   (ct-xdata-items tag *rm-mig-app*)
           rawText (ct-tag-raw-text tag)
           ok      (and (if (and existing (not (ct-room-get plan "section_added")))
                          T
                          (ct-room-write b (ct-room-get plan "data")))
                        (rm-mig-convert-tag tag (ct-room-get plan "data") (ct-room-get info "vd"))))
     (if ok
       (list T nil)
       (progn
         (setq ok (rm-mig-tag-restore tag items rawText))
         (cond
           ((not existing) (if (not (ct-room-strip b)) (setq ok nil)))
           ((ct-room-get plan "section_added")
            (if (not (ct-room-write b (ct-room-get plan "old_data"))) (setq ok nil)))
         )
         (list nil (if ok "write_failed" "restore_failed"))
       )
     )
    )
  )
)

;; --------------------------------------------------------------------------
;; Run and report
;; --------------------------------------------------------------------------

;; ROOMSMIGRATE over the current space; mode "report" (changes nothing) or
;; "migrate" (the caller opens the undo group). No prompts. Returns an alist:
;;   ("mode" . s) ("tag_count" . n) ("unlinked" . (tag ...)) ("rooms" . (record ...))
;; Room record alist: "bndry" "result" "reason" "text" "name" "notes" "tags";
;; result "migrated" / "would_migrate" / "stopped" / "failed".
(defun rm-mig-run (mode / tags groups g b infos plan res rooms unlinked result reason)
  (setq tags (rm-mig-collect))
  (foreach tg tags
    (if (setq b (ct-tag-bndry tg))
      (if (setq g (assoc b groups))
        (setq groups (subst (append g (list tg)) g groups))
        (setq groups (cons (list b tg) groups)))
      (setq unlinked (cons tg unlinked)))
  )
  (foreach g (reverse groups)
    (setq b      (car g)
          infos  (mapcar 'rm-mig-tag-info (cdr g))
          plan   (rm-mig-plan b infos)
          reason (ct-room-get plan "reason"))
    (cond
      ((= (ct-room-get plan "result") "stopped") (setq result "stopped"))
      ((/= mode "migrate") (setq result "would_migrate"))
      ((car (setq res (rm-mig-apply b plan (car infos)))) (setq result "migrated"))
      (T (setq result "failed" reason (cadr res)))
    )
    (rm-log-event (if (member result '("migrated" "would_migrate")) "INFO" "WARN") "MIGRATE_ROOM"
      (append
        (list (cons "mode"          mode)
              (cons "result"        result)
              (cons "reason"        reason)
              (cons "bndry_handle"  (rm-log-handle b))
              (cons "tag_handles"   (mapcar 'rm-log-handle (cdr g)))
              (cons "existing_room" (rm-log-bool (ct-room-get plan "existing")))
              (cons "notes"         (ct-room-get plan "notes")))
        (if (ct-room-get plan "data")
          (rm-room-log-fields (ct-room-get plan "data"))
          (list (cons "room_name" (ct-room-get plan "name"))))))
    (setq rooms (cons (list (cons "bndry"  b)
                            (cons "result" result)
                            (cons "reason" reason)
                            (cons "text"   (cond ((= reason "locked") "the tag or the outline is on a locked layer")
                                                 ((= reason "write_failed") "the tag couldn't be rewritten; put back")
                                                 ((= reason "restore_failed") "the tag couldn't be rewritten or fully put back; check it (U undoes the run)")
                                                 (T (ct-room-get plan "text"))))
                            (cons "name"   (ct-room-get plan "name"))
                            (cons "notes"  (ct-room-get plan "notes"))
                            (cons "tags"   (cdr g)))
                      rooms))
  )
  (list (cons "mode"      mode)
        (cons "tag_count" (length tags))
        (cons "unlinked"  (reverse unlinked))
        (cons "rooms"     (reverse rooms)))
)

;; Number of room records of run result res with result r
(defun rm-mig-count (res r)
  (length (vl-remove-if-not '(lambda (rec) (= (ct-room-get rec "result") r)) (ct-room-get res "rooms")))
)

;; Print run result res, select the problem tags (stopped / failed rooms and
;; unlinked tags), log MIGRATE_COMPLETE. Returns the counts (RUN_END data).
(defun rm-mig-report (res / migrate nTags nUnl nMig nWould nStop nFail sel parts counts)
  (setq migrate (= (ct-room-get res "mode") "migrate")
        nTags   (ct-room-get res "tag_count")
        nUnl    (length (ct-room-get res "unlinked"))
        nMig    (rm-mig-count res "migrated")
        nWould  (rm-mig-count res "would_migrate")
        nStop   (rm-mig-count res "stopped")
        nFail   (rm-mig-count res "failed")
        sel     (ssadd))
  (princ (strcat "\nROOMSMIGRATE (" (if migrate "Migrate" "Report") "): " (itoa nTags)
                 " old HVAC tag(s) in this space, " (itoa nUnl) " of them not linked to a boundary (left as they are)."))
  (foreach rec (ct-room-get res "rooms")
    ;; "<name>: <result>[ - <why stopped / failed>; <note>; ...]"
    (setq parts (append (if (member (ct-room-get rec "result") '("stopped" "failed"))
                          (list (ct-room-get rec "text")))
                        (ct-room-get rec "notes")))
    (princ (strcat "\n  " (ct-room-get rec "name") ": "
                   (cond ((= (ct-room-get rec "result") "migrated") "migrated")
                         ((= (ct-room-get rec "result") "would_migrate") "would be migrated")
                         ((= (ct-room-get rec "result") "stopped") "STOPPED")
                         (T "FAILED"))
                   (if parts (strcat " - " (rm-mig-join parts "; ")) "")))
    (if (member (ct-room-get rec "result") '("stopped" "failed"))
      (foreach tg (ct-room-get rec "tags") (if (entget tg) (ssadd tg sel))))
  )
  (foreach tg (ct-room-get res "unlinked") (if (entget tg) (ssadd tg sel)))
  (if migrate
    (princ (strcat "\nRooms: " (itoa nMig) " migrated, " (itoa nStop) " stopped, " (itoa nFail) " failed."))
    (princ (strcat "\nRooms: " (itoa nWould) " would be migrated, " (itoa nStop) " stopped."))
  )
  (if (> (sslength sel) 0)
    (progn
      (sssetfirst nil sel)
      (princ (strcat "\n" (itoa (sslength sel)) " tag(s) not migrated are left selected.")))
  )
  (if migrate (princ "\nU undoes the whole migration. ROOMSCHECK lists what is left."))
  (setq counts
    (list (cons "mode"          (ct-room-get res "mode"))
          (cons "tag_count"     nTags)
          (cons "unlinked"      nUnl)
          (cons "boundaries"    (length (ct-room-get res "rooms")))
          (cons "migrated"      nMig)
          (cons "would_migrate" nWould)
          (cons "stopped"       nStop)
          (cons "failed"        nFail)))
  (rm-log-event "INFO" "MIGRATE_COMPLETE" counts)
  counts
)

;; Strings of lst joined by sep
(defun rm-mig-join (lst sep / out)
  (foreach s lst (setq out (if out (strcat out sep s) s)))
  (if out out "")
)

(princ)
