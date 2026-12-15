;;; ==========================================================================
;;; src/xlk_refedit.lsp - REFEDIT working-set lock (REFLOCK)
;;; ==========================================================================
;;; While REFEDIT is open in this drawing, only the objects being edited stay
;;; in the pickfirst selection; everything else is dropped with a note.
;;;
;;; ZWCAD 2024 (probed 2026-12-15, tools/zwcad_test/probe_refedit.py):
;;; - REFEDIT copies the reference's objects into model space as new entities,
;;;   so the working set is every entity whose handle is above the last
;;;   entity noted when REFEDIT started. Objects drawn during the edit are
;;;   above it too, and REFCLOSE Save adds them to the block.
;;; - The edited INSERT moves to a temporary layer "<layer>-RefEdit0" that
;;;   REFCLOSE deletes. The layer that appears during this REFEDIT (one not
;;;   there when it started) is remembered; while it exists the edit is open.
;;;   REFEDITNAME is not used: its value is shared between open drawings.
;;; - REFSET changes the working set in ways this lock can't see, so after a
;;;   REFSET the lock pauses until REFEDIT closes.

;; Initialize persistent state only once across reloads
(if (null *xlk-re-initialized*)
  (setq *xlk-re-initialized*   T
        *xlk-re-active*        T     ; REFLOCK toggle
        *xlk-re-mark*          nil   ; handle string noted at REFEDIT start
        *xlk-re-mark-cmd*      nil   ; command that set the mark, "DONE" once open
        *xlk-re-layer*         nil   ; RefEdit layer of the open edit
        *xlk-re-layers-before* nil   ; RefEdit-pattern layers when REFEDIT started
        *xlk-re-paused*        nil   ; T after REFSET until REFEDIT closes
        *xlk-re-warned*        nil   ; REFLOCK_NO_MARK already logged for this edit
  )
)

;; --------------------------------------------------------------------------
;; Detection
;; --------------------------------------------------------------------------

;; Layers named like a REFEDIT temporary layer (*-RefEdit<digit>*), skipping
;; Xref-dependent names (with "|"). Uppercase names.
(defun xlk-re-refedit-layers (/ d nm out)
  (setq d (tblnext "LAYER" T))
  (while d
    (setq nm (strcase (cdr (assoc 2 d))))
    (if (and (wcmatch nm "*-REFEDIT#*") (not (wcmatch nm "*|*")))
      (setq out (cons nm out)))
    (setq d (tblnext "LAYER")))
  (reverse out)
)

;; T if the drawing has any REFEDIT-like temporary layer (full table scan).
(defun xlk-re-layer-open-p ()
  (if (xlk-re-refedit-layers) T nil)
)

;; T while the edit this lock tracks is open: its RefEdit layer still exists.
(defun xlk-re-edit-open-p ()
  (if (and *xlk-re-layer* (tblsearch "LAYER" *xlk-re-layer*)) T nil)
)

;; T if handle string h is above handle string mark (both hex).
(defun xlk-re-handle-above-p (h mark)
  (setq h (strcase h) mark (strcase mark))
  (cond
    ((> (strlen h) (strlen mark)) T)
    ((< (strlen h) (strlen mark)) nil)
    (T (> h mark))
  )
)

;; T if ename belongs to the REFEDIT working set (created after the mark).
(defun xlk-re-in-working-set-p (ename / h)
  (and ename
       *xlk-re-mark*
       (setq h (cdr (assoc 5 (entget ename))))
       (xlk-re-handle-above-p h *xlk-re-mark*))
)

;; Forget the REFEDIT state (REFEDIT closed, cancelled or failed).
(defun xlk-re-clear ()
  (setq *xlk-re-mark*          nil
        *xlk-re-mark-cmd*      nil
        *xlk-re-layer*         nil
        *xlk-re-layers-before* nil
        *xlk-re-paused*        nil
        *xlk-re-warned*        nil)
  nil
)

;; The tracked edit has closed: log it once and clear the state.
;; via is the command name, or "PICKFIRST" when the filter noticed it first.
(defun xlk-re-close (via)
  (xlk-log-reactor-event "INFO" "REFLOCK_CLOSED"
    (list (cons "cmd"    via)
          (cons "mark"   *xlk-re-mark*)
          (cons "layer"  *xlk-re-layer*)
          (cons "paused" (xlk-log-bool *xlk-re-paused*))))
  (xlk-re-clear)
)

;; T while the lock should filter: toggle on, an open tracked edit, not paused.
;; Closes the tracked state when its layer is gone.
(defun xlk-re-lock-applies-p ()
  (cond
    ((not *xlk-re-active*) nil)
    ((not (= *xlk-re-mark-cmd* "DONE")) nil)
    ((not (xlk-re-edit-open-p))
     (xlk-re-close "PICKFIRST")
     nil)
    (*xlk-re-paused* nil)
    (T T)
  )
)

;; --------------------------------------------------------------------------
;; Pickfirst filtering
;; --------------------------------------------------------------------------

;; Drop every object outside the REFEDIT working set from the pickfirst set.
;; Shares *xlk-filtering* with xlk-filter-pickfirst as the re-entrancy guard.
(defun xlk-re-filter-pickfirst (/ ss i ename newss dropped res)
  (if (and (not *xlk-filtering*)
           (setq ss (ssget "_I"))
           (> (sslength ss) 0)
           (xlk-re-lock-applies-p))
    (progn
      (setq newss   (ssadd)
            i       0
            dropped 0)
      (repeat (sslength ss)
        (setq ename (ssname ss i))
        (if (xlk-re-in-working-set-p ename)
          (ssadd ename newss)
          (setq dropped (1+ dropped)))
        (setq i (1+ i)))
      (if (> dropped 0)
        (progn
          (setq *xlk-filtering* T)
          (setq res (vl-catch-all-apply 'xlk-apply-pickfirst (list newss)))
          (setq *xlk-filtering* nil)
          (if (vl-catch-all-error-p res)
            (xlk-log-reactor-event "ERROR" "REACTOR_ERROR"
              (list (cons "callback" "xlk-re-filter-pickfirst")
                    (cons "message"  (vl-catch-all-error-message res))))
            (progn
              (princ (strcat "\nRefLock: " (itoa dropped)
                             " object(s) outside the edited reference dropped."))
              (xlk-log-reactor-event "INFO" "REFLOCK_FILTERED"
                (list
                  (cons "count_before" (sslength ss))
                  (cons "dropped"      dropped)
                  (cons "count_after"  (sslength newss))
                  (cons "mark"         *xlk-re-mark*)
                )
              )
            )
          )
        )
      )
    )
  )
  nil
)

;; --------------------------------------------------------------------------
;; Command tracking (called from the command reactor in xlk_reactor.lsp)
;; --------------------------------------------------------------------------

(defun xlk-re-refedit-cmd-p (name) (wcmatch (strcase name) "REFEDIT,-REFEDIT"))
(defun xlk-re-refset-cmd-p (name)  (wcmatch (strcase name) "REFSET,-REFSET"))

;; :vlr-commandWillStart. REFEDIT notes the mark (unless an edit is already
;; open, which ZWCAD won't replace); REFSET pauses the lock.
(defun xlk-re-on-command-start (name / lastEnt)
  (cond
    ((and (xlk-re-refedit-cmd-p name)
          (= *xlk-re-mark-cmd* "DONE")
          (xlk-re-edit-open-p))
     (xlk-log-reactor-event "INFO" "REFLOCK_MARK_KEPT"
       (list (cons "cmd" (strcase name)) (cons "mark" *xlk-re-mark*))))
    ((xlk-re-refedit-cmd-p name)
     (setq lastEnt (entlast))
     (setq *xlk-re-mark*          (if lastEnt (cdr (assoc 5 (entget lastEnt))) "0")
           *xlk-re-mark-cmd*      (strcase name)
           *xlk-re-layer*         nil
           *xlk-re-layers-before* (xlk-re-refedit-layers)
           *xlk-re-paused*        nil
           *xlk-re-warned*        nil)
     (xlk-log-reactor-event "INFO" "REFLOCK_MARK"
       (list (cons "cmd" *xlk-re-mark-cmd*) (cons "mark" *xlk-re-mark*))))
    ((and (xlk-re-refset-cmd-p name)
          (= *xlk-re-mark-cmd* "DONE")
          (not *xlk-re-paused*)
          (xlk-re-edit-open-p))
     (setq *xlk-re-paused* T)
     (if *xlk-re-active*
       (princ "\nRefLock: paused until REFCLOSE (REFSET changes the objects being edited)."))
     (xlk-log-reactor-event "INFO" "REFLOCK_PAUSED"
       (list (cons "cmd" (strcase name)) (cons "mark" *xlk-re-mark*))))
  )
  nil
)

;; :vlr-commandEnded / Cancelled / Failed. ended is T only for commandEnded.
(defun xlk-re-on-command-end (name ended / newLayers)
  (cond
    ;; A REFEDIT that started while an edit was open: nothing changed
    ((and (xlk-re-refedit-cmd-p name) (= *xlk-re-mark-cmd* "DONE"))
     nil)
    ;; The REFEDIT that set the mark: open if a new RefEdit layer appeared
    ((and (xlk-re-refedit-cmd-p name) *xlk-re-mark*)
     (setq newLayers (vl-remove-if '(lambda (l) (member l *xlk-re-layers-before*))
                                   (xlk-re-refedit-layers)))
     (if newLayers
       (setq *xlk-re-layer*         (car newLayers)
             *xlk-re-mark-cmd*      "DONE"
             *xlk-re-layers-before* nil)
       (xlk-re-clear)))
    ;; Any command that closed the edit (REFCLOSE, the toolbar, UNDO, ...)
    ((and (= *xlk-re-mark-cmd* "DONE") (not (xlk-re-edit-open-p)))
     (xlk-re-close (strcase name)))
    ;; REFEDIT open but no mark: started by a command this lock doesn't know.
    ;; Only REF / EDIT / BLOCK-like commands pay for the layer scan.
    ((and (null *xlk-re-mark*)
          (not *xlk-re-warned*)
          (wcmatch (strcase name) "*REF*,*EDIT*,*BLOCK*,*BLK*")
          (xlk-re-layer-open-p))
     (setq *xlk-re-warned* T)
     (xlk-log-reactor-event "WARN" "REFLOCK_NO_MARK"
       (list (cons "cmd" (strcase name)) (cons "ended" (xlk-log-bool ended)))))
  )
  nil
)

;; --------------------------------------------------------------------------
;; State control
;; --------------------------------------------------------------------------

;; Set the REFLOCK toggle; when turning on, filter the current selection now.
(defun xlk-re-set-active (flag)
  (setq *xlk-re-active* (if flag T nil))
  (if *xlk-re-active*
    (xlk-re-filter-pickfirst))
  *xlk-re-active*
)

;; "open" / "paused" / "closed" for status lines and logs.
(defun xlk-re-state-name ()
  (cond
    ((not (and (= *xlk-re-mark-cmd* "DONE") (xlk-re-edit-open-p))) "closed")
    (*xlk-re-paused* "paused")
    (T "open")
  )
)
