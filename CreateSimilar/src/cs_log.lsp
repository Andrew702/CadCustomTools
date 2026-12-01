;;; ==========================================================================
;;; CreateSimilar/src/cs_log.lsp - CreateSimilar wrapper over the shared logger (common/ct_log.lsp)
;;; Command: CSDEBUG
;;; Log file: CreateSimilar/logs/createsimilar_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "CreateSimilar" "cs" "createsimilar" "CS" *cs-root-dir*)

(defun cs-log-bool   (v)   (ct-log-bool v))
(defun cs-log-handle (ent) (ct-log-handle ent))

(defun cs-log-begin (cmdName dataAlist)
  (ct-log-begin "CreateSimilar" cmdName
    (append
      (list
        (cons "pickfirst"  (getvar "PICKFIRST"))
        (cons "clayer"     (getvar "CLAYER"))
        (cons "cecolor"    (getvar "CECOLOR"))
        (cons "xdata_mode" (cs-get-xdata-mode))
      )
      dataAlist
    )
  )
)

(defun cs-log-event (level eventName dataAlist) (ct-log-event "CreateSimilar" level eventName dataAlist))
(defun cs-log-end   (outcome dataAlist)         (ct-log-end   "CreateSimilar" outcome dataAlist))
(defun cs-log-error (msg)                       (ct-log-error "CreateSimilar" msg))
(defun cs-log-debug-cmd ()                      (ct-log-debug-cmd "CreateSimilar"))

(princ)
