;;; ==========================================================================
;;; DwgClean.lsp - Entry Point & Module Loader for DwgClean (ZWCAD)
;;; Commands: DWGCLEAN, DCLEXPORT, DCLDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun dcl-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun dcl-resolve-root-dir (/ p)
  (cond
    ((and *dcl-root-dir* (findfile (strcat *dcl-root-dir* "src/dcl_csv.lsp")))
     *dcl-root-dir*
    )
    ((setq p (findfile "DwgClean.lsp"))
     (dcl-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "DwgClean/DwgClean.lsp"))
     (dcl-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/dcl_csv.lsp"))
     (dcl-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/dcl_csv.lsp"))
     (dcl-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate DwgClean.lsp (add folder to Support Path to skip)" "DwgClean.lsp" "lsp" 0))
     (dcl-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun dcl-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *dcl-root-dir*
    (setq parent (vl-filename-directory
                   (substr *dcl-root-dir* 1 (1- (strlen *dcl-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (dcl-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun dcl-load-common (/ dir)
  (setq dir (dcl-resolve-common-dir))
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

(defun dcl-load-modules (/ modules ok modPath)
  (setq *dcl-root-dir* (dcl-resolve-root-dir))
  (if (null *dcl-root-dir*)
    (progn
      (princ "\nError: Could not locate DwgClean src/ modules.")
      nil
    )
    (progn
      (setq ok (dcl-load-common))
      (setq modules '("src/dcl_log.lsp"
                      "src/dcl_csv.lsp"
                      "src/dcl_blkcmp.lsp"
                      "src/dcl_flags.lsp"
                      "src/dcl_scan.lsp"
                      "src/dcl_apply.lsp"
                      "src/dcl_svg.lsp"
                      "src/dcl_export.lsp"
                      "src/dcl_dialog.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *dcl-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if dcl-log-event
        (dcl-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir" *dcl-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"       (dcl-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *dcl-loaded* (dcl-load-modules))

;; --------------------------------------------------------------------------
;; Commands
;; --------------------------------------------------------------------------

(defun dcl-cancel-msg-p (msg)
  (or (null msg) (wcmatch (strcase msg) "*BREAK*,*CANCEL*,*EXIT*"))
)

;; Standards file + rows: (std rows errs); std nil when there is none
(defun dcl-load-standard (/ std ld)
  (setq std (dcl-std-path))
  (if std
    (progn (setq ld (dcl-std-load (car std))) (list std (car ld) (cadr ld)))
    (list nil nil nil))
)

;; Counts of a plan for the log
(defun dcl-plan-counts (plan)
  (list (cons "moves" (length (cdr (assoc "moves" plan))))
        (cons "layers_mapped" (length (vl-remove-if-not '(lambda (l) (= (nth 2 l) "map")) (cdr (assoc "layers" plan)))))
        (cons "layers_mixed" (length (vl-remove-if-not '(lambda (l) (nth 4 l)) (cdr (assoc "layers" plan)))))
        (cons "layers_unmapped" (length (vl-remove-if-not '(lambda (l) (= (nth 2 l) "none")) (cdr (assoc "layers" plan)))))
        (cons "block_ops" (length (cdr (assoc "blocks" plan))))
        (cons "lost_values" (length (cdr (assoc "lost" plan)))))
)

;; DWGCLEAN: scan, preview, apply (one U undoes it)
(defun c:DWGCLEAN (/ *error* oldEcho ld std rows errs acts plan ui res)
  (defun *error* (msg)
    (if *dcl-lock-states* (dcl-relock))
    (ct-undo-end)
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if (dcl-cancel-msg-p msg)
      (dcl-log-end "cancelled" nil)
      (progn (dcl-log-error msg) (princ (strcat "\nError: " msg))))
    (princ)
  )
  (if (not *dcl-loaded*)
    (princ "\nDwgClean could not start because required modules failed to load.")
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (dcl-log-begin "DWGCLEAN" nil)
      (setq ld (dcl-load-standard) std (car ld) rows (cadr ld) errs (caddr ld))
      (setq acts (dcl-actions-load (dcl-actions-path))
            errs (append errs (cadr acts)))
      (dcl-log-event (if errs "WARN" "INFO") "dcl_standard"
        (list (cons "path" (if std (car std) "")) (cons "source" (if std (cdr std) "none"))
              (cons "rows" (length rows)) (cons "actions" (length (car acts))) (cons "errors" errs)))
      (cond
        ((and (null std) (null (car acts)))
         (princ (strcat "\nDwgClean: no standard. Put standards.csv in the DwgClean folder or "
                        "dwgclean.csv next to the drawing (or an actions file from Claude)."))
         (dcl-log-end "no_standard" nil))
        (T
         (princ "\nDwgClean: reading the drawing...")
         (setq plan (dcl-scan rows (car acts)))
         (dcl-log-event "INFO" "dcl_scan" (dcl-plan-counts plan))
         (setq ui (dcl-dialog plan errs std))
         (if (/= (car ui) 1)
           (progn (princ "\nDwgClean: cancelled, nothing changed.") (dcl-log-end "cancelled" nil))
           (progn
             (setvar "CMDECHO" 0)
             (ct-undo-begin)
             (setq res (dcl-apply plan rows (cadr ui) (caddr ui)))
             (ct-undo-end)
             (setvar "CMDECHO" oldEcho)
             (foreach a (cdr (assoc "lost" plan))
               (dcl-log-event "WARN" "dcl_lost_value"
                 (list (cons "handle" (car a)) (cons "block" (cadr a)) (cons "tag" (caddr a)) (cons "value" (cadddr a)))))
             (dcl-log-event (if (cdr (assoc "problems" res)) "WARN" "INFO") "dcl_apply"
               (append (list (cons "ticked" (cadr ui)) (cons "bylayer_on" (dcl-log-bool (caddr ui)))) res))
             (princ (strcat "\nDwgClean: " (itoa (cdr (assoc "moved" res))) " object(s) moved, "
                            (itoa (cdr (assoc "layers_renamed" res))) " layer(s) renamed, "
                            (itoa (cdr (assoc "layers_deleted" res))) " merged away, "
                            (itoa (cdr (assoc "blocks_renamed" res))) " block(s) renamed, "
                            (itoa (cdr (assoc "inserts_redirected" res))) " insert(s) redirected, "
                            (itoa (cdr (assoc "blocks_deleted" res))) " block(s) removed. U undoes it all."))
             (foreach p (cdr (assoc "problems" res)) (princ (strcat "\n  ! " p)))
             (if (assoc "error" res)
               (progn
                 (princ (strcat "\nDwgClean stopped: " (cdr (assoc "error" res))
                                "\nLayer locks are back; type U to undo the part already done."))
                 (dcl-log-end "failed" (list (cons "reason" (cdr (assoc "error" res))))))
               (dcl-log-end "applied" (list (cons "problems" (length (cdr (assoc "problems" res)))))))))))
      (princ)))
)

;; DCLEXPORT: per-layer profiles and pictures for Claude (files only)
(defun c:DCLEXPORT (/ *error* ld std res)
  (defun *error* (msg)
    (setq *dcl-def-cache* nil *dcl-def-caching* nil)
    (if (dcl-cancel-msg-p msg)
      (dcl-log-end "cancelled" nil)
      (progn (dcl-log-error msg) (princ (strcat "\nError: " msg))))
    (princ)
  )
  (if (not *dcl-loaded*)
    (princ "\nDwgClean could not start because required modules failed to load.")
    (progn
      (dcl-log-begin "DCLEXPORT" nil)
      (setq ld (dcl-load-standard) std (car ld))
      (princ "\nDwgClean: exporting layer profiles and pictures...")
      (setq res (dcl-export (cadr ld) (caddr ld) std))
      (if (= (type res) 'STR)
        (progn (princ (strcat "\nDwgClean: " res)) (dcl-log-end "failed" (list (cons "reason" res))))
        (progn
          (dcl-log-event "INFO" "dcl_export"
            (list (cons "folder" (car res)) (cons "layers" (cadr res)) (cons "objects" (caddr res))
                  (cons "ms" (cadddr res))))
          (princ (strcat "\nDwgClean: " (itoa (cadr res)) " layer(s), " (itoa (caddr res))
                         " object(s) exported to " (car res) "  (open viewer.html)"))
          (dcl-log-end "exported" nil)))
      (princ)))
)

(defun c:DCLDEBUG () (dcl-log-debug-cmd) (princ))

(princ)
