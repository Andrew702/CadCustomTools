;;; ==========================================================================
;;; tools/zwcad_test/probe_refedit.lsp - how does ZWCAD REFEDIT behave?
;;; ==========================================================================
;;; Dev tooling for the XrefLock REFEDIT lock (REFLOCK) plan, loaded by
;;; probe_refedit.py into a blank drawing. Never loaded by a tool.
;;; (zwt-re-setup report) makes block ZWT_RE_B (two lines), one INSERT of it
;;; at 0,0 and a host LINE at 50,0 .. 60,0, notes entlast, and installs probe
;;; reactors that log command names, REFEDITNAME changes and pickfirst events.
;;; probe_refedit.py then drives -REFEDIT; (zwt-re-inside) and
;;; (zwt-re-after-close) report what changed. Lines are appended to report.

(vl-load-com)

(setq *zwt-re-tag* "ZWT_RE_PROBE")

(defun zwt-re-line (key val / f)
  (if *zwt-re-report*
    (progn
      (setq f (open *zwt-re-report* "a"))
      (write-line (strcat key " = " (if (= (type val) 'STR) val (vl-prin1-to-string val))) f)
      (close f)))
  nil
)

(defun zwt-re-var (name / r)
  (setq r (vl-catch-all-apply 'getvar (list name)))
  (if (vl-catch-all-error-p r) (strcat "ERROR: " (vl-catch-all-error-message r)) r)
)

(defun zwt-re-h (e) (if e (cdr (assoc 5 (entget e)))))

;; (handle type layer pt10 owner-handle) of an entity, or "erased"
(defun zwt-re-desc (e / d)
  (if (setq d (entget e))
    (list (cdr (assoc 5 d)) (cdr (assoc 0 d)) (cdr (assoc 8 d))
          (cdr (assoc 10 d)) (zwt-re-h (cdr (assoc 330 d))))
    (list "erased"))
)

;; Every entity after mark (from the first entity when mark is nil)
(defun zwt-re-after (mark / e out)
  (setq e (if mark (entnext mark) (entnext)))
  (while e
    (setq out (cons (zwt-re-desc e) out)
          e   (entnext e)))
  (reverse out)
)

;; Entities inside a block definition
(defun zwt-re-blk (name / e out)
  (if (setq e (tblobjname "BLOCK" name)) (setq e (entnext e)))
  (while e
    (setq out (cons (zwt-re-desc e) out)
          e   (entnext e)))
  (reverse out)
)

(defun zwt-re-ss-handles (ss / i out)
  (if ss
    (progn
      (setq i 0)
      (repeat (sslength ss)
        (setq out (cons (zwt-re-h (ssname ss i)) out) i (1+ i)))
      (reverse out))
    "nil")
)

;; --------------------------------------------------------------------------
;; Probe reactors
;; --------------------------------------------------------------------------

(defun zwt-re-on-cmd (r args)
  (zwt-re-line (strcat "reactor." (vl-symbol-name (vlr-current-reaction-name)))
               (list (car args) (zwt-re-var "REFEDITNAME") (zwt-re-h (entlast))))
)

(defun zwt-re-on-sysvar (r args)
  (if (= (strcase (car args)) "REFEDITNAME")
    (zwt-re-line "reactor.sysVarChanged REFEDITNAME" (zwt-re-var "REFEDITNAME")))
)

(defun zwt-re-on-pf (r args)
  (setq *zwt-re-pf* (1+ (if *zwt-re-pf* *zwt-re-pf* 0)))
)

(defun zwt-re-remove-reactors (/ typ grp r)
  (foreach typ (list :vlr-command-reactor :vlr-editor-reactor :vlr-miscellaneous-reactor)
    (foreach grp (vlr-reactors typ)
      (foreach r (cdr grp)
        (if (and r (equal (vlr-data r) *zwt-re-tag*)) (vlr-remove r)))))
)

(defun zwt-re-install-reactors ()
  (zwt-re-remove-reactors)
  (vlr-command-reactor *zwt-re-tag*
    '((:vlr-commandWillStart . zwt-re-on-cmd)
      (:vlr-commandEnded . zwt-re-on-cmd)
      (:vlr-commandCancelled . zwt-re-on-cmd)
      (:vlr-commandFailed . zwt-re-on-cmd)))
  (vlr-editor-reactor *zwt-re-tag* '((:vlr-sysVarChanged . zwt-re-on-sysvar)))
  (vlr-miscellaneous-reactor *zwt-re-tag* '((:vlr-pickfirstModified . zwt-re-on-pf)))
  (setq *zwt-re-pf* 0)
)

;; --------------------------------------------------------------------------
;; Steps
;; --------------------------------------------------------------------------

(defun zwt-re-setup (report)
  (setq *zwt-re-report* report)
  (if (findfile report) (vl-file-delete report))
  (zwt-re-line "setup.REFEDITNAME" (zwt-re-var "REFEDITNAME"))
  (zwt-re-line "setup.XFADECTL" (zwt-re-var "XFADECTL"))
  (zwt-re-line "setup.REFEDITLOCK" (zwt-re-var "REFEDITLOCK"))
  (zwt-re-line "setup.DBLCLKEDIT" (zwt-re-var "DBLCLKEDIT"))
  (zwt-re-line "setup.LASTPROMPT" (zwt-re-var "LASTPROMPT"))
  (zwt-re-line "setup.layers" (zwt-re-layers))
  (entmake '((0 . "BLOCK") (2 . "ZWT_RE_B") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "0") (10 0.0 0.0 0.0) (11 10.0 0.0 0.0)))
  (entmake '((0 . "LINE") (8 . "0") (10 0.0 0.0 0.0) (11 0.0 10.0 0.0)))
  (entmake '((0 . "ENDBLK")))
  (entmake '((0 . "INSERT") (2 . "ZWT_RE_B") (10 0.0 0.0 0.0)))
  (setq *zwt-re-ins* (entlast))
  (entmake '((0 . "LINE") (8 . "0") (10 50.0 0.0 0.0) (11 60.0 0.0 0.0)))
  (setq *zwt-re-host* (entlast)
        *zwt-re-mark* (entlast)
        *zwt-re-new*  nil)
  (vla-ZoomExtents (vlax-get-acad-object))
  (zwt-re-line "setup.insert" (zwt-re-desc *zwt-re-ins*))
  (zwt-re-line "setup.host" (zwt-re-desc *zwt-re-host*))
  (zwt-re-line "setup.mark" (zwt-re-h *zwt-re-mark*))
  (zwt-re-line "setup.block" (zwt-re-blk "ZWT_RE_B"))
  (zwt-re-line "setup.modelspace_owner" (zwt-re-h (cdr (assoc 330 (entget *zwt-re-host*)))))
  (zwt-re-install-reactors)
  (princ)
)

;; Run while REFEDIT is open (no command active)
(defun zwt-re-inside (/ ss pf0 r)
  (zwt-re-line "inside.REFEDITNAME" (zwt-re-var "REFEDITNAME"))
  (zwt-re-line "inside.layers" (zwt-re-layers))
  (zwt-re-line "inside.entlast" (zwt-re-h (entlast)))
  (zwt-re-line "inside.after_mark" (zwt-re-after *zwt-re-mark*))
  (zwt-re-line "inside.block" (zwt-re-blk "ZWT_RE_B"))
  (zwt-re-line "inside.insert" (zwt-re-desc *zwt-re-ins*))
  (zwt-re-line "inside.host" (zwt-re-desc *zwt-re-host*))
  (zwt-re-line "inside.ssget_X" (zwt-re-ss-handles (ssget "_X")))
  ;; Can the host line be put in the pickfirst set?
  (setq pf0 *zwt-re-pf*)
  (setq r (vl-catch-all-apply 'sssetfirst (list nil (ssadd *zwt-re-host*))))
  (zwt-re-line "inside.sssetfirst_host" (if (vl-catch-all-error-p r) (vl-catch-all-error-message r) "OK"))
  (zwt-re-line "inside.ssget_I_after_host" (zwt-re-ss-handles (ssget "_I")))
  (zwt-re-line "inside.pickfirst_events" (- *zwt-re-pf* pf0))
  (sssetfirst nil nil)
  ;; Crossing window over the host line only, and over the whole drawing
  (zwt-re-line "inside.ssget_C_host" (zwt-re-ss-handles (ssget "_C" '(49.0 -1.0) '(61.0 1.0))))
  (zwt-re-line "inside.ssget_C_all" (zwt-re-ss-handles (ssget "_C" '(-5.0 -5.0) '(65.0 15.0))))
  ;; Can a command move the host line?
  (setq r (vl-catch-all-apply
            '(lambda ()
               (command "_.MOVE" *zwt-re-host* "")
               (if (> (getvar "CMDACTIVE") 0) (command "0,0" "0,5"))
               (while (> (getvar "CMDACTIVE") 0) (command ""))
               "done")))
  (zwt-re-line "inside.move_host" (if (vl-catch-all-error-p r) (vl-catch-all-error-message r) r))
  (zwt-re-line "inside.host_after_move" (zwt-re-desc *zwt-re-host*))
  ;; Draw a new line during the edit
  (command "_.LINE" "200,0" "210,0" "")
  (setq *zwt-re-new* (entlast))
  (zwt-re-line "inside.new_line" (zwt-re-desc *zwt-re-new*))
  (zwt-re-line "inside.after_mark_with_new" (mapcar 'car (zwt-re-after *zwt-re-mark*)))
  (princ)
)

;; Names of layers whose name contains REFEDIT
(defun zwt-re-layers (/ d out)
  (setq d (tblnext "LAYER" T))
  (while d
    (if (wcmatch (strcase (cdr (assoc 2 d))) "*REFEDIT*")
      (setq out (cons (cdr (assoc 2 d)) out)))
    (setq d (tblnext "LAYER")))
  (reverse out)
)

(defun zwt-re-state (key)
  (zwt-re-line (strcat key ".CMDACTIVE") (getvar "CMDACTIVE"))
  (zwt-re-line (strcat key ".CMDNAMES") (getvar "CMDNAMES"))
  (zwt-re-line (strcat key ".LASTPROMPT") (zwt-re-var "LASTPROMPT"))
)

;; REFCLOSE from LISP with CMDDIA 0 / EXPERT 5 (restored). opt is the
;; option typed at the first prompt ("_S" or "_D"). At most 3 more Enters,
;; then a cancel, so it can't loop.
(defun zwt-re-close (opt / cd ex n r)
  (setq cd (getvar "CMDDIA") ex (getvar "EXPERT"))
  (setvar "CMDDIA" 0)
  (setvar "EXPERT" 5)
  (zwt-re-line (strcat "close" opt ".layers_before") (zwt-re-layers))
  (setq r (vl-catch-all-apply
            '(lambda ()
               (command "_.REFCLOSE")
               (zwt-re-state (strcat "close" opt ".0"))
               (if (> (getvar "CMDACTIVE") 0) (command opt))
               (zwt-re-state (strcat "close" opt ".1"))
               (setq n 2)
               (while (and (> (getvar "CMDACTIVE") 0) (< n 5))
                 (command "")
                 (zwt-re-state (strcat "close" opt "." (itoa n)))
                 (setq n (1+ n)))
               (if (> (getvar "CMDACTIVE") 0)
                 (progn (command) (zwt-re-line (strcat "close" opt ".cancelled") T)))
               "done")))
  (setvar "CMDDIA" cd)
  (setvar "EXPERT" ex)
  (zwt-re-line (strcat "close" opt ".result") (if (vl-catch-all-error-p r) (vl-catch-all-error-message r) r))
  (zwt-re-line (strcat "close" opt ".layers_after") (zwt-re-layers))
  (princ)
)

;; Run after REFCLOSE
(defun zwt-re-after-close ()
  (zwt-re-line "closed.layers" (zwt-re-layers))
  (zwt-re-line "closed.REFEDITNAME" (zwt-re-var "REFEDITNAME"))
  (zwt-re-line "closed.entlast" (zwt-re-h (entlast)))
  (zwt-re-line "closed.after_mark" (zwt-re-after *zwt-re-mark*))
  (zwt-re-line "closed.block" (zwt-re-blk "ZWT_RE_B"))
  (zwt-re-line "closed.insert" (zwt-re-desc *zwt-re-ins*))
  (zwt-re-line "closed.host" (zwt-re-desc *zwt-re-host*))
  (zwt-re-line "closed.new_line" (if *zwt-re-new* (zwt-re-desc *zwt-re-new*) "none"))
  (zwt-re-line "closed.pickfirst_events_total" *zwt-re-pf*)
  (zwt-re-remove-reactors)
  (princ)
)

;; Probe end without a REFCLOSE path: just drop the reactors
(defun zwt-re-cleanup ()
  (zwt-re-remove-reactors)
  (princ)
)
