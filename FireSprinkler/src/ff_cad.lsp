;;; ==========================================================================
;;; FireSprinkler/src/ff_cad.lsp - Layers, Boundary Preview & MTEXT/XDATA
;;; ==========================================================================

;; Shared helpers used here live in common/ct_cad.lsp (ct-get-local-layers, ct-resolve-layer, ct-get-area-at, ct-get-area-from-ent, ct-show-preview, ct-clear-preview).

;; Build the FFSPRINKLER_DATA XDATA app list.
;; XDATA layout:
;;   0: (1000 . roomName)      - e.g. "Office#1"
;;   1: (1000 . rtype)         - e.g. "Office"
;;   2: (1040 . areaM2)        - final adjusted & rounded area (m2)
;;   3: (1000 . hazardLabel)   - "Light", "Ordinary", "Extra", or "Custom"
;;   4: (1040 . covArea)       - coverage area per sprinkler (m2)
;;   5: (1070 . sprCount)      - integer sprinkler count (rounded up)
;;   6: (1000 . pipeSched)     - NFPA 13 schedule used: "Light"/"Ordinary"/"Extra"
;;   7: (1000 . pipeSize)      - e.g. "1-1/2\"", "40mm", ">3-1/2\""
;;   8: (1000 . pipeUnit)      - "inch" or "mm"
;;   9: (1005 . srcHandle)     - Append tags only: handle of the linked HvacRoom tag
;; Tags written before v3 carry items 0-5 only.
(defun ff-build-xdata-app (roomName rtype areaM2 hazardLabel covArea sprCount
                           pipeSched pipeSize pipeUnit srcHandle)
  (append
    (list "FFSPRINKLER_DATA"
      (cons 1000 roomName)
      (cons 1000 rtype)
      (cons 1040 (float areaM2))
      (cons 1000 hazardLabel)
      (cons 1040 (float covArea))
      (cons 1070 sprCount)
      (cons 1000 pipeSched)
      (cons 1000 pipeSize)
      (cons 1000 pipeUnit)
    )
    (if srcHandle (list (cons 1005 srcHandle)) nil)
  )
)

;; Create MTEXT with FFSPRINKLER_DATA XDATA attached.
;;   pt: insertion point in UCS; attach: MTEXT attachment (5 = Middle-Center,
;;   2 = Top-Center); xdApp: list from ff-build-xdata-app.
(defun ff-create-room-mtext (pt height labelStr attach mtextLayer xdApp
                             / resolvedLayer dxf)
  (regapp "FFSPRINKLER_DATA")
  (setq resolvedLayer (ct-resolve-layer mtextLayer))
  (setq dxf
    (append
      (list
        '(0 . "MTEXT")
        '(100 . "AcDbEntity")
      )
      (if resolvedLayer
        (list (cons 8 resolvedLayer))
        nil
      )
      (list
        '(100 . "AcDbMText")
        (cons 10 (trans pt 1 0))
        (cons 40 (float height))
        (cons 71 attach)
        (cons 1 labelStr)
        (list -3 xdApp)
      )
    )
  )
  (if (entmake dxf)
    (entlast)
    nil
  )
)

;; Read (list roomName rtype areaM2 source) from an HvacRoom / plain MTEXT tag:
;;   1. ROOMTAG_DATA XDATA (from HvacRoom)
;;   2. Fallback: parse "Area: <num>" from the MTEXT text string
;; Returns nil for MTEXT that carries FFSPRINKLER_DATA but no ROOMTAG_DATA
;; (a sprinkler tag) and for HVAC tags placed by HVACAPPEND (ROOMTAG_DATA with
;; a 1005 link), so FFAPPEND and HVACAPPEND never chain into duplicates.
(defun ff-read-tag-area-info (ent txt / edata xdList xd areaM2 roomName rtype firstTok spPos)
  (setq edata  (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))
        xdList (cdr (assoc -3 edata))
  )
  (cond
    ;; HVAC tag made by HVACAPPEND whose sprinkler tag still exists: not a source
    ((ct-xdata-link-alive-p ent "ROOMTAG_DATA") nil)
    ;; Old in-place appended tag (both apps): clean it with FFUNAPPEND first,
    ;; otherwise FFEXPORT would count the room twice
    ((and (assoc "ROOMTAG_DATA" xdList) (assoc "FFSPRINKLER_DATA" xdList)) nil)
    ((and (setq xd (cdr (assoc "ROOMTAG_DATA" xdList)))
          (>= (length xd) 3)
          (numberp (cdr (nth 2 xd)))
          (> (cdr (nth 2 xd)) 0.0))
     (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)) "ROOMTAG_DATA")
    )
    ((assoc "FFSPRINKLER_DATA" xdList) nil)
    ((setq areaM2 (ff-extract-area-from-text txt))
     ;; Derive a best-effort room name from the first token before space / \P
     (setq firstTok (vl-string-trim " \t" txt))
     (if (setq spPos (vl-string-search "\\P" firstTok))
       (setq firstTok (substr firstTok 1 spPos))
     )
     (if (setq spPos (vl-string-search " " firstTok))
       (setq firstTok (substr firstTok 1 spPos))
     )
     (setq roomName (if (/= firstTok "") firstTok "Room")
           rtype    (if (setq spPos (vl-string-position (ascii "#") roomName nil T))
                      (if (> spPos 0) (substr roomName 1 spPos) roomName)
                      roomName)
     )
     (list roomName rtype areaM2 "TEXT_FALLBACK")
    )
    (T nil)
  )
)

;; WARN when the room is past the last row of its pipe schedule
(defun ff-log-pipe-over (roomName sprCount pipeSched pipeSize)
  (if (ff-pipe-over-p pipeSize)
    (ff-log-event "WARN" "PIPE_OVER_SCHEDULE"
      (list
        (cons "room_name"  roomName)
        (cons "sprinklers" sprCount)
        (cons "schedule"   pipeSched)
        (cons "pipe_size"  pipeSize)
      )
    )
  )
)

;; Room info for refreshing a sprinkler tag itself:
;;   (list roomName rtype areaM2 srcHandle source), or nil.
;; Applies to MTEXT with FFSPRINKLER_DATA and no ROOMTAG_DATA:
;;   - FFAPPEND tags (1005 link): name/area from the linked HVAC tag while it
;;     exists (source "LINKED_TAG"), else the tag's own XDATA ("OWN_XDATA");
;;     the link handle is kept either way.
;;   - FFSPRINKLER Pick Rooms tags (no link): own XDATA ("OWN_XDATA").
(defun ff-read-self-info (ent / xdList xd h src rxd)
  (setq xdList (cdr (assoc -3 (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))))
        xd     (cdr (assoc "FFSPRINKLER_DATA" xdList))
        h      (cdr (assoc 1005 xd))
  )
  (cond
    ((or (null xd) (assoc "ROOMTAG_DATA" xdList)) nil)
    ((and h
          (setq src (handent h))
          (entget src)
          (setq rxd (cdr (assoc "ROOMTAG_DATA" (cdr (assoc -3 (entget src '("ROOMTAG_DATA")))))))
          (>= (length rxd) 3)
          (numberp (cdr (nth 2 rxd)))
          (> (cdr (nth 2 rxd)) 0.0))
     (list (cdr (nth 0 rxd)) (cdr (nth 1 rxd)) (cdr (nth 2 rxd)) h "LINKED_TAG")
    )
    ((and (>= (length xd) 3)
          (numberp (cdr (nth 2 xd)))
          (> (cdr (nth 2 xd)) 0.0))
     (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)) h "OWN_XDATA")
    )
    (T nil)
  )
)

;; Prompt for MTEXT tags. With the current (last dialog) settings:
;;   - HVAC / area tags: create, or update, a separate linked sprinkler tag
;;     under each one (the HVAC tag itself is never modified);
;;   - sprinkler tags (FFAPPEND or Pick Rooms): recalculate the tag itself.
;; Updated / refreshed tags keep position and height and move to the dialog
;; MTEXT layer.
(defun ff-append-sprinklers-to-selection (/ ss selCount i ent obj txt info selfInfo
                                            areaM2 sprCount pipeSched pipeSize srcHandle
                                            linkHandle linkMap linked height sep labelStr
                                            xdApp pt ffEnt action source
                                            created updated refreshed skipped)
  (setq pipeSched (ff-pipe-schedule *ff-hazard* *ff-custom-sched*))
  (princ
    (strcat "\nSelect HVAC tags to add sprinkler tags, or sprinkler tags to update ("
            *ff-hazard* ", " *ff-cov-str* " m2/sprinkler, " pipeSched " pipe schedule): ")
  )
  (setq ss        (ssget '((0 . "MTEXT")))
        created   0
        updated   0
        refreshed 0
        skipped   0
  )
  (if (null ss)
    (progn
      (ff-log-event "INFO" "APPEND_COMPLETE"
        (list
          (cons "selected_count" 0)
          (cons "created"        0)
          (cons "updated"        0)
          (cons "refreshed"      0)
          (cons "skipped"        0)
          (cons "hazard"         *ff-hazard*)
          (cons "cov_area"       (float *ff-cov-area*))
          (cons "pipe_schedule"  pipeSched)
          (cons "pipe_unit"      *ff-pipe-unit*)
        )
      )
      (princ "\nNo MTEXT tags selected.")
    )
    (progn
      ;; One undo group for the whole batch (also closed by the commands' *error*)
      (ct-undo-begin)
      (setq selCount (sslength ss)
            i        0
            linkMap  (ct-linked-tag-map "FFSPRINKLER_DATA")
            sep      (if (= *ff-multiline* "1") "\\P" " ")
      )
      (repeat selCount
        (setq ent      (ssname ss i)
              obj      (vlax-ename->vla-object ent)
              txt      (vl-catch-all-apply 'vla-get-TextString (list obj))
              info     (if (vl-catch-all-error-p txt) nil (ff-read-tag-area-info ent txt))
              selfInfo (if info nil (ff-read-self-info ent))
              ffEnt    nil
              action   "skipped"
        )
        (cond
          ((or info selfInfo)
           (if info
             ;; Source HVAC tag: the target is its linked sprinkler tag
             (setq srcHandle  (cdr (assoc 5 (entget ent)))
                   linkHandle srcHandle
                   source     (nth 3 info)
                   linked     (cdr (assoc (strcase srcHandle) linkMap))
             )
             ;; Sprinkler tag itself: keep its link (nil for Pick Rooms tags)
             (setq info       selfInfo
                   srcHandle  (cdr (assoc 5 (entget ent)))
                   linkHandle (nth 3 selfInfo)
                   source     (nth 4 selfInfo)
                   linked     ent
             )
           )
           (setq areaM2   (nth 2 info)
                 sprCount (ff-calc-sprinklers areaM2 *ff-cov-area*)
                 pipeSize (ff-calc-pipe-size sprCount pipeSched *ff-pipe-unit*)
                 labelStr (ff-format-label (nth 0 info) areaM2 *ff-prec* sprCount
                                           pipeSize *ff-extra* sep nil)
                 xdApp    (ff-build-xdata-app (nth 0 info) (nth 1 info) areaM2
                            *ff-hazard* *ff-cov-area* sprCount
                            pipeSched pipeSize *ff-pipe-unit* linkHandle)
           )
           (cond
             ;; Existing tag: rewrite it in place (failure, e.g. locked layer,
             ;; counts as skipped and never creates a duplicate)
             ((and linked (entget linked))
              (if (ct-update-tag linked xdApp labelStr *ff-mtext-layer*)
                (setq ffEnt linked)
              )
              (cond
                ((null ffEnt) (setq skipped (1+ skipped)))
                (selfInfo (setq action "refreshed" refreshed (1+ refreshed)))
                (T        (setq action "updated"   updated   (1+ updated)))
              )
             )
             ;; Otherwise create a new tag under the source tag
             ((and (setq height (cdr (assoc 40 (entget ent))))
                   (setq pt (ct-point-next-to-tag obj height "below"))
                   (setq ffEnt (ff-create-room-mtext pt height labelStr 2
                                 *ff-mtext-layer* xdApp)))
              (setq action  "created"
                    created (1+ created))
             )
             (T (setq skipped (1+ skipped)))
           )
           (if ffEnt (ff-log-pipe-over (nth 0 info) sprCount pipeSched pipeSize))
           (ff-log-event (if ffEnt "INFO" "WARN") "APPEND_ITEM"
             (list
               (cons "src_handle" srcHandle)
               (cons "ff_handle"  (ff-log-handle ffEnt))
               (cons "room_name"  (nth 0 info))
               (cons "source"     source)
               (cons "area_m2"    (float areaM2))
               (cons "cov_area"   (float *ff-cov-area*))
               (cons "sprinklers" sprCount)
               (cons "schedule"   pipeSched)
               (cons "pipe_size"  pipeSize)
               (cons "action"     action)
             )
           )
          )
          (T
           (setq skipped (1+ skipped))
           (ff-log-event "WARN" "APPEND_ITEM"
             (list
               (cons "src_handle" (ff-log-handle ent))
               (cons "source"     "NONE")
               (cons "action"     action)
             )
           )
          )
        )
        (setq i (1+ i))
      )
      (ct-undo-end)
      (ff-log-event "INFO" "APPEND_COMPLETE"
        (list
          (cons "selected_count" selCount)
          (cons "created"        created)
          (cons "updated"        updated)
          (cons "refreshed"      refreshed)
          (cons "skipped"        skipped)
          (cons "hazard"         *ff-hazard*)
          (cons "cov_area"       (float *ff-cov-area*))
          (cons "pipe_schedule"  pipeSched)
          (cons "pipe_unit"      *ff-pipe-unit*)
        )
      )
      (princ
        (strcat "\nSprinkler tags: " (itoa created) " created, "
                (itoa updated) " updated, " (itoa refreshed) " refreshed"
                (if (> skipped 0)
                  (strcat ", " (itoa skipped) " skipped (no room data, HVAC tag linked to a sprinkler tag, old appended tag - run FFUNAPPEND, or locked layer).")
                  "."
                ))
      )
    )
  )
)

(princ)
