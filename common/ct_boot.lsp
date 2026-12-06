;;; ==========================================================================
;;; common/ct_boot.lsp - Loads the shared ct- runtime for every tool
;;; ==========================================================================
;;; Each <Tool>/<Tool>.lsp finds this folder, loads this file, then calls
;;; (ct-load-common dir) before loading its own src/ modules. Loading it again
;;; from a second tool only redefines the same functions; the logger registry
;;; (*ct-log-reg*) and other state survive reloads.

(setq *ct-modules* '("ct_log.lsp"
                     "ct_math.lsp"
                     "ct_state.lsp"
                     "ct_cad.lsp"
                     "ct_dialog.lsp"
                     "ct_export.lsp"
                     "ct_pipe.lsp"
                     "ct_rtypes.lsp"
                     "ct_bndry.lsp"
                     "ct_room.lsp"))

;; Load every shared module from dir (with trailing slash). Returns T if all loaded.
(defun ct-load-common (dir / ok m p)
  (setq ok T)
  (foreach m *ct-modules*
    (setq p (strcat dir m))
    (if (findfile p)
      (load p)
      (progn
        (princ (strcat "\nError: Missing shared module: " p))
        (setq ok nil)
      )
    )
  )
  (setq *ct-root-dir* dir
        *ct-loaded*   ok)
)

(princ)
