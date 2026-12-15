;;; ==========================================================================
;;; XrefLock.lsp - Entry Point & Module Loader (ZWCAD)
;;; Commands: XREFLOCK, XRL, XREFLOCKON, XREFLOCKOFF, REFLOCK, RFL, REFLOCKON, REFLOCKOFF, XLKDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun xlk-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun xlk-resolve-root-dir (/ p)
  (cond
    ((and *xlk-root-dir* (findfile (strcat *xlk-root-dir* "src/xlk_core.lsp")))
     *xlk-root-dir*
    )
    ((setq p (findfile "XrefLock.lsp"))
     (xlk-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "XrefLock/XrefLock.lsp"))
     (xlk-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/xlk_core.lsp"))
     (xlk-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/xlk_core.lsp"))
     (xlk-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate XrefLock.lsp (add folder to Support Path to skip)" "XrefLock.lsp" "lsp" 0))
     (xlk-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun xlk-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *xlk-root-dir*
    (setq parent (vl-filename-directory
                   (substr *xlk-root-dir* 1 (1- (strlen *xlk-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (xlk-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun xlk-load-common (/ dir)
  (setq dir (xlk-resolve-common-dir))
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

(defun xlk-load-modules (/ modules ok modPath)
  (setq *xlk-root-dir* (xlk-resolve-root-dir))
  (if (null *xlk-root-dir*)
    (progn
      (princ "\nError: Could not locate XrefLock src/ modules.")
      nil
    )
    (progn
      (setq ok (xlk-load-common))
      (setq modules '("src/xlk_log.lsp"
                      "src/xlk_core.lsp"
                      "src/xlk_refedit.lsp"
                      "src/xlk_reactor.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *xlk-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if xlk-log-event
        (xlk-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir"   *xlk-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"         (xlk-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *xlk-loaded* (xlk-load-modules))

;; Automatically install background reactor and apply initial state on load
(if *xlk-loaded*
  (progn
    (xlk-install-reactors)
    (xlk-set-active *xlk-active*)
  )
)

;; --------------------------------------------------------------------------
;; Command Helpers
;; --------------------------------------------------------------------------

(defun xlk-ensure-ready ()
  (if (not *xlk-loaded*)
    (progn
      (setq *xlk-loaded* (xlk-load-modules))
      (if *xlk-loaded*
        (xlk-install-reactors)
      )
    )
  )
  *xlk-loaded*
)

(defun xlk-print-status ()
  (princ
    (if *xlk-active*
      "\nXrefLock: LOCKED (Xrefs unselectable; hover preview disabled)."
      "\nXrefLock: UNLOCKED (Xrefs selectable)."
    )
  )
)

(defun xlk-run-set (mode / *error* activeBefore logged)
  (defun *error* (msg)
    (setq *xlk-filtering* nil)
    ;; Only close a run this call opened, never the previous run_id
    (if (and logged xlk-log-error)
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (xlk-log-error msg)
        (xlk-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not (xlk-ensure-ready))
    (princ "\nXrefLock could not start because required modules failed to load.")
    (progn
      (setq activeBefore *xlk-active*)
      (xlk-log-begin
        (cond ((= mode 'ON) "XREFLOCKON") ((= mode 'OFF) "XREFLOCKOFF") (T "XREFLOCK"))
        (list (cons "mode" (vl-symbol-name mode)))
      )
      (setq logged T)
      (cond
        ((= mode 'TOGGLE) (xlk-set-active (not *xlk-active*)))
        ((= mode 'ON)     (xlk-set-active T))
        ((= mode 'OFF)    (xlk-set-active nil))
      )
      (xlk-print-status)
      (xlk-log-end "done"
        (list
          (cons "active_before"        (xlk-log-bool activeBefore))
          (cons "active_after"         (xlk-log-bool *xlk-active*))
          (cons "previewfilter_after"  (xlk-log-previewfilter))
          (cons "saved_pf_state"       (if *xlk-saved-pf-state* (vl-symbol-name *xlk-saved-pf-state*) nil))
        )
      )
    )
  )
  (princ)
)

(defun xlk-re-print-status ()
  (princ
    (if *xlk-re-active*
      "\nRefLock: ON (during REFEDIT only the objects being edited can be selected)."
      "\nRefLock: OFF (during REFEDIT every object can be selected)."
    )
  )
)

;; REFLOCK / REFLOCKON / REFLOCKOFF: the REFEDIT working-set lock toggle.
(defun xlk-re-run-set (mode / *error* activeBefore logged)
  (defun *error* (msg)
    (setq *xlk-filtering* nil)
    (if (and logged xlk-log-error)
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (xlk-log-error msg)
        (xlk-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not (xlk-ensure-ready))
    (princ "\nRefLock could not start because required modules failed to load.")
    (progn
      (setq activeBefore *xlk-re-active*)
      (xlk-log-begin
        (cond ((= mode 'ON) "REFLOCKON") ((= mode 'OFF) "REFLOCKOFF") (T "REFLOCK"))
        (list
          (cons "mode"    (vl-symbol-name mode))
          (cons "reflock" (xlk-log-bool *xlk-re-active*))
          (cons "refedit" (xlk-re-state-name))
        )
      )
      (setq logged T)
      (cond
        ((= mode 'TOGGLE) (xlk-re-set-active (not *xlk-re-active*)))
        ((= mode 'ON)     (xlk-re-set-active T))
        ((= mode 'OFF)    (xlk-re-set-active nil))
      )
      (xlk-re-print-status)
      (xlk-log-end "done"
        (list
          (cons "reflock_before" (xlk-log-bool activeBefore))
          (cons "reflock_after"  (xlk-log-bool *xlk-re-active*))
          (cons "refedit"        (xlk-re-state-name))
          (cons "mark"           *xlk-re-mark*)
        )
      )
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMANDS: XREFLOCK, XRL, XREFLOCKON, XREFLOCKOFF,
;;           REFLOCK, RFL, REFLOCKON, REFLOCKOFF, XLKDEBUG
;; --------------------------------------------------------------------------

(defun c:XREFLOCK () (xlk-run-set 'TOGGLE))
(defun c:XRL () (xlk-run-set 'TOGGLE))
(defun c:XREFLOCKON () (xlk-run-set 'ON))
(defun c:XREFLOCKOFF () (xlk-run-set 'OFF))
(defun c:REFLOCK () (xlk-re-run-set 'TOGGLE))
(defun c:RFL () (xlk-re-run-set 'TOGGLE))
(defun c:REFLOCKON () (xlk-re-run-set 'ON))
(defun c:REFLOCKOFF () (xlk-re-run-set 'OFF))

;; Toggle / inspect the XrefLock debug logger (XrefLock/logs/xreflock_YYYYMMDD.jsonl)
(defun c:XLKDEBUG ()
  (if (xlk-ensure-ready)
    (xlk-log-debug-cmd)
    (princ "\nXrefLock modules are not loaded.")
  )
  (princ)
)

(if *xlk-loaded*
  (princ
    (strcat
      "\nXrefLock loaded (Xref selection: "
      (if *xlk-active* "LOCKED" "UNLOCKED")
      "; RefLock: "
      (if *xlk-re-active* "ON" "OFF")
      "). Commands: XREFLOCK (XRL), XREFLOCKON, XREFLOCKOFF, REFLOCK (RFL), REFLOCKON, REFLOCKOFF, XLKDEBUG."
    )
  )
)
(princ)
