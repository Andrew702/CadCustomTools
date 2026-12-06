;;; ==========================================================================
;;; FloorModel.lsp - Entry Point & Module Loader for FloorModel (ZWCAD)
;;; Commands: FMLAYERS, FMCONFIG, FMROLE, FMCHECK, FMEXPORT, FMDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun fm-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun fm-resolve-root-dir (/ p)
  (cond
    ((and *fm-root-dir* (findfile (strcat *fm-root-dir* "src/fm_model.lsp")))
     *fm-root-dir*
    )
    ((setq p (findfile "FloorModel.lsp"))
     (fm-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "FloorModel/FloorModel.lsp"))
     (fm-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/fm_model.lsp"))
     (fm-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/fm_model.lsp"))
     (fm-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate FloorModel.lsp (add folder to Support Path to skip)" "FloorModel.lsp" "lsp" 0))
     (fm-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun fm-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *fm-root-dir*
    (setq parent (vl-filename-directory
                   (substr *fm-root-dir* 1 (1- (strlen *fm-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (fm-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun fm-load-common (/ dir)
  (setq dir (fm-resolve-common-dir))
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

(defun fm-load-modules (/ modules ok modPath)
  (setq *fm-root-dir* (fm-resolve-root-dir))
  (if (null *fm-root-dir*)
    (progn
      (princ "\nError: Could not locate FloorModel src/ modules.")
      nil
    )
    (progn
      (setq ok (fm-load-common))
      (setq modules '("src/fm_log.lsp"
                      "src/fm_state.lsp"
                      "src/fm_ini.lsp"
                      "src/fm_geom.lsp"
                      "src/fm_label.lsp"
                      "src/fm_model.lsp"
                      "src/fm_check.lsp"
                      "src/fm_json.lsp"
                      "src/fm_config.lsp"
                      "src/fm_role.lsp"
                      "src/fm_layers.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *fm-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if fm-log-event
        (fm-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir" *fm-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"       (fm-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *fm-loaded* (fm-load-modules))

;; --------------------------------------------------------------------------
;; COMMANDS
;; --------------------------------------------------------------------------

;; Shared *error* body: unload an open dialog, close the undo group, restore
;; CMDECHO (oldEcho nil = unchanged), close the log run
(defun fm-on-error (msg oldEcho / cancel)
  (setq cancel (or (null msg) (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
  (if fm-unload-dialog (fm-unload-dialog))
  ;; a JSON file left open by an error mid-write
  (if *fm-json-fp* (progn (close *fm-json-fp*) (setq *fm-json-fp* nil)))
  (if *fm-json-tmp* (progn (vl-file-delete *fm-json-tmp*) (setq *fm-json-tmp* nil)))
  (if ct-undo-end (ct-undo-end))
  (if oldEcho (setvar "CMDECHO" oldEcho))
  (if fm-log-error
    (if cancel (fm-log-end "cancelled" nil) (fm-log-error msg))
  )
  (if (not cancel) (princ (strcat "\nError: " msg)))
  (princ)
)

;; Summary line per floor: "L03: 2 error(s), 5 warning(s)"
(defun fm-models-summary (models / out nErr nAll)
  (foreach m models
    (setq nAll (length (fm-get m "issues"))
          nErr (length (fm-issue-errors (fm-get m "issues")))
          out  (cons (strcat (fm-config-level (fm-get m "config")) ": " (itoa nErr) " error(s), "
                             (itoa (- nAll nErr)) " warning(s)")
                     out))
  )
  (fm-join (reverse out) "  |  ")
)

;; FMLAYERS: map xref / drawing layers to roles
(defun c:FMLAYERS (/ *error* oldEcho res)
  (defun *error* (msg) (fm-on-error msg oldEcho))
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded*
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (setvar "CMDECHO" 0)
      (fm-log-begin "FMLAYERS" nil)
      (setq res (fm-layers-run))
      (fm-log-end res nil)
      (setvar "CMDECHO" oldEcho)
    )
    (princ "\nFloorModel modules are not loaded.")
  )
  (princ)
)

;; FMCONFIG: make or edit a Floor Config
(defun c:FMCONFIG (/ *error* res)
  (defun *error* (msg) (fm-on-error msg nil))
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded*
    (progn
      (fm-log-begin "FMCONFIG" nil)
      (setq res (fm-config-run))
      (fm-log-end res nil)
    )
    (princ "\nFloorModel modules are not loaded.")
  )
  (princ)
)

;; FMROLE: role shape on FM-ROLE
(defun c:FMROLE (/ *error* res)
  (defun *error* (msg) (fm-on-error msg nil))
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded*
    (progn
      (fm-log-begin "FMROLE" nil)
      (setq res (fm-role-run))
      (fm-log-end res nil)
    )
    (princ "\nFloorModel modules are not loaded.")
  )
  (princ)
)

;; FMCHECK: list the problems of one floor (or all)
(defun c:FMCHECK (/ *error* oldEcho settings cfgs models rows)
  (defun *error* (msg) (fm-on-error msg oldEcho))
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded*
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (setvar "CMDECHO" 0)
      (fm-log-begin "FMCHECK" nil)
      (setq settings (fm-ini-settings)
            cfgs     (fm-pick-configs "\nSelect a Floor Config to check <All>: " settings))
      (if cfgs
        (progn
          (setq models (fm-run-floors cfgs settings)
                rows   (fm-check-rows models))
          (princ (strcat "\n" (fm-models-summary models)))
          (fm-check-dialog rows (if rows (fm-models-summary models) "No problems found."))
          (fm-log-end "checked"
            (list (cons "floors" (length models))
                  (cons "errors" (length (vl-remove-if-not '(lambda (r) (= (fm-get (cdr r) "level") "ERROR")) rows)))
                  (cons "issues" (length rows))))
        )
        (fm-log-end "nothing" nil)
      )
      (setvar "CMDECHO" oldEcho)
    )
    (princ "\nFloorModel modules are not loaded.")
  )
  (princ)
)

;; FMEXPORT: write <dwg>_<level>.floor_model.json for each clean floor
(defun c:FMEXPORT (/ *error* oldEcho settings cfgs models blocked written path lvl mapPath ok)
  (defun *error* (msg) (fm-on-error msg oldEcho))
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded*
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (setvar "CMDECHO" 0)
      (fm-log-begin "FMEXPORT" nil)
      (setq settings (fm-ini-settings))
      (cond
        ((/= (getvar "DWGTITLED") 1)
         (princ "\nSave the drawing first: the JSON files are written next to the DWG.")
         (fm-log-end "not_saved" nil))
        ((null (setq cfgs (fm-pick-configs "\nSelect a Floor Config to export <All>: " settings)))
         (fm-log-end "nothing" nil))
        (T
         (setq models  (fm-run-floors cfgs settings)
               mapPath (fm-layer-map-path)
               written 0)
         (if (not (findfile mapPath)) (setq mapPath nil))
         (foreach m models
           (setq lvl (fm-config-level (fm-get m "config")))
           (if (fm-issue-errors (fm-get m "issues"))
             (progn
               (setq blocked (cons m blocked))
               (princ (strcat "\n" lvl ": not exported (errors).")))
             (progn
               ;; level names are unique (a duplicate is the level_duplicate error)
               (setq path (fm-json-path lvl)
                     ok   (fm-json-write m path mapPath))
               (if ok (setq written (1+ written)))
               (princ (if ok (strcat "\n" lvl ": written " path) (strcat "\n" lvl ": could not write " path)))
               (fm-log-event (if ok "INFO" "ERROR") "EXPORT_WRITTEN"
                 (list (cons "level_name" lvl) (cons "path" path) (cons "success" (fm-log-bool ok))
                       (cons "spaces" (length (fm-get m "spaces")))
                       (cons "warnings" (length (fm-get m "issues")))))))
         )
         (if blocked
           (fm-check-dialog (fm-check-rows (reverse blocked))
                            (strcat "Not exported, fix the errors first:  " (fm-models-summary (reverse blocked)))))
         (fm-log-end (cond ((null blocked) "exported") ((> written 0) "partial") (T "blocked"))
           (list (cons "floors" (length models)) (cons "written" written) (cons "blocked" (length blocked)))))
      )
      (setvar "CMDECHO" oldEcho)
    )
    (princ "\nFloorModel modules are not loaded.")
  )
  (princ)
)

(defun c:FMDEBUG ()
  (if (not *fm-loaded*) (setq *fm-loaded* (fm-load-modules)))
  (if *fm-loaded* (fm-log-debug-cmd) (princ "\nFloorModel modules are not loaded."))
  (princ))

(if *fm-loaded* (princ "\nFloorModel loaded. Commands: FMLAYERS, FMCONFIG, FMROLE, FMCHECK, FMEXPORT, FMDEBUG"))
(princ)
