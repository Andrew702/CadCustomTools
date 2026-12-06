;;; ==========================================================================
;;; Rooms/src/rm_log.lsp - Rooms wrapper over the shared logger (common/ct_log.lsp)
;;; Command: RMDEBUG
;;; Log file: Rooms/logs/rooms_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "Rooms" "rm" "rooms" "ROOMS" *rm-root-dir*)

(defun rm-log-bool   (v)   (ct-log-bool v))
(defun rm-log-handle (ent) (ct-log-handle ent))

(defun rm-log-begin (cmdName dataAlist)
  (ct-log-begin "Rooms" cmdName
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

(defun rm-log-event (level eventName dataAlist) (ct-log-event "Rooms" level eventName dataAlist))
(defun rm-log-end   (outcome dataAlist)         (ct-log-end   "Rooms" outcome dataAlist))
(defun rm-log-error (msg)                       (ct-log-error "Rooms" msg))
(defun rm-log-debug-cmd ()                      (ct-log-debug-cmd "Rooms"))

(princ)
