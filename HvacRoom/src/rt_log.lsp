;;; ==========================================================================
;;; HvacRoom/src/rt_log.lsp - HvacRoom wrapper over the shared logger (common/ct_log.lsp)
;;; Command: RTDEBUG
;;; Log file: HvacRoom/logs/hvacroom_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "HvacRoom" "rt" "hvacroom" "HVACROOM" *rt-root-dir*)

(defun rt-log-bool   (v)   (ct-log-bool v))
(defun rt-log-handle (ent) (ct-log-handle ent))

(defun rt-log-begin (cmdName dataAlist)
  (ct-log-begin "HvacRoom" cmdName
    (append
      (list
        (cons "clayer"   (getvar "CLAYER"))
        (cons "textsize" (getvar "TEXTSIZE"))
        (cons "insunits" (getvar "INSUNITS"))
      )
      dataAlist
    )
  )
)

(defun rt-log-event (level eventName dataAlist) (ct-log-event "HvacRoom" level eventName dataAlist))
(defun rt-log-end   (outcome dataAlist)         (ct-log-end   "HvacRoom" outcome dataAlist))
(defun rt-log-error (msg)                       (ct-log-error "HvacRoom" msg))
(defun rt-log-debug-cmd ()                      (ct-log-debug-cmd "HvacRoom"))

(princ)
