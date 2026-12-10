;;; ==========================================================================
;;; Rooms/src/rm_sync.lsp - ROOMSSYNC: copy rooms from a master rooms DWG
;;; ==========================================================================
;;; Plan: docs/plans/rooms-sync-plan.md. The master is a separate DWG that
;;; holds the room definitions. ROOMSSYNC, run in a discipline drawing (CHW,
;;; FF), copies the master's rooms of the chosen floors in as read-only local
;;; copies (ROOM_DATA "synced" 1), matched by room ID:
;;;   - a master room with no copy here is copied in (boundary on the master's
;;;     layer, marked as made by the tools, no tags: tags stay local);
;;;   - a copy whose master room changed is updated in place (same handle, so
;;;     its tags and ChwNet terminals stay linked) and its tags are rewritten;
;;;   - copies whose master room is gone (or is on a floor no longer synced)
;;;     are listed and deleted with their tags only on Yes;
;;;   - on the first sync, local rooms with the master room's ID or floor +
;;;     name can be adopted (they become the synced copy, keeping their handle).
;;; The master is read with ObjectDBX, or from ZWCAD's open documents when it
;;; is open (unsaved changes included). It is never written: a master room
;;; without an ID stops the sync (ROOMSREFRESH in the master gives one).
;;;
;;; Drawing state: vlax-ldata "CT_ROOMS" "sync" = alist
;;;   ("rel" . master path relative to this DWG, "" when unsaved)
;;;   ("abs" . absolute master path) ("floors" . list of floor names)
;;;   ("source" . "file" | "open") ("master_time" . vl-file-systime list)
;;;   ("synced_at" . CDATE real)
;; Session globals while a sync runs (cleared by rm-sync-cleanup, also from
;; c:ROOMSSYNC's *error*): *rm-sync-src* = the open master, *rm-sync-tmps* =
;; fresh master copies not used yet (erased on Esc, or they would be stray
;; rooms carrying a master room's ID), *rm-sync-locked* = layers this sync
;; unlocked (locked again at the end, also on Esc).

;; Unlock the locked layers among names (layer names) for this sync; they are
;; remembered in *rm-sync-locked* for rm-sync-relock
(defun rm-sync-unlock (names / lays lay)
  (setq lays (vla-get-layers (vla-get-activedocument (vlax-get-acad-object))))
  (foreach n names
    (if (and (not (member (strcase n) (mapcar 'strcase *rm-sync-locked*)))
             (setq lay (tblsearch "LAYER" n))
             (= 4 (logand 4 (cdr (assoc 70 lay))))
             (not (vl-catch-all-error-p
                    (vl-catch-all-apply 'vla-put-lock (list (vla-item lays n) :vlax-false)))))
      (setq *rm-sync-locked* (cons n *rm-sync-locked*))))
)

;; Lock again the layers rm-sync-unlock unlocked
(defun rm-sync-relock (/ lays)
  (if *rm-sync-locked*
    (progn
      (setq lays (vla-get-layers (vla-get-activedocument (vlax-get-acad-object))))
      (foreach n *rm-sync-locked*
        (vl-catch-all-apply 'vla-put-lock (list (vla-item lays n) :vlax-true)))))
  (setq *rm-sync-locked* nil)
)

;; Release the master, erase unused fresh copies and lock the layers again
;; (normal end and Esc). Copies are erased before the relock: a copy on a
;; locked layer could not be erased.
(defun rm-sync-cleanup ()
  (foreach e *rm-sync-tmps* (if (entget e) (entdel e)))
  (rm-sync-relock)
  (if *rm-sync-src* (rm-sync-close *rm-sync-src*))
  (setq *rm-sync-tmps* nil *rm-sync-src* nil)
)

;; Layer of ename e
(defun rm-sync-layer (e) (cdr (assoc 8 (entget e))))

;; --------------------------------------------------------------------------
;; Paths
;; --------------------------------------------------------------------------

;; T when path p names this drawing
(defun rm-sync-self-p (p)
  (and (= (getvar "DWGTITLED") 1)
       (= (strcase (strcat (getvar "DWGPREFIX") (getvar "DWGNAME"))) (strcase p)))
)

;; --------------------------------------------------------------------------
;; Read-only synced copies (guards used by the Rooms edit commands)
;; --------------------------------------------------------------------------

;; Name of this drawing's master DWG for messages ("the master drawing" when
;; no sync state is saved)
(defun rm-sync-master-name (/ st p)
  (setq st (ct-sync-state)
        p  (if st (ct-room-get st "abs")))
  (if (= (type p) 'STR) (strcat (vl-filename-base p) ".dwg") "the master drawing")
)

;; Refuse to change synced room b (data = its room data) in command cmd:
;; prints why, logs SYNCED_REFUSED, returns T. Returns nil for a local room.
(defun rm-synced-refuse (b data cmd)
  (if (and data (ct-room-synced-p data))
    (progn
      (princ (strcat "\n" (ct-room-full-name data) " comes from " (rm-sync-master-name)
                     ": edit it there and run ROOMSSYNC here."))
      (rm-log-event "INFO" "SYNCED_REFUSED"
        (list (cons "cmd" cmd) (cons "bndry_handle" (rm-log-handle b))
              (cons "room" (ct-room-full-name data)) (cons "room_id" (ct-room-id data))))
      T)
    nil
  )
)

;; --------------------------------------------------------------------------
;; Reading the master
;; --------------------------------------------------------------------------

;; Open the master at path p. Returns (doc kind) with kind "open" (a document
;; open in ZWCAD: read live) or "file" (an ObjectDBX copy of the file), or a
;; string: why it could not be opened.
(defun rm-sync-open (p / acad found dbx ver pids r)
  (setq acad (vlax-get-acad-object))
  (vlax-for d (vla-get-documents acad)
    (if (and (null found) (= (strcase (vla-get-fullname d)) (strcase p))) (setq found d)))
  (if found
    (list found "open")
    (progn
      (setq ver  (vl-catch-all-apply 'vla-get-version (list acad))
            pids (append (if (= (type ver) 'STR) (list (strcat "ZwCAD.AxDbDocument." ver)))
                         '("ObjectDBX.AxDbDocument.24" "ObjectDBX.AxDbDocument.25")))
      (foreach pid pids
        (if (null dbx)
          (progn
            (setq r (vl-catch-all-apply 'vla-getinterfaceobject (list acad pid)))
            (if (not (vl-catch-all-error-p r)) (setq dbx r)))))
      (cond
        ((null dbx) "ObjectDBX is not available in this ZWCAD")
        ((vl-catch-all-error-p (setq r (vl-catch-all-apply 'vla-open (list dbx p))))
         (vl-catch-all-apply 'vlax-release-object (list dbx))
         (strcat "could not open it (" (vl-catch-all-error-message r) ")"))
        (T (list dbx "file"))
      )
    )
  )
)

;; Release a master opened by rm-sync-open (an open document is left alone);
;; gc frees the vla-objects still held for its rooms, so the file is unlocked
(defun rm-sync-close (src)
  (if (and (listp src) (= (cadr src) "file"))
    (progn
      (vl-catch-all-apply 'vlax-release-object (list (car src)))
      (gc)))
)

;; ROOM_DATA items of vla-object obj (without the app name), or nil
(defun rm-sync-obj-items (obj / typ val r)
  (setq r (vl-catch-all-apply 'vla-getxdata (list obj *ct-room-app* 'typ 'val)))
  (if (and (not (vl-catch-all-error-p r)) typ val)
    (cdr (mapcar 'cons (vlax-safearray->list typ)
                       (mapcar 'vlax-variant-value (vlax-safearray->list val))))
  )
)

;; Rooms in the master's model space: list of (id data obj), rooms with
;; unreadable data skipped. Returns (recs unreadableCount).
(defun rm-sync-read (src / recs bad items data)
  (setq bad 0)
  (vlax-for o (vla-get-modelspace (car src))
    (if (setq items (rm-sync-obj-items o))
      (if (setq data (ct-room-parse items))
        (setq recs (cons (list (ct-room-id data) data o) recs))
        (setq bad (1+ bad))))
  )
  (list (reverse recs) bad)
)

;; Distinct floors of master recs, in order of first appearance
(defun rm-sync-floors (recs / out f)
  (foreach r recs
    (setq f (ct-room-floor (cadr r)))
    (if (not (member f out)) (setq out (cons f out))))
  (reverse out)
)

;; Floor shown to the user ("" = "-")
(defun rm-sync-floor-label (f) (if (= f "") "-" f))

;; --------------------------------------------------------------------------
;; Geometry
;; --------------------------------------------------------------------------

;; Property groups entget leaves out at their default value: rm-sync-geo
;; always lists them (with the default when missing), so a local override
;; (colour set by hand...) is compared and reset like any other property
(setq *rm-sync-prop-defaults* '((62 . 256) (6 . "ByLayer") (370 . -1) (48 . 1.0) (60 . 0) (67 . 0)))

;; entget of e without identity, owner and reactor groups, the default-able
;; property groups moved to the end in a fixed order (for comparing and
;; copying geometry + properties between two entities)
(defun rm-sync-geo (e / ed skip)
  (setq ed   (entget e)
        skip (append '(-1 5 330 360 102 410) (mapcar 'car *rm-sync-prop-defaults*)))
  (append (vl-remove-if '(lambda (g) (member (car g) skip)) ed)
          (mapcar '(lambda (d) (if (assoc (car d) ed) (assoc (car d) ed) d)) *rm-sync-prop-defaults*))
)

;; Entity types whose geometry is updated in place with entmod
(setq *rm-sync-entmod-types* '("LWPOLYLINE" "CIRCLE" "ELLIPSE"))

;; Give boundary b the geometry and properties (layer, colour...) of src, an
;; entity in this drawing. Its handle and XDATA stay. Returns T on success.
(defun rm-sync-set-geo (b src)
  (if (entmod (cons (cons -1 b) (rm-sync-geo src))) T nil)
)

;; T when the insertion point of tag lies inside boundary b (LWPOLYLINE and
;; CIRCLE tested; other shapes count as inside)
(defun rm-sync-tag-inside-p (tag b / ed pt)
  (setq ed (entget b)
        pt (cdr (assoc 10 (entget tag))))
  (cond
    ((= (cdr (assoc 0 ed)) "LWPOLYLINE") (ct-pt-in-poly-p pt (ct-pline-pts b)))
    ((= (cdr (assoc 0 ed)) "CIRCLE")
     (<= (distance (list (car pt) (cadr pt)) (list (car (cdr (assoc 10 ed))) (cadr (cdr (assoc 10 ed)))))
         (cdr (assoc 40 ed))))
    (T T)
  )
)

;; Turn a fresh copy of a master boundary into a local boundary: its master
;; tag links are dropped (tags stay in the master) and it is marked as made
;; by the tools, so deleting the room erases it
(defun rm-sync-clean-copy (e)
  (ct-replace-xdata-app e (list "TAGBNDRY_DATA"))
  (ct-replace-xdata-app e (list "BNDRYTAGS_DATA" (cons 1070 1)))
)

;; --------------------------------------------------------------------------
;; Sync
;; --------------------------------------------------------------------------

;; Yes/No answer: mode "yes" / "no", or "ask" = prompt msg with default No.
;; Esc at the prompt answers No (the sync has already written rooms: it must
;; still finish and save its state).
(defun rm-sync-yes-p (mode msg / kw)
  (cond
    ((= mode "yes") T)
    ((= mode "no") nil)
    (T (initget "Yes No")
       (setq kw (vl-catch-all-apply 'getkword (list (strcat msg " [Yes/No] <No>: "))))
       (= kw "Yes"))
  )
)

;; Print a list of names under a heading, at most 20
(defun rm-sync-list (head names / n)
  (princ (strcat "\n" head))
  (setq n 0)
  (foreach x names
    (setq n (1+ n))
    (if (<= n 20) (princ (strcat "\n  " x))))
  (if (> n 20) (princ (strcat "\n  ... and " (itoa (- n 20)) " more")))
)

;; One SYNC_ROOM event
(defun rm-sync-log (action b data detail)
  (rm-log-event (if (= action "failed") "WARN" "INFO") "SYNC_ROOM"
    (list (cons "action" action) (cons "bndry_handle" (if b (rm-log-handle b) ""))
          (cons "room_id" (if data (ct-room-id data) ""))
          (cons "room" (if data (ct-room-full-name data) ""))
          (cons "detail" (if detail detail ""))))
)

;; Bring master room rec (id data obj), already copied into this drawing as
;; tmp, onto local boundary b: new data (synced) and, when it changed, the
;; master geometry. A shape that can't be updated in place (another entity
;; type, a region, a hatch) moves the room and its tags onto tmp instead.
;; Returns (action boundary tmpUsed outsideTags) with action "updated",
;; "unchanged" or "failed".
(defun rm-sync-update (b rec tmp force / new old geoSame dataSame target used ok out)
  (setq new      (ct-room-put (cadr rec) "synced" T)
        old      (ct-room-data b)
        geoSame  (equal (rm-sync-geo b) (rm-sync-geo tmp) 1e-6)
        dataSame (and (not force) old (equal old new 1e-9))
        target   b)
  (cond
    ((and geoSame dataSame) (list "unchanged" b nil nil))
    ((or (ct-bndry-locked-p b) (vl-some 'ct-bndry-locked-p (ct-room-views b)))
     (list "failed" b nil nil))
    (T
     (setq ok T)
     (if (not geoSame)
       (if (and (= (cdr (assoc 0 (entget b))) (cdr (assoc 0 (entget tmp))))
                (member (cdr (assoc 0 (entget b))) *rm-sync-entmod-types*))
         (setq ok (rm-sync-set-geo b tmp))
         ;; another shape: room + tags move onto the fresh copy
         (progn
           (rm-sync-clean-copy tmp)
           (setq ok (and (ct-room-write tmp new) (ct-room-strip b)))
           (if ok
             (if (or (null (ct-bndry-tags b)) (ct-bndry-replace b tmp))
               (progn
                 ;; tmp holds the room now: never erased by rm-sync-cleanup
                 (setq target tmp used T *rm-sync-tmps* (vl-remove tmp *rm-sync-tmps*))
                 (if (and (entget b) (ct-bndry-made-p b)) (entdel b)))
               (progn (ct-room-write b old) (ct-room-strip tmp) (setq ok nil))))
         )
       )
     )
     (if ok (setq ok (rm-room-save target new)))
     (if ok
       (foreach tg (ct-room-views target)
         (if (not (rm-sync-tag-inside-p tg target)) (setq out (cons tg out)))))
     (list (if ok "updated" "failed") target used (reverse out))
    )
  )
)

;; Sync master src (from rm-sync-open) into this drawing for floors (list of
;; floor names). first = T on the first sync (adoption offered). adoptMode /
;; delMode = "ask", "yes" or "no". rd = rm-sync-read's result (recs
;; unreadableCount): with unreadable master rooms nothing is deleted, since
;; their copies would look gone from the master.
;; Returns an alist of counts, or a string: why nothing was done.
(defun rm-sync-apply (src rd floors first adoptMode delMode
                      / recs bad want ids noId dupIds local byId adopt adoptNames tmps i objs r b tmp
                        res created updated unchanged adopted failed deleted kept gone goneNames
                        outside used lst m syncedRecs extras gd clash clashNames lays skipped)
  (setq recs (car rd)
        bad  (cadr rd)
        want (vl-remove-if-not '(lambda (r) (member (ct-room-floor (cadr r)) floors)) recs))
  ;; every master room needs a unique ID (the master is never written)
  (foreach r recs
    (cond ((= (car r) "") (setq noId (cons (ct-room-full-name (cadr r)) noId)))
          ((member (car r) ids) (setq dupIds (cons (ct-room-full-name (cadr r)) dupIds)))
          (T (setq ids (cons (car r) ids)))))
  (cond
    (noId
     (rm-sync-list (strcat (itoa (length noId)) " master room(s) have no room ID:") (reverse noId))
     "master_no_id")
    (dupIds
     (rm-sync-list (strcat (itoa (length dupIds)) " master room(s) share another room's ID (copies):") (reverse dupIds))
     "master_dup_id")
    (T
     (setq created 0 updated 0 unchanged 0 adopted 0 failed 0 deleted 0 kept 0 skipped 0)
     ;; local rooms: synced copies by ID
     (foreach lb (ct-room-all T)
       (if (setq m (ct-room-data lb))
         (setq local (cons (list lb m) local))))
     ;; two synced copies of one room (a COPY of a copy): the one with tags,
     ;; else the oldest, is the copy (rm-id-dup-order, as ROOMSREFRESH
     ;; decides); the others are listed with the gone copies
     (foreach x local
       (if (ct-room-synced-p (cadr x))
         (setq syncedRecs (cons (list (if (ct-room-views (car x)) T nil)
                                      (rm-handle-num (cdr (assoc 5 (entget (car x)))))
                                      (car x) (ct-room-id (cadr x)))
                                syncedRecs))))
     (foreach s (vl-sort syncedRecs 'rm-id-dup-order)
       (if (assoc (cadddr s) byId)
         (setq extras (cons (caddr s) extras))
         (setq byId (cons (cons (cadddr s) (caddr s)) byId))))
     ;; first sync: local rooms to adopt (same ID, else same floor + name)
     (if first
       (foreach r want
         (if (not (assoc (car r) byId))
           (if (setq m (vl-some '(lambda (x)
                                   (if (and (not (ct-room-synced-p (cadr x)))
                                            (not (member (car x) (mapcar 'cdr adopt)))
                                            (or (= (ct-room-id (cadr x)) (car r))
                                                (= (strcase (ct-room-full-name (cadr x)))
                                                   (strcase (ct-room-full-name (cadr r))))))
                                     (car x)))
                               local))
             (setq adopt (cons (cons (car r) m) adopt)
                   adoptNames (cons (ct-room-full-name (cadr r)) adoptNames))))))
     (if adopt
       (progn
         (rm-sync-list (strcat (itoa (length adopt)) " room(s) here match master rooms:") (reverse adoptNames))
         (if (rm-sync-yes-p adoptMode "\nTurn them into synced copies (their tags stay)?")
           (setq byId (append adopt byId))
           (setq adopt nil))))
     ;; a local room (not synced, not adopted) with a wanted master room's ID:
     ;; that master room is skipped, the local room is never touched
     (foreach r want
       (if (and (not (assoc (car r) byId))
                (vl-some '(lambda (x) (and (not (ct-room-synced-p (cadr x))) (= (ct-room-id (cadr x)) (car r))))
                         local))
         (setq clash (cons (car r) clash)
               clashNames (cons (ct-room-full-name (cadr r)) clashNames))))
     (if clash
       (rm-sync-list (strcat (itoa (length clash)) " master room(s) skipped: a local room here already has the "
                             "same room ID (adopt it on a first sync, or delete it):")
                     (reverse clashNames)))
     ;; locked layers: the synced copies, their tags, the adopted rooms and the
     ;; master layers new copies land on are unlocked for the sync (relocked
     ;; at the end, also on Esc: rm-sync-relock / rm-sync-cleanup)
     (setq lays (mapcar '(lambda (r) (vla-get-layer (caddr r))) want))
     (foreach x local
       (if (or (ct-room-synced-p (cadr x)) (member (car x) (mapcar 'cdr byId)))
         (setq lays (append lays (mapcar 'rm-sync-layer (cons (car x) (ct-room-views (car x))))))))
     (rm-sync-unlock lays)
     ;; copy the wanted master rooms in one go (fresh copies = tmps, same order)
     (if want
       (progn
         (setq objs (vlax-make-safearray vlax-vbObject (cons 0 (1- (length want)))))
         (vlax-safearray-fill objs (mapcar 'caddr want))
         (setq r (vl-catch-all-apply 'vla-copyobjects
                   (list (car src) objs (vla-get-modelspace (vla-get-activedocument (vlax-get-acad-object))))))
         (if (vl-catch-all-error-p r)
           (setq res (strcat "copy_failed: " (vl-catch-all-error-message r)))
           (setq tmps (mapcar 'vlax-vla-object->ename (vlax-safearray->list (vlax-variant-value r)))
                 *rm-sync-tmps* tmps))))
     (if res
       (progn (rm-sync-relock) res)
       (progn
         (setq i 0)
         (foreach r want
           (setq tmp  (nth i tmps)
                 i    (1+ i)
                 b    (cdr (assoc (car r) byId))
                 used nil)
           (cond
             ((member (car r) clash)
              (setq skipped (1+ skipped))
              (rm-sync-log "skipped" nil (cadr r) "local_has_id"))
             ((null b)
              ;; new copy: the fresh copy is the boundary
              (rm-sync-clean-copy tmp)
              (if (ct-room-write tmp (ct-room-put (cadr r) "synced" T))
                (progn (setq created (1+ created) used T *rm-sync-tmps* (vl-remove tmp *rm-sync-tmps*))
                       (rm-sync-log "created" tmp (cadr r) nil))
                (progn (setq failed (1+ failed)) (rm-sync-log "failed" tmp (cadr r) "write_failed"))))
             (T
              (setq lst (rm-sync-update b r tmp (and (assoc (car r) adopt) T))
                    used (caddr lst))
              (cond
                ((= (car lst) "failed")
                 (setq failed (1+ failed))
                 (princ (strcat "\n" (ct-room-full-name (cadr r)) ": not updated (locked layer?)."))
                 (rm-sync-log "failed" b (cadr r) "locked_or_write"))
                ((assoc (car r) adopt)
                 (setq adopted (1+ adopted)) (rm-sync-log "adopted" (cadr lst) (cadr r) nil))
                ((= (car lst) "updated")
                 (setq updated (1+ updated)) (rm-sync-log "updated" (cadr lst) (cadr r) nil))
                (T (setq unchanged (1+ unchanged))))
              (foreach tg (cadddr lst)
                (setq outside (cons (strcat (ct-room-full-name (cadr r)) " (" (ct-view-type tg) " tag)") outside)))))
           (if (and (not used) (entget tmp)) (entdel tmp))
           (setq *rm-sync-tmps* (vl-remove tmp *rm-sync-tmps*))
         )
         ;; synced copies whose master room is gone or on a floor not synced,
         ;; plus extra copies of one room
         (foreach x local
           (if (and (ct-room-synced-p (cadr x))
                    (entget (car x))
                    (or (member (car x) extras)
                        (not (vl-some '(lambda (r) (= (car r) (ct-room-id (cadr x)))) want))))
             (setq gone (cons (car x) gone)
                   goneNames (cons (strcat (ct-room-full-name (cadr x)) (if (member (car x) extras) " (extra copy)" ""))
                                   goneNames))))
         (if gone
           (progn
             (rm-sync-list (strcat (itoa (length gone)) " synced room(s) are no longer in the master (or on a floor not synced):")
                           (reverse goneNames))
             (if (and (> bad 0)
                      (princ (strcat "\n" (itoa bad) " master room(s) have unreadable data, so these are kept "
                                     "(fix the master and sync again to delete them).")))
               (setq kept (length gone))
               (if (rm-sync-yes-p delMode "\nDelete them and their tags?")
                 (foreach g gone
                   (setq gd (ct-room-data g)
                         m  (rm-log-handle g))
                   (if (rm-delete-room g)
                     (progn
                       (setq deleted (1+ deleted))
                       (rm-log-event "INFO" "SYNC_ROOM"
                         (list (cons "action" "deleted") (cons "bndry_handle" m)
                               (cons "room_id" (ct-room-id gd)) (cons "room" (ct-room-full-name gd))
                               (cons "detail" ""))))
                     (setq failed (1+ failed))))
                 (setq kept (length gone))))
             (if (> kept 0)
               (foreach g gone (rm-sync-log "kept" g (ct-room-data g) "gone_from_master")))))
         (if outside
           (rm-sync-list "Tags now outside their room (move them if needed):" (reverse outside)))
         (rm-sync-relock)
         (list (cons "created" created) (cons "updated" updated) (cons "unchanged" unchanged)
               (cons "adopted" adopted) (cons "deleted" deleted) (cons "kept" kept)
               (cons "skipped" skipped) (cons "failed" failed) (cons "tags_outside" (length outside)))
       )
     )
    )
  )
)

;; Save the sync state after a sync from master path p
(defun rm-sync-save-state (p floors kind)
  (rm-ldata-put "sync"
    (list (cons "rel" (if (= (getvar "DWGTITLED") 1) (ct-sync-rel-path (getvar "DWGPREFIX") p) ""))
          (cons "abs" p)
          (cons "floors" floors)
          (cons "source" kind)
          (cons "master_time" (vl-file-systime p))
          (cons "synced_at" (getvar "CDATE"))))
)

;; Ask which master floors to sync (all = Enter or *). cur = the saved choice.
;; Returns a list of floor names, or nil on Esc / no valid floor.
(defun rm-sync-ask-floors (floors cur / s parts out bad done m)
  (princ (strcat "\nFloors in the master: "
                 (vl-string-right-trim ", " (apply 'strcat (mapcar '(lambda (f) (strcat (rm-sync-floor-label f) ", ")) floors)))
                 "   (- = no floor)"))
  (while (not done)
    (setq s (getstring T (strcat "\nFloors to sync, separated by commas (* = all) <"
                                 (if cur (vl-string-right-trim "," (apply 'strcat (mapcar '(lambda (f) (strcat (rm-sync-floor-label f) ",")) cur))) "*")
                                 ">: ")))
    (cond
      ((and (= s "") cur) (setq out cur done T))
      ((or (= s "") (= s "*")) (setq out floors done T))
      (T
       (setq parts (mapcar '(lambda (x) (vl-string-trim " " x)) (ct-sync-path-parts (vl-string-translate "," "/" s)))
             out nil bad nil)
       (foreach x parts
         (setq x (if (= x "-") "" x))
         (if (setq m (vl-some '(lambda (f) (if (= (strcase f) (strcase x)) f)) floors))
           (if (not (member m out)) (setq out (cons m out)))
           (setq bad (cons x bad))))
       (if bad
         (princ (strcat "\nNot a floor of the master: " (car bad)))
         (setq out (reverse out) done (and out T))))
    )
  )
  out
)

;; ROOMSSYNC body (called by c:ROOMSSYNC inside its log run). Returns the
;; outcome for RUN_END and the counts: (outcome counts).
(defun rm-sync-run (/ st p src rd recs bad floors kw first res done)
  (setq st    (ct-sync-state)
        first (null st)
        p     (if st (ct-sync-master-path st)))
  (if (and st (null p))
    (princ (strcat "\nThe master drawing was not found: " (ct-room-get st "abs"))))
  (while (not done)
    (if (null p)
      (setq p (getfiled "Select the master rooms drawing" (if (= (getvar "DWGTITLED") 1) (getvar "DWGPREFIX") "") "dwg" 0)))
    (cond
      ((null p) (setq done T res "cancelled"))
      ((rm-sync-self-p p)
       (princ "\nThis drawing is the master itself. Pick another drawing.")
       (setq p nil))
      ((progn (setq src (rm-sync-open p) *rm-sync-src* (if (listp src) src))
              (= (type src) 'STR))
       (princ (strcat "\nThe master " (vl-filename-base p) ".dwg: " src))
       (setq p nil src nil))
      (T
       (setq rd   (rm-sync-read src)
             recs (car rd)
             bad  (cadr rd))
       (if (> bad 0) (princ (strcat "\nWarning: " (itoa bad) " master room(s) have unreadable data and are skipped.")))
       (princ (strcat "\nMaster: " p (if (= (cadr src) "open") " (open in ZWCAD, unsaved changes included)" "")
                      "\n" (itoa (length recs)) " room(s) in the master."))
       (if (null recs)
         (progn (princ "\nThe master has no rooms.") (rm-sync-cleanup) (setq done T res "master_empty"))
         (progn
           (setq floors (if st (vl-remove-if-not '(lambda (f) (member f (rm-sync-floors recs))) (ct-room-get st "floors"))))
           (if (null floors)
             (setq floors (rm-sync-ask-floors (rm-sync-floors recs) nil))
             (progn
               (initget "Master Floors Sync")
               (setq kw (getkword (strcat "\nFloors: "
                                          (vl-string-right-trim ", " (apply 'strcat (mapcar '(lambda (f) (strcat (rm-sync-floor-label f) ", ")) floors)))
                                          " [Master/Floors/Sync] <Sync>: ")))
               (cond
                 ((= kw "Master")
                  (rm-sync-cleanup)
                  (setq p (getfiled "Select the master rooms drawing" (vl-filename-directory p) "dwg" 0)
                        floors nil src nil)
                  (if p (setq st nil first nil)))
                 ((= kw "Floors") (setq floors (rm-sync-ask-floors (rm-sync-floors recs) floors))))))
           (cond
             ((null src) (if (null p) (setq done T res "cancelled")))
             ((null floors) (rm-sync-cleanup) (setq done T res "cancelled"))
             (T
              (rm-log-event "INFO" "SYNC_START"
                (list (cons "master" p) (cons "source" (cadr src)) (cons "first" (rm-log-bool first))
                      (cons "master_rooms" (length recs)) (cons "unreadable" bad)
                      (cons "floors" (vl-string-right-trim "," (apply 'strcat (mapcar '(lambda (f) (strcat f ",")) floors))))))
              (ct-undo-begin)
              (setq res (rm-sync-apply src rd floors first "ask" "ask"))
              (ct-undo-end)
              (rm-sync-cleanup)
              (if (= (type res) 'STR)
                (princ (cond ((= res "master_no_id") "\nOpen the master and run ROOMSREFRESH to give its rooms an ID, save it, then sync again.")
                             ((= res "master_dup_id") "\nOpen the master and run ROOMSREFRESH (it re-issues copied IDs), save it, then sync again.")
                             (T (strcat "\nSync failed: " res))))
                (progn
                  (rm-sync-save-state p floors (cadr src))
                  (princ (strcat "\nSynced: " (itoa (ct-room-get res "created")) " new, "
                                 (itoa (ct-room-get res "updated")) " updated, "
                                 (itoa (ct-room-get res "adopted")) " adopted, "
                                 (itoa (ct-room-get res "unchanged")) " unchanged, "
                                 (itoa (ct-room-get res "deleted")) " deleted"
                                 (if (> (ct-room-get res "kept") 0) (strcat ", " (itoa (ct-room-get res "kept")) " kept") "")
                                 (if (> (ct-room-get res "skipped") 0) (strcat ", " (itoa (ct-room-get res "skipped")) " skipped") "")
                                 (if (> (ct-room-get res "failed") 0) (strcat ", " (itoa (ct-room-get res "failed")) " failed") "")
                                 "."))))
              (rm-log-event "INFO" "SYNC_COMPLETE"
                (if (= (type res) 'STR) (list (cons "result" res)) (cons (cons "result" "done") res)))
              (setq done T)))))))
  )
  (list (cond ((null res) "cancelled") ((= (type res) 'STR) res) (T "done"))
        (if (listp res) res nil))
)

(princ)
