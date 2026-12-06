;;; ==========================================================================
;;; RoomTag/RoomTag.lsp - Entry Point & Module Loader for RoomTag (ZWCAD)
;;; Room name + area tags (HvacRoom without the HVAC calculations)
;;; Commands: ROOMTAG, ROOMTAGEDIT, ROOMTAGEXPORT, RGDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun rg-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun rg-resolve-root-dir (/ p)
  (cond
    ((and *rg-root-dir* (findfile (strcat *rg-root-dir* "src/rg_state.lsp")))
     *rg-root-dir*
    )
    ((setq p (findfile "RoomTag.lsp"))
     (rg-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "RoomTag/RoomTag.lsp"))
     (rg-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/rg_state.lsp"))
     (rg-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/rg_state.lsp"))
     (rg-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate RoomTag.lsp (add folder to Support Path to skip)" "RoomTag.lsp" "lsp" 0))
     (rg-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun rg-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *rg-root-dir*
    (setq parent (vl-filename-directory
                   (substr *rg-root-dir* 1 (1- (strlen *rg-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (rg-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun rg-load-common (/ dir)
  (setq dir (rg-resolve-common-dir))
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

(defun rg-load-modules (/ modules ok modPath)
  (setq *rg-root-dir* (rg-resolve-root-dir))
  (if (null *rg-root-dir*)
    (progn
      (princ "\nError: Could not locate RoomTag src/ modules.")
      nil
    )
    (progn
      (setq ok (rg-load-common))
      (setq modules '("src/rg_log.lsp"
                      "src/rg_state.lsp"
                      "src/rg_cad.lsp"
                      "src/rg_dialog.lsp"
                      "src/rg_edit.lsp"
                      "src/rg_export.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *rg-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if rg-log-event
        (rg-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir"   *rg-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"         (rg-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *rg-loaded* (rg-load-modules))

;; Rewrite an existing room tag in place from a re-measured room.
;; Name: kept when *rg-upd-keep-name* = "1", otherwise current Room Type and
;; next number (counter advances). Show Area follows the dialog.
;; Position and height are kept; layer = dialog MTEXT layer (ct-update-tag).
;; Returns an undo record
;;   ("update" ent oldText oldXdApp oldLayer numBefore renamed)
;; or nil if the tag couldn't be rewritten (e.g. locked layer).
(defun rg-update-room-tag (tagEnt rawArea / obj ed oldXdApp xd oldText oldLayer oldName oldArea
                                            keepName roomName rtype areaM2 showArea sep
                                            labelStr ok numBefore rec)
  (setq obj       (vlax-ename->vla-object tagEnt)
        ed        (entget tagEnt '("ROOMAREA_DATA"))
        oldXdApp  (assoc "ROOMAREA_DATA" (cdr (assoc -3 ed)))
        xd        (cdr oldXdApp)
        oldText   (vla-get-TextString obj)
        oldLayer  (cdr (assoc 8 ed))
        oldName   (cdr (nth 0 xd))
        oldArea   (cdr (nth 2 xd))
        keepName  (and (= *rg-upd-keep-name* "1") (= (type oldName) 'STR) (/= oldName ""))
        numBefore *rg-num*
  )
  (if keepName
    (setq roomName oldName
          rtype    (if (= (type (cdr (nth 1 xd))) 'STR) (cdr (nth 1 xd)) *rg-rtype*))
    (setq roomName (strcat *rg-rtype* "#" (itoa *rg-num*))
          rtype    *rg-rtype*)
  )
  (setq areaM2   (ct-calc-area rawArea *rg-factor* *rg-bias* *rg-prec* *rg-round-mode*)
        showArea (= *rg-show-area* "1")
        sep      (if (= *rg-multiline* "1") "\\P" " ")
        labelStr (rg-format-label roomName areaM2 *rg-prec* *rg-extra* sep showArea)
        ok       (ct-update-tag tagEnt
                   (rg-build-xdata-app roomName rtype areaM2 showArea (= *rg-multiline* "1"))
                   labelStr *rg-mtext-layer*)
  )
  ;; ct-update-tag can fail after writing part of the tag (e.g. the layer
  ;; step): put the old XDATA / text / layer back so "nothing changed" holds
  (if (and (not ok) (entget tagEnt))
    (rg-undo-update (list "update" tagEnt oldText oldXdApp oldLayer numBefore nil))
  )
  (if (and ok (not keepName))
    (progn
      (rg-set-count *rg-rtype* *rg-num*)
      (setq *rg-num* (1+ *rg-num*))
    )
  )
  (if ok
    (progn
      (princ (strcat "\nUpdated: " (rg-tag-status roomName areaM2)
                     (if keepName "" (strcat " (was " (if (= (type oldName) 'STR) oldName "?") ")"))))
      (setq rec (list "update" tagEnt oldText oldXdApp oldLayer numBefore (not keepName)))
    )
    (princ "\nCould not update the tag (locked layer?). Nothing changed.")
  )
  (rg-log-event (if ok "INFO" "ERROR") "TAG_UPDATED"
    (list
      (cons "tag_handle"  (rg-log-handle tagEnt))
      (cons "old_name"    (if (= (type oldName) 'STR) oldName ""))
      (cons "new_name"    roomName)
      (cons "name_kept"   (rg-log-bool keepName))
      (cons "num_before"  numBefore)
      (cons "num_after"   *rg-num*)
      (cons "old_area_m2" (if (numberp oldArea) (float oldArea) nil))
      (cons "raw_area"    (float rawArea))
      (cons "factor"      (float *rg-factor*))
      (cons "bias"        (float *rg-bias*))
      (cons "round_mode"  *rg-round-mode*)
      (cons "prec"        *rg-prec*)
      (cons "area_m2"     (float areaM2))
      (cons "show_area"   (rg-log-bool showArea))
      (cons "layer"       *rg-mtext-layer*)
      (cons "success"     (rg-log-bool ok))
      (cons "label"       labelStr)
    )
  )
  rec
)

;; Compute the area, place the MTEXT, print status, bump the counter
(defun rg-place-room-tag (placePt rawArea / areaM2 showArea roomName sep labelStr mtextEnt numBefore)
  (setq numBefore *rg-num*
        areaM2    (ct-calc-area rawArea *rg-factor* *rg-bias* *rg-prec* *rg-round-mode*)
        showArea  (= *rg-show-area* "1")
        roomName  (strcat *rg-rtype* "#" (itoa *rg-num*))
        sep       (if (= *rg-multiline* "1") "\\P" " ")
        labelStr  (rg-format-label roomName areaM2 *rg-prec* *rg-extra* sep showArea)
        mtextEnt  (ct-create-tag-mtext
                    placePt *rg-height* labelStr 5 *rg-mtext-layer*
                    (rg-build-xdata-app roomName *rg-rtype* areaM2 showArea (= *rg-multiline* "1")))
  )
  ;; Counter only advances when the tag exists (entmake can fail, e.g. bad layer)
  (if mtextEnt
    (progn
      (princ (strcat "\nPlaced: " (rg-tag-status roomName areaM2)))
      (rg-set-count *rg-rtype* *rg-num*)
      (setq *rg-num* (1+ *rg-num*))
    )
    (princ "\nCould not create the room tag. Nothing placed.")
  )
  (rg-log-event (if mtextEnt "INFO" "ERROR") "TAG_PLACED"
    (list
      (cons "room_name"    roomName)
      (cons "rtype"        *rg-rtype*)
      (cons "num_before"   numBefore)
      (cons "num_after"    *rg-num*)
      (cons "raw_area"     (float rawArea))
      (cons "factor"       (float *rg-factor*))
      (cons "bias"         (float *rg-bias*))
      (cons "round_mode"   *rg-round-mode*)
      (cons "prec"         *rg-prec*)
      (cons "area_m2"      (float areaM2))
      (cons "show_area"    (rg-log-bool showArea))
      (cons "layer"        *rg-mtext-layer*)
      (cons "mtext_handle" (rg-log-handle mtextEnt))
      (cons "label"        labelStr)
    )
  )
  mtextEnt
)

;; Clear the boundary preview. keepBoundary non-nil: a boundary this pick
;; made is kept (on the dialog's boundary layer) while a tag links to it;
;; nil: it is erased (Undo / cancelled Update). Reused or selected boundaries
;; are only unhighlighted.
(defun rg-clear-preview (ent owned keepBoundary)
  (if keepBoundary
    (ct-bndry-clear-preview ent *rg-bndry-layer* owned)
    (ct-clear-preview ent nil nil owned)
  )
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMTAG
;; --------------------------------------------------------------------------
(defun c:ROOMTAG (/ *error* oldEcho keepLoop rc pickLoop pickMode updMode inp res
                    ent selRes previewEnt previewOwned lastAction detRes tagEnt updRec
                    placedCnt updatedCnt undoneCnt undoHandle numBefore outcome)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (if previewEnt (rg-clear-preview previewEnt previewOwned T))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if rg-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rg-log-error msg)
        (rg-log-end "cancelled"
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

  (if (not *rg-loaded*)
    (setq *rg-loaded* (rg-load-modules))
  )

  (if (not *rg-loaded*)
    (princ "\nRoomTag could not start because required modules failed to load.")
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
      (regapp "ROOMAREA_DATA")
      (rg-log-begin "ROOMTAG"
        (list
          (cons "rtype"  *rg-rtype*)
          (cons "preset" *rg-preset*)
          (cons "factor" (float *rg-factor*))
        )
      )

      (setq keepLoop T)
      (while keepLoop
        (setq rc (rg-show-dialog))
        (rg-log-event "INFO" "DIALOG_CLOSE"
          (list
            (cons "rc"          rc)
            (cons "rtype"       *rg-rtype*)
            (cons "num"         *rg-num*)
            (cons "show_area"   (rg-log-bool (= *rg-show-area* "1")))
            (cons "preset"      *rg-preset*)
            (cons "factor"      (float *rg-factor*))
            (cons "bias"        (float *rg-bias*))
            (cons "round_mode"  *rg-round-mode*)
            (cons "prec"        *rg-prec*)
            (cons "multiline"   (rg-log-bool (= *rg-multiline* "1")))
            (cons "fast_bndry"  (rg-log-bool (= *rg-fast-bndry* "1")))
            (cons "mtext_layer" *rg-mtext-layer*)
            (cons "bndry_layer" *rg-bndry-layer*)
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
           (rg-do-export)
           (setq outcome  "exported"
                 keepLoop nil
           )
          )
          ;; Pick / Select Rooms: new tags, or (Update mode) rewrite existing tags.
          ;; lastAction is the one-step undo record: ("new" mtextEnt) or the
          ;; ("update" ...) record from rg-update-room-tag.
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
                (setq inp (entsel (strcat "\nSelect closed polyline for " *rg-rtype* "#" (itoa *rg-num*) " [Pick/UPdate/Undo/Dialog] <Done>: ")))
               )
               (T
                (initget "Select UPdate Undo Dialog")
                (setq inp (getpoint (strcat "\nPick inside room for " *rg-rtype* "#" (itoa *rg-num*) " [Select/UPdate/Undo/Dialog] <Done>: ")))
               )
             )
             (cond
               ((= inp "Select")
                (setq pickMode "select")
                (rg-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "select") (cons "update" (rg-log-bool updMode))))
               )
               ((= inp "Pick")
                (setq pickMode "point")
                (rg-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "point") (cons "update" (rg-log-bool updMode))))
               )
               ((= inp "UPdate")
                (setq updMode T)
                (rg-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rg-log-bool T))))
                (princ (strcat "\nUpdate mode: pick a room, then the tag to rewrite ("
                               (if (= *rg-upd-keep-name* "1") "tag names kept" "tags renamed to the next number")
                               "). New = back to new tags."))
               )
               ((= inp "New")
                (setq updMode nil)
                (rg-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rg-log-bool nil))))
               )
               ((= inp "Undo")
                (cond
                  ;; Undo a new tag: delete it and step the counter back
                  ((and lastAction (= (car lastAction) "new")
                        (cadr lastAction) (entget (cadr lastAction)))
                   (setq undoHandle (rg-log-handle (cadr lastAction))
                         numBefore  *rg-num*
                   )
                   (ct-bndry-unlink (cadr lastAction))
                   (entdel (cadr lastAction))
                   ;; its boundary goes too if this pick made it and no other tag uses it
                   (ct-bndry-drop-if-orphan (nth 2 lastAction) (nth 3 lastAction))
                   (setq lastAction nil)
                   (if previewEnt
                     (progn
                       ;; Delete if we created it; only unhighlight if pre-existing
                       (rg-clear-preview previewEnt previewOwned nil)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                   (if (> *rg-num* 0)
                     (setq *rg-num* (1- *rg-num*))
                   )
                   (rg-set-count *rg-rtype* (max 0 (1- *rg-num*)))
                   (setq undoneCnt (1+ undoneCnt))
                   (rg-log-event "INFO" "TAG_UNDONE"
                     (list
                       (cons "action"        "placed")
                       (cons "undone_handle" undoHandle)
                       (cons "rtype"         *rg-rtype*)
                       (cons "num_before"    numBefore)
                       (cons "num_after"     *rg-num*)
                     )
                   )
                   (princ (strcat "\nUndid last tag. Next room: " *rg-rtype* "#" (itoa *rg-num*)))
                  )
                  ;; Undo an update: restore the tag's text, XDATA and layer
                  ((and lastAction (= (car lastAction) "update"))
                   (setq undoHandle (rg-log-handle (nth 1 lastAction))
                         numBefore  *rg-num*
                   )
                   ;; old boundary and its tags back first, then drop the new one
                   (ct-bndry-undo-update (nth 7 lastAction))
                   (ct-bndry-drop-if-orphan (nth 2 (nth 7 lastAction)) (nth 8 lastAction))
                   (if previewEnt
                     (progn
                       (rg-clear-preview previewEnt previewOwned nil)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                   (if (rg-undo-update lastAction)
                     (progn
                       (setq undoneCnt (1+ undoneCnt))
                       (rg-log-event "INFO" "TAG_UNDONE"
                         (list
                           (cons "action"        "updated")
                           (cons "undone_handle" undoHandle)
                           (cons "renamed"       (rg-log-bool (nth 6 lastAction)))
                           (cons "rtype"         *rg-rtype*)
                           (cons "num_before"    numBefore)
                           (cons "num_after"     *rg-num*)
                         )
                       )
                       (princ "\nUndid last update: tag restored.")
                       (setq lastAction nil)
                     )
                     (progn
                       (rg-log-event "WARN" "TAG_UNDONE"
                         (list (cons "action" "updated") (cons "undone_handle" undoHandle)
                               (cons "success" (rg-log-bool nil))))
                       (princ "\nCould not fully restore the tag (erased or locked layer). Undo again to retry.")
                     )
                   )
                  )
                  (T
                   (rg-log-event "INFO" "UNDO_EMPTY" nil)
                   (princ "\nNothing to undo in this pick session.")
                  )
                )
               )
               ((= inp "Dialog")
                (if previewEnt
                  (progn
                    (rg-clear-preview previewEnt previewOwned T)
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
                        (rg-clear-preview previewEnt previewOwned T)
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
                    (rg-clear-preview previewEnt previewOwned T)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                  )
                )
                (setq ent    (car inp)
                      selRes (ct-get-area-from-ent ent)
                )
                (rg-log-event (if selRes "INFO" "WARN") "BOUNDARY_DETECT"
                  (list
                    (cons "mode"       "select")
                    (cons "update"     (rg-log-bool updMode))
                    (cons "ent_handle" (rg-log-handle ent))
                    (cons "success"    (rg-log-bool selRes))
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
                    (rg-clear-preview previewEnt previewOwned T)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                  )
                )
                ;; New tags reuse a room's linked boundary; Update re-measures
                (setq res (ct-bndry-detect-at inp (= *rg-fast-bndry* "1") (not updMode)))
                (rg-log-event (if res "INFO" "WARN") "BOUNDARY_DETECT"
                  (list
                    (cons "mode"       "point")
                    (cons "update"     (rg-log-bool updMode))
                    (cons "fast_bndry" (rg-log-bool (= *rg-fast-bndry* "1")))
                    (cons "success"    (rg-log-bool res))
                    (cons "raw_area"   (if res (float (car res)) 0.0))
                    (cons "ent_handle" (if res (rg-log-handle (cadr res)) nil))
                    (cons "reused"     (rg-log-bool (and res (nth 3 res))))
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
                 ;; Update: room first, then the tag to rewrite
                 (progn
                   (setq updRec nil)
                   (if (ct-bndry-room-p (caddr detRes))
                     ;; a Rooms V2 room: its tags are changed with Rooms only
                     (princ "\nThat outline is a Rooms room (V2.0). Use ROOMS UPdate / ROOMSTAG for it.")
                   (if (setq tagEnt (rg-select-room-tag "\nSelect room tag to update <Cancel>: "))
                     (if (setq updRec (rg-update-room-tag tagEnt (car detRes)))
                       ;; the re-measured boundary takes over the room
                       ;; (item 7 = its undo record, item 8 = made by this pick)
                       (setq lastAction (append updRec
                                          (list (ct-bndry-update-log "RoomTag" tagEnt (caddr detRes))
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
                       (rg-clear-preview previewEnt previewOwned nil)
                       (setq previewEnt   nil
                             previewOwned nil
                       )
                     )
                   )
                 )
                 ;; New tag: one RoomTag tag per room, linked to the room's boundary
                 (cond
                   ((ct-bndry-refuse-same "RoomTag" (caddr detRes) "ROOMAREA_DATA"
                      "Use UPdate to rewrite it.")
                    (rg-clear-preview previewEnt previewOwned T)
                    (setq previewEnt   nil
                          previewOwned nil
                    )
                   )
                   ((setq ent (rg-place-room-tag (cadr detRes) (car detRes)))
                    (setq lastAction (list "new" ent (caddr detRes) previewOwned)
                          placedCnt  (1+ placedCnt)
                    )
                    (ct-bndry-link-new "RoomTag" ent (caddr detRes))
                   )
                 )
               )
             )
           )
          )
        )
      )

      (if previewEnt
        (rg-clear-preview previewEnt previewOwned T)
      )
      (setvar "CMDECHO" oldEcho)
      (rg-log-end outcome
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
;; COMMAND: ROOMTAGEDIT (edit a tag's name, type, area and Show Area)
;; --------------------------------------------------------------------------
(defun c:ROOMTAGEDIT (/ *error* ent edited)
  (defun *error* (msg)
    (if *rg-edit-dlg-id* (progn (unload_dialog *rg-edit-dlg-id*) (setq *rg-edit-dlg-id* nil)))
    (if *rg-edit-bndry* (progn (ct-bndry-edit-end *rg-edit-bndry*) (setq *rg-edit-bndry* nil)))
    (if ct-undo-end (ct-undo-end))
    (if rg-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rg-log-error msg)
        (rg-log-end "cancelled" (list (cons "edited" edited)))
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *rg-loaded*)
    (setq *rg-loaded* (rg-load-modules))
  )
  (if *rg-loaded*
    (progn
      (regapp "ROOMAREA_DATA")
      (setq edited 0)
      (rg-log-begin "ROOMTAGEDIT" (list (cons "prec" *rg-prec*)))
      (while (setq ent (rg-select-room-tag "\nSelect room tag to edit <Done>: "))
        (if (rg-edit-tag ent) (setq edited (1+ edited)))
      )
      (princ (strcat "\n" (itoa edited) " tag(s) edited."))
      (rg-log-end "done" (list (cons "edited" edited)))
    )
    (princ "\nRoomTag modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMTAGEXPORT (direct shortcut without opening dialog)
;; --------------------------------------------------------------------------
(defun c:ROOMTAGEXPORT (/ *error*)
  (defun *error* (msg)
    (if rg-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (rg-log-error msg)
        (rg-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *rg-loaded*)
    (setq *rg-loaded* (rg-load-modules))
  )
  (if *rg-loaded*
    (progn
      (rg-log-begin "ROOMTAGEXPORT" nil)
      (rg-do-export)
      (rg-log-end "done" nil)
    )
    (princ "\nRoomTag modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: RGDEBUG (toggle / inspect RoomTag debug logger)
;; --------------------------------------------------------------------------
(defun c:RGDEBUG ()
  (if (not *rg-loaded*)
    (setq *rg-loaded* (rg-load-modules))
  )
  (if *rg-loaded*
    (rg-log-debug-cmd)
    (princ "\nRoomTag modules are not loaded.")
  )
  (princ)
)

(if *rg-loaded*
  (princ "\nRoomTag loaded. Commands: ROOMTAG, ROOMTAGEDIT, ROOMTAGEXPORT, RGDEBUG\n")
)
(princ)
