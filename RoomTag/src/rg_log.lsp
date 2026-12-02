;;; ==========================================================================
;;; RoomTag/src/rg_log.lsp - RoomTag wrapper over the shared logger (common/ct_log.lsp)
;;; Command: RGDEBUG
;;; Log file: RoomTag/logs/roomtag_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "RoomTag" "rg" "roomtag" "ROOMTAG" *rg-root-dir*)

(defun rg-log-bool   (v)   (ct-log-bool v))
(defun rg-log-handle (ent) (ct-log-handle ent))

(defun rg-log-begin (cmdName dataAlist)
  (ct-log-begin "RoomTag" cmdName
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

(defun rg-log-event (level eventName dataAlist) (ct-log-event "RoomTag" level eventName dataAlist))
(defun rg-log-end   (outcome dataAlist)         (ct-log-end   "RoomTag" outcome dataAlist))
(defun rg-log-error (msg)                       (ct-log-error "RoomTag" msg))
(defun rg-log-debug-cmd ()                      (ct-log-debug-cmd "RoomTag"))

(princ)
