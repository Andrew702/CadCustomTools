;;; ==========================================================================
;;; FireSprinkler/src/ff_log.lsp - FireSprinkler wrapper over the shared logger (common/ct_log.lsp)
;;; Command: FFDEBUG
;;; Log file: FireSprinkler/logs/firesprinkler_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "FireSprinkler" "ff" "firesprinkler" "FFSPRINKLER" *ff-root-dir*)

(defun ff-log-bool   (v)   (ct-log-bool v))
(defun ff-log-handle (ent) (ct-log-handle ent))

(defun ff-log-begin (cmdName dataAlist)
  (ct-log-begin "FireSprinkler" cmdName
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

(defun ff-log-event (level eventName dataAlist) (ct-log-event "FireSprinkler" level eventName dataAlist))
(defun ff-log-end   (outcome dataAlist)         (ct-log-end   "FireSprinkler" outcome dataAlist))
(defun ff-log-error (msg)                       (ct-log-error "FireSprinkler" msg))
(defun ff-log-debug-cmd ()                      (ct-log-debug-cmd "FireSprinkler"))

(princ)
