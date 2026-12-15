;;; ==========================================================================
;;; src/xlk_reactor.lsp - Visual LISP Reactors for Xref and REFEDIT Filtering
;;; ==========================================================================

(setq *xlk-pf-reactor-tag*  "XREFLOCK_PICKFIRST_REACTOR"
      *xlk-cmd-reactor-tag* "XREFLOCK_REFEDIT_REACTOR")

;; Log a callback error and reset the re-entrancy guard.
(defun xlk-reactor-error (callback res)
  (setq *xlk-filtering* nil)
  (if xlk-log-reactor-event
    (xlk-log-reactor-event "ERROR" "REACTOR_ERROR"
      (list
        (cons "callback" callback)
        (cons "message"  (vl-catch-all-error-message res))
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Protected Reactor Callback Entry Point
;; --------------------------------------------------------------------------

(defun xlk-on-pickfirst-modified (reactor args / res)
  ;; Xref filter first, then the REFEDIT working-set filter
  (setq res (vl-catch-all-apply 'xlk-filter-pickfirst nil))
  (if (vl-catch-all-error-p res)
    (xlk-reactor-error "xlk-on-pickfirst-modified" res))
  (setq res (vl-catch-all-apply 'xlk-re-filter-pickfirst nil))
  (if (vl-catch-all-error-p res)
    (xlk-reactor-error "xlk-re-filter-pickfirst" res))
  nil
)

;; Command reactor callbacks: REFEDIT / REFSET / REFCLOSE tracking
(defun xlk-on-command-will-start (reactor args / res)
  (setq res (vl-catch-all-apply 'xlk-re-on-command-start (list (car args))))
  (if (vl-catch-all-error-p res)
    (xlk-reactor-error "xlk-on-command-will-start" res))
  nil
)

(defun xlk-on-command-ended (reactor args / res)
  (setq res (vl-catch-all-apply 'xlk-re-on-command-end (list (car args) T)))
  (if (vl-catch-all-error-p res)
    (xlk-reactor-error "xlk-on-command-ended" res))
  nil
)

(defun xlk-on-command-stopped (reactor args / res)
  (setq res (vl-catch-all-apply 'xlk-re-on-command-end (list (car args) nil)))
  (if (vl-catch-all-error-p res)
    (xlk-reactor-error "xlk-on-command-stopped" res))
  nil
)

;; --------------------------------------------------------------------------
;; Reactor Installation & Reload-Safe Cleanup
;; --------------------------------------------------------------------------

;; Remove any existing reactors of reactorType matching our tag string.
(defun xlk-remove-tagged-reactors (reactorType tag / groups grp r)
  (setq groups (vlr-reactors reactorType))
  (foreach grp groups
    (foreach r (cdr grp)
      (if (and r (equal (vlr-data r) tag))
        (vlr-remove r)
      )
    )
  )
)

;; Remove the XrefLock reactors if present.
(defun xlk-remove-reactors ()
  (xlk-remove-tagged-reactors :vlr-miscellaneous-reactor *xlk-pf-reactor-tag*)
  (xlk-remove-tagged-reactors :vlr-command-reactor *xlk-cmd-reactor-tag*)
  (setq *xlk-pf-reactor*  nil
        *xlk-cmd-reactor* nil)
  T
)

;; Install (or cleanly reinstall) the XrefLock pickfirst and command reactors.
(defun xlk-install-reactors ()
  (xlk-remove-reactors)
  (setq *xlk-pf-reactor*
    (vlr-miscellaneous-reactor
      *xlk-pf-reactor-tag*
      '(
        (:vlr-pickfirstModified . xlk-on-pickfirst-modified)
      )
    )
  )
  (setq *xlk-cmd-reactor*
    (vlr-command-reactor
      *xlk-cmd-reactor-tag*
      '(
        (:vlr-commandWillStart  . xlk-on-command-will-start)
        (:vlr-commandEnded      . xlk-on-command-ended)
        (:vlr-commandCancelled  . xlk-on-command-stopped)
        (:vlr-commandFailed     . xlk-on-command-stopped)
      )
    )
  )
  T
)
