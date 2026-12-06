;;; ==========================================================================
;;; FloorModel/src/fm_log.lsp - FloorModel wrapper over the shared logger (common/ct_log.lsp)
;;; Command: FMDEBUG
;;; Log file: FloorModel/logs/floormodel_YYYYMMDD.jsonl
;;; ==========================================================================

(ct-log-register "FloorModel" "fm" "floormodel" "FMCONFIG" *fm-root-dir*)

(defun fm-log-bool   (v)   (ct-log-bool v))
(defun fm-log-handle (ent) (ct-log-handle ent))

(defun fm-log-begin (cmdName dataAlist) (ct-log-begin "FloorModel" cmdName dataAlist))

(defun fm-log-event (level eventName dataAlist) (ct-log-event "FloorModel" level eventName dataAlist))
(defun fm-log-end   (outcome dataAlist)         (ct-log-end   "FloorModel" outcome dataAlist))
(defun fm-log-error (msg)                       (ct-log-error "FloorModel" msg))
(defun fm-log-debug-cmd ()                      (ct-log-debug-cmd "FloorModel"))

(princ)
