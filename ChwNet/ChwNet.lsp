;;; ==========================================================================
;;; ChwNet.lsp - Entry Point & Module Loader for ChwNet (ZWCAD)
;;; CHW network sizing: flows from Rooms rooms (ROOM_DATA), summed leaf to root over
;;; the single-line supply/return pipes, sized with EDRC-STD-H-PD-001.
;;; Its Branches... button draws supply/return branch tie-ins with their fittings.
;;; CHWNETEXPORT writes the pipe / fitting BOQ (CSV).
;;; Commands: CHWNET, CHWNETEXPORT, CNDEBUG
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
                   (if (> (cn-res-get res "unmatched") 0) (strcat "; " (itoa (cn-res-get res "unmatched")) " terminal(s) not near an open end (magenta X)") "")
                   (if (> (cn-res-get res "root_dist") *cn-gap-tol*) (strcat "; root pick is " (rtos (cn-res-get res "root_dist") 2 0) " away from the nearest pipe node") "")))
  )
)

(defun c:CHWNET (/ *error* oldEcho keepLoop rc tf flows rootS rootR resS resR outcome stale
                   br branches other cleared tres)
  (defun *error* (msg)
    (if *cn-dlg-id* (progn (unload_dialog *cn-dlg-id*) (setq *cn-dlg-id* nil)))
    (redraw)
    (if cn-unhilite (cn-unhilite))
    ;; a branch half-built when the error hit (Branches...): remove its pieces
    (foreach e *cn-pending* (if (and e (entget e)) (vl-catch-all-apply 'entdel (list e))))
    (setq *cn-pending* nil)
    ;; Guide > Draw switched the current layer
    (if *cn-old-clayer*
      (progn (vl-catch-all-apply 'setvar (list "CLAYER" *cn-old-clayer*)) (setq *cn-old-clayer* nil)))
    (if ct-undo-end (ct-undo-end))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if cn-log-error
      (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
        (cn-log-error msg)
        (cn-log-end "cancelled" (list (cons "branches" (if (numberp branches) branches 0))))
      )
    )
    ;; Esc inside Branches...: branches kept so far are drawn but not sized
    (if (and (numberp branches) (> branches 0))
      (princ (strcat "\n" (itoa branches) " branch(es) drawn, not sized yet: run CHWNET > Size + Tag."))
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
            branches 0
            outcome  "cancelled")
      (setvar "CMDECHO" 0)
      (cn-dlg-settings-load)   ; this drawing's saved dialog settings
      (cn-log-begin "CHWNET" (list (cons "dlg_loaded" *cn-dlg-loaded*)))
      ;; rooms synced from a master DWG (Rooms ROOMSSYNC) that was saved since
      (if (setq stale (ct-sync-stale))
        (progn
          (princ (strcat "\nWarning: the master rooms drawing " (vl-filename-base stale)
                         ".dwg was saved after the last ROOMSSYNC; room flows may be out of date. Run ROOMSSYNC first."))
          (cn-log-event "WARN" "ROOMS_STALE" (list (cons "master" stale)))))
      (while keepLoop
        (setq rc (cn-show-dialog))
        (cn-log-event "INFO" "DIALOG_CLOSE"
          (list (cons "rc" rc)
                (cons "s_layer" *cn-s-layer*) (cons "r_layer" *cn-r-layer*)
                (cons "tag_layer" *cn-tag-layer*)
                (cons "vtag_layer" *cn-vtag-layer*) (cons "guide_layer" *cn-guide-layer*)
                (cons "mark_layer" *cn-mark-layer*)
                (cons "mark_vis" (cn-log-bool (= *cn-mark-vis* "1")))
                (cons "gap_tol" *cn-gap-tol*) (cons "match_rad" *cn-match-rad*)
                (cons "height" *cn-height*) (cons "prec" *cn-prec*)
                (cons "pipe_unit" *cn-pipe-unit*) (cons "pipe_min_idx" *cn-pipe-min-idx*)
                (cons "tag_svc" *cn-tag-svc*)
                (cons "tag_tiein" (cn-log-bool (= *cn-tag-tiein* "1")))
                (cons "box_size" *cn-box-size*) (cons "ret_offset" *cn-ret-offset*)
                (cons "fit_start" *cn-fit-start*) (cons "u_width" *cn-u-width*)))
        (cond
          ((= rc 2) (cn-pick-terminals))
          ;; cn-branch-loop keeps branches (this command's local) up to date
          ((= rc 3) (setq br (cn-branch-loop)))
          ((= rc 4) (cn-clear-terminals))
          ((= rc 5) (cn-unsize *cn-tag-svc*))
          ((= rc 1) (setq keepLoop nil outcome "run"))
          (T        (setq keepLoop nil))
        )
      )
      (if (= outcome "run")
        (progn
          (setq tf    (cn-terminal-flows (cn-get-terminals))
                flows (car tf))
          (if (> (cadr tf) 0)
            (princ (strcat "\nWarning: " (itoa (cadr tf)) " terminal(s) link to no Rooms room (erased, or an old HvacRoom tag) (0 gpm)."))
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
              (cn-mark-terminals (cn-get-terminals))   ; labels show the current tag GPM
              ;; both services are sized; only *cn-tag-svc* carries size tags
              (if rootS (setq resS (cn-size-network "S" *cn-s-layer* rootS flows (= *cn-tag-svc* "S"))))
              (if rootR (setq resR (cn-size-network "R" *cn-r-layer* rootR flows (= *cn-tag-svc* "R"))))
              ;; erase the other service's old tags only once the tagged one was sized
              (setq other   (if (= *cn-tag-svc* "S") "R" "S")
                    tres    (if (= *cn-tag-svc* "S") resS resR)
                    cleared (if (and tres (not (cn-res-get tres "error")))
                              (cn-erase-tags other)
                              (list 0 0)))
              (if (> (+ (car cleared) (cadr cleared)) 0)
                (cn-log-event (if (> (cadr cleared) 0) "WARN" "INFO") "TAGS_CLEARED"
                  (list (cons "svc" other) (cons "erased" (car cleared))
                        (cons "failed" (cadr cleared))))
              )
              (if (> (car cleared) 0)
                (princ (strcat "\n" (itoa (car cleared)) " old "
                               (if (= other "S") "supply" "return")
                               " size tag(s) erased (only one service is tagged)."))
              )
              (if (> (cadr cleared) 0)
                (princ (strcat "\nWarning: " (itoa (cadr cleared))
                               " old size tag(s) could not be erased (locked layer?)."))
              )
              (ct-undo-end)
              (if resS (cn-report resS))
              (if resR (cn-report resR))
              (setq outcome (if (or resS resR) "done" "no_root"))
            )
          )
        )
      )
      (setvar "CMDECHO" oldEcho)
      (if (and (= outcome "cancelled") (> branches 0))
        (princ (strcat "\n" (itoa branches) " branch(es) drawn, not sized yet: run CHWNET > Size + Tag."))
      )
      (cn-log-end outcome
        (list (cons "terminals" (length flows))
              (cons "missing_tags" (if tf (cadr tf) 0))
              (cons "branches" branches)))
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

;; Guide > Draw: draw a polyline with PLINE on the guide layer (*cn-guide-layer*,
;; "<Current>" = the current layer; a named one is created if missing) and
;; return it, or nil when nothing was drawn (Esc or no segment). A guide on a
;; pipe layer is drawn anyway, with a warning (sizing would read it as pipe).
;; *cn-old-clayer* lets CHWNET's *error* put the current layer back.
(defun cn-draw-guide (/ lay prev e ptype)
  (setq lay (if (or (null *cn-guide-layer*) (= *cn-guide-layer* "") (= *cn-guide-layer* "<Current>"))
              (getvar "CLAYER")
              (cn-ensure-layer *cn-guide-layer*)))
  (if (member (strcase lay) (list (strcase *cn-s-layer*) (strcase *cn-r-layer*)))
    (progn
      (princ (strcat "\nWarning: the guide goes on pipe layer " lay
                     "; sizing will read it as pipe. Set a Guides layer in CHWNET."))
      (cn-log-event "WARN" "GUIDE_ON_PIPE_LAYER" (list (cons "layer" lay)))))
  (setq *cn-old-clayer* (getvar "CLAYER"))
  (if (not (equal (strcase lay) (strcase *cn-old-clayer*)))
    (if (vl-catch-all-error-p (vl-catch-all-apply 'setvar (list "CLAYER" lay)))
      (progn
        (princ (strcat "\nCan't draw on layer " lay " (frozen?): drawing on " *cn-old-clayer* "."))
        (setq lay *cn-old-clayer*))))
  (princ "\nDraw the guide line (Enter to finish).")
  (setq prev (entlast)
        ptype (getvar "PLINETYPE"))
  (setvar "PLINETYPE" 2)     ; LWPOLYLINE: a heavy POLYLINE isn't read as a guide
  (ct-cmd-pause "_.PLINE")   ; Esc keeps the segments drawn so far, like PLINE
  (setvar "PLINETYPE" ptype)
  (setq e (entlast))
  (vl-catch-all-apply 'setvar (list "CLAYER" *cn-old-clayer*))
  (setq *cn-old-clayer* nil)
  (if (and e (not (equal e prev))) e nil)
)

;; Pick the guide polyline the BTU meter boxes line up on (any layer), or
;; Draw one (cn-draw-guide). Returns its segments, or nil when the user
;; presses Enter (no guide).
(defun cn-pick-guide (/ sel ed segs done drawn e)
  (while (not done)
    (setvar "ERRNO" 0)
    (setq drawn nil)
    (initget "Draw")
    (setq sel (entsel "\nSelect the guide line or polyline for the BTU meter boxes [Draw] <none>: "))
    (if (= sel "Draw")
      (if (setq e (cn-draw-guide))
        (setq sel (list e (getvar "LASTPOINT")) drawn T)
        (setq sel "Draw")))
    (cond
      ((= sel "Draw") (princ "\nNo guide drawn."))
      ((and (null sel) (= (getvar "ERRNO") 7)) (princ "\nNothing selected."))
      ((null sel) (setq done T))
      ((not (member (cdr (assoc 0 (setq ed (entget (car sel))))) '("LINE" "LWPOLYLINE")))
       (princ "\nPick a LINE or polyline."))
      ((null (setq segs (cn-ent-segs (car sel) nil)))
       (princ "\nThat line has no length."))
      (T (setq done T))
    )
  )
  (cn-log-event "INFO" "GUIDE_SET"
    (list (cons "guide" (cn-log-bool segs))
          (cons "handle" (if segs (cn-log-handle (car sel)) ""))
          (cons "segments" (length segs))
          (cons "drawn" (cn-log-bool (and segs drawn)))
          (cons "layer" (if segs (cdr (assoc 8 (entget (car sel)))) ""))))
  segs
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

;; Branches... (CHWNET dialog): pick both headers (and optionally a guide
;; line for the BTU meter boxes), then for each unit point preview the
;; supply/return branches and the box (Accept/Flip/Skip), pick the room (a tag
;; or its boundary) or type the gpm, and draw both branches, their flow arrows
;; and the box block (cn-box-plan). Each branch is stored as a terminal. Runs
;; inside the CHWNET log run;
;; CHWNET's *error* removes a half-built branch (*cn-pending*). Accept / Undo
;; also update CHWNET's local branches count (dynamic scope), so an Esc here
;; still logs and reports the branches kept.
;; Returns (added undone skipped).
(defun cn-branch-loop (/ fits brow guide heads pt wpt plan side kw keepGoing previewing noted
                         term sEnt rEnt fS fR boxE lastRec terms added undone skipped left warn noBox sSeg)
  (setq added 0 undone 0 skipped 0)
  (cn-ensure-layer *cn-vtag-layer*)
  (setq fits (cn-load-fittings)
        brow (cn-box-row))
  (if (null fits)
    (princ (strcat "\nWarning: no flow arrows in " *cn-root-dir* "blocks/blocks.csv."))
  )
  ;; load the arrow blocks and this size's two box blocks now, so the preview
  ;; never defines one
  (foreach ft fits (cn-fit-geom ft))
  (if brow
    (foreach v '("A" "B")
      (if (not (cn-ensure-block (cn-box-name brow v) (strcat *cn-root-dir* "blocks/" (cn-box-name brow v) ".dwg")))
        (princ (strcat "\nWarning: blocks/" (cn-box-name brow v) ".dwg is missing (tools/zwcad_test/make_btu_boxes.py)."))))
  )
  (cond
    ((null brow)
     (princ (strcat "\nNo BTU meter box sizes in " *cn-root-dir* "blocks/box_sizes.csv; Branches can't run."))
     (setq heads nil noBox T))
    ((and (= (getvar "TILEMODE") 0) (= (getvar "CVPORT") 1))
     (princ "\nBranches work in model space: switch to the Model tab or into a viewport.")
     (setq heads nil))
    (T (setq heads (cn-pick-headers)))
  )
  (redraw)
  (setq keepGoing (and heads T))
  (while keepGoing
    (initget "Header Guide Twostep Cmd Undo Done")
    (setq pt (getpoint (strcat "\nTerminal point (supply connection)"
                               (if guide " (guide on)" "")
                               (if *cn-twostep* " (twostep)" "")
                               " [Header/Guide/Twostep/Cmd/Undo/Done] <Done>: ")))
    (cond
      ((or (null pt) (= pt "Done"))
       (setq keepGoing nil))
      ;; run ZWCAD commands here (draw a guide, offset, move...); headers,
      ;; guide and the Undo record are kept (Undo skips objects erased meanwhile)
      ((= pt "Cmd")
       (redraw)
       (ct-run-nested "ChwNet")
       (redraw)
       (princ "\nMoved a header or the guide? Re-pick it with Header / Guide."))
      ((= pt "Header")
       (if (setq plan (cn-pick-headers)) (setq heads plan))
       (redraw))
      ;; Twostep (Andrew 2026-12-10): sticky for the session; each terminal
      ;; then asks which supply header line to connect to
      ((= pt "Twostep")
       (setq *cn-twostep* (not *cn-twostep*))
       (cn-log-event "INFO" "TWOSTEP_SET" (list (cons "on" (cn-log-bool *cn-twostep*))))
       (princ (if *cn-twostep*
                "\nTwostep on: after each terminal point, click the supply header line to connect to."
                "\nTwostep off: branches go to the nearest header line.")))
      ((= pt "Guide")
       (setq guide (cn-pick-guide))
       (princ (if guide "\nGuide set: BTU meter boxes are centred on it." "\nNo guide: boxes go from the header.")))
      ((= pt "Undo")
       (if (null lastRec)
         (princ "\nNothing to undo.")
         (progn
           (setq left 0)
           (foreach e (car lastRec)
             (if (entget e) (vl-catch-all-apply 'entdel (list e)))
             (if (entget e) (setq left (1+ left)))   ; still there: locked layer
           )
           (setq terms (cn-remove-last (cadr lastRec) (cn-get-terminals)))
           (cn-set-terminals terms)
           (cn-mark-terminals terms)
           (cn-log-event (if (> left 0) "WARN" "INFO") "BRANCH_UNDONE"
             (list (cons "x" (car (cadr lastRec))) (cons "y" (cadr (cadr lastRec)))
                   (cons "left" left)))
           (setq lastRec nil undone (1+ undone))
           (if (numberp branches) (setq branches (1- branches)))   ; CHWNET's count
           (if (> left 0)
             (princ (strcat "\nTerminal removed, but " (itoa left)
                            " object(s) could not be erased (locked layer?)."))
             (princ "\nLast branch removed."))
         )
       ))
      ((and *cn-twostep* (null (setq sSeg (cn-pick-header-seg (car heads)))))
       (princ "\nNo header line picked; pick the terminal point again."))
      (T
       (if (not *cn-twostep*) (setq sSeg nil))
       (setq wpt (cn-pt2 (trans pt 1 0)) side 1 previewing T kw nil noted nil)
       (while previewing
         (setq plan (cn-branch-plan wpt (car heads) (cadr heads) side brow guide sSeg))
         (redraw)
         (if (null plan)
           (progn
             (princ "\nThat point is on a header; pick the unit's connection point.")
             (setq previewing nil kw "Skip"))
           (progn
             (cn-preview-plan plan brow)
             (if (and (/= (nth 4 plan) "") (not (equal noted (nth 4 plan))))
               (progn
                 (princ (strcat (if (= (nth 3 plan) "refused") "\nCan't draw this one: " "\nNote: ")
                                (nth 4 plan) "."))
                 (if (= (nth 3 plan) "refused")
                   (cn-log-event "WARN" "BRANCH_REFUSED"
                     (list (cons "x" (car wpt)) (cons "y" (cadr wpt)) (cons "side" side)
                           (cons "reason" (nth 4 plan)) (cons "guide" (cn-log-bool guide)))))
                 (setq noted (nth 4 plan))))
             (initget "Accept Flip Skip")
             (setq kw (getkword "\nSupply green, return red, BTU meter box yellow [Accept/Flip/Skip] <Accept>: "))
             (cond
               ((= kw "Flip") (setq side (- side)))
               ((= kw "Skip") (setq previewing nil))
               ((= (nth 3 plan) "refused")
                (princ (if (wcmatch (nth 4 plan) "*Flip*")
                         "\nThis one can't be drawn as it is: Flip or Skip."
                         "\nThis one can't be drawn as it is: Skip (draw it by hand).")))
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
                 ;; cn-place-fittings / cn-box-insert add each insert to *cn-pending*
                 fS           (cn-place-fittings "S" (car plan) *cn-s-layer* fits)
                 fR           (cn-place-fittings "R" (cadr plan) *cn-r-layer* fits)
                 boxE         (if (caddr plan) (cn-box-insert brow (caddr plan))))
           (setq *cn-pending* nil)
           (ct-undo-end)
           (cn-set-terminals (append (cn-get-terminals) (list term)))
           (cn-mark-terminals (cn-get-terminals))
           (setq lastRec (list (vl-remove nil (append (list sEnt rEnt (if (= (type boxE) 'ENAME) boxE))
                                                      (car fS) (car fR)))
                               term)
                 added   (1+ added)
                 warn    (strcat (cadr fS) (cadr fR) (if (= (type boxE) 'STR) boxE "") (nth 5 plan)))
           (if (numberp branches) (setq branches (1+ branches)))   ; CHWNET's count
           (if (/= warn "")
             (princ (strcat "\nWarning: " warn))
           )
           (cn-log-event (if (= warn "") "INFO" "WARN") "BRANCH_ADDED"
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
                   (cons "route" (nth 3 plan))
                   (cons "mode" (if sSeg "twostep" "nearest"))
                   (cons "elbow" (cn-log-bool (nth 6 plan)))
                   (cons "note" (nth 4 plan))
                   (cons "guide" (cn-log-bool guide))
                   (cons "box_size" (car brow))
                   (cons "box_variant" (if (caddr plan) (caddr (caddr plan)) nil))
                   (cons "box_handle" (if (= (type boxE) 'ENAME) (cn-log-handle boxE) ""))
                   (cons "warning" warn)))
         )
         (setq skipped (1+ skipped))
       ))
    )
  )
  (redraw)
  (princ (strcat "\n" (itoa added) " branch(es) added."))
  (cn-log-event "INFO" "BRANCHES_DONE"
    (list (cons "outcome" (cond (noBox "no_box_sizes") (heads "done") (T "no_header")))
          (cons "added" added) (cons "undone" undone) (cons "skipped" skipped)
          (cons "box_size" (car brow)) (cons "guide" (cn-log-bool guide))))
  (list added undone skipped)
)

(defun c:CHWNETEXPORT (/ *error* oldEcho rootS rootR path res)
  (defun *error* (msg)
    (if *cn-export-fp* (progn (vl-catch-all-apply 'close (list *cn-export-fp*)) (setq *cn-export-fp* nil)))
    (if *cn-dimzin* (progn (setvar "DIMZIN" *cn-dimzin*) (setq *cn-dimzin* nil)))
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
      (setq oldEcho (getvar "CMDECHO"))
      (setvar "CMDECHO" 0)
      (cn-dlg-settings-load)   ; same layers / sizing as the drawing's CHWNET
      (cn-log-begin "CHWNETEXPORT"
        (list (cons "dlg_loaded" *cn-dlg-loaded*)
              (cons "s_layer" *cn-s-layer*) (cons "r_layer" *cn-r-layer*)
              (cons "pipe_unit" *cn-pipe-unit*) (cons "pipe_min_idx" *cn-pipe-min-idx*)))
      (cond
        ((null (cn-get-terminals))
         (princ "\nNo terminals stored in this drawing. Use CHWNET (Terminals... or Branches...) first.")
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
           ((null (assoc "error"
                         (setq res (progn (ct-undo-begin)   ; markers it replaces: one undo
                                          (setq res (cn-export-boq path rootS rootR))
                                          (ct-undo-end)
                                          res))))
            ;; problem markers (open ends, loops, unconnected terminals) were updated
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
  (princ "\nChwNet loaded. Commands: CHWNET, CHWNETEXPORT, CNDEBUG\n")
)
(princ)
