;;; ==========================================================================
;;; XrefLock/src/xlk_log.lsp - XrefLock wrapper over the shared logger (common/ct_log.lsp)
;;; Command: XLKDEBUG
;;; Log file: XrefLock/logs/xreflock_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "XrefLock" "xlk" "xreflock" "XREFLOCK" *xlk-root-dir*)

(defun xlk-log-bool (v) (ct-log-bool v))

;; Current PREVIEWFILTER value, or nil if this ZWCAD build lacks the sysvar.
(defun xlk-log-previewfilter (/ v)
  (setq v (vl-catch-all-apply 'getvar '("PREVIEWFILTER")))
  (if (and (not (vl-catch-all-error-p v)) (numberp v)) v nil)
)

(defun xlk-log-begin (cmdName dataAlist)
  (ct-log-begin "XrefLock" cmdName
    (append
      (list
        (cons "pickfirst"     (getvar "PICKFIRST"))
        (cons "active"        (ct-log-bool *xlk-active*))
        (cons "previewfilter" (xlk-log-previewfilter))
      )
      dataAlist
    )
  )
)

(defun xlk-log-event (level eventName dataAlist) (ct-log-event "XrefLock" level eventName dataAlist))
(defun xlk-log-end   (outcome dataAlist)         (ct-log-end   "XrefLock" outcome dataAlist))
(defun xlk-log-error (msg)                       (ct-log-error "XrefLock" msg))
(defun xlk-log-reactor-event (level eventName dataAlist)
  (ct-log-reactor-event "XrefLock" level eventName dataAlist))
(defun xlk-log-debug-cmd ()                      (ct-log-debug-cmd "XrefLock"))

(princ)
