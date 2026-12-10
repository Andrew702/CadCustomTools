;;; ==========================================================================
;;; Rooms/Rooms.lsp - Entry Point & Module Loader for Rooms V2.0 (ZWCAD)
;;; One room object per boundary (ROOM_DATA) with AREA / HVAC / FF tag views
;;; Commands: ROOMS, ROOMSTAG, ROOMSEDIT, ROOMSMASS, ROOMSREFRESH, ROOMSCHECK, ROOMSDELETE, ROOMSEXPORT, ROOMSMIGRATE, ROOMSSYNC, RMDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun rm-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun rm-resolve-root-dir (/ p)
  (cond
    ((and *rm-root-dir* (findfile (strcat *rm-root-dir* "src/rm_state.lsp")))
     *rm-root-dir*
    )
    ((setq p (findfile "Rooms.lsp"))
     (rm-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "Rooms/Rooms.lsp"))
     (rm-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/rm_state.lsp"))
     (rm-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/rm_state.lsp"))
     (rm-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate Rooms.lsp (add folder to Support Path to skip)" "Rooms.lsp" "lsp" 0))
     (rm-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun rm-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *rm-root-dir*
    (setq parent (vl-filename-directory
                   (substr *rm-root-dir* 1 (1- (strlen *rm-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (rm-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun rm-load-common (/ dir)
  (setq dir (rm-resolve-common-dir))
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

(defun rm-load-modules (/ modules ok modPath)
  (setq *rm-root-dir* (rm-resolve-root-dir))
  (if (null *rm-root-dir*)
    (progn
      (princ "\nError: Could not locate Rooms src/ modules.")
      nil
    )
    (progn
      (setq ok (rm-load-common))
      (setq modules '("src/rm_log.lsp"
                      "src/rm_state.lsp"
                      "src/rm_hvac.lsp"
                      "src/rm_ff.lsp"
                      "src/rm_room.lsp"
                      "src/rm_view.lsp"
                      "src/rm_dialog.lsp"
                      "src/rm_edit.lsp"
                      "src/rm_mass.lsp"
                      "src/rm_check.lsp"
                      "src/rm_export.lsp"
                      "src/rm_mtext.lsp"
                      "src/rm_migrate.lsp"
                      "src/rm_sync.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *rm-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if rm-log-event
        (rm-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir"   *rm-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"         (rm-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *rm-loaded* (rm-load-modules))

;; Common start of every command: modules loaded, apps registered, this
;; drawing's area settings read. Returns T when the command may run.
(defun rm-start ()
  (if (not *rm-loaded*) (setq *rm-loaded* (rm-load-modules)))
  (if *rm-loaded*
    (progn
      (foreach app '("ROOM_DATA" "ROOMVIEW_DATA" "TAGBNDRY_DATA" "BNDRYTAGS_DATA") (regapp app))
      (rm-area-load)
      (rm-dlg-settings-load)  ; this drawing's dialog defaults (rm_state.lsp)
      T
    )
    (progn (princ "\nRooms modules are not loaded.") nil)
  )
)

;; T when msg is a plain cancel (Esc / quit), not an error
(defun rm-cancel-msg-p (msg)
  (or (null msg) (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*"))
)

;; --------------------------------------------------------------------------
;; ROOMS helpers: new room, update, undo
;; --------------------------------------------------------------------------

;; Make a room on detRes = (rawArea placePt boundary): ROOM_DATA on the
;; boundary, then the ticked tags stacked at placePt. Returns the undo record
;; ("new" boundary owned views), or nil when refused or failed.
(defun rm-new-room (detRes owned / b rtype name withH withF walls data ok vtypes views)
  (setq b (caddr detRes))
  (if (rm-refuse-bndry b)
    nil
    (progn
      (setq rtype (if (= *rm-rtype* "") "Room" *rm-rtype*)
            name  (strcat rtype "#" (itoa (rm-next-num *rm-floor* rtype)))
            withH (= *rm-show-hvac-v* "1")
            withF (= *rm-show-ff-v* "1")
            walls (if (and withH (= *rm-wall-en* "1")) (rm-calc-room-walls b))
            data  (rm-room-new-data name rtype (car detRes) withH withF walls)
            ok    (ct-room-write b data))
      (if ok
        (progn
          (rm-start-num-step data 1)
          (setq vtypes (append (if (= *rm-show-area-v* "1") '("AREA")) (if withH '("HVAC")) (if withF '("FF")))
                views  (rm-views-place b data (cadr detRes) vtypes)))
      )
      (rm-log-event (if ok "INFO" "ERROR") "ROOM_CREATED"
        (append
          (list (cons "bndry_handle" (rm-log-handle b))
                (cons "owned"        (rm-log-bool owned))
                (cons "view_types"   vtypes)
                (cons "view_count"   (length views))
                (cons "success"      (rm-log-bool ok)))
          (rm-room-log-fields data)))
      (cond
        ((not ok) (princ "\nCould not write the room data (locked layer?). Nothing created.") nil)
        (T
         (princ (strcat "\nRoom: " (rm-room-status data)
                        (if vtypes "" " (no tags shown)")
                        (if (< (length views) (length vtypes)) " - some tags could not be placed" "")))
         (list "new" b owned views))
      )
    )
  )
)

;; Undo a new room: its tags go, its data goes, and the boundary too when
;; this pick made it. Returns T, or nil when the room data couldn't be
;; removed (locked layer; the caller keeps the record so Undo can retry).
(defun rm-undo-new (rec / b h ok data)
  (setq b    (nth 1 rec)
        h    (rm-log-handle b)
        data (ct-room-data b))
  (foreach v (nth 3 rec)
    (if (entget v) (progn (ct-bndry-unlink v) (entdel v)))
  )
  (setq ok (ct-room-strip b))
  (if ok
    (progn
      (if data (rm-start-num-step data -1))
      (ct-bndry-drop-if-orphan b (nth 2 rec))
      (if (entget b) (redraw b 4)))
  )
  (rm-log-event (if ok "INFO" "WARN") "ROOM_UNDONE"
    (list (cons "action" "created") (cons "bndry_handle" h)
          (cons "view_count" (length (nth 3 rec))) (cons "success" (rm-log-bool ok))))
  ok
)

;; UPdate: re-measure a room. detRes = (rawArea placePt newBoundary); the user
;; then picks the room. The new outline takes over the room (tags move, a
;; tool-made old outline is erased). Returns the undo record
;; ("update" oldB newB oldData movedTags oldErased owned), or nil.
(defun rm-update-room (detRes owned / oldB oldH newB data newData walls hv mv rec)
  (setq newB (caddr detRes))
  (if (setq oldB (rm-select-room "\nSelect the room to update (a tag or its boundary) <Cancel>: "))
    (progn
      (setq data (ct-room-data oldB)
            oldH (rm-log-handle oldB))
      (cond
        ((null data)
         (princ "\nThis room's data is unreadable (ROOMSCHECK). Nothing updated."))
        ((rm-synced-refuse oldB data "ROOMS_UPDATE") nil)
        ((and (not (equal newB oldB)) (rm-refuse-bndry newB)) nil)
        ((ct-bndry-locked-p oldB)
         (princ "\nThe room's boundary is on a locked layer. Unlock it to update the room."))
        (T
         (setq newData data)
         (if (/= *rm-upd-keep-name* "1")
           (setq newData (ct-room-put
                           (ct-room-put newData "name"
                             (strcat *rm-rtype* "#" (itoa (rm-next-num (ct-room-floor newData) *rm-rtype*))))
                           "type" *rm-rtype*)))
         (if (and (setq hv (ct-room-get newData "hvac"))
                  (= *rm-wall-en* "1")
                  (setq walls (rm-calc-room-walls newB)))
           (setq newData (ct-room-put newData "hvac" (ct-room-put hv "walls" walls))))
         (setq newData (rm-room-set-area newData (car detRes)))
         (if (equal newB oldB)
           (if (rm-room-save oldB newData)
             (setq rec (list "update" oldB oldB data nil nil owned)))
           (if (setq mv (rm-room-move oldB newB newData))
             (progn
               (if (> (rm-views-refresh newB newData) 0)
                 (princ "\nWarning: some tags could not be rewritten (locked layer?). ROOMSCHECK lists them."))
               (setq rec (append (list "update") mv (list owned))))))
         (rm-log-event (if rec "INFO" "ERROR") "ROOM_UPDATED"
           (append
             (list (cons "old_bndry_handle" oldH)
                   (cons "bndry_handle"     (rm-log-handle newB))
                   (cons "old_name"         (ct-room-get data "name"))
                   (cons "old_area_m2"      (float (ct-room-get data "area")))
                   (cons "name_kept"        (rm-log-bool (= *rm-upd-keep-name* "1")))
                   (cons "moved_count"      (if mv (length (nth 3 mv)) 0))
                   (cons "old_erased"       (rm-log-bool (and mv (nth 4 mv))))
                   (cons "success"          (rm-log-bool rec)))
             (rm-room-log-fields newData)))
         (if (and rec (/= (ct-room-get data "name") (ct-room-get newData "name")))
           (rm-start-num-step newData 1))
         (if rec
           (princ (strcat "\nUpdated: " (rm-room-status newData)
                          (if (/= (ct-room-get data "name") (ct-room-get newData "name"))
                            (strcat " (was " (ct-room-get data "name") ")") "")))
           (princ "\nCould not update the room (locked layer?). Nothing changed."))
        )
      )
    )
    (princ "\nNo room selected. Nothing updated.")
  )
  rec
)

;; Undo an update. Returns T when the room is back as it was.
(defun rm-undo-update (rec / oldB newB ok cur)
  (setq oldB (nth 1 rec)
        newB (nth 2 rec)
        cur  (ct-room-data newB))
  (if (equal oldB newB)
    (setq ok (rm-room-save oldB (nth 3 rec)))
    (progn
      (setq ok (rm-room-move-undo (list oldB newB (nth 3 rec) (nth 4 rec) (nth 5 rec))))
      (if ok
        (progn
          (rm-views-refresh oldB (nth 3 rec))
          (ct-bndry-drop-if-orphan newB (nth 6 rec))
        )
      )
    )
  )
  (if (and ok cur (/= (ct-room-get cur "name") (ct-room-get (nth 3 rec) "name")))
    (rm-start-num-step cur -1))
  (rm-log-event (if ok "INFO" "WARN") "ROOM_UNDONE"
    (list (cons "action" "updated") (cons "bndry_handle" (rm-log-handle oldB))
          (cons "success" (rm-log-bool ok))))
  ok
)

;; After the dialog: when the drawing's area settings changed, offer to
;; recalculate every room (A23)
(defun rm-offer-recalc (sigBefore / rooms kw)
  (if (and (not (equal sigBefore (rm-area-sig)))
           (setq rooms (ct-room-all T)))
    (progn
      (initget "Yes No")
      (setq kw (getkword (strcat "\nArea settings changed. Recalculate all " (itoa (length rooms))
                                 " rooms now? [Yes/No] <Yes>: ")))
      (rm-log-event "INFO" "AREA_SETTINGS_CHANGED"
        (list (cons "old" sigBefore) (cons "new" (rm-area-sig))
              (cons "room_count" (length rooms)) (cons "recalculated" (rm-log-bool (/= kw "No")))))
      (if (/= kw "No")
        (rm-refresh-rooms rooms)
        (princ "\nExisting rooms keep their areas until ROOMSREFRESH (ROOMSCHECK lists them)."))
    )
  )
)

;; ROOMS pick loop (the dialog's Pick button): pick or select rooms until
;; Enter (ends ROOMS: keepLoop nil) or Dialog (back to the dialog). Runs inside
;; the ROOMS log run and works on c:ROOMS' locals by dynamic scope: pickMode,
;; updMode, previewEnt, previewOwned, lastAction (the one-step undo record
;; ("new" ...) or ("update" ...)), createdCnt, updatedCnt, undoneCnt, keepLoop,
;; so ROOMS' *error* still lets the preview go and logs the counts. The test
;; harness calls it from its own command with those variables bound.
(defun rm-pick-loop (/ pickLoop inp res ent selRes detRes rec)
    (setq pickLoop T lastAction nil)
    (while pickLoop
      (setq detRes nil)
      (cond
        ((and updMode (= pickMode "select"))
         (setvar "ERRNO" 0)
         (initget "Pick New NUmber Cmd Undo Dialog")
         (setq inp (entsel "\nUPDATE - select the new closed outline of the room [Pick/New/NUmber/Cmd/Undo/Dialog] <Done>: ")))
        (updMode
         (initget "Select New NUmber Cmd Undo Dialog")
         (setq inp (getpoint "\nUPDATE - pick inside the room [Select/New/NUmber/Cmd/Undo/Dialog] <Done>: ")))
        ((= pickMode "select")
         (setvar "ERRNO" 0)
         (initget "Pick UPdate NUmber Cmd Undo Dialog")
         (setq inp (entsel (strcat "\nSelect closed outline for " (rm-next-name *rm-rtype*)
                                   " [Pick/UPdate/NUmber/Cmd/Undo/Dialog] <Done>: "))))
        (T
         (initget "Select UPdate NUmber Cmd Undo Dialog")
         (setq inp (getpoint (strcat "\nPick inside room for " (rm-next-name *rm-rtype*)
                                     " [Select/UPdate/NUmber/Cmd/Undo/Dialog] <Done>: "))))
      )
      (cond
        ((= inp "Select") (setq pickMode "select")
         (rm-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "select") (cons "update" (rm-log-bool updMode)))))
        ((= inp "Pick") (setq pickMode "point")
         (rm-log-event "INFO" "MODE_SWITCH" (list (cons "mode" "point") (cons "update" (rm-log-bool updMode)))))
        ((= inp "UPdate") (setq updMode T)
         (rm-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rm-log-bool T))))
         (princ (strcat "\nUpdate mode: pick the room's new outline, then the room ("
                        (if (= *rm-upd-keep-name* "1") "names kept" "renamed to the next number")
                        "). New = back to new rooms.")))
        ((= inp "NUmber") (rm-prompt-start-num))
        ((= inp "New") (setq updMode nil)
         (rm-log-event "INFO" "MODE_SWITCH" (list (cons "mode" pickMode) (cons "update" (rm-log-bool nil)))))
        ;; Undo first; the undo itself erases an outline this pick made
        ;; (ct-bndry-drop-if-orphan), the preview is then only let go
        ((= inp "Undo")
         (cond
           ((and lastAction (= (car lastAction) "new"))
            (if (rm-undo-new lastAction)
              (progn (setq lastAction nil undoneCnt (1+ undoneCnt))
                     (if (and previewEnt (entget previewEnt)) (redraw previewEnt 4))
                     (setq previewEnt nil previewOwned nil)
                     (princ "\nUndid the last room."))
              (princ "\nCould not remove the room data (locked layer?). Undo again to retry.")))
           ((and lastAction (= (car lastAction) "update"))
            (if (rm-undo-update lastAction)
              (progn (setq lastAction nil undoneCnt (1+ undoneCnt))
                     (if (and previewEnt (entget previewEnt)) (redraw previewEnt 4))
                     (setq previewEnt nil previewOwned nil)
                     (princ "\nUndid the last update: room restored."))
              (princ "\nCould not fully restore the room (erased or locked layer). Undo again to retry.")))
           (T (rm-log-event "INFO" "UNDO_EMPTY" nil)
              (princ "\nNothing to undo in this pick session.")))
        )
        ;; run ZWCAD commands here; the outline preview is let go first
        ;; (the command may erase it), the one-step Undo record is kept
        ((= inp "Cmd")
         (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
         (setq previewEnt nil previewOwned nil)
         (ct-run-nested "Rooms"))
        ((= inp "Dialog")
         (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
         (setq previewEnt nil previewOwned nil lastAction nil pickLoop nil))
        ((null inp)
         (if (and (= pickMode "select") (= (getvar "ERRNO") 7))
           (princ "\nNo object selected. Try again or press Enter to finish.")
           (progn
             (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
             (setq previewEnt nil previewOwned nil pickLoop nil keepLoop nil))))
        ;; Select mode: entsel returned (ename pickPt)
        ((and (= pickMode "select") (listp inp) (eq (type (car inp)) 'ENAME))
         (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
         (setq previewEnt nil previewOwned nil
               ent        (car inp)
               selRes     (ct-get-area-from-ent ent))
         (rm-log-event (if selRes "INFO" "WARN") "BOUNDARY_DETECT"
           (list (cons "mode" "select") (cons "update" (rm-log-bool updMode))
                 (cons "ent_handle" (rm-log-handle ent)) (cons "success" (rm-log-bool selRes))
                 (cons "raw_area" (if selRes (float (car selRes)) 0.0))))
         (if selRes
           (progn
             (setq previewEnt ent previewOwned nil
                   detRes     (list (car selRes) (cadr selRes) ent))
             (redraw ent 3))
           (princ "\nSelected object has no closed area. Select a closed polyline, circle, region, or hatch.")))
        ;; Point mode: getpoint returned (x y z)
        ((listp inp)
         (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
         (setq previewEnt nil previewOwned nil)
         ;; new rooms reuse a matching room outline (then refused as existing); Update re-measures
         (setq res (ct-bndry-detect-at inp (= *rm-fast-bndry* "1") (not updMode)))
         (rm-log-event (if res "INFO" "WARN") "BOUNDARY_DETECT"
           (list (cons "mode" "point") (cons "update" (rm-log-bool updMode))
                 (cons "fast_bndry" (rm-log-bool (= *rm-fast-bndry* "1")))
                 (cons "success" (rm-log-bool res))
                 (cons "raw_area" (if res (float (car res)) 0.0))
                 (cons "ent_handle" (if res (rm-log-handle (cadr res)) nil))
                 (cons "reused" (rm-log-bool (and res (nth 3 res))))))
         (if res
           (progn
             (setq previewEnt   (cadr res)
                   previewOwned (caddr res)
                   detRes       (list (car res) inp (cadr res)))
             (if previewOwned (ct-show-preview previewEnt) (redraw previewEnt 3)))
           (princ "\nCould not detect a closed boundary. Ensure the full room is visible and has no gaps.")))
      )
      ;; A room outline was measured: detRes = (rawArea placePt boundary)
      (if detRes
        (progn
          (setq rec (if updMode
                      (rm-update-room detRes previewOwned)
                      (rm-new-room detRes previewOwned)))
          (if rec
            (progn
              (setq lastAction rec)
              (if updMode (setq updatedCnt (1+ updatedCnt)) (setq createdCnt (1+ createdCnt))))
            ;; refused or failed: drop this pick's outline so Undo only touches the last action
            (if previewEnt
              (progn (ct-clear-preview previewEnt nil nil previewOwned)
                     (setq previewEnt nil previewOwned nil))))
        )
      )
    )
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMS
;; --------------------------------------------------------------------------
(defun c:ROOMS (/ *error* oldEcho keepLoop rc pickMode updMode
                  previewEnt previewOwned lastAction sigBefore
                  createdCnt updatedCnt undoneCnt outcome)
  (defun *error* (msg)
    (if *rm-dlg-id* (progn (unload_dialog *rm-dlg-id*) (setq *rm-dlg-id* nil)))
    (if ct-undo-end (ct-undo-end))
    (redraw) ; clear exterior-wall pick vectors
    (if *rm-wall-osm* (progn (setvar "OSMODE" *rm-wall-osm*) (setq *rm-wall-osm* nil)))
    (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if rm-log-error
      (if (rm-cancel-msg-p msg)
        (rm-log-end "cancelled"
          (list (cons "created_count" (if createdCnt createdCnt 0))
                (cons "updated_count" (if updatedCnt updatedCnt 0))
                (cons "undone_count"  (if undoneCnt undoneCnt 0))))
        (rm-log-error msg)
      )
    )
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )

  (if (rm-start)
    (progn
      (setq oldEcho    (getvar "CMDECHO")
            pickMode   "point"
            createdCnt 0
            updatedCnt 0
            undoneCnt  0
            outcome    "done")
      (setvar "CMDECHO" 0)
      (rm-log-begin "ROOMS" (list (cons "rtype" *rm-rtype*) (cons "factor" (float *rm-factor*))
                                  (cons "dlg_loaded" *rm-dlg-loaded*)))

      (setq keepLoop T)
      (while keepLoop
        (setq sigBefore (rm-area-sig)
              rc        (rm-show-dialog))
        (rm-log-event "INFO" "DIALOG_CLOSE"
          (list (cons "rc" rc) (cons "rtype" *rm-rtype*) (cons "floor" *rm-floor*)
                (cons "show_area_v" (rm-log-bool (= *rm-show-area-v* "1")))
                (cons "show_hvac_v" (rm-log-bool (= *rm-show-hvac-v* "1")))
                (cons "show_ff_v"   (rm-log-bool (= *rm-show-ff-v* "1")))
                (cons "preset" *rm-preset*) (cons "factor" (float *rm-factor*))
                (cons "bias" (float *rm-bias*)) (cons "round_mode" *rm-round-mode*) (cons "prec" *rm-prec*)
                (cons "chw_en" (rm-log-bool (= *rm-chw-en* "1"))) (cons "ton_factor" (float *rm-ton-factor*))
                (cons "pipe_en" (rm-log-bool (= *rm-pipe-en* "1"))) (cons "pipe_unit" *rm-pipe-unit*)
                (cons "wall_en" (rm-log-bool (= *rm-wall-en* "1")))
                (cons "hazard" *rm-hazard*) (cons "cov_area" (float *rm-cov-area*))
                (cons "ff_pipe_unit" *rm-ff-pipe-unit*)
                (cons "layer_area" *rm-layer-area*) (cons "layer_hvac" *rm-layer-hvac*)
                (cons "layer_ff" *rm-layer-ff*) (cons "bndry_layer" *rm-bndry-layer*)))
        (if (member rc '(1 4)) (rm-offer-recalc sigBefore))
        (cond
          ((= rc 0) (setq outcome "cancelled" keepLoop nil))
          ((= rc 2) (rm-do-export) (setq outcome "exported" keepLoop nil))
          ((= rc 4) (rm-pick-north))
          ;; Pick rooms. lastAction is the one-step undo record ("new" ...) or ("update" ...)
          ((= rc 1) (rm-pick-loop))
        )
      )
      (if previewEnt (ct-bndry-clear-preview previewEnt *rm-bndry-layer* previewOwned))
      (setvar "CMDECHO" oldEcho)
      (rm-log-end outcome
        (list (cons "created_count" createdCnt) (cons "updated_count" updatedCnt)
              (cons "undone_count" undoneCnt)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSTAG (add or remove tags on rooms)
;; --------------------------------------------------------------------------
(defun c:ROOMSTAG (/ *error* b res added removed)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    ;; Esc while picking exterior walls (adding an HVAC tag)
    (redraw)
    (if *rm-wall-osm* (progn (setvar "OSMODE" *rm-wall-osm*) (setq *rm-wall-osm* nil)))
    (if (and b (entget b)) (redraw b 4))
    (if rm-log-error
      (if (rm-cancel-msg-p msg)
        (rm-log-end "cancelled" (list (cons "added" added) (cons "removed" removed)))
        (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (setq added 0 removed 0)
      (rm-log-begin "ROOMSTAG" nil)
      (while (setq b (rm-select-room "\nSelect a room (a tag or its boundary) <Done>: "))
        (redraw b 3)
        (ct-undo-begin)
        (setq res (rm-tag-room b))
        (ct-undo-end)
        (if (entget b) (redraw b 4))
        (setq added   (+ added (car res))
              removed (+ removed (cadr res)))
      )
      (princ (strcat "\n" (itoa added) " tag(s) added, " (itoa removed) " removed."))
      (rm-log-end "done" (list (cons "added" added) (cons "removed" removed)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSEDIT (edit a whole room in one dialog)
;; --------------------------------------------------------------------------
(defun c:ROOMSEDIT (/ *error* ent edited)
  (defun *error* (msg)
    (if *rm-edit-dlg-id* (progn (unload_dialog *rm-edit-dlg-id*) (setq *rm-edit-dlg-id* nil)))
    (if (and *rm-edit-bndry* (entget *rm-edit-bndry*)) (redraw *rm-edit-bndry* 4))
    (setq *rm-edit-bndry* nil)
    (if ct-undo-end (ct-undo-end))
    (if rm-log-error
      (if (rm-cancel-msg-p msg)
        (rm-log-end "cancelled" (list (cons "edited" edited)))
        (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (setq edited 0)
      (rm-log-begin "ROOMSEDIT" (list (cons "prec" *rm-prec*)))
      ;; the picked object matters: a picked tag's options are edited too
      (while (setq ent (rm-select-room-ent "\nSelect a room tag or room boundary to edit <Done>: "))
        (if (rm-edit-room ent) (setq edited (1+ edited)))
      )
      (princ (strcat "\n" (itoa edited) " room(s) edited."))
      (rm-log-end "done" (list (cons "edited" edited)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSREFRESH (re-read areas, recalculate, rewrite tags)
;; --------------------------------------------------------------------------
(defun c:ROOMSREFRESH (/ *error* ss rooms scope)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" nil) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSREFRESH" nil)
      (princ "\nSelect rooms to refresh (tags or boundaries; Enter = ALL rooms in the drawing): ")
      (setq ss    (ssget)
            rooms (rm-ss-rooms ss)
            scope "selected")
      (if (null rooms) (setq rooms (ct-room-all T) scope "all"))
      (if rooms
        (rm-refresh-rooms rooms)
        (princ "\nNo rooms found in the drawing."))
      (rm-log-end "done" (list (cons "scope" scope) (cons "room_count" (length rooms))))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSSYNC (copy rooms from a master rooms DWG; src/rm_sync.lsp)
;; --------------------------------------------------------------------------
(defun c:ROOMSSYNC (/ *error* res)
  (defun *error* (msg)
    (if rm-sync-cleanup (rm-sync-cleanup))
    (if ct-undo-end (ct-undo-end))
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" nil) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSSYNC" nil)
      (setq res (rm-sync-run))
      (rm-sync-cleanup)
      (rm-log-end (car res) (cadr res))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSCHECK (report stale or broken rooms and tags)
;; --------------------------------------------------------------------------
(defun c:ROOMSCHECK (/ *error* n)
  (defun *error* (msg)
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" nil) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSCHECK" nil)
      (setq n (rm-check-all))
      (rm-log-end "done" (list (cons "issue_count" n)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSMASS (change many rooms at once; src/rm_mass.lsp)
;; --------------------------------------------------------------------------
(defun c:ROOMSMASS (/ *error* ss rooms scope spec counts)
  (defun *error* (msg)
    (if *rm-mass-dlg-id* (progn (unload_dialog *rm-mass-dlg-id*) (setq *rm-mass-dlg-id* nil)))
    (if ct-undo-end (ct-undo-end))
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" nil) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSMASS" nil)
      (princ "\nSelect rooms to change (tags or boundaries; Enter = ALL rooms in the drawing): ")
      ;; only Enter means every room: a selection with no room in it changes nothing
      (setq ss    (ssget)
            rooms (if ss (rm-ss-rooms ss) (ct-room-all T))
            scope (if ss "selected" "all"))
      (cond
        ((null rooms)
         (princ (if ss "\nNo rooms in the selection. Nothing changed." "\nNo rooms found in the drawing."))
         (rm-log-end "done" (list (cons "scope" scope) (cons "room_count" 0))))
        ((null (setq spec (rm-mass-dialog (length rooms) (= scope "all"))))
         (rm-log-end "cancelled" (list (cons "scope" scope) (cons "room_count" (length rooms)))))
        (T
         (setq counts (rm-mass-run rooms spec))
         (rm-log-end "done" (list (cons "scope" scope) (cons "room_count" (length rooms))
                                  (cons "changed" (nth 0 counts)) (cons "unchanged" (nth 1 counts))
                                  (cons "skipped" (nth 2 counts)) (cons "failed" (nth 3 counts)))))
      )
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSDELETE (delete rooms with their tags)
;; --------------------------------------------------------------------------
(defun c:ROOMSDELETE (/ *error* ss rooms nTags kw deleted picked)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (if rm-log-error
      (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" (list (cons "deleted" deleted))) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (setq deleted 0 nTags 0)
      (rm-log-begin "ROOMSDELETE" nil)
      (princ "\nSelect rooms to delete (tags or boundaries): ")
      (setq ss     (ssget)
            picked (rm-ss-rooms ss)
            rooms  (vl-remove-if '(lambda (b) (rm-synced-refuse b (ct-room-data b) "ROOMSDELETE")) picked))
      (foreach b rooms (setq nTags (+ nTags (length (ct-bndry-tags b)))))
      (if (null rooms)
        (princ (if picked
                 "\nNo rooms to delete (a synced room is deleted by ROOMSSYNC once it leaves the master)."
                 "\nNo rooms selected."))
        (progn
          (initget "Yes No")
          (setq kw (getkword (strcat "\nDelete " (itoa (length rooms)) " room(s) and " (itoa nTags)
                                     " tag(s)? Your own outlines are kept, without room data. [Yes/No] <No>: ")))
          (if (= kw "Yes")
            (progn
              (ct-undo-begin)
              (foreach b rooms (if (rm-delete-room b) (setq deleted (1+ deleted))))
              (ct-undo-end)
              (princ (strcat "\n" (itoa deleted) " room(s) deleted (U undoes it).")))
            (princ "\nNothing deleted."))
        )
      )
      (rm-log-end "done" (list (cons "selected" (length picked)) (cons "synced_refused" (- (length picked) (length rooms)))
                               (cons "deleted" deleted)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSEXPORT (one CSV with every room)
;; --------------------------------------------------------------------------
(defun c:ROOMSEXPORT (/ *error*)
  (defun *error* (msg)
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" nil) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSEXPORT" nil)
      (rm-do-export)
      (rm-log-end "done" nil)
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: ROOMSMIGRATE (old HvacRoom tags linked to a boundary -> rooms)
;; --------------------------------------------------------------------------
(defun c:ROOMSMIGRATE (/ *error* oldEcho kw mode res counts)
  (defun *error* (msg)
    (if ct-undo-end (ct-undo-end))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if rm-log-error (if (rm-cancel-msg-p msg) (rm-log-end "cancelled" (list (cons "mode" mode))) (rm-log-error msg)))
    (if (not (rm-cancel-msg-p msg)) (princ (strcat "\nError: " msg)))
    (if (= mode "migrate") (princ "\nU undoes what was migrated before the stop."))
    (princ)
  )
  (if (rm-start)
    (progn
      (rm-log-begin "ROOMSMIGRATE" nil)
      (if (not (numberp (rm-ldata-get "factor")))
        (progn
          (princ "\nROOMSMIGRATE: Set this drawing's area settings in ROOMS first (open the ROOMS dialog and press OK).")
          (rm-log-end "no_area_settings" nil))
        (progn
          ;; B8: until Rooms phase 3, ChwNet and FloorModel read the old tags
          (princ "\nNote: ChwNet and FloorModel still read the old HVAC tags until Rooms phase 3. Migrate a copy of the drawing.")
          (initget "Report Migrate")
          (setq kw   (getkword "\nROOMSMIGRATE [Report/Migrate] <Report>: ")
                mode (if (= kw "Migrate") "migrate" "report"))
          (setq oldEcho (getvar "CMDECHO"))
          (setvar "CMDECHO" 0)
          (if (= mode "migrate") (ct-undo-begin))
          (setq res (rm-mig-run mode))
          (if (= mode "migrate") (ct-undo-end))
          (setvar "CMDECHO" oldEcho)
          (setq oldEcho nil
                counts  (rm-mig-report res))
          (rm-log-end "done" counts)
        )
      )
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMAND: RMDEBUG (toggle / inspect the Rooms debug logger)
;; --------------------------------------------------------------------------
(defun c:RMDEBUG ()
  (if (not *rm-loaded*) (setq *rm-loaded* (rm-load-modules)))
  (if *rm-loaded*
    (rm-log-debug-cmd)
    (princ "\nRooms modules are not loaded.")
  )
  (princ)
)

(if *rm-loaded*
  (princ "\nRooms loaded. Commands: ROOMS, ROOMSTAG, ROOMSEDIT, ROOMSMASS, ROOMSREFRESH, ROOMSCHECK, ROOMSDELETE, ROOMSEXPORT, ROOMSMIGRATE, RMDEBUG\n")
)
(princ)
