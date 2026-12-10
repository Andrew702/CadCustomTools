;;; ==========================================================================
;;; common/ct_cad.lsp - Local layers, boundary/area detection & preview (shared, ct- namespace)
;;; ==========================================================================

;; Return sorted list of local drawing layer names (excludes Xref "|" layers),
;; prefixed with "<Current>" so the user can always follow CLAYER.
(defun ct-get-local-layers (/ lay name names)
  (setq lay (tblnext "LAYER" T))
  (while lay
    (setq name (cdr (assoc 2 lay)))
    (if (and name (not (vl-string-search "|" name)))
      (setq names (cons name names))
    )
    (setq lay (tblnext "LAYER"))
  )
  (cons "<Current>" (vl-sort names '(lambda (a b) (< (strcase a) (strcase b)))))
)

;; Resolve a layer choice ("<Current>" or explicit name) to an actual layer name
;; (returns nil if "<Current>" or if the layer does not exist in this drawing).
(defun ct-resolve-layer (layerChoice)
  (if (and layerChoice
           (/= layerChoice "")
           (/= layerChoice "<Current>")
           (tblsearch "LAYER" layerChoice))
    layerChoice
    nil
  )
)

;; Detect closed boundary at picked point (Xref-compatible).
;; When skipIslands is non-nil, disables Island Detection (Nearest ray cast)
;; for faster boundary tracing on dense floorplans.
;; Deletes any inner island boundaries and returns (list maxArea maxEnt),
;; leaving maxEnt alive so the caller can display a polyline preview and
;; later clean it up with ct-clear-preview. Returns nil on failure, and when
;; the largest outline has zero area (it is erased too).
(defun ct-get-area-at (pt skipIslands / lastEnt e ents maxArea maxEnt a obj)
  (setq lastEnt (entlast))
  (if skipIslands
    (command "_.-boundary" "_A" "_I" "_N" "_N" "" "_non" pt "")
    (command "_.-boundary" "_non" pt "")
  )
  (while (> (getvar "CMDACTIVE") 0)
    (command "")
  )
  (setq e (if lastEnt (entnext lastEnt) (entnext)))
  (while e
    (setq ents (cons e ents))
    (setq e (entnext e))
  )
  (setq maxArea nil
        maxEnt  nil
  )
  (foreach ent ents
    (setq obj (vlax-ename->vla-object ent))
    (setq a (vl-catch-all-apply 'vla-get-Area (list obj)))
    (if (and (not (vl-catch-all-error-p a)) (numberp a))
      (if (or (null maxArea) (> a maxArea))
        (setq maxArea a
              maxEnt  ent
        )
      )
    )
  )
  ;; A zero-area result (ZWCAD can trace a self-crossing outline) is no room
  (if (and maxArea (<= maxArea 1e-9))
    (setq maxArea nil
          maxEnt  nil
    )
  )
  ;; Remove any secondary/inner boundary entities immediately
  (foreach ent ents
    (if (not (equal ent maxEnt))
      (entdel ent)
    )
  )
  (if (and maxArea maxEnt)
    (list maxArea maxEnt)
    nil
  )
)

;; Instantly read area and bounding-box center (in UCS) from an existing
;; closed polyline, circle, ellipse, region, or hatch. Returns (list area pt) or nil.
(defun ct-get-area-from-ent (ent / obj a minPt maxPt p1 p2 mid)
  (if (and ent (entget ent))
    (progn
      (setq obj (vlax-ename->vla-object ent))
      (setq a (vl-catch-all-apply 'vla-get-Area (list obj)))
      (if (and (not (vl-catch-all-error-p a)) (numberp a) (> a 0.0))
        (progn
          (if (not (vl-catch-all-error-p
                     (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt))))
            (progn
              (setq p1  (vlax-safearray->list minPt)
                    p2  (vlax-safearray->list maxPt)
                    mid (list (/ (+ (car p1) (car p2)) 2.0)
                              (/ (+ (cadr p1) (cadr p2)) 2.0)
                              0.0)
              )
              (list a (trans mid 0 1))
            )
            nil
          )
        )
        nil
      )
    )
    nil
  )
)

;; Highlight the detected boundary polyline in bright green as a quick preview
(defun ct-show-preview (ent / obj)
  (if (and ent (entget ent))
    (progn
      (setq obj (vlax-ename->vla-object ent))
      (vl-catch-all-apply 'vla-put-Color (list obj 3)) ; ACI 3 = Green
      (vl-catch-all-apply 'vla-Update (list obj))
      (redraw ent 3) ; Highlight
    )
  )
)

;; Clear the preview polyline:
;; - If owned is nil (pre-existing selected object): only unhighlight it.
;; - If owned is non-nil and keepBoundary is non-nil: assign targetLayer, ByLayer, unhighlight.
;; - If owned is non-nil and keepBoundary is nil: delete temporary boundary.
(defun ct-clear-preview (ent keepBoundary bndryLayer owned / obj resolvedLayer)
  (if (and ent (entget ent))
    (cond
      ((not owned)
       (redraw ent 4) ; Unhighlight existing object only
      )
      (keepBoundary
       (setq obj           (vlax-ename->vla-object ent)
             resolvedLayer (ct-resolve-layer bndryLayer)
       )
       (if resolvedLayer
         (vl-catch-all-apply 'vla-put-Layer (list obj resolvedLayer))
       )
       (vl-catch-all-apply 'vla-put-Color (list obj 256)) ; ByLayer
       (vl-catch-all-apply 'vla-Update (list obj))
       (redraw ent 4) ; Unhighlight
      )
      (T
       (entdel ent)
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Tag MTEXT: XDATA, create, rewrite, raw text, placement
;; --------------------------------------------------------------------------

;; Replace appName's XDATA on ent with xdApp ("APPNAME" (code . val) ...),
;; keeping every other app's XDATA. Returns entmod's result (nil on failure).
(defun ct-replace-xdata-app (ent xdApp / appUp edata oldXd otherXd newXd)
  (regapp (car xdApp))
  (setq appUp   (strcase (car xdApp))
        edata   (entget ent '("*"))
        oldXd   (cdr (assoc -3 edata))
        otherXd (vl-remove-if '(lambda (x) (= (strcase (car x)) appUp)) oldXd)
        newXd   (cons -3 (append otherXd (list xdApp)))
  )
  (if (assoc -3 edata)
    (entmod (subst newXd (assoc -3 edata) edata))
    (entmod (append edata (list newXd)))
  )
)

;; Create a tag MTEXT with XDATA attached.
;;   pt: insertion point (UCS); attach: MTEXT attachment (5 = Middle-Center,
;;   8 = Bottom-Center); mtextLayer: layer choice for ct-resolve-layer
;;   ("<Current>" = CLAYER); xdApp: ("APPNAME" (code . val) ...).
;; Returns the new MTEXT ename, or nil on failure.
(defun ct-create-tag-mtext (pt height labelStr attach mtextLayer xdApp / resolvedLayer dxf)
  (regapp (car xdApp))
  (setq resolvedLayer (ct-resolve-layer mtextLayer))
  (setq dxf
    (append
      (list
        '(0 . "MTEXT")
        '(100 . "AcDbEntity")
      )
      (if resolvedLayer
        (list (cons 8 resolvedLayer))
        nil
      )
      (list
        '(100 . "AcDbMText")
        (cons 10 (trans pt 1 0))
        (cons 40 (float height))
        (cons 71 attach)
        (cons 1 labelStr)
        (list -3 xdApp)
      )
    )
  )
  (if (entmake dxf)
    (entlast)
    nil
  )
)

;; Rewrite an existing tag in place: XDATA first (exports read it, so it must
;; never lag the text), then the label text, then the layer (layerChoice via
;; ct-resolve-layer; "<Current>" moves it to CLAYER). Position and height kept.
;; Returns T on success, nil if any step failed (e.g. locked layer).
(defun ct-update-tag (ent xdApp labelStr layerChoice / obj lay)
  (setq obj (vlax-ename->vla-object ent)
        lay (ct-resolve-layer layerChoice)
  )
  (if (null lay) (setq lay (getvar "CLAYER")))
  (and (entget ent)
       (ct-replace-xdata-app ent xdApp)
       (not (vl-catch-all-error-p
              (vl-catch-all-apply 'vla-put-TextString (list obj labelStr))))
       (not (vl-catch-all-error-p
              (vl-catch-all-apply 'vla-put-Layer (list obj lay))))
  )
)

;; Raw MTEXT contents (DXF 3 chunks then 1), format codes such as \U+03D5
;; kept, unlike vla-get-TextString, which ZWCAD returns decoded
(defun ct-tag-raw-text (ent / ed out)
  (setq ed (entget ent))
  (foreach g ed
    (if (= (car g) 3) (setq out (strcat (if out out "") (cdr g))))
  )
  (strcat (if out out "") (cdr (assoc 1 ed)))
)

;; Insertion point (UCS) next to a tag, from its WCS bounding box:
;;   side "below": bbox bottom-centre minus half a text height (use attach 2 Top-Center)
;;   side "above": bbox top-centre plus half a text height (use attach 8 Bottom-Center)
;; Returns nil if the bounding box can't be read.
(defun ct-point-next-to-tag (obj height side / res minPt maxPt p1 p2)
  (setq res (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt)))
  (if (vl-catch-all-error-p res)
    nil
    (progn
      (setq p1 (vlax-safearray->list minPt)
            p2 (vlax-safearray->list maxPt)
      )
      (trans
        (list (/ (+ (car p1) (car p2)) 2.0)
              (if (= side "above")
                (+ (cadr p2) (* 0.5 height))
                (- (cadr p1) (* 0.5 height)))
              (caddr p1))
        0 1
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Undo grouping for batch edits. *ct-undo-open* is common's own flag so a
;; tool's *error* handler can close a group left open by a cancel/error.
;; --------------------------------------------------------------------------
(defun ct-undo-begin ()
  (ct-undo-end) ; close a stale group left open by an earlier failed run
  (vla-StartUndoMark (vla-get-ActiveDocument (vlax-get-acad-object)))
  (setq *ct-undo-open* T)
)

(defun ct-undo-end ()
  (if *ct-undo-open*
    (progn
      (vla-EndUndoMark (vla-get-ActiveDocument (vlax-get-acad-object)))
      (setq *ct-undo-open* nil)
    )
  )
)

;; --------------------------------------------------------------------------
;; Nested commands: a tool's long prompt loop runs ZWCAD commands inside
;; itself (keyword Cmd) and comes back to the same prompt with its state kept.
;; --------------------------------------------------------------------------

;; Commands ct-run-nested refuses: they would undo the tool's own work behind
;; its Undo record, or switch / close the drawing while the tool runs
(setq *ct-nested-refused* '("U" "UNDO" "OOPS" "MREDO" "REDO" "CLOSE" "CLOSEALL" "OPEN"
                            "NEW" "QNEW" "QUIT" "EXIT"))

;; Start command cmdName and hand every prompt to the user until it ends.
;; Esc ends only this command (caught here, the command is cancelled), never
;; the calling tool. CMDECHO is 1 while it runs (prompts must show).
;; Returns T when it ended normally, nil when cancelled.
(defun ct-cmd-pause (cmdName / oldEcho r)
  (setq oldEcho (getvar "CMDECHO"))
  (setvar "CMDECHO" 1)
  (setq r (vl-catch-all-apply 'ct-cmd-pause-1 (list cmdName)))
  (if (vl-catch-all-error-p r)
    ;; (command) with no arguments cancels; bounded in case it can't
    (repeat 3 (if (= 1 (logand 1 (getvar "CMDACTIVE"))) (command)))
  )
  (setvar "CMDECHO" oldEcho)
  (not (vl-catch-all-error-p r))
)

(defun ct-cmd-pause-1 (cmdName)
  (command cmdName)
  ;; bit 1 only: bits 4 (script) / 8 (dialog) can stay set and would loop forever
  (while (= 1 (logand 1 (getvar "CMDACTIVE")))
    (command pause)
  )
  T
)

;; Name is a LISP command (C:name is defined): those can't go through (command)
(defun ct-lisp-cmd-p (name / sym v)
  ;; _ROOMS / _.CHWNET / -SDIST name the same C: function
  (setq name (vl-string-left-trim "_.-" name))
  (setq sym (vl-catch-all-apply 'read (list (strcat "C:" name))))
  (and (not (vl-catch-all-error-p sym))
       (= (type sym) 'SYM)
       (setq v (vl-catch-all-apply 'eval (list sym)))
       (not (vl-catch-all-error-p v))
       (member (type v) '(SUBR USUBR EXRXSUBR LIST)))
)

;; Cmd keyword body: ask for ZWCAD commands and run each (ct-cmd-pause) until
;; Enter or Esc at the prompt. LISP commands (ours or any other) and
;; *ct-nested-refused* (undo, document switches) are refused;
;; a name may hold letters, digits, - _ . only (-LAYER, _.PLINE).
;; toolName: the tool's logger name (ct-log-event) for NESTED_CMD events.
;; Returns the number of commands run.
(defun ct-run-nested (toolName / name n done ok)
  (setq n 0)
  (princ "\nRun ZWCAD commands; Enter goes back to where you were.")
  (while (not done)
    (setq name (vl-catch-all-apply 'getstring (list "\nCommand to run <back>: ")))
    (if (or (vl-catch-all-error-p name) (null name))
      (setq name ""))
    (setq name (vl-string-trim " \t" name))
    (if (= (substr name 1 1) "'") (setq name (substr name 2)))
    (cond
      ((= name "") (setq done T))
      ((not (vl-every '(lambda (c) (or (<= 65 c 90) (<= 97 c 122) (<= 48 c 57) (member c '(45 46 95))))
                      (vl-string->list name)))
       (princ (strcat "\n\"" name "\" is not a command name.")))
      ((ct-lisp-cmd-p name)
       (princ (strcat "\n" (strcase name) " is a LISP command and can't run inside another one."))
       (ct-log-event toolName "INFO" "NESTED_CMD"
         (list (cons "cmd" (strcase name)) (cons "outcome" "refused_lisp"))))
      ;; undo and document switches would break the tool's own Undo / state
      ((member (strcase (vl-string-left-trim "_.-" name)) *ct-nested-refused*)
       (princ (strcat "\n" (strcase name) " can't run here: use the tool's own Undo, or finish the tool first."))
       (ct-log-event toolName "INFO" "NESTED_CMD"
         (list (cons "cmd" (strcase name)) (cons "outcome" "refused"))))
      (T
       (setq ok (ct-cmd-pause name)
             n  (1+ n))
       (ct-log-event toolName "INFO" "NESTED_CMD"
         (list (cons "cmd" (strcase name)) (cons "outcome" (if ok "done" "cancelled")))))
    )
  )
  n
)

(princ)
