;;; ==========================================================================
;;; ChwNet.lsp - Entry Point & Module Loader for ChwNet (ZWCAD)
;;; CHW network sizing: flows from HvacRoom room tags, summed leaf to root over
;;; the single-line supply/return pipes, sized with EDRC-STD-H-PD-001.
;;; CHWBRANCH draws supply/return branch tie-ins with their fittings.
;;; CHWNETEXPORT writes the pipe / fitting BOQ (CSV).
;;; Commands: CHWNET, CHWBRANCH, CHWNETEXPORT, CNDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun cn-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun cn-resolve-root-dir (/ p)
  (cond
    ((and *cn-root-dir* (findfile (strcat *cn-root-dir* "src/cn_graph.lsp")))
     *cn-root-dir*
    )
    ((setq p (findfile "ChwNet.lsp"))
     (cn-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "ChwNet/ChwNet.lsp"))
     (cn-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/cn_graph.lsp"))
     (cn-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/cn_graph.lsp"))
     (cn-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate ChwNet.lsp (add folder to Support Path to skip)" "ChwNet.lsp" "lsp" 0))
     (cn-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun cn-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *cn-root-dir*
    (setq parent (vl-filename-directory
                   (substr *cn-root-dir* 1 (1- (strlen *cn-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (cn-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun cn-load-common (/ dir)
  (setq dir (cn-resolve-common-dir))
  (cond
    ((null dir)
     (princ "\nError: Could not locate CadCustomTools common/ folder (add the CadCustomTools root to the Support Path).")
     nil
    )
    (T
     (load (strcat dir "ct_boot.lsp"))
     (ct-load-common dir)
    )
  )
)

(defun cn-load-modules (/ modules ok modPath)
  (setq *cn-root-dir* (cn-resolve-root-dir))
  (if (null *cn-root-dir*)
    (progn
      (princ "\nError: Could not locate ChwNet src/ modules.")
      nil
    )
    (progn
      (setq ok (cn-load-common))
      (setq modules '("src/cn_log.lsp"
                      "src/cn_state.lsp"
                      "src/cn_graph.lsp"
                      "src/cn_term.lsp"
                      "src/cn_size.lsp"
                      "src/cn_branch.lsp"
                      "src/cn_export.lsp"
                      "src/cn_dialog.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *cn-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if cn-log-event
        (cn-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir" *cn-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"       (cn-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *cn-loaded* (cn-load-modules))

;; --------------------------------------------------------------------------
;; Commands
;; --------------------------------------------------------------------------

;; Pick a service root (riser end). Enter reuses the one stored in the drawing.
(defun cn-pick-root (svc label / prev pt)
  (setq prev (cn-get-root svc))
  (setq pt (getpoint (strcat "\nPick the " label " root (riser end of the header)"
                             (if prev " <last>" "") ": ")))
  (cond
    (pt   (cn-set-root svc (trans pt 1 0)))
    (prev prev)
    (T    nil)
  )
)

(defun cn-res-get (res k) (cdr (assoc k res)))

(defun cn-report (res)
  (if (cn-res-get res "error")
    (princ (strcat "\n" (cn-res-get res "svc") ": no pipes on the layer."))
    (princ (strcat "\n" (cn-res-get res "svc") ": " (rtos (cn-res-get res "root_gpm") 2 *cn-prec*) " gpm at the root, "
                   (itoa (cn-res-get res "runs")) " run(s); tags placed " (itoa (cn-res-get res "placed"))
                   ", updated " (itoa (cn-res-get res "updated")) ", erased " (itoa (cn-res-get res "erased"))
                   (if (> (cn-res-get res "failed") 0) (strcat "; " (itoa (cn-res-get res "failed")) " tag(s) could NOT be written (locked layer?)") "")
                   (if (> (cn-res-get res "loops") 0) (strcat "; " (itoa (cn-res-get res "loops")) " LOOP edge(s) (yellow)") "")
                   (if (> (cn-res-get res "open_unloaded") 0) (strcat "; " (itoa (cn-res-get res "open_unloaded")) " open end(s) without a terminal (red X)") "")
                   (if (> (cn-res-get res "unmatched") 0) (strcat "; " (itoa (cn-res-get res "unmatched")) " terminal(s) not near an open end") "")
                   (if (> (cn-res-get res "root_dist") *cn-gap-tol*) (strcat "; root pick is " (rtos (cn-res-get res "root_dist") 2 0) " away from the nearest pipe node") "")))
  )
)

(defun c:CHWNET (/ *error* oldEcho keepLoop rc tf flows rootS rootR resS resR outcome)
  (defun *error* (msg)
    (if *cn-dlg-id* (progn (unload_dialog *cn-dlg-id*) (setq *cn-dlg-id* nil)))
    (redraw)
    (if ct-undo-end (ct-undo-end))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if cn-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (cn-log-error msg)
        (cn-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not *cn-loaded*)
    (setq *cn-loaded* (cn-load-modules))
  )

  (if (not *cn-loaded*)
    (princ "\nChwNet could not start because required modules failed to load.")
    (progn
      (setq oldEcho  (getvar "CMDECHO")
            keepLoop T
            outcome  "cancelled")
      (setvar "CMDECHO" 0)
      (cn-log-begin "CHWNET" nil)
      (while keepLoop
        (setq rc (cn-show-dialog))
        (cn-log-event "INFO" "DIALOG_CLOSE"
          (list (cons "rc" rc)
                (cons "s_layer" *cn-s-layer*) (cons "r_layer" *cn-r-layer*)
                (cons "tag_layer" *cn-tag-layer*)
                (cons "vtag_layer" *cn-vtag-layer*) (cons "vtag_height" *cn-vtag-height*)
                (cons "gap_tol" *cn-gap-tol*) (cons "match_rad" *cn-match-rad*)
                (cons "height" *cn-height*) (cons "prec" *cn-prec*)
                (cons "pipe_unit" *cn-pipe-unit*) (cons "pipe_min_idx" *cn-pipe-min-idx*)
                (cons "tag_s" (cn-log-bool (= *cn-tag-s* "1")))
                (cons "tag_r" (cn-log-bool (= *cn-tag-r* "1")))))
        (cond
          ((= rc 2) (cn-pick-terminals))
          ((= rc 1) (setq keepLoop nil outcome "run"))
          (T        (setq keepLoop nil))
        )
      )
      (if (= outcome "run")
        (progn
          (setq tf    (cn-terminal-flows (cn-get-terminals))
                flows (car tf))
          (if (> (cadr tf) 0)
            (princ (strcat "\nWarning: " (itoa (cadr tf)) " terminal(s) link to a room tag that no longer exists (0 gpm)."))
          )
          (if (null flows)
            (progn
              (princ "\nNo terminals stored in this drawing. Use Terminals... first.")
              (setq outcome "no_terminals")
            )
            (progn
              (setq rootS (cn-pick-root "S" "SUPPLY")
                    rootR (cn-pick-root "R" "RETURN"))
              (redraw)
              (ct-undo-begin)
              (if rootS (setq resS (cn-size-network "S" *cn-s-layer* rootS flows (= *cn-tag-s* "1"))))
              (if rootR (setq resR (cn-size-network "R" *cn-r-layer* rootR flows (= *cn-tag-r* "1"))))
              (ct-undo-end)
              (if resS (cn-report resS))
              (if resR (cn-report resR))
              (setq outcome (if (or resS resR) "done" "no_root"))
            )
          )
        )
      )
      (setvar "CMDECHO" oldEcho)
      (cn-log-end outcome
        (list (cons "terminals" (length flows))
              (cons "missing_tags" (if tf (cadr tf) 0))))
    )
  )
  (princ)
)

;; Pick both headers. Returns (sSegs rSegs) or nil.
(defun cn-pick-headers (/ hS hR)
  (if (setq hS (cn-pick-header "SUPPLY" *cn-s-layer*))
    (setq hR (cn-pick-header "RETURN" *cn-r-layer*))
  )
  (cn-unhilite)   ; the pick highlight would otherwise stay until REGEN
  (if (and hS hR) (list hS hR) nil)
)

;; Number of block inserts (fitting symbols, not labels) among enames
(defun cn-count-inserts (enames / n)
  (setq n 0)
  (foreach e enames
    (if (and e (entget e) (= (cdr (assoc 0 (entget e))) "INSERT")) (setq n (1+ n)))
  )
  n
)

;; Remove the last record equal to rec from lst (earlier duplicates stay)
(defun cn-remove-last (rec lst / out found)
  (foreach x (reverse lst)
    (if (and (not found) (equal x rec 1e-9))
      (setq found T)
      (setq out (cons x out))
    )
  )
  out
)

(defun c:CHWBRANCH (/ *error* oldEcho fits heads pt wpt plan side kw keepGoing previewing
                      term sEnt rEnt fS fR lastRec terms added undone skipped left)
  (defun *error* (msg)
    (redraw)
    (if cn-unhilite (cn-unhilite))
    ;; a branch half-built when the error hit: remove its pieces
    (foreach e *cn-pending* (if (and e (entget e)) (entdel e)))
    (setq *cn-pending* nil)
    (if ct-undo-end (ct-undo-end))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if cn-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (cn-log-error msg)
        (cn-log-end "cancelled" (list (cons "added" added) (cons "undone" undone)))
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not *cn-loaded*)
    (setq *cn-loaded* (cn-load-modules))
  )
  (if (not *cn-loaded*)
    (princ "\nChwNet could not start because required modules failed to load.")
    (progn
      (setq oldEcho (getvar "CMDECHO")
            added   0
            undone  0
            skipped 0)
      (setvar "CMDECHO" 0)
      (cn-log-begin "CHWBRANCH"
        (list (cons "s_layer" *cn-s-layer*) (cons "r_layer" *cn-r-layer*)
              (cons "ret_offset" *cn-ret-offset*) (cons "fit_scale" *cn-fit-scale*)
              (cons "fit_start" *cn-fit-start*) (cons "fit_gap" *cn-fit-gap*)
              (cons "vtag_layer" *cn-vtag-layer*) (cons "vtag_height" *cn-vtag-height*)))
      (cn-ensure-layer *cn-vtag-layer*)
      (setq fits (cn-load-fittings))
      (if (null fits)
        (princ (strcat "\nWarning: no fittings in " *cn-root-dir* "blocks/blocks.csv; branches only."))
      )
      (if (and (= (getvar "TILEMODE") 0) (= (getvar "CVPORT") 1))
        (progn
          (princ "\nCHWBRANCH works in model space: switch to the Model tab or into a viewport.")
          (setq heads nil))
        (setq heads (cn-pick-headers))
      )
      (redraw)
      (setq keepGoing (and heads T))
      (while keepGoing
        (initget "Header Undo Done")
        (setq pt (getpoint "\nTerminal point (supply connection) [Header/Undo/Done] <Done>: "))
        (cond
          ((or (null pt) (= pt "Done"))
           (setq keepGoing nil))
          ((= pt "Header")
           (if (setq plan (cn-pick-headers)) (setq heads plan))
           (redraw))
          ((= pt "Undo")
           (if (null lastRec)
             (princ "\nNothing to undo.")
             (progn
               (setq left 0)
               (foreach e (car lastRec)
                 (if (entget e) (entdel e))
                 (if (entget e) (setq left (1+ left)))   ; still there: locked layer
               )
               (setq terms (cn-remove-last (cadr lastRec) (cn-get-terminals)))
               (cn-set-terminals terms)
               (cn-log-event (if (> left 0) "WARN" "INFO") "BRANCH_UNDONE"
                 (list (cons "x" (car (cadr lastRec))) (cons "y" (cadr (cadr lastRec)))
                       (cons "left" left)))
               (setq lastRec nil undone (1+ undone))
               (if (> left 0)
                 (princ (strcat "\nTerminal removed, but " (itoa left)
                                " object(s) could not be erased (locked layer?)."))
                 (princ "\nLast branch removed."))
             )
           ))
          (T
           (setq wpt (cn-pt2 (trans pt 1 0)) side 1 previewing T kw nil)
           (while previewing
             (setq plan (cn-branch-plan wpt (car heads) (cadr heads) side))
             (redraw)
             (if (null plan)
               (progn
                 (princ "\nThat point is on a header; pick the unit's connection point.")
                 (setq previewing nil kw "Skip"))
               (progn
                 (cn-draw-path (car plan) 3)
                 (cn-draw-path (cadr plan) 1)
                 (initget "Accept Flip Skip")
                 (setq kw (getkword "\nSupply green, return red [Accept/Flip/Skip] <Accept>: "))
                 (cond
                   ((= kw "Flip") (setq side (- side)))
                   ((= kw "Skip") (setq previewing nil))
                   ((cn-paths-overlap-p (car plan) (cadr plan))
                    (princ (strcat "\nSupply and return would run along the same line past the"
                                   " header end. Skip and draw this one by hand, or extend a header.")))
                   (T (setq kw "Accept" previewing nil)))
               ))
           )
           (redraw)
           (if (and (= kw "Accept") (setq term (cn-pick-flow wpt)))
             (progn
               ;; the return network matches this branch's own start point
               (setq term (append term (list (car (car (cadr plan))) (cadr (car (cadr plan))))))
               (ct-undo-begin)
               (setq sEnt         (cn-make-pline (car plan) *cn-s-layer*)
                     *cn-pending* (list sEnt)
                     rEnt         (cn-make-pline (cadr plan) *cn-r-layer*)
                     *cn-pending* (list sEnt rEnt)
                     fS           (cn-place-fittings "S" (car plan) *cn-s-layer* fits)
                     *cn-pending* (append *cn-pending* (car fS))
                     fR           (cn-place-fittings "R" (cadr plan) *cn-r-layer* fits)
                     *cn-pending* nil)
               (ct-undo-end)
               (cn-set-terminals (append (cn-get-terminals) (list term)))
               (setq lastRec (list (vl-remove nil (append (list sEnt rEnt) (car fS) (car fR))) term)
                     added   (1+ added))
               (if (/= (strcat (cadr fS) (cadr fR)) "")
                 (princ (strcat "\nWarning: " (cadr fS) (cadr fR)))
               )
               (if (or (= (length (car plan)) 3) (= (length (cadr plan)) 3))
                 (princ "\nNote: L-bend branch (past the header end). Check that supply and return don't overlap.")
               )
               (cn-log-event (if (= (strcat (cadr fS) (cadr fR)) "") "INFO" "WARN") "BRANCH_ADDED"
                 (list (cons "x" (car wpt)) (cons "y" (cadr wpt))
                       (cons "side" side)
                       (cons "tag_handle" (caddr term))
                       (cons "typed_gpm" (cadddr term))
                       (cons "s_handle" (if sEnt (cn-log-handle sEnt) ""))
                       (cons "r_handle" (if rEnt (cn-log-handle rEnt) ""))
                       (cons "s_vertices" (length (car plan)))
                       (cons "r_vertices" (length (cadr plan)))
                       (cons "s_fittings" (cn-count-inserts (car fS)))
                       (cons "r_fittings" (cn-count-inserts (car fR)))
                       (cons "labels" (- (+ (length (car fS)) (length (car fR)))
                                         (cn-count-inserts (car fS)) (cn-count-inserts (car fR))))
                       (cons "warning" (strcat (cadr fS) (cadr fR)))))
             )
             (setq skipped (1+ skipped))
           ))
        )
      )
      (redraw)
      (setvar "CMDECHO" oldEcho)
      (princ (strcat "\n" (itoa added) " branch(es) added. Run CHWNET to size and tag them."))
      (cn-log-end (if heads "done" "no_header")
        (list (cons "added" added) (cons "undone" undone) (cons "skipped" skipped)))
    )
  )
  (princ)
)

(defun c:CHWNETEXPORT (/ *error* oldEcho rootS rootR path res)
  (defun *error* (msg)
    (if *cn-export-fp* (progn (vl-catch-all-apply 'close (list *cn-export-fp*)) (setq *cn-export-fp* nil)))
    (if *cn-dimzin* (progn (setvar "DIMZIN" *cn-dimzin*) (setq *cn-dimzin* nil)))
    (redraw)
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if cn-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (cn-log-error msg)
        (cn-log-end "cancelled" nil)
      )
    )
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )

  (if (not *cn-loaded*)
    (setq *cn-loaded* (cn-load-modules))
  )
  (if (not *cn-loaded*)
    (princ "\nChwNet could not start because required modules failed to load.")
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (setvar "CMDECHO" 0)
      (cn-log-begin "CHWNETEXPORT"
        (list (cons "s_layer" *cn-s-layer*) (cons "r_layer" *cn-r-layer*)
              (cons "pipe_unit" *cn-pipe-unit*) (cons "pipe_min_idx" *cn-pipe-min-idx*)))
      (cond
        ((null (cn-get-terminals))
         (princ "\nNo terminals stored in this drawing. Run CHWNET or CHWBRANCH first.")
         (cn-log-end "no_terminals" nil))
        (T
         ;; the roots CHWNET used; asked for only when none is stored
         (setq rootS (if (cn-get-root "S") (cn-get-root "S") (cn-pick-root "S" "SUPPLY"))
               rootR (if (cn-get-root "R") (cn-get-root "R") (cn-pick-root "R" "RETURN"))
               path  (getfiled "Export CHW pipe and fitting BOQ (CSV)"
                               (strcat (getvar "DWGPREFIX") (vl-filename-base (getvar "DWGNAME")) "_CHW_BOQ.csv")
                               "csv" 1))
         (cond
           ((null path)
            (cn-log-event "INFO" "EXPORT_CANCELLED" nil)
            (cn-log-end "cancelled" nil))
           ((null (assoc "error" (setq res (cn-export-boq path rootS rootR))))
            ;; loop / open-end marks stay on screen with the printed warnings
            (cn-log-event (if (cdr (assoc "skipped" res)) "WARN" "INFO") "EXPORT_COMPLETE" res)
            (princ (strcat "\nCHW BOQ written to: " path))
            (cn-log-end "done" nil))
           (T
            (redraw)
            (cn-log-event "ERROR" "EXPORT_ERROR"
              (list (cons "reason" (cdr (assoc "error" res))) (cons "csv_path" path)
                    (cons "skipped" (cdr (assoc "skipped" res)))))
            (princ (if (= (cdr (assoc "error" res)) "open_failed")
                     (strcat "\nError: could not open " path " for writing (open in Excel?).")
                     "\nNothing to export: neither network could be sized. No file written."))
            (cn-log-end "error" nil))
         ))
      )
      (setvar "CMDECHO" oldEcho)
    )
  )
  (princ)
)

(defun c:CNDEBUG ()
  (if (not *cn-loaded*)
    (setq *cn-loaded* (cn-load-modules))
  )
  (if *cn-loaded*
    (cn-log-debug-cmd)
    (princ "\nChwNet modules are not loaded.")
  )
  (princ)
)

(if *cn-loaded*
  (princ "\nChwNet loaded. Commands: CHWNET, CHWBRANCH, CHWNETEXPORT, CNDEBUG\n")
)
(princ)
