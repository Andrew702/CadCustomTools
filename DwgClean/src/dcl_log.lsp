;;; ==========================================================================
;;; DwgClean/src/dcl_log.lsp - DwgClean wrapper over the shared logger (common/ct_log.lsp)
;;; Command: DCLDEBUG
;;; Log file: DwgClean/logs/dwgclean_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "DwgClean" "dcl" "dwgclean" "DWGCLEAN" *dcl-root-dir*)

(defun dcl-log-bool   (v)   (ct-log-bool v))
(defun dcl-log-handle (ent) (ct-log-handle ent))

(defun dcl-log-begin (cmdName dataAlist)
  (ct-log-begin "DwgClean" cmdName
    (append
      (list
        (cons "dwg" (getvar "DWGNAME"))
        (cons "insunits" (getvar "INSUNITS"))
      )
      dataAlist
    )
  )
)

(defun dcl-log-event (level eventName dataAlist) (ct-log-event "DwgClean" level eventName dataAlist))
(defun dcl-log-end   (outcome dataAlist)         (ct-log-end   "DwgClean" outcome dataAlist))
(defun dcl-log-error (msg)                       (ct-log-error "DwgClean" msg))
(defun dcl-log-debug-cmd ()                      (ct-log-debug-cmd "DwgClean"))

(princ)
