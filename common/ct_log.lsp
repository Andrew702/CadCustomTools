;;; ==========================================================================
;;; common/ct_log.lsp - Shared Structured JSONL Debug Logger (ZWCAD)
;;; Used by every CadCustomTools tool through a thin <pfx>_log.lsp wrapper.
;;; ==========================================================================
;;;
;;; Each tool registers once with ct-log-register; its state (enabled flag,
;;; run id, sequence, counters) lives in the *ct-log-reg* registry under the
;;; tool name, so tools never share run ids or seq numbers. The registry is
;;; kept across APPLOAD reloads.
;;;
;;; Output file : <toolRoot>/logs/<stem>_YYYYMMDD.jsonl (fallback TEMPPREFIX)
;;; Line format : {"ts","ms","tool","run_id","seq","dwg","cmd","level","event","data"}

(if (not (boundp '*ct-log-reg*)) (setq *ct-log-reg* nil))

;; --------------------------------------------------------------------------
;; Registry
;; --------------------------------------------------------------------------

;; Read field key of tool's state.
(defun ct-log-get (tool key)
  (cdr (assoc key (cdr (assoc tool *ct-log-reg*))))
)

;; Set field key of tool's state.
(defun ct-log-put (tool key val / state)
  (setq state (cdr (assoc tool *ct-log-reg*)))
  (setq state (if (assoc key state)
                (subst (cons key val) (assoc key state) state)
                (cons (cons key val) state)))
  (setq *ct-log-reg*
    (if (assoc tool *ct-log-reg*)
      (subst (cons tool state) (assoc tool *ct-log-reg*) *ct-log-reg*)
      (cons (cons tool state) *ct-log-reg*)))
  val
)

;; Register a tool. prefix = run_id prefix ("rt"), stem = file stem
;; ("hvacroom"), defaultCmd = cmd used before the first run, rootDir = the
;; tool folder (logs go to <rootDir>/logs). Re-registering on reload keeps
;; the existing state and only refreshes the static fields.
(defun ct-log-register (tool prefix stem defaultCmd rootDir)
  (if (not (assoc tool *ct-log-reg*))
    (progn
      (ct-log-put tool "enabled"     T)
      (ct-log-put tool "run-counter" 0)
      (ct-log-put tool "event-total" 0)
      (ct-log-put tool "run-id"      nil)
      (ct-log-put tool "seq"         0)
      (ct-log-put tool "reactor-seq" 0)
      (ct-log-put tool "run-ms"      0)
      (ct-log-put tool "cmd"         defaultCmd)
    )
  )
  (ct-log-put tool "prefix"      prefix)
  (ct-log-put tool "stem"        stem)
  (ct-log-put tool "default-cmd" defaultCmd)
  (ct-log-put tool "root-dir"    rootDir)
  tool
)

(defun ct-log-enabled-p (tool) (ct-log-get tool "enabled"))

;; --------------------------------------------------------------------------
;; Timestamp & Value Helpers (DIMZIN-safe)
;; --------------------------------------------------------------------------

;; Return (list dateStr isoTs) from CDATE, e.g. ("20261126" "2026-11-26T00:15:30")
(defun ct-log-now (/ raw dotPos dPart tPart)
  (setq raw    (rtos (getvar "CDATE") 2 6)
        dotPos (vl-string-position (ascii ".") raw)
  )
  (if dotPos
    (setq dPart (substr raw 1 dotPos)
          tPart (substr raw (+ dotPos 2))
    )
    (setq dPart raw
          tPart "000000"
    )
  )
  (while (< (strlen dPart) 8) (setq dPart (strcat dPart "0")))
  (while (< (strlen tPart) 6) (setq tPart (strcat tPart "0")))
  (list
    (substr dPart 1 8)
    (strcat (substr dPart 1 4) "-" (substr dPart 5 2) "-" (substr dPart 7 2)
            "T"
            (substr tPart 1 2) ":" (substr tPart 3 2) ":" (substr tPart 5 2))
  )
)

;; Return explicit boolean marker for JSON serializer ('true or 'false)
(defun ct-log-bool (v)
  (if v 'true 'false)
)

;; Safely extract DXF handle string from an ename, or nil
(defun ct-log-handle (ent / ed)
  (if (and ent (eq (type ent) 'ENAME) (setq ed (entget ent)))
    (cdr (assoc 5 ed))
    nil
  )
)

;; --------------------------------------------------------------------------
;; JSON Serialization Helpers (RFC-8259 compliant, DIMZIN-safe)
;; --------------------------------------------------------------------------

(defun ct-log-json-escape (str / i len ch code out)
  (if (not (eq (type str) 'STR))
    ""
    (progn
      (setq i   1
            len (strlen str)
            out ""
      )
      (while (<= i len)
        (setq ch   (substr str i 1)
              code (ascii ch)
        )
        (cond
          ((= ch "\\") (setq out (strcat out "\\\\")))
          ((= ch "\"") (setq out (strcat out "\\\"")))
          ((= code 10) (setq out (strcat out "\\n")))
          ((= code 13) (setq out (strcat out "\\r")))
          ((= code 9)  (setq out (strcat out "\\t")))
          ((< code 32) (setq out (strcat out " ")))
          (T           (setq out (strcat out ch)))
        )
        (setq i (1+ i))
      )
      out
    )
  )
)

;; Format a REAL as a valid JSON number (guards against DIMZIN ".5" / "-.5" / "1.")
(defun ct-log-real->json (val / s)
  (setq s (rtos (float val) 2 8))
  (cond
    ((= (substr s 1 1) ".")  (setq s (strcat "0" s)))
    ((= (substr s 1 2) "-.") (setq s (strcat "-0." (substr s 3))))
  )
  (if (= (substr s (strlen s) 1) ".")
    (setq s (strcat s "0"))
  )
  s
)

;; Serialize any supported AutoLISP value to JSON
(defun ct-log-json-val (val / parts item)
  (cond
    ((null val)           "null")
    ((eq val 'true)       "true")
    ((eq val 'false)      "false")
    ((eq val T)           "true")
    ((eq (type val) 'INT) (itoa val))
    ((eq (type val) 'REAL)(ct-log-real->json val))
    ((eq (type val) 'STR) (strcat "\"" (ct-log-json-escape val) "\""))
    ((listp val)
     (if (and (car val) (listp (car val)) (eq (type (caar val)) 'STR))
       (ct-log-json-obj val)
       (progn
         (setq parts "")
         (foreach item val
           (setq parts
             (if (= parts "")
               (ct-log-json-val item)
               (strcat parts "," (ct-log-json-val item))
             )
           )
         )
         (strcat "[" parts "]")
       )
     )
    )
    (T (strcat "\"" (ct-log-json-escape (vl-princ-to-string val)) "\""))
  )
)

;; Serialize an alist (("key" . val) ...) to a JSON object string
(defun ct-log-json-obj (alist / parts pair)
  (if (null alist)
    "{}"
    (progn
      (setq parts "")
      (foreach pair alist
        (if (and pair (eq (type (car pair)) 'STR))
          (setq parts
            (if (= parts "")
              (strcat "\"" (ct-log-json-escape (car pair)) "\":" (ct-log-json-val (cdr pair)))
              (strcat parts ",\"" (ct-log-json-escape (car pair)) "\":" (ct-log-json-val (cdr pair)))
            )
          )
        )
      )
      (strcat "{" parts "}")
    )
  )
)

;; --------------------------------------------------------------------------
;; Log Directory & File Path Resolution (with TEMPPREFIX fallback)
;; --------------------------------------------------------------------------

(defun ct-log-strip-slash (dir)
  (if (and dir (> (strlen dir) 1) (member (substr dir (strlen dir) 1) '("\\" "/")))
    (substr dir 1 (1- (strlen dir)))
    dir
  )
)

(defun ct-log-dir (tool / rootDir baseDir logDir)
  (setq rootDir (ct-log-get tool "root-dir")
        baseDir (if (and rootDir (> (strlen rootDir) 0))
                  rootDir
                  (getvar "TEMPPREFIX")
                )
        logDir  (strcat (ct-log-strip-slash baseDir) "/logs")
  )
  (if (not (vl-file-directory-p logDir))
    (vl-catch-all-apply 'vl-mkdir (list logDir))
  )
  (if (vl-file-directory-p logDir)
    (strcat logDir "/")
    (getvar "TEMPPREFIX")
  )
)

(defun ct-log-file-path (tool / nowInfo)
  (setq nowInfo (ct-log-now))
  (strcat (ct-log-dir tool) (ct-log-get tool "stem") "_" (car nowInfo) ".jsonl")
)

;; --------------------------------------------------------------------------
;; Core Write & Lifecycle API (Zero-Crash Guaranteed)
;; --------------------------------------------------------------------------

(defun ct-log-write-line (tool line / path fp)
  (setq path (ct-log-file-path tool))
  (setq fp (open path "a"))
  (if fp
    (progn
      (write-line line fp)
      (close fp)
      (ct-log-put tool "event-total" (1+ (ct-log-get tool "event-total")))
      T
    )
    nil
  )
)

;; Build and write one envelope line. runId/seq/cmd are passed in so command
;; runs and background reactor streams share one writer.
(defun ct-log-write-envelope (tool runId seq cmd level eventName dataAlist / nowInfo dwg)
  (setq nowInfo (ct-log-now)
        dwg     (getvar "DWGNAME"))
  (ct-log-write-line tool
    (ct-log-json-obj
      (list
        (cons "ts"     (cadr nowInfo))
        (cons "ms"     (getvar "MILLISECS"))
        (cons "tool"   tool)
        (cons "run_id" runId)
        (cons "seq"    seq)
        (cons "dwg"    (if dwg dwg ""))
        (cons "cmd"    cmd)
        (cons "level"  level)
        (cons "event"  eventName)
        (cons "data"   (if dataAlist dataAlist '()))
      )
    )
  )
)

(defun ct-log-emit (tool level eventName dataAlist / cmd)
  (if (ct-log-enabled-p tool)
    (vl-catch-all-apply
      '(lambda ()
         (ct-log-put tool "seq" (1+ (ct-log-get tool "seq")))
         (if (null (ct-log-get tool "run-id"))
           (ct-log-put tool "run-id"
             (strcat (ct-log-get tool "prefix") "-init-" (car (ct-log-now))))
         )
         (setq cmd (ct-log-get tool "cmd"))
         (ct-log-write-envelope tool
           (ct-log-get tool "run-id")
           (ct-log-get tool "seq")
           (if cmd cmd (ct-log-get tool "default-cmd"))
           level eventName dataAlist)
       )
      nil
    )
  )
)

;; Background reactor events use a dedicated per-day stream
;; (run_id "<prefix>-reactor-YYYYMMDD", cmd "REACTOR") so they never
;; interfere with explicit command run_id / seq pairs.
(defun ct-log-reactor-event (tool level eventName dataAlist)
  (if (ct-log-enabled-p tool)
    (vl-catch-all-apply
      '(lambda ()
         (ct-log-put tool "reactor-seq" (1+ (ct-log-get tool "reactor-seq")))
         (ct-log-write-envelope tool
           (strcat (ct-log-get tool "prefix") "-reactor-" (car (ct-log-now)))
           (ct-log-get tool "reactor-seq")
           "REACTOR"
           level eventName dataAlist)
       )
      nil
    )
  )
)

;; Start a run: new run_id "<prefix>-YYYYMMDD-HHMMSS-<n>", seq reset, RUN_START.
;; Tool wrappers prepend their own environment fields to dataAlist.
(defun ct-log-begin (tool cmdName dataAlist / nowInfo rawTime counter)
  (setq counter (ct-log-put tool "run-counter" (1+ (ct-log-get tool "run-counter")))
        nowInfo (ct-log-now)
        rawTime (vl-string-subst "" ":" (vl-string-subst "" ":" (substr (cadr nowInfo) 12)))
  )
  (ct-log-put tool "run-id" (strcat (ct-log-get tool "prefix") "-" (car nowInfo) "-" rawTime "-" (itoa counter)))
  (ct-log-put tool "seq"    0)
  (ct-log-put tool "run-ms" (getvar "MILLISECS"))
  (ct-log-put tool "cmd"    (if cmdName cmdName (ct-log-get tool "default-cmd")))
  (ct-log-emit tool "INFO" "RUN_START" dataAlist)
)

(defun ct-log-event (tool level eventName dataAlist)
  (ct-log-emit tool level eventName dataAlist)
)

(defun ct-log-elapsed (tool / elapsed)
  (setq elapsed (- (getvar "MILLISECS") (ct-log-get tool "run-ms")))
  (if (< elapsed 0) 0 elapsed)
)

(defun ct-log-end (tool outcome dataAlist)
  (ct-log-emit tool "INFO" "RUN_END"
    (append
      (list
        (cons "outcome"    outcome)
        (cons "elapsed_ms" (ct-log-elapsed tool))
      )
      dataAlist
    )
  )
)

(defun ct-log-error (tool msg)
  (ct-log-emit tool "ERROR" "ERROR"
    (list
      (cons "message"    (if msg msg ""))
      (cons "elapsed_ms" (ct-log-elapsed tool))
    )
  )
)

;; --------------------------------------------------------------------------
;; Interactive Debug Control (backs RTDEBUG, FFDEBUG, SFDEBUG, SHDEBUG, XLKDEBUG)
;; --------------------------------------------------------------------------

;; Optional per-tool registry keys (set by the tool wrapper after registering):
;;   "toggle-stream" "reactor" -> DEBUG_TOGGLE goes to the reactor stream
;;                                (tools whose runs are mostly background events)
;;   "status-fn"     'symbol   -> function returning the Status segment shown
;;                                instead of " | Last run: <run_id>"
(defun ct-log-toggle-event (tool flag)
  (if (= (ct-log-get tool "toggle-stream") "reactor")
    (ct-log-reactor-event tool "INFO" "DEBUG_TOGGLE" (list (cons "enabled" flag)))
    (ct-log-emit          tool "INFO" "DEBUG_TOGGLE" (list (cons "enabled" flag)))
  )
)

(defun ct-log-debug-cmd (tool / kw logDir files deleted f runId statusFn)
  (initget "On Off Path Clear Status")
  (setq kw (getkword (strcat "\n" tool " Debug Log [On/Off/Path/Clear/Status] <Status>: ")))
  (if (null kw) (setq kw "Status"))
  (cond
    ((= kw "On")
     (ct-log-put tool "enabled" T)
     (ct-log-toggle-event tool 'true)
     (princ (strcat "\n" tool " debug logging ENABLED -> " (ct-log-file-path tool)))
    )
    ((= kw "Off")
     (ct-log-toggle-event tool 'false)
     (ct-log-put tool "enabled" nil)
     (princ (strcat "\n" tool " debug logging DISABLED."))
    )
    ((= kw "Path")
     (princ (strcat "\n" tool " debug log path: " (ct-log-file-path tool)))
    )
    ((= kw "Clear")
     (setq logDir  (ct-log-dir tool)
           files   (vl-directory-files logDir (strcat (ct-log-get tool "stem") "_*.jsonl") 1)
           deleted 0
     )
     (foreach f files
       (if (vl-file-delete (strcat logDir f))
         (setq deleted (1+ deleted))
       )
     )
     (princ (strcat "\n" tool " debug logs cleared (" (itoa deleted) " file(s) deleted)."))
    )
    (T
     (setq runId    (ct-log-get tool "run-id")
           statusFn (ct-log-get tool "status-fn"))
     (princ (strcat "\n" tool " Debug Log: " (if (ct-log-enabled-p tool) "ON" "OFF")
                    " | Events this session: " (itoa (ct-log-get tool "event-total"))
                    (if statusFn
                      (apply statusFn nil)
                      (strcat " | Last run: " (if runId runId "(none)")))
                    "\nLog file: " (ct-log-file-path tool)))
    )
  )
  (princ)
)

(princ)
