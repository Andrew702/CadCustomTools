;;; ==========================================================================
;;; src/rt_cad.lsp - ZWCAD Layers, Boundary Preview & MTEXT/XDATA Creation
;;; ==========================================================================

;; Shared helpers used here live in common/ct_cad.lsp (ct-get-local-layers, ct-resolve-layer, ct-get-area-at, ct-get-area-from-ent, ct-show-preview, ct-clear-preview, ct-create-tag-mtext, ct-replace-xdata-app, ct-update-tag, ct-point-next-to-tag, ct-undo-begin, ct-undo-end) and common/ct_bndry.lsp (ct-tag-bndry, ct-bndry-tag-with-app, ct-bndry-link-new).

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
;;   then, only when walls is non-nil (walls block, found by its marker since
;;   tags written before 2026-12 may still carry an old (1005 . sprinklerTag)
;;   item 8, which is no longer written or read):
;;      (1000 . "WALLS") (1040 . heightM) 8 x (1040 . areaM2) in N NE E SE S SW W NW order
;; The tag's link to its room boundary is a separate app (common/ct_bndry.lsp).
(defun rt-build-xdata-app (roomName rtype areaM2 chwEnabled chwGpm tonFactor pipeStr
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

;; Source room from a FireSprinkler tag: (list roomName rtype areaM2), or nil.
;; Any sprinkler tag qualifies (FFSPRINKLER_DATA with a positive area) except
;; old in-place appended tags that also carry ROOMTAG_DATA.
(defun rt-read-sprinkler-room (ent / xdList xd)
  (setq xdList (cdr (assoc -3 (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))))
        xd     (cdr (assoc "FFSPRINKLER_DATA" xdList))
  )
  (if (and xd
           (not (assoc "ROOMTAG_DATA" xdList))
           (>= (length xd) 3)
           (eq (type (cdr (nth 0 xd))) 'STR)
           (eq (type (cdr (nth 1 xd))) 'STR)
           (numberp (cdr (nth 2 xd)))
           (> (cdr (nth 2 xd)) 0.0))
    (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)))
    nil
  )
)

;; Room info for refreshing an HVAC tag itself from its own XDATA:
;;   (list roomName rtype areaM2), or nil.
;; Applies to MTEXT with ROOMTAG_DATA and no FFSPRINKLER_DATA (old in-place
;; appended tags are left for FFUNAPPEND).
(defun rt-read-self-info (ent / xdList xd)
  (setq xdList (cdr (assoc -3 (entget ent '("FFSPRINKLER_DATA" "ROOMTAG_DATA"))))
        xd     (cdr (assoc "ROOMTAG_DATA" xdList))
  )
  (if (and xd
           (not (assoc "FFSPRINKLER_DATA" xdList))
           (>= (length xd) 3)
           (numberp (cdr (nth 2 xd)))
           (> (cdr (nth 2 xd)) 0.0))
    (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (cdr (nth 2 xd)))
    nil
  )
)

;; Prompt for MTEXT tags. With the current (last dialog) CHW / pipe settings:
;;   - FireSprinkler tags: the HVAC tag of the same room (the one linked to
;;     the sprinkler tag's boundary) is updated; with none, a new HVAC tag is
;;     placed above the sprinkler tag and linked to that boundary (a sprinkler
;;     tag without a boundary always gets a new, unlinked tag). The sprinkler
;;     tag itself is never modified, and no tag stores another tag's handle.
;;   - HVAC tags: recalculated from their own XDATA.
;; Updated / refreshed tags keep position and height and move to the dialog
;; MTEXT layer.
(defun rt-append-to-sprinkler-tags (/ ss selCount i ent info selfInfo areaM2 chwEn chwGpm
                                      pipeEn pipeStr srcHandle bndry linked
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
           (setq srcHandle (cdr (assoc 5 (entget ent))))
           (if info
             ;; Source sprinkler tag: the target is the HVAC tag on its boundary
             (setq bndry  (ct-tag-bndry ent)
                   source "FFSPRINKLER_DATA"
                   linked (if bndry (ct-bndry-tag-with-app bndry "ROOMTAG_DATA"))
             )
             ;; HVAC tag itself
             (setq info   selfInfo
                   bndry  nil
                   source "OWN_XDATA"
                   linked ent
             )
           )
           (setq areaM2   (nth 2 info)
                 chwGpm   (if chwEn (rt-calc-chw areaM2 *rt-ton-factor* *rt-prec*) 0.0)
                 pipeStr  (if pipeEn (ct-pipe-size chwGpm *rt-pipe-min-idx* *rt-pipe-unit*) nil)
                 labelStr (rt-format-label (nth 0 info) areaM2 *rt-prec* *rt-extra* sep
                                           chwEn chwGpm pipeStr nil)
                 ;; Keep the wall areas already stored on the tag being rewritten
                 xdApp    (rt-build-xdata-app (nth 0 info) (nth 1 info) areaM2
                            chwEn chwGpm *rt-ton-factor* pipeStr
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
                   (setq rtEnt (ct-create-tag-mtext pt height labelStr 8
                                 *rt-mtext-layer* xdApp)))
              (setq action  "created"
                    created (1+ created))
              ;; the new tag shares the sprinkler tag's room boundary
              (if bndry (ct-bndry-link-new "HvacRoom" rtEnt bndry))
             )
             (T (setq skipped (1+ skipped)))
           )
           (rt-log-event (if rtEnt "INFO" "WARN") "APPEND_ITEM"
             (list
               (cons "src_handle" srcHandle)
               (cons "rt_handle"  (rt-log-handle rtEnt))
               (cons "bndry_handle" (rt-log-handle bndry))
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
                          " skipped (no room data, old appended tag, or locked layer).")
                  "."
                ))
      )
    )
  )
)

(princ)
