;;; ==========================================================================
;;; SelectionHistory/src/sh_log.lsp - SelectionHistory wrapper over the shared logger (common/ct_log.lsp)
;;; Command: SHDEBUG
;;; Log file: SelectionHistory/logs/selectionhistory_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "SelectionHistory" "sh" "selectionhistory" "SH" *sh-root-dir*)
;; Most SelectionHistory events come from reactors, so SHDEBUG On/Off is logged
;; on the reactor stream and Status shows slot usage (both as before the refactor).
(ct-log-put "SelectionHistory" "toggle-stream" "reactor")
(ct-log-put "SelectionHistory" "status-fn"     'sh-log-status-segment)

(defun sh-log-status-segment ()
  (strcat " | Slots used: " (itoa (length *sh-history*)) "/" (itoa *sh-max-slots*))
)

(defun sh-log-bool   (v)   (ct-log-bool v))
(defun sh-log-handle (ent) (ct-log-handle ent))

(defun sh-log-begin (cmdName dataAlist)
  (ct-log-begin "SelectionHistory" cmdName
    (append
      (list
        (cons "pickfirst"   (getvar "PICKFIRST"))
        (cons "history_len" (length *sh-history*))
      )
      dataAlist
    )
  )
)

(defun sh-log-event (level eventName dataAlist) (ct-log-event "SelectionHistory" level eventName dataAlist))
;; RUN_END always carries history_len right after outcome / elapsed_ms
(defun sh-log-end (outcome dataAlist)
  (ct-log-end "SelectionHistory" outcome
    (cons (cons "history_len" (length *sh-history*)) dataAlist))
)
(defun sh-log-error (msg)                       (ct-log-error "SelectionHistory" msg))
(defun sh-log-reactor-event (level eventName dataAlist)
  (ct-log-reactor-event "SelectionHistory" level eventName dataAlist))
(defun sh-log-debug-cmd ()                      (ct-log-debug-cmd "SelectionHistory"))

(princ)
