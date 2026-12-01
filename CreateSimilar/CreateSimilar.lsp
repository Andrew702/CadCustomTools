;;; ==========================================================================
;;; CreateSimilar.lsp - Entry Point & Module Loader for CreateSimilar (ZWCAD)
;;; Revit-style "Create Similar": pick an object, its draw command starts and
;;; every new object gets the source's properties.
;;; Commands: CS, CREATESIMILAR, CSSETTINGS, CSDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun cs-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun cs-resolve-root-dir (/ p)
  (cond
    ((and *cs-root-dir* (findfile (strcat *cs-root-dir* "src/cs_map.lsp")))
     *cs-root-dir*
    )
    ((setq p (findfile "CreateSimilar.lsp"))
     (cs-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "CreateSimilar/CreateSimilar.lsp"))
     (cs-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/cs_map.lsp"))
     (cs-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/cs_map.lsp"))
     (cs-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate CreateSimilar.lsp (add folder to Support Path to skip)" "CreateSimilar.lsp" "lsp" 0))
     (cs-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun cs-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *cs-root-dir*
    (setq parent (vl-filename-directory
                   (substr *cs-root-dir* 1 (1- (strlen *cs-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (cs-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun cs-load-common (/ dir)
  (setq dir (cs-resolve-common-dir))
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

(defun cs-load-modules (/ modules ok modPath)
  (setq *cs-root-dir* (cs-resolve-root-dir))
  (if (null *cs-root-dir*)
    (progn
      (princ "\nError: Could not locate CreateSimilar src/ modules.")
      nil
    )
    (progn
      (setq ok (cs-load-common))
      (setq modules '("src/cs_log.lsp"
                      "src/cs_settings.lsp"
                      "src/cs_sysvar.lsp"
                      "src/cs_types.lsp"
                      "src/cs_map.lsp"
                      "src/cs_apply.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *cs-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if cs-log-event
        (cs-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir"   *cs-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"         (cs-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *cs-loaded* (cs-load-modules))

;; --------------------------------------------------------------------------
;; Helpers
;; --------------------------------------------------------------------------

;; Source object: a single pickfirst object, else entsel (retries on a miss).
;; Clears pickfirst so the started command doesn't act on it.
;; Returns (ename "pickfirst"|"prompt") or nil.
(defun cs-pick-source (/ ss ent how sel done)
  (setq ss (ssget "_I"))
  (if (and ss (= (sslength ss) 1))
    (setq ent (ssname ss 0)
          how "pickfirst"
    )
  )
  (sssetfirst nil nil)
  (setvar "ERRNO" 0)
  (while (and (null ent) (not done))
    (setq sel (entsel "\nSelect object to create similar: "))
    (cond
      (sel (setq ent (car sel) how "prompt"))
      ((= (getvar "ERRNO") 7)
       (princ "\nNothing found, try again.")
       (setvar "ERRNO" 0))
      (T (setq done T))
    )
  )
  (if ent (list ent how))
)

;; Unlocks the source's layer for the run. Returns the VLA layer to relock, or nil.
(defun cs-unlock-layer (layName / lay)
  (setq lay (vl-catch-all-apply 'vla-item
              (list (vla-get-Layers (vla-get-ActiveDocument (vlax-get-acad-object)))
                    layName)))
  (if (and (not (vl-catch-all-error-p lay))
           (= (vla-get-Lock lay) :vlax-true)
           (not (vl-catch-all-error-p (vl-catch-all-apply 'vla-put-Lock (list lay :vlax-false)))))
    lay
  )
)

(defun cs-cleanup (saved relockLay)
  (ct-undo-end)
  (if saved (cs-sysvar-restore saved))
  (if relockLay (vl-catch-all-apply 'vla-put-Lock (list relockLay :vlax-true)))
)

;; One placement pass: start the command (or COPY), then hand every prompt to
;; the user until the command ends.
(defun cs-run-pass (spec src)
  (cond
    ((= (cs-spec-get spec "kind") "copy") (command "_.COPY" src ""))
    ((cs-spec-get spec "run") (apply (cs-spec-get spec "run") (list spec src)))
    (T (command (cs-spec-get spec "cmd")))
  )
  ;; bit 1 only: bits 4 (script) / 8 (dialog) can stay set and would loop forever
  (while (= 1 (logand 1 (getvar "CMDACTIVE")))
    (command pause)
  )
)

;; Post-apply + log for the entities a pass created. Returns their count.
(defun cs-finish-pass (src spec marker mode pass cancelled errMsg / ents applyLog)
  (setq ents (cs-new-ents marker))
  (if ents (setq applyLog (cs-apply-pass src spec ents mode)))
  (ct-undo-end)
  (cs-log-event "INFO" "CS_CREATE"
    (list
      (cons "pass"      pass)
      (cons "count"     (length ents))
      (cons "handles"   (mapcar 'cs-log-handle ents))
      (cons "cancelled" (cs-log-bool cancelled))
      (cons "error"     (if errMsg errMsg ""))
    )
  )
  (if ents
    (cs-log-event (if (cdr (assoc "failed" applyLog)) "WARN" "INFO") "CS_APPLY"
      (append (list (cons "pass" pass) (cons "kind" (cs-spec-get spec "kind")))
              applyLog))
  )
  (length ents)
)

;; --------------------------------------------------------------------------
;; Core Command Runner
;; --------------------------------------------------------------------------

(defun cs-run (cmdName / *error* saved relockLay picked src ed spec kind label mode
                         presetRes passes total more marker inPass wasInPass r cancelled errMsg n)
  (defun *error* (msg)
    ;; Esc inside a pass is normally caught by vl-catch-all-apply; if it
    ;; isn't, still finish the objects that pass already made.
    (setq wasInPass inPass)
    (if inPass
      (progn
        (repeat 3 (if (= 1 (logand 1 (getvar "CMDACTIVE"))) (command)))
        (setq inPass nil
              n      (vl-catch-all-apply 'cs-finish-pass (list src spec marker mode passes T msg)))
        (if (= (type n) 'INT) (setq total (+ total n)))
      )
    )
    (cs-cleanup saved relockLay)
    (if cs-log-error
      (cond
        ((and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
         (cs-log-error msg))
        (wasInPass
         ;; Esc that escaped vl-catch-all-apply: same RUN_END as the normal path
         (princ (strcat "\nCreateSimilar: " (itoa total) " object(s) created."))
         (cs-log-end (if (> total 0) "done" "no_objects")
           (list
             (cons "kind"          kind)
             (cons "passes"        passes)
             (cons "created_count" total)
             (cons "clayer_after"  (getvar "CLAYER"))
           )
         ))
        (T
         (cs-log-end "cancelled" (list (cons "passes" passes) (cons "clayer_after" (getvar "CLAYER")))))
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not *cs-loaded*)
    (setq *cs-loaded* (cs-load-modules))
  )

  (if (not *cs-loaded*)
    (princ "\nCreateSimilar could not start because required modules failed to load.")
    (progn
      (cs-log-begin cmdName nil)
      (setq saved  (cs-sysvar-save *cs-sysvars*)
            passes 0
            total  0
      )
      (setvar "CMDECHO" 0)
      (setq picked (cs-pick-source))
      (if (null picked)
        (progn
          (princ "\nCreateSimilar: nothing selected.")
          (cs-cleanup saved nil)
          (cs-log-end "no_selection" (list (cons "clayer_after" (getvar "CLAYER"))))
        )
        (progn
          (setq src   (car picked)
                ed    (entget src)
                spec  (cs-map-source ed)
                kind  (cs-spec-get spec "kind")
                label (cs-spec-get spec "label")
                mode  (cs-get-xdata-mode)
          )
          (setq relockLay (cs-unlock-layer (cdr (assoc 8 ed))))
          (cs-log-event "INFO" "CS_SOURCE"
            (list
              (cons "handle"       (cs-log-handle src))
              (cons "type"         (cdr (assoc 0 ed)))
              (cons "label"        label)
              (cons "kind"         kind)
              (cons "cmd"          (cs-spec-get spec "cmd"))
              (cons "source"       (cadr picked))
              (cons "layer"        (cdr (assoc 8 ed)))
              (cons "layer_locked" (cs-log-bool relockLay))
              (cons "xdata_mode"   mode)
            )
          )
          (cond
            ((= kind "skip")
              ;; confirmed by Andrew: e.g. gradient hatches create nothing (no COPY)
              (princ (strcat "\nCS: " label " is not supported; nothing created."))
              (cs-log-event "INFO" "CS_SKIPPED"
                (list
                  (cons "handle" (cs-log-handle src))
                  (cons "label"  label)
                  (cons "reason" (cs-spec-get spec "reason"))
                )
              )
            )
            ((= kind "copy")
              (princ (strcat "\nCS: " label
                             (if (= (cs-spec-get spec "reason") "planned")
                               " is not supported yet; using COPY."
                               " has no draw command; using COPY.")))
              (cs-log-event "INFO" "CS_FALLBACK_COPY"
                (list
                  (cons "handle" (cs-log-handle src))
                  (cons "label"  label)
                  (cons "reason" (cs-spec-get spec "reason"))
                )
              )
            )
            (T
              (setq presetRes (cs-sysvar-apply-presets
                                (append (cs-general-presets ed) (cs-spec-get spec "presets"))))
              (cs-log-event (if (cadr presetRes) "WARN" "INFO") "CS_PRESET"
                (list
                  (cons "set"    (car presetRes))
                  (cons "failed" (cadr presetRes))
                )
              )
              (princ (strcat "\nCS: creating " label " like the source. Esc to finish."))
            )
          )

          ;; Prompts must be visible while the user places objects.
          (setvar "CMDECHO" 1)
          (setq more (/= kind "skip"))
          (while more
            (setq passes  (1+ passes)
                  errMsg  nil
            )
            (ct-undo-begin)
            (setq marker (entlast)
                  inPass T
            )
            (setq r (vl-catch-all-apply 'cs-run-pass (list spec src)))
            (setq cancelled (vl-catch-all-error-p r))
            (if cancelled
              (progn
                (setq errMsg (vl-catch-all-error-message r))
                ;; (command) with no arguments cancels; bounded in case it can't
                (repeat 3 (if (= 1 (logand 1 (getvar "CMDACTIVE"))) (command)))
              )
            )
            (setq inPass nil
                  n      (cs-finish-pass src spec marker mode passes cancelled errMsg)
                  total  (+ total n)
            )
            (if (or cancelled (= n 0))
              (setq more nil)
            )
          )

          (cs-cleanup saved relockLay)
          (princ (strcat "\nCreateSimilar: " (itoa total) " object(s) created."))
          (cs-log-end (cond ((= kind "skip") "skipped") ((> total 0) "done") (T "no_objects"))
            (list
              (cons "kind"          kind)
              (cons "passes"        passes)
              (cons "created_count" total)
              (cons "clayer_after"  (getvar "CLAYER"))
            )
          )
        )
      )
    )
  )
  (princ)
)

(defun cs-settings-run (/ *error*)
  (defun *error* (msg)
    (if cs-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (cs-log-error msg)
        (cs-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not *cs-loaded*)
    (setq *cs-loaded* (cs-load-modules))
  )
  (if *cs-loaded*
    (progn
      (cs-log-begin "CSSETTINGS" nil)
      (cs-log-end "saved" (list (cons "xdata_mode" (cs-settings-prompt))))
    )
    (princ "\nCreateSimilar modules are not loaded.")
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMANDS: CS, CREATESIMILAR, CSSETTINGS, CSDEBUG
;; --------------------------------------------------------------------------

(defun c:CREATESIMILAR () (cs-run "CREATESIMILAR"))
(defun c:CS () (cs-run "CS"))
(defun c:CSSETTINGS () (cs-settings-run))

(defun c:CSDEBUG ()
  (if (not *cs-loaded*)
    (setq *cs-loaded* (cs-load-modules))
  )
  (if *cs-loaded*
    (cs-log-debug-cmd)
    (princ "\nCreateSimilar modules are not loaded.")
  )
  (princ)
)

(if *cs-loaded*
  (princ "\nCreateSimilar loaded. Commands: CS, CREATESIMILAR, CSSETTINGS, CSDEBUG")
)
(princ)
