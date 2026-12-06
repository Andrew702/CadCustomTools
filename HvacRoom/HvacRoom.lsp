;;; ==========================================================================
;;; HvacRoom/HvacRoom.lsp - Entry Point & Module Loader for HvacRoom (ZWCAD)
;;; Commands: HVACROOM, HVACAPPEND, HVACEDIT, HVACROOMEXPORT, RTDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun rt-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun rt-resolve-root-dir (/ p)
  (cond
    ((and *rt-root-dir* (findfile (strcat *rt-root-dir* "src/rt_state.lsp")))
     *rt-root-dir*
    )
    ((setq p (findfile "HvacRoom.lsp"))
     (rt-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "HvacRoom/HvacRoom.lsp"))
     (rt-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/rt_state.lsp"))
     (rt-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/rt_state.lsp"))
     (rt-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate HvacRoom.lsp (add folder to Support Path to skip)" "HvacRoom.lsp" "lsp" 0))
     (rt-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun rt-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *rt-root-dir*
    (setq parent (vl-filename-directory
                   (substr *rt-root-dir* 1 (1- (strlen *rt-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (rt-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun rt-load-common (/ dir)
  (setq dir (rt-resolve-common-dir))
  (cond
    ((null dir)
     (princ "\nError: Could not locate CadCustomTools common/ folder (add the CadCustomTools root to the Support Path).")
     nil
    )
    (T
     (load (strcat dir "ct_boot.lsp"))
     (ct-load-common dir)
    )
  )
)

(defun rt-load-modules (/ modules ok modPath)
  (setq *rt-root-dir* (rt-resolve-root-dir))
  (if (null *rt-root-dir*)
    (progn
      (princ "\nError: Could not locate HvacRoom src/ modules.")
      nil
    )
    (progn
      (setq ok (rt-load-common))
      (setq modules '("src/rt_log.lsp"
                      "src/rt_state.lsp"
                      "src/rt_math.lsp"
                      "src/rt_cad.lsp"
                      "src/rt_walls.lsp"
                      "src/rt_dialog.lsp"
                      "src/rt_edit.lsp"
                      "src/rt_export.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *rt-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if rt-log-event
        (rt-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir" *rt-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"       (rt-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *rt-loaded* (rt-load-modules))

;; Helper: area / CHW / pipe from a raw CAD area with the current dialog
;; settings. Returns (areaM2 chwEn chwGpm pipeEn pipeStr); shared by new tags
;; and Update so both always compute the same values.
(defun rt-calc-tag-values (rawArea / areaM2 chwEn chwGpm pipeEn)
  (setq areaM2 (ct-calc-area rawArea *rt-factor* *rt-bias* *rt-prec* *rt-round-mode*)
        chwEn  (= *rt-chw-en* "1")
        chwGpm (if chwEn (rt-calc-chw areaM2 *rt-ton-factor* *rt-prec*) 0.0)
        pipeEn (and chwEn (= *rt-pipe-en* "1"))
  )
  (list areaM2 chwEn chwGpm pipeEn
        (if pipeEn (ct-pipe-size chwGpm *rt-pipe-min-idx* *rt-pipe-unit*) nil))
)

;; Helper: status line text shared by new and updated tags
(defun rt-tag-status (roomName areaM2 chwEn chwGpm pipeStr walls / msg)
  (setq msg (strcat roomName " -> " (rtos areaM2 2 *rt-prec*) " m2"))
  (if chwEn   (setq msg (strcat msg " | CHW: " (rtos chwGpm 2 *rt-prec*) " gpm")))
  (if pipeStr (setq msg (strcat msg " | phi " pipeStr)))
  (if walls   (setq msg (strcat msg " | Walls: " (rt-walls-text walls))))
  msg
)

;; Prompt for the HVAC room tag to update. Returns its ename, or nil on Enter.
;; Only MTEXT with ROOMTAG_DATA qualifies; old in-place appended tags (also
;; carrying FFSPRINKLER_DATA) are refused, as in HVACAPPEND.
(defun rt-select-update-tag ()
  (rt-select-room-tag "\nSelect HVAC room tag to update <Cancel>: ")
)

;; Prompt with msg for an HVAC room tag (same rules as above). ename or nil.
(defun rt-select-room-tag (msg)
  (ct-select-tag msg "ROOMTAG_DATA" "FFSPRINKLER_DATA"
    "\nThat is not an HVAC room tag."
    "\nThis tag still has an old in-place sprinkler count. Run FFUNAPPEND first.")
)

;; Rewrite an existing HVAC room tag in place from a re-measured room.
;; Name: kept when *rt-upd-keep-name* = "1", otherwise current Room Type and
;; next number (counter advances). An old 1005 tag link is dropped (tags link
;; only to their boundary, see common/ct_bndry.lsp). walls nil
;; (Wall Areas off or skipped) keeps the wall data already on the tag.
;; Position and height are kept; layer = dialog MTEXT layer (ct-update-tag).
;; Returns an undo record
;;   ("update" ent oldText oldXdApp oldLayer numBefore renamed)
;; or nil if the tag couldn't be rewritten (e.g. locked layer).
(defun rt-update-room-tag (tagEnt rawArea walls / obj ed oldXdApp xd oldText oldLayer
                                                  oldName oldArea keepName roomName rtype
                                                  vals areaM2 chwEn chwGpm pipeEn pipeStr
                                                  wallsKept sep labelStr ok numBefore rec)
  (setq obj       (vlax-ename->vla-object tagEnt)
        ed        (entget tagEnt '("ROOMTAG_DATA"))
        oldXdApp  (assoc "ROOMTAG_DATA" (cdr (assoc -3 ed)))
        xd        (cdr oldXdApp)
        oldText   (vla-get-TextString obj)
        oldLayer  (cdr (assoc 8 ed))
        oldName   (cdr (nth 0 xd))
        oldArea   (cdr (nth 2 xd))
        keepName  (and (= *rt-upd-keep-name* "1") (= (type oldName) 'STR) (/= oldName ""))
        numBefore *rt-num*
        wallsKept (and (null walls) (rt-xdata-walls xd) T)
  )
  (if (null walls) (setq walls (rt-xdata-walls xd)))
  (if keepName
    (setq roomName oldName
          rtype    (if (= (type (cdr (nth 1 xd))) 'STR) (cdr (nth 1 xd)) *rt-rtype*))
    (setq roomName (strcat *rt-rtype* "#" (itoa *rt-num*))
          rtype    *rt-rtype*)
  )
  (setq vals     (rt-calc-tag-values rawArea)
        areaM2   (nth 0 vals)
        chwEn    (nth 1 vals)
        chwGpm   (nth 2 vals)
        pipeEn   (nth 3 vals)
        pipeStr  (nth 4 vals)
        sep      (if (= *rt-multiline* "1") "\\P" " ")
        labelStr (rt-format-label roomName areaM2 *rt-prec* *rt-extra* sep chwEn chwGpm pipeStr nil)
        ok       (ct-update-tag tagEnt
                   (rt-build-xdata-app roomName rtype areaM2 chwEn chwGpm *rt-ton-factor*
                                       pipeStr walls)
                   labelStr *rt-mtext-layer*)
  )
  ;; ct-update-tag can fail after writing part of the tag (e.g. the layer
  ;; step): put the old XDATA / text / layer back so "nothing changed" holds
  (if (and (not ok) (entget tagEnt))
    (rt-undo-update (list "update" tagEnt oldText oldXdApp oldLayer numBefore nil))
  )
  (if (and ok (not keepName))
    (progn
      (rt-set-count *rt-rtype* *rt-num*)
      (setq *rt-num* (1+ *rt-num*))
    )
  )
  (if ok
    (progn
      (princ (strcat "\nUpdated: " (rt-tag-status roomName areaM2 chwEn chwGpm pipeStr walls)
                     (if keepName "" (strcat " (was " (if (= (type oldName) 'STR) oldName "?") ")"))))
      (setq rec (list "update" tagEnt oldText oldXdApp oldLayer numBefore (not keepName)))
    )
    (princ "\nCould not update the tag (locked layer?). Nothing changed.")
  )
  (rt-log-event (if ok "INFO" "ERROR") "TAG_UPDATED"
    (list
      (cons "tag_handle"   (rt-log-handle tagEnt))
      (cons "old_name"     (if (= (type oldName) 'STR) oldName ""))
      (cons "new_name"     roomName)
      (cons "name_kept"    (rt-log-bool keepName))
      (cons "num_before"   numBefore)
      (cons "num_after"    *rt-num*)
      (cons "old_area_m2"  (if (numberp oldArea) (float oldArea) nil))
      (cons "raw_area"     (float rawArea))
      (cons "factor"       (float *rt-factor*))
      (cons "bias"         (float *rt-bias*))
      (cons "round_mode"   *rt-round-mode*)
      (cons "prec"         *rt-prec*)
      (cons "area_m2"      (float areaM2))
      (cons "chw_en"       (rt-log-bool chwEn))
      (cons "ton_factor"   (float *rt-ton-factor*))
      (cons "chw_gpm"      (float chwGpm))
      (cons "pipe_en"      (rt-log-bool pipeEn))
      (cons "pipe_size"    (if pipeStr pipeStr ""))
      (cons "wall_en"      (rt-log-bool (and walls (not wallsKept))))
      (cons "walls_kept"   (rt-log-bool wallsKept))
      (cons "layer"        *rt-mtext-layer*)
      (cons "success"      (rt-log-bool ok))
      (cons "label"        labelStr)
    )
  )
  rec
)

;; Restore a tag from an rt-update-room-tag undo record. Returns T on success.
;; The counter goes back as soon as the XDATA (the tag's identity) is restored,
;; even if the text or layer step then fails; the caller keeps the record on
;; failure so Undo can be retried.
(defun rt-undo-update (rec / res)
  (setq res (ct-restore-tag (nth 1 rec) (nth 2 rec) (nth 3 rec) (nth 4 rec)))
  (if (and res (nth 6 rec))
    (progn
      (setq *rt-num* (nth 5 rec))
      (rt-set-count *rt-rtype* (max 0 (1- *rt-num*)))
    )
  )
  (eq res T)
)

;; Helper: compute area/CHW/pipe, place MTEXT, print status, bump counter
(defun rt-place-room-tag (placePt rawArea walls / vals areaM2 chwEn chwGpm pipeEn pipeStr roomName sep
                                            labelStr statusMsg mtextEnt numBefore)
  (setq numBefore *rt-num*
        vals      (rt-calc-tag-values rawArea)
        areaM2    (nth 0 vals)
        chwEn     (nth 1 vals)
        chwGpm    (nth 2 vals)
        pipeEn    (nth 3 vals)
        pipeStr   (nth 4 vals)
        roomName  (strcat *rt-rtype* "#" (itoa *rt-num*))
        sep       (if (= *rt-multiline* "1") "\\P" " ")
        labelStr  (rt-format-label roomName areaM2 *rt-prec* *rt-extra* sep chwEn chwGpm pipeStr nil)
        mtextEnt  (ct-create-tag-mtext
                    placePt *rt-height* labelStr 5 *rt-mtext-layer*
                    (rt-build-xdata-app roomName *rt-rtype* areaM2
                                        chwEn chwGpm *rt-ton-factor* pipeStr walls)
                  )
  )
  (setq statusMsg (strcat "\nPlaced: " (rt-tag-status roomName areaM2 chwEn chwGpm pipeStr walls)))
  (princ statusMsg)
  (rt-set-count *rt-rtype* *rt-num*)
  (setq *rt-num* (1+ *rt-num*))
  (rt-log-event (if mtextEnt "INFO" "ERROR") "TAG_PLACED"
    (list
      (cons "room_name"    roomName)
      (cons "rtype"        *rt-rtype*)
      (cons "num_before"   numBefore)
      (cons "num_after"    *rt-num*)
      (cons "raw_area"     (float rawArea))
      (cons "factor"       (float *rt-factor*))
      (cons "bias"         (float *rt-bias*))
      (cons "round_mode"   *rt-round-mode*)
      (cons "prec"         *rt-prec*)
      (cons "area_m2"      (float areaM2))
      (cons "chw_en"       (rt-log-bool chwEn))
      (cons "ton_factor"   (float *rt-ton-factor*))
      (cons "chw_gpm"      (float chwGpm))
      (cons "pipe_en"      (rt-log-bool pipeEn))
      (cons "pipe_unit"    *rt-pipe-unit*)
      (cons "pipe_min_idx" *rt-pipe-min-idx*)
      (cons "pipe_size"    (if pipeStr pipeStr ""))
      (cons "wall_en"      (rt-log-bool walls))
      (cons "layer"        *rt-mtext-layer*)
      (cons "mtext_handle" (rt-log-handle mtextEnt))
      (cons "label"        labelStr)
    )
  )
  mtextEnt
)

;; --------------------------------------------------------------------------
;; COMMAND: HVACROOM
;; --------------------------------------------------------------------------
(defun c:HVACROOM (/ *error* oldEcho keepLoop rc pickLoop pickMode updMode inp res
                     ent selRes previewEnt previewOwned lastAction detRes tagEnt updRec
                     newTag placedCnt updatedCnt undoneCnt undoHandle numBefore outcome)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (redraw) ; clear exterior-wall pick vectors
    (if *rt-wall-osm*
      (progn (setvar "OSMODE" *rt-wall-osm*) (setq *rt-wall-osm* nil))
    )
    (if previewEnt (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if rt-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rt-log-error msg)
        (rt-log-end "cancelled"
          (list
            (cons "placed_count"  (if placedCnt placedCnt 0))
            (cons "updated_count" (if updatedCnt updatedCnt 0))
            (cons "undone_count"  (if undoneCnt undoneCnt 0))
          )
        )
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not *rt-loaded*)
    (setq *rt-loaded* (rt-load-modules))
  )

  (if (not *rt-loaded*)
    (princ "\nHvacRoom could not start because required modules failed to load.")
    (progn
      (setq oldEcho      (getvar "CMDECHO")
            previewEnt   nil
            previewOwned nil
            lastAction   nil
            pickMode     "point"
            updMode      nil
            placedCnt    0
            updatedCnt   0
            undoneCnt    0
            outcome      "done"
      )
      (setvar "CMDECHO" 0)
      (regapp "ROOMTAG_DATA")
      (rt-log-begin "HVACROOM"
        (list
          (cons "rtype"  *rt-rtype*)
          (cons "preset" *rt-preset*)
          (cons "factor" (float *rt-factor*))
        )
      )

      (setq keepLoop T)
      (while keepLoop
        (setq rc (rt-show-dialog))
        (rt-log-event "INFO" "DIALOG_CLOSE"
          (list
            (cons "rc"           rc)
            (cons "rtype"        *rt-rtype*)
            (cons "num"          *rt-num*)
            (cons "preset"       *rt-preset*)
            (cons "factor"       (float *rt-factor*))
            (cons "bias"         (float *rt-bias*))
            (cons "round_mode"   *rt-round-mode*)
            (cons "prec"         *rt-prec*)
            (cons "chw_en"       (rt-log-bool (= *rt-chw-en* "1")))
            (cons "ton_factor"   (float *rt-ton-factor*))
            (cons "pipe_en"      (rt-log-bool (= *rt-pipe-en* "1")))
            (cons "pipe_unit"    *rt-pipe-unit*)
            (cons "pipe_min_idx" *rt-pipe-min-idx*)
            (cons "multiline"    (rt-log-bool (= *rt-multiline* "1")))
            (cons "fast_bndry"   (rt-log-bool (= *rt-fast-bndry* "1")))
            (cons "wall_en"      (rt-log-bool (= *rt-wall-en* "1")))
            (cons "wall_height"  (float *rt-wall-height*))
            (cons "wall_min_edge" (float *rt-wall-min-edge*))
            (cons "mtext_layer"  *rt-mtext-layer*)
            (cons "bndry_layer"  *rt-bndry-layer*)
          )
        )
        (cond
          ;; Cancel
          ((= rc 0)
           (setq outcome  "cancelled"
                 keepLoop nil
           )
          )
          ;; Export Excel (CSV)
          ((= rc 2)
           (rt-do-export)
           (setq outcome  "exported"
                 keepLoop nil
           )
          )
          ;; Append: create/update a linked HVAC tag above each sprinkler tag
          ((= rc 3)
           (rt-append-to-sprinkler-tags)
           (setq outcome  "appended"
                 keepLoop nil
           )
          )
          ;; Set North: pick it, then reopen the dialog
          ((= rc 4)
           (rt-pick-north)
          )
          ;; Pick / Select Rooms: new tags, or (Update mode) rewrite existing tags.
          ;; lastAction is the one-step undo record: ("new" mtextEnt) or the
          ;; ("update" ...) record from rt-update-room-tag.
          ((= rc 1)
           (setq pickLoop   T
                 lastAction nil
           )
           (while pickLoop
             (setq detRes nil)
             (cond
               ((and updMode (= pickMode "select"))
                (setvar "ERRNO" 0)
                (initget "Pick New Undo Dialog")
                (setq inp (entsel "\nUPDATE - select closed polyline of the room [Pick/New/Undo/Dialog] <Done>: "))
               )
               (updMode
                (initget "Select New Undo Dialog")
                (setq inp (getpoint "\nUPDATE - pick inside the room [Select/New/Undo/Dialog] <Done>: "))
               )
               ((= pickMode "select")
                (setvar "ERRNO" 0)
                (initget "Pick UPdate Undo Dialog")
                (setq inp (entsel (strcat "\nSelect closed polyline for " *rt-rtype* "#" (itoa *rt-num*) " [Pick/UPdate/Undo/Dialog] <Done>: ")))
               )
               (T
                (initget "Select UPdate Undo Dialog")
                (setq inp (getpoint (strcat "\nPick inside room for " *rt-rtype* "#" (itoa *rt-num*) " [Select/UPdate/Undo/Dialog] <Done>: ")))
               )
             )
             (cond
               ((= inp "Select")
                (setq pickMode "select")
                (rt-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "select") (cons "update" (rt-log-bool updMode))))
               )
               ((= inp "Pick")
                (setq pickMode "point")
                (rt-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "point") (cons "update" (rt-log-bool updMode))))
               )
               ((= inp "UPdate")
                (setq updMode T)
                (rt-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rt-log-bool T))))
                (princ (strcat "\nUpdate mode: pick a room, then the tag to rewrite ("
                               (if (= *rt-upd-keep-name* "1") "tag names kept" "tags renamed to the next number")
                               "). New = back to new tags."))
               )
               ((= inp "New")
                (setq updMode nil)
                (rt-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rt-log-bool nil))))
               )
               ((= inp "Undo")
                (cond
                  ;; Undo a new tag: delete it and step the counter back
                  ((and lastAction (= (car lastAction) "new")
                        (cadr lastAction) (entget (cadr lastAction)))
                   (setq undoHandle (rt-log-handle (cadr lastAction))
                         numBefore  *rt-num*
                   )
                   (ct-bndry-unlink (cadr lastAction))
                   (entdel (cadr lastAction))
                   ;; its boundary goes too if this pick made it and no other tag uses it
                   (ct-bndry-drop-if-orphan (nth 2 lastAction) (nth 3 lastAction))
                   (setq lastAction nil)
                   (if previewEnt
                     (progn
                       ;; Delete if we created it; only unhighlight if pre-existing
                       (ct-clear-preview previewEnt nil nil previewOwned)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                   (if (> *rt-num* 0)
                     (setq *rt-num* (1- *rt-num*))
                   )
                   (rt-set-count *rt-rtype* (max 0 (1- *rt-num*)))
                   (setq undoneCnt (1+ undoneCnt))
                   (rt-log-event "INFO" "TAG_UNDONE"
                     (list
                       (cons "action"        "placed")
                       (cons "undone_handle" undoHandle)
                       (cons "rtype"         *rt-rtype*)
                       (cons "num_before"    numBefore)
                       (cons "num_after"     *rt-num*)
                     )
                   )
                   (princ (strcat "\nUndid last tag. Next room: " *rt-rtype* "#" (itoa *rt-num*)))
                  )
                  ;; Undo an update: restore the tag's text, XDATA and layer
                  ((and lastAction (= (car lastAction) "update"))
                   (setq undoHandle (rt-log-handle (nth 1 lastAction))
                         numBefore  *rt-num*
                   )
                   ;; old boundary and its tags back first, then drop the new one
                   (ct-bndry-undo-update (nth 7 lastAction))
                   (ct-bndry-drop-if-orphan (nth 2 (nth 7 lastAction)) (nth 8 lastAction))
                   (if previewEnt
                     (progn
                       (ct-clear-preview previewEnt nil nil previewOwned)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                   (if (rt-undo-update lastAction)
                     (progn
                       (setq undoneCnt (1+ undoneCnt))
                       (rt-log-event "INFO" "TAG_UNDONE"
                         (list
                           (cons "action"        "updated")
                           (cons "undone_handle" undoHandle)
                           (cons "renamed"       (rt-log-bool (nth 6 lastAction)))
                           (cons "rtype"         *rt-rtype*)
                           (cons "num_before"    numBefore)
                           (cons "num_after"     *rt-num*)
                         )
                       )
                       (princ "\nUndid last update: tag restored.")
                       (setq lastAction nil)
                     )
                     (progn
                       (rt-log-event "WARN" "TAG_UNDONE"
                         (list (cons "action" "updated") (cons "undone_handle" undoHandle)
                               (cons "success" (rt-log-bool nil))))
                       (princ "\nCould not fully restore the tag (erased or locked layer). Undo again to retry.")
                     )
                   )
                  )
                  (T
                   (rt-log-event "INFO" "UNDO_EMPTY" nil)
                   (princ "\nNothing to undo in this pick session.")
                  )
                )
               )
               ((= inp "Dialog")
                (if previewEnt
                  (progn
                    (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                  )
                )
                (setq lastAction nil
                      pickLoop   nil
                )
               )
               ((null inp)
                (if (and (= pickMode "select") (= (getvar "ERRNO") 7))
                  (princ "\nNo object selected. Try again or press Enter to finish.")
                  (progn
                    (if previewEnt
                      (progn
                        (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
                        (setq previewEnt   nil
                              previewOwned nil
                        )
                      )
                    )
                    (setq pickLoop nil
                          keepLoop nil
                    )
                  )
                )
               )
               ;; Select Mode: entsel returned (ename pickPt)
               ((and (= pickMode "select") (listp inp) (eq (type (car inp)) 'ENAME))
                (if previewEnt
                  (progn
                    (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                  )
                )
                (setq ent    (car inp)
                      selRes (ct-get-area-from-ent ent)
                )
                (rt-log-event (if selRes "INFO" "WARN") "BOUNDARY_DETECT"
                  (list
                    (cons "mode"       "select")
                    (cons "update"     (rt-log-bool updMode))
                    (cons "ent_handle" (rt-log-handle ent))
                    (cons "success"    (rt-log-bool selRes))
                    (cons "raw_area"   (if selRes (float (car selRes)) 0.0))
                  )
                )
                (if selRes
                  (progn
                    (setq previewEnt   ent
                          previewOwned nil
                          detRes       (list (car selRes) (cadr selRes) ent)
                    )
                    (redraw ent 3) ; Highlight selected polyline
                  )
                  (princ "\nSelected object has no closed area. Select a closed polyline, circle, region, or hatch.")
                )
               )
               ;; Point Pick Mode: getpoint returned (x y z)
               ((listp inp)
                (if previewEnt
                  (progn
                    (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                  )
                )
                ;; New tags reuse a room's linked boundary; Update re-measures
                (setq res (ct-bndry-detect-at inp (= *rt-fast-bndry* "1") (not updMode)))
                (rt-log-event (if res "INFO" "WARN") "BOUNDARY_DETECT"
                  (list
                    (cons "mode"       "point")
                    (cons "update"     (rt-log-bool updMode))
                    (cons "fast_bndry" (rt-log-bool (= *rt-fast-bndry* "1")))
                    (cons "success"    (rt-log-bool res))
                    (cons "raw_area"   (if res (float (car res)) 0.0))
                    (cons "ent_handle" (if res (rt-log-handle (cadr res)) nil))
                    (cons "reused"     (rt-log-bool (and res (nth 3 res))))
                  )
                )
                (if res
                  (progn
                    (setq previewEnt   (cadr res)
                          previewOwned (caddr res)
                          detRes       (list (car res) inp (cadr res))
                    )
                    (if previewOwned (ct-show-preview previewEnt) (redraw previewEnt 3))
                  )
                  (princ "\nCould not detect a closed boundary. Ensure the full room is visible and has no gaps.")
                )
               )
             )
             ;; A room was measured: detRes = (rawArea placePt boundaryEnt)
             (if detRes
               (if updMode
                 ;; Update: room first, then the tag to rewrite, then walls
                 (progn
                   (setq updRec nil)
                   (if (ct-bndry-room-p (caddr detRes))
                     ;; a Rooms V2 room: its tags are changed with Rooms only
                     (princ "\nThat outline is a Rooms room (V2.0). Use ROOMS UPdate / ROOMSTAG for it.")
                   (if (setq tagEnt (rt-select-update-tag))
                     (if (setq updRec (rt-update-room-tag tagEnt (car detRes)
                                        (if (= *rt-wall-en* "1") (rt-calc-room-walls (caddr detRes)) nil)))
                       ;; the re-measured boundary takes over the room
                       ;; (item 7 = its undo record, item 8 = made by this pick)
                       (setq lastAction (append updRec
                                          (list (ct-bndry-update-log "HvacRoom" tagEnt (caddr detRes))
                                                previewOwned))
                             updatedCnt (1+ updatedCnt)
                       )
                     )
                     (princ "\nNo tag selected. Nothing updated.")
                   ))
                   ;; Cancelled or failed: drop this attempt's boundary preview so a
                   ;; later Undo only ever touches the action it undoes
                   (if (and (null updRec) previewEnt)
                     (progn
                       (ct-clear-preview previewEnt nil nil previewOwned)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                 )
                 ;; New tag: one HVAC tag per room, linked to the room's boundary
                 (if (ct-bndry-refuse-same "HvacRoom" (caddr detRes) "ROOMTAG_DATA"
                       "Use UPdate to rewrite it.")
                   (progn
                     (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
                     (setq previewEnt   nil
                           previewOwned nil
                     )
                   )
                   (progn
                     (setq newTag     (rt-place-room-tag (cadr detRes) (car detRes)
                                        (if (= *rt-wall-en* "1") (rt-calc-room-walls (caddr detRes)) nil))
                           lastAction (list "new" newTag (caddr detRes) previewOwned)
                           placedCnt  (1+ placedCnt)
                     )
                     (if newTag (ct-bndry-link-new "HvacRoom" newTag (caddr detRes)))
                   )
                 )
               )
             )
           )
          )
        )
      )

      (if previewEnt
        (ct-bndry-clear-preview previewEnt *rt-bndry-layer* previewOwned)
      )
      (setvar "CMDECHO" oldEcho)
      (rt-log-end outcome
        (list
          (cons "placed_count"  placedCnt)
          (cons "updated_count" updatedCnt)
          (cons "undone_count"  undoneCnt)
        )
      )
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: HVACAPPEND (HVAC tags above selected FireSprinkler room tags)
;; --------------------------------------------------------------------------
(defun c:HVACAPPEND (/ *error*)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (if rt-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rt-log-error msg)
        (rt-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *rt-loaded*)
    (setq *rt-loaded* (rt-load-modules))
  )
  (if *rt-loaded*
    (progn
      (regapp "ROOMTAG_DATA")
      (rt-log-begin "HVACAPPEND"
        (list
          (cons "chw_en"     (rt-log-bool (= *rt-chw-en* "1")))
          (cons "ton_factor" (float *rt-ton-factor*))
          (cons "pipe_en"    (rt-log-bool (= *rt-pipe-en* "1")))
        )
      )
      (rt-append-to-sprinkler-tags)
      (rt-log-end "done" nil)
    )
    (princ "\nHvacRoom modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: HVACEDIT (edit a tag's name, area, CHW, GPM and pipe size)
;; --------------------------------------------------------------------------
(defun c:HVACEDIT (/ *error* ent edited)
  (defun *error* (msg)
    (if *rt-edit-dlg-id* (progn (unload_dialog *rt-edit-dlg-id*) (setq *rt-edit-dlg-id* nil)))
    (if *rt-edit-bndry* (progn (ct-bndry-edit-end *rt-edit-bndry*) (setq *rt-edit-bndry* nil)))
    (if ct-undo-end (ct-undo-end))
    (if rt-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rt-log-error msg)
        (rt-log-end "cancelled" (list (cons "edited" edited)))
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *rt-loaded*)
    (setq *rt-loaded* (rt-load-modules))
  )
  (if *rt-loaded*
    (progn
      (regapp "ROOMTAG_DATA")
      (setq edited 0)
      (rt-log-begin "HVACEDIT"
        (list (cons "prec" *rt-prec*)
              (cons "recompute" (rt-log-bool (= *rt-edit-recompute* "1")))))
      (while (setq ent (rt-select-room-tag "\nSelect HVAC room tag to edit <Done>: "))
        (if (rt-edit-tag ent) (setq edited (1+ edited)))
      )
      (princ (strcat "\n" (itoa edited) " tag(s) edited."))
      (rt-log-end "done" (list (cons "edited" edited)))
    )
    (princ "\nHvacRoom modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: HVACROOMEXPORT (direct shortcut without opening dialog)
;; --------------------------------------------------------------------------
(defun c:HVACROOMEXPORT (/ *error*)
  (defun *error* (msg)
    (if rt-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rt-log-error msg)
        (rt-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *rt-loaded*)
    (setq *rt-loaded* (rt-load-modules))
  )
  (if *rt-loaded*
    (progn
      (rt-log-begin "HVACROOMEXPORT" nil)
      (rt-do-export)
      (rt-log-end "done" nil)
    )
    (princ "\nHvacRoom modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: RTDEBUG (toggle / inspect HvacRoom debug logger)
;; --------------------------------------------------------------------------
(defun c:RTDEBUG ()
  (if (not *rt-loaded*)
    (setq *rt-loaded* (rt-load-modules))
  )
  (if *rt-loaded*
    (rt-log-debug-cmd)
    (princ "\nHvacRoom modules are not loaded.")
  )
  (princ)
)

(if *rt-loaded*
  (princ "\nHvacRoom loaded. Commands: HVACROOM, HVACAPPEND, HVACEDIT, HVACROOMEXPORT, RTDEBUG\n")
)
(princ)