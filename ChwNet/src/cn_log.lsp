;;; ==========================================================================
;;; ChwNet/src/cn_log.lsp - ChwNet wrapper over the shared logger (common/ct_log.lsp)
;;; Command: CNDEBUG
;;; Log file: ChwNet/logs/chwnet_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "ChwNet" "cn" "chwnet" "CHWNET" *cn-root-dir*)

(defun cn-log-bool   (v)   (ct-log-bool v))
(defun cn-log-handle (ent) (ct-log-handle ent))

(defun cn-log-begin (cmdName dataAlist)
  (ct-log-begin "ChwNet" cmdName
    (append
      (list
        (cons "clayer"   (getvar "CLAYER"))
        (cons "insunits" (getvar "INSUNITS"))
      )
      dataAlist
    )
  )
)

(defun cn-log-event (level eventName dataAlist) (ct-log-event "ChwNet" level eventName dataAlist))
(defun cn-log-end   (outcome dataAlist)         (ct-log-end   "ChwNet" outcome dataAlist))
(defun cn-log-error (msg)                       (ct-log-error "ChwNet" msg))
(defun cn-log-debug-cmd ()                      (ct-log-debug-cmd "ChwNet"))

(princ)
