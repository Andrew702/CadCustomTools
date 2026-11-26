;;; ==========================================================================
;;; src/rt_cad.lsp - ZWCAD Layers, Boundary Preview & MTEXT/XDATA Creation
;;; ==========================================================================

;; Shared helpers used here live in common/ct_cad.lsp (ct-get-local-layers, ct-resolve-layer, ct-get-area-at, ct-get-area-from-ent, ct-show-preview, ct-clear-preview, ct-replace-xdata-app, ct-update-tag, ct-xdata-link-handle, ct-linked-tag-map, ct-point-next-to-tag, ct-undo-begin, ct-undo-end).

;; Build the ROOMTAG_DATA XDATA app list.
;; XDATA layout (backward-compatible with v1 3-item and v1.1 6-item tags):
;;   0: (1000 . roomName)   - e.g. "Cafe#1"
;;   1: (1000 . rtype)      - e.g. "Cafe"
;;   2: (1040 . areaM2)     - final adjusted & rounded area (m2)
;;   3: (1070 . chwFlag)    - 1 if CHW enabled, 0 if disabled
;;   4: (1040 . chwGpm)     - CHW flow in gpm (0.0 if disabled)
;;   5: (1040 . tonFactor)  - Area Ton Factor used (0.0 if disabled)
;;   6: (1070 . pipeFlag)   - 1 if pipe sizing enabled, 0 if disabled
;;   7: (1000 . pipeSize)   - e.g. "25mm" or "1\"" ("" if disabled)
;;   8: (1005 . srcHandle)  - HVACAPPEND tags only: handle of the linked FireSprinkler tag
;;   then, only when walls is non-nil (walls block, found by its marker since
;;   the 1005 item is optional):
;;      (1000 . "WALLS") (1040 . heightM) 8 x (1040 . areaM2) in N NE E SE S SW W NW order
(defun rt-build-xdata-app (roomName rtype areaM2 chwEnabled chwGpm tonFactor pipeStr srcHandle
                           walls / hasPipe)
  (setq hasPipe (and chwEnabled pipeStr (/= pipeStr "")))
  (append
    (list "ROOMTAG_DATA"
      (cons 1000 roomName)
      (cons 1000 rtype)
      (cons 1040 (float areaM2))
      (cons 1070 (if chwEnabled 1 0))
      (cons 1040 (if chwEnabled (float chwGpm) 0.0))
      (cons 1040 (if chwEnabled (float tonFactor) 0.0))
      (cons 1070 (if hasPipe 1 0))
      (cons 1000 (if hasPipe pipeStr ""))
    )
    (if srcHandle (list (cons 1005 srcHandle)) nil)
    (if walls
      (cons (cons 1000 "WALLS") (mapcar '(lambda (v) (cons 1040 (float v))) walls))
      nil
    )
  )
)

;; Walls value (heightM a0..a7) from a ROOMTAG_DATA item list, or nil.
;; The marker is searched after item 7 so a room type named "WALLS" never matches.
(defun rt-xdata-walls (xd / tail vals)
  (setq tail xd)
  (repeat 8 (setq tail (cdr tail)))
  (if (setq tail (member (cons 1000 "WALLS") tail))
    (progn
      (foreach item (cdr tail)
        (if (and (= (car item) 1040) (< (length vals) 9))
          (setq vals (cons (cdr item) vals))
        )
      )
      (if (= (length vals) 9) (reverse vals) nil)
    )
    nil
  )
)

;; Walls value stored on a tag entity, or nil
(defun rt-ent-walls (ent)
  (rt-xdata-walls (cdr (assoc "ROOMTAG_DATA" (cdr (assoc -3 (entget ent '("ROOMTAG_DATA")))))))
)

;; Create MTEXT with ROOMTAG_DATA XDATA attached.
;;   pt: insertion point in UCS; attach: MTEXT attachment (5 = Middle-Center,
;;   8 = Bottom-Center); xdApp: list from rt-build-xdata-app.
;; Places MTEXT on mtextLayer if specified (else current CLAYER).
;; Returns the new MTEXT entity name (ename) or nil on failure.
(defun rt-create-room-mtext (pt height labelStr attach mtextLayer xdApp / resolvedLayer dxf)
  (regapp "ROOMTAG_DATA")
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

;; Source room from a FireSprinkler tag: (list roomName rtype areaM2), or nil.
;; Only tags placed by FFSPRINKLER Pick Rooms qualify: FFSPRINKLER_DATA with a
;; positive area, no live 1005 link (FFAPPEND tags already sit under an HVAC
;; tag; once that HVAC tag is erased they qualify again)
;; and no ROOMTAG_DATA (old in-place appended HVAC tags).
(defun rt-read-sprinkler-room (ent / xdList xd)
  (setq xdList (cdr (assoc -3 (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))))
        xd     (cdr (assoc "FFSPRINKLER_DATA" xdList))
  )
  (if (and xd
           (not (assoc "ROOMTAG_DATA" xdList))
           (not (ct-xdata-link-alive-p ent "FFSPRINKLER_DATA"))
           (>= (length xd) 3)
           (eq (type (cdr (nth 0 xd))) 'STR)
           (eq (type (cdr (nth 1 xd))) 'STR)
           (numberp (cdr (nth 2 xd)))
           (> (cdr (nth 2 xd)) 0.0))
    (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)))
    nil
  )
)

;; Room info for refreshing an HVAC tag itself:
;;   (list roomName rtype areaM2 srcHandle source), or nil.
;; Applies to MTEXT with ROOMTAG_DATA and no FFSPRINKLER_DATA (old in-place
;; appended tags are left for FFUNAPPEND):
;;   - HVACAPPEND tags (1005 link): name/area from the linked sprinkler tag
;;     while it exists (source "LINKED_TAG"), else own XDATA ("OWN_XDATA");
;;     the link handle is kept either way.
;;   - HVACROOM Pick tags (no link): own XDATA ("OWN_XDATA").
(defun rt-read-self-info (ent / xdList xd h src fxd)
  (setq xdList (cdr (assoc -3 (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))))
        xd     (cdr (assoc "ROOMTAG_DATA" xdList))
        h      (cdr (assoc 1005 xd))
  )
  (cond
    ((or (null xd) (assoc "FFSPRINKLER_DATA" xdList)) nil)
    ((and h
          (setq src (handent h))
          (entget src)
          (setq fxd (cdr (assoc "FFSPRINKLER_DATA" (cdr (assoc -3 (entget src '("FFSPRINKLER_DATA")))))))
          (>= (length fxd) 3)
          (numberp (cdr (nth 2 fxd)))
          (> (cdr (nth 2 fxd)) 0.0))
     (list (cdr (nth 0 fxd)) (cdr (nth 1 fxd)) (cdr (nth 2 fxd)) h "LINKED_TAG")
    )
    ((and (>= (length xd) 3)
          (numberp (cdr (nth 2 xd)))
          (> (cdr (nth 2 xd)) 0.0))
     (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)) h "OWN_XDATA")
    )
    (T nil)
  )
)

;; Prompt for MTEXT tags. With the current (last dialog) CHW / pipe settings:
;;   - FireSprinkler Pick Rooms tags: create, or update, a linked HVAC tag
;;     above each one (the sprinkler tag itself is never modified);
;;   - HVAC tags (HVACAPPEND or HVACROOM Pick): recalculate the tag itself.
;; Updated / refreshed tags keep position and height and move to the dialog
;; MTEXT layer.
(defun rt-append-to-sprinkler-tags (/ ss selCount i ent info selfInfo areaM2 chwEn chwGpm
                                      pipeEn pipeStr srcHandle linkHandle linkMap linked
                                      height sep labelStr xdApp pt rtEnt action source
                                      created updated refreshed skipped)
  (princ "\nSelect sprinkler tags to add HVAC tags above, or HVAC tags to update: ")
  (setq ss        (ssget '((0 . "MTEXT")))
        created   0
        updated   0
        refreshed 0
        skipped   0
        chwEn     (= *rt-chw-en* "1")
        pipeEn    (and chwEn (= *rt-pipe-en* "1"))
  )
  (if (null ss)
    (progn
      (rt-log-event "INFO" "APPEND_COMPLETE"
        (list
          (cons "selected_count" 0)
          (cons "created"        0)
          (cons "updated"        0)
          (cons "refreshed"      0)
          (cons "skipped"        0)
          (cons "chw_en"         (rt-log-bool chwEn))
          (cons "pipe_en"        (rt-log-bool pipeEn))
        )
      )
      (princ "\nNo MTEXT tags selected.")
    )
    (progn
      ;; One undo group for the whole batch (also closed by the commands' *error*)
      (ct-undo-begin)
      (setq selCount (sslength ss)
            i        0
            linkMap  (ct-linked-tag-map "ROOMTAG_DATA")
            sep      (if (= *rt-multiline* "1") "\\P" " ")
      )
      (repeat selCount
        (setq ent      (ssname ss i)
              info     (rt-read-sprinkler-room ent)
              selfInfo (if info nil (rt-read-self-info ent))
              rtEnt    nil
              action   "skipped"
        )
        (cond
          ((or info selfInfo)
           (if info
             ;; Source sprinkler tag: the target is its linked HVAC tag
             (setq srcHandle  (cdr (assoc 5 (entget ent)))
                   linkHandle srcHandle
                   source     "FFSPRINKLER_DATA"
                   linked     (cdr (assoc (strcase srcHandle) linkMap))
             )
             ;; HVAC tag itself: keep its link (nil for HVACROOM Pick tags)
             (setq info       selfInfo
                   srcHandle  (cdr (assoc 5 (entget ent)))
                   linkHandle (nth 3 selfInfo)
                   source     (nth 4 selfInfo)
                   linked     ent
             )
           )
           (setq areaM2   (nth 2 info)
                 chwGpm   (if chwEn (rt-calc-chw areaM2 *rt-ton-factor* *rt-prec*) 0.0)
                 pipeStr  (if pipeEn (rt-calc-pipe-size chwGpm *rt-pipe-min-idx* *rt-pipe-unit*) nil)
                 labelStr (rt-format-label (nth 0 info) areaM2 *rt-prec* *rt-extra* sep
                                           chwEn chwGpm pipeStr nil)
                 ;; Keep the wall areas already stored on the tag being rewritten
                 xdApp    (rt-build-xdata-app (nth 0 info) (nth 1 info) areaM2
                            chwEn chwGpm *rt-ton-factor* pipeStr linkHandle
                            (if (and linked (entget linked)) (rt-ent-walls linked) nil))
           )
           (cond
             ;; Existing tag: rewrite it in place (failure, e.g. locked layer,
             ;; counts as skipped and never creates a duplicate)
             ((and linked (entget linked))
              (if (ct-update-tag linked xdApp labelStr *rt-mtext-layer*)
                (setq rtEnt linked)
              )
              (cond
                ((null rtEnt) (setq skipped (1+ skipped)))
                (selfInfo (setq action "refreshed" refreshed (1+ refreshed)))
                (T        (setq action "updated"   updated   (1+ updated)))
              )
             )
             ;; Otherwise create a new tag above the sprinkler tag
             ((and (setq height (cdr (assoc 40 (entget ent))))
                   (setq pt (ct-point-next-to-tag (vlax-ename->vla-object ent) height "above"))
                   (setq rtEnt (rt-create-room-mtext pt height labelStr 8
                                 *rt-mtext-layer* xdApp)))
              (setq action  "created"
                    created (1+ created))
             )
             (T (setq skipped (1+ skipped)))
           )
           (rt-log-event (if rtEnt "INFO" "WARN") "APPEND_ITEM"
             (list
               (cons "src_handle" srcHandle)
               (cons "rt_handle"  (rt-log-handle rtEnt))
               (cons "room_name"  (nth 0 info))
               (cons "source"     source)
               (cons "area_m2"    (float areaM2))
               (cons "chw_en"     (rt-log-bool chwEn))
               (cons "ton_factor" (float *rt-ton-factor*))
               (cons "chw_gpm"    (float chwGpm))
               (cons "pipe_en"    (rt-log-bool pipeEn))
               (cons "pipe_size"  (if pipeStr pipeStr ""))
               (cons "action"     action)
             )
           )
          )
          (T
           (setq skipped (1+ skipped))
           (rt-log-event "WARN" "APPEND_ITEM"
             (list
               (cons "src_handle" (rt-log-handle ent))
               (cons "source"     "NONE")
               (cons "action"     action)
             )
           )
          )
        )
        (setq i (1+ i))
      )
      (ct-undo-end)
      (rt-log-event "INFO" "APPEND_COMPLETE"
        (list
          (cons "selected_count" selCount)
          (cons "created"        created)
          (cons "updated"        updated)
          (cons "refreshed"      refreshed)
          (cons "skipped"        skipped)
          (cons "chw_en"         (rt-log-bool chwEn))
          (cons "pipe_en"        (rt-log-bool pipeEn))
        )
      )
      (princ
        (strcat "\nHVAC tags: " (itoa created) " created, "
                (itoa updated) " updated, " (itoa refreshed) " refreshed"
                (if (> skipped 0)
                  (strcat ", " (itoa skipped)
                          " skipped (no room data, sprinkler tag linked to an HVAC tag, old appended tag, or locked layer).")
                  "."
                ))
      )
    )
  )
)

(princ)
