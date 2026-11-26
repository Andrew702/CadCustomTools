;;; ==========================================================================
;;; SmartFilter/src/sf_log.lsp - SmartFilter wrapper over the shared logger (common/ct_log.lsp)
;;; Command: SFDEBUG
;;; Log file: SmartFilter/logs/smartfilter_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "SmartFilter" "sf" "smartfilter" "SMARTFILTER" *sf-root-dir*)

(defun sf-log-bool   (v)   (ct-log-bool v))
(defun sf-log-handle (ent) (ct-log-handle ent))

(defun sf-log-begin (cmdName dataAlist)
  (ct-log-begin "SmartFilter" cmdName
    (append
      (list
        (cons "pickfirst" (getvar "PICKFIRST"))
        (cons "by_layer"  (ct-log-bool (= *sf-by-layer* "1")))
      )
      dataAlist
    )
  )
)

(defun sf-log-event (level eventName dataAlist) (ct-log-event "SmartFilter" level eventName dataAlist))
(defun sf-log-end   (outcome dataAlist)         (ct-log-end   "SmartFilter" outcome dataAlist))
(defun sf-log-error (msg)                       (ct-log-error "SmartFilter" msg))
(defun sf-log-debug-cmd ()                      (ct-log-debug-cmd "SmartFilter"))

(princ)
