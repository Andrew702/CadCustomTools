;;; ==========================================================================
;;; SimpleDistribution/src/sd_log.lsp - SimpleDistribution wrapper over the shared logger (common/ct_log.lsp)
;;; Command: SDDEBUG
;;; Log file: SimpleDistribution/logs/simpledistribution_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "SimpleDistribution" "sd" "simpledistribution" "SDIST" *sd-root-dir*)

(defun sd-log-bool   (v)   (ct-log-bool v))
(defun sd-log-handle (ent) (ct-log-handle ent))

(defun sd-log-begin (cmdName dataAlist)
  (ct-log-begin "SimpleDistribution" cmdName
    (append
      (list
        (cons "cmdecho" (getvar "CMDECHO"))
      )
      dataAlist
    )
  )
)

(defun sd-log-event (level eventName dataAlist) (ct-log-event "SimpleDistribution" level eventName dataAlist))
(defun sd-log-end   (outcome dataAlist)         (ct-log-end   "SimpleDistribution" outcome dataAlist))
(defun sd-log-error (msg)                       (ct-log-error "SimpleDistribution" msg))
(defun sd-log-debug-cmd ()                      (ct-log-debug-cmd "SimpleDistribution"))

(princ)
