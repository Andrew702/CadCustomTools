;;; ==========================================================================
;;; SimpleDistribution.lsp - Entry Point & Module Loader for SimpleDistribution (ZWCAD)
;;; Commands: SDIST, SDEXPORT, SDDEBUG
;;; ==========================================================================

(vl-load-com)

;; --------------------------------------------------------------------------
;; Module Loader
;; --------------------------------------------------------------------------

(defun sd-ensure-trailing-slash (dir)
  (if (and dir (> (strlen dir) 0))
    (if (member (substr dir (strlen dir) 1) '("\\" "/"))
      dir
      (strcat dir "/")
    )
    ""
  )
)

(defun sd-resolve-root-dir (/ p)
  (cond
    ((and *sd-root-dir* (findfile (strcat *sd-root-dir* "src/sd_state.lsp")))
     *sd-root-dir*
    )
    ((setq p (findfile "SimpleDistribution.lsp"))
     (sd-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "SimpleDistribution/SimpleDistribution.lsp"))
     (sd-ensure-trailing-slash (vl-filename-directory p))
    )
    ((setq p (findfile "src/sd_state.lsp"))
     (sd-ensure-trailing-slash (vl-filename-directory (vl-filename-directory p)))
    )
    ((findfile (strcat (getvar "DWGPREFIX") "src/sd_state.lsp"))
     (sd-ensure-trailing-slash (getvar "DWGPREFIX"))
    )
    ((setq p (getfiled "Locate SimpleDistribution.lsp (add folder to Support Path to skip)" "SimpleDistribution.lsp" "lsp" 0))
     (sd-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

(defun sd-resolve-common-dir (/ p parent)
  ;; Sibling of the tool folder: strip the trailing slash, take the parent
  ;; directory and append common/ (no ".." so findfile never has to normalise it)
  (if *sd-root-dir*
    (setq parent (vl-filename-directory
                   (substr *sd-root-dir* 1 (1- (strlen *sd-root-dir*))))))
  (cond
    ((and parent (findfile (strcat parent "/common/ct_boot.lsp")))
     (strcat parent "/common/")
    )
    ((setq p (findfile "common/ct_boot.lsp"))
     (sd-ensure-trailing-slash (vl-filename-directory p))
    )
    (T nil)
  )
)

;; Load the shared runtime (common/ct_*.lsp). Returns T on success.
(defun sd-load-common (/ dir)
  (setq dir (sd-resolve-common-dir))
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

(defun sd-load-modules (/ modules ok modPath)
  (setq *sd-root-dir* (sd-resolve-root-dir))
  (if (null *sd-root-dir*)
    (progn
      (princ "\nError: Could not locate SimpleDistribution src/ modules.")
      nil
    )
    (progn
      (setq ok (sd-load-common))
      (setq modules '("src/sd_log.lsp"
                      "src/sd_state.lsp"
                      "src/sd_calc.lsp"
                      "src/sd_place.lsp"
                      "src/sd_net.lsp"
                      "src/sd_dialog.lsp"
                      "src/sd_export.lsp")
      )
      (foreach m (if ok modules nil)
        (setq modPath (strcat *sd-root-dir* m))
        (if (findfile modPath)
          (load modPath)
          (progn
            (princ (strcat "\nError: Missing module: " modPath))
            (setq ok nil)
          )
        )
      )
      (if sd-log-event
        (sd-log-event (if ok "INFO" "ERROR") "MODULE_LOAD"
          (list
            (cons "root_dir" *sd-root-dir*)
            (cons "common_dir" (if *ct-root-dir* *ct-root-dir* ""))
            (cons "ok"       (sd-log-bool ok))
          )
        )
      )
      ok
    )
  )
)

(setq *sd-loaded* (sd-load-modules))

;; --------------------------------------------------------------------------
;; COMMANDS RUNNER (sd-run, sd-export-run)
;; --------------------------------------------------------------------------

(defun sd-cancel-msg-p (msg)
  (or (null msg) (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*"))
)

;; Pick an inserted block: name (effective name for dynamic blocks), X scale
;; and layer go into cfg. Returns cfg.
(defun sd-pick-block (cfg / sel o nm)
  (setq sel (vl-catch-all-apply 'entsel (list "\nPick an inserted block: ")))
  (if (vl-catch-all-error-p sel) (setq sel nil)) ; Esc: back to the dialog
  (cond
    ((null sel) cfg)
    ((/= (cdr (assoc 0 (entget (car sel)))) "INSERT")
     (princ "\nThat is not a block insert.")
     cfg)
    (T
     (setq o  (vlax-ename->vla-object (car sel))
           nm (vl-catch-all-apply 'vla-get-EffectiveName (list o)))
     (if (vl-catch-all-error-p nm) (setq nm (vla-get-Name o)))
     (if (not (member (strcase nm) (mapcar 'strcase (sd-block-names))))
       (progn
         (princ (strcat "\n" nm " is an xref or anonymous block: pick a normal block."))
         cfg)
       (sd-cfg-put (sd-cfg-put (sd-cfg-put cfg "block" nm)
                               "scale" (abs (vla-get-XScaleFactor o)))
                   "layer" (vla-get-Layer o))))
  )
)

(defun sd-layer-locked-p (lay / t70)
  (setq t70 (tblsearch "LAYER" lay))
  (and t70 (= 4 (logand 4 (cdr (assoc 70 t70)))))
)

(defun sd-log-cfg (cfg / out kv)
  (foreach kv cfg (setq out (cons kv out)))
  (sd-log-event "INFO" "sd_settings" (reverse out))
)

;; One SDIST pass after the dialog's OK (or a CMd return): lines, side point,
;; plan, preview, then Accept / Settings / Cancel / CMd. Works on sd-run's
;; locals by dynamic scope: picked (lines kept between passes), sidePt, skipDlg
;; (set by CMd: next pass skips the dialog, keeps the side point) and done
;; (set when the run ended; the pass has then called sd-log-end). The test
;; harness calls it from its own command with those variables bound.
(defun sd-run-pass (cfg / lines plan kw res nTot it)
    (if (not skipDlg)
      (progn (sd-settings-save cfg) (sd-log-cfg cfg)))
    ;; back from CMd: lines erased meanwhile are dropped
    (if skipDlg (setq picked (vl-remove-if-not 'entget picked)))
    ;; picked lines are kept when coming back from Settings; the layer
    ;; expansion is redone each pass (the toggle may have changed)
    (if (null picked)
      (progn
        (princ "\nSelect lines in model space (LINE, polyline, ARC, SPLINE): ")
        (setq picked (sd-ss-list (ssget (append *sd-curve-filter* '((410 . "Model"))))))))
    (setq lines (if (and picked (= (sd-cfg cfg "bylayer") "1"))
                  (sd-expand-by-layer picked)
                  picked))
    (sd-log-event "INFO" "sd_selection"
      (list (cons "count" (length lines))
            (cons "by_layer" (sd-log-bool (= (sd-cfg cfg "bylayer") "1")))))
    (cond
      ((null lines)
       (princ "\nSimpleDistribution: no lines selected.")
       (sd-log-end "empty_selection" nil)
       (setq done T))
      (T
       ;; back from CMd: the side point is kept
       (if (not skipDlg) (setq sidePt nil))
       (setq skipDlg nil)
       (if (and (= (sd-cfg cfg "pos") "side") (null sidePt))
         (if (setq sidePt (getpoint "\nPick a point on the side for the blocks: "))
           (setq sidePt (trans sidePt 1 0))))
       (setq plan (sd-make-plan lines cfg sidePt)
             nTot (sd-plan-count plan))
       (foreach it plan
         (sd-log-event (if (nth 6 it) "WARN" "INFO") "sd_line"
           (list (cons "handle"   (nth 1 it))
                 (cons "layer"    (nth 2 it))
                 (cons "length"   (nth 3 it))
                 (cons "n"        (nth 4 it))
                 (cons "blocks"   (length (nth 9 it)))
                 (cons "slid"     (nth 5 it))
                 (cons "merged"   (nth 8 it))
                 (cons "fallback" (sd-log-bool (nth 6 it)))
                 (cons "spacing"  (nth 7 it)))))
       (cond
         ;; network total below the free-end count: back to the dialog
         (*sd-net-short*
          (princ (strcat "\nSimpleDistribution: the total (" (itoa (sd-cfg cfg "count"))
                         ") is below the number of free line ends (" (itoa *sd-net-short*)
                         "); each free end needs a block. Raise the total."))
          (sd-log-event "WARN" "sd_total_short"
            (list (cons "count" (sd-cfg cfg "count")) (cons "free_ends" *sd-net-short*))))
         ((and (= (sd-cfg cfg "pos") "side") (null sidePt))
          (princ "\nSimpleDistribution: no side point picked.")
          (sd-log-end "cancelled" (list (cons "reason" "no_side_point")))
          (setq done T))
         ((= nTot 0)
          (princ "\nSimpleDistribution: nothing to place.")
          (sd-log-end "nothing_to_place" nil)
          (setq done T))
         (T
          (sd-preview plan)
          (princ (strcat "\n" (itoa nTot) " block(s) on " (itoa (length plan)) " line(s)."))
          (initget "Accept Settings Cancel CMd")
          (setq kw (getkword "\nInsert? [Accept/Settings/Cancel/CMd] <Accept>: "))
          (redraw)
          (cond
            ((= kw "Settings") nil) ; back to the dialog, lines kept
            ;; run ZWCAD commands, then re-plan the same lines and preview again
            ((= kw "CMd")
             (ct-run-nested "SimpleDistribution")
             (setq skipDlg T))
            ((= kw "Cancel")
             (princ "\nSimpleDistribution: cancelled.")
             (sd-log-end "cancelled" nil)
             (setq done T))
            ((not (tblsearch "BLOCK" (sd-cfg cfg "block")))
             (princ (strcat "\nBlock not defined in this drawing: " (sd-cfg cfg "block")))
             (sd-log-end "failed" (list (cons "reason" "block_missing")))
             (setq done T))
            ((sd-layer-locked-p (if (= (sd-cfg cfg "layer") "") (getvar "CLAYER") (sd-cfg cfg "layer")))
             (princ "\nThe insert layer is locked: unlock it or pick a block on another layer.")
             (sd-log-end "failed" (list (cons "reason" "layer_locked")))
             (setq done T))
            (T
             (ct-undo-begin)
             (setq res (sd-apply-plan plan cfg))
             (ct-undo-end)
             (sd-log-event "INFO" "sd_replace"
               (list (cons "erased" (cdr (assoc "erased" res)))
                     (cons "failed" (cdr (assoc "erase_failed" res)))))
             (sd-log-event (if (> (cdr (assoc "insert_failed" res)) 0) "WARN" "INFO") "sd_insert"
               (list (cons "count"   (cdr (assoc "inserted" res)))
                     (cons "failed"  (cdr (assoc "insert_failed" res)))
                     (cons "planned" nTot)))
             (princ (strcat "\nSimpleDistribution: " (itoa (cdr (assoc "inserted" res)))
                            " x " (sd-cfg cfg "block") " on " (itoa (length plan)) " line(s)"
                            (if (> (cdr (assoc "erased" res)) 0)
                              (strcat ", replaced " (itoa (cdr (assoc "erased" res))) " old") "")
                            (if (> (cdr (assoc "erase_failed" res)) 0)
                              (strcat ", " (itoa (cdr (assoc "erase_failed" res))) " old on locked layers kept") "")
                            (if (> (cdr (assoc "insert_failed" res)) 0)
                              (strcat ", " (itoa (cdr (assoc "insert_failed" res))) " failed") "")
                            "."))
             (sd-log-end "applied" (list (cons "inserted" (cdr (assoc "inserted" res)))))
             (setq done T)))))))
)

(defun sd-run (/ *error* oldEcho cfg act picked sidePt res done skipDlg)
  (defun *error* (msg)
    (redraw)
    (ct-undo-end)
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if (sd-cancel-msg-p msg)
      (sd-log-end "cancelled" nil)
      (progn (sd-log-error msg) (princ (strcat "\nError: " msg))))
    (princ)
  )
  (if (not *sd-loaded*)
    (princ "\nSimpleDistribution could not start because required modules failed to load.")
    (progn
      (setq oldEcho (getvar "CMDECHO"))
      (sd-log-begin "SDIST" nil)
      (setvar "CMDECHO" 0)
      (setq cfg (sd-settings-load))
      (while (not done)
        ;; dialog (Pick < loops back to it); skipped after CMd (same settings)
        (if skipDlg
          (setq act "ok")
          (progn
            (setq act "pick")
            (while (= act "pick")
              (setq res (sd-show-dialog cfg)
                    act (car res)
                    cfg (cdr res))
              (if (= act "pick") (setq cfg (sd-pick-block cfg)))
            )))
        (cond
          ((/= act "ok")
           (princ "\nSimpleDistribution: cancelled.")
           (sd-log-end "cancelled" nil)
           (setq done T))
          (T (sd-run-pass cfg)))
      )
      (setvar "CMDECHO" oldEcho)
    )
  )
  (princ)
)

(defun sd-export-run (/ *error* path res)
  (defun *error* (msg)
    (if *sd-export-fp* (progn (close *sd-export-fp*) (setq *sd-export-fp* nil)))
    (if (sd-cancel-msg-p msg)
      (sd-log-end "cancelled" nil)
      (progn (sd-log-error msg) (princ (strcat "\nError: " msg))))
    (princ)
  )
  (if (not *sd-loaded*)
    (princ "\nSimpleDistribution could not start because required modules failed to load.")
    (progn
      (sd-log-begin "SDEXPORT" nil)
      (setq path (getfiled "Save SimpleDistribution count CSV"
                           (strcat (getvar "DWGPREFIX") (vl-filename-base (getvar "DWGNAME")) "_sdist.csv")
                           "csv" 1))
      (cond
        ((null path)
         (sd-log-end "cancelled" nil))
        ((null (setq res (sd-export-csv path)))
         (princ (strcat "\nCould not write " path))
         (sd-log-end "failed" (list (cons "reason" "open_failed") (cons "path" path))))
        (T
         (sd-log-event "INFO" "sd_export"
           (list (cons "path" path)
                 (cons "inserts" (cdr (assoc "inserts" res)))
                 (cons "totals"  (cdr (assoc "totals" res)))
                 (cons "lines"   (cdr (assoc "lines" res)))))
         (princ (strcat "\nSimpleDistribution: " (itoa (cdr (assoc "inserts" res)))
                        " block(s) counted, written to " path))
         (sd-log-end "exported" nil)))
    )
  )
  (princ)
)

;; --------------------------------------------------------------------------
;; COMMANDS: SDIST, SDEXPORT, SDDEBUG
;; --------------------------------------------------------------------------

(defun c:SDIST () (sd-run))
(defun c:SDEXPORT () (sd-export-run))

(defun c:SDDEBUG ()
  (if (not *sd-loaded*)
    (setq *sd-loaded* (sd-load-modules))
  )
  (if *sd-loaded*
    (sd-log-debug-cmd)
    (princ "\nSimpleDistribution modules are not loaded.")
  )
  (princ)
)

(if *sd-loaded*
  (princ "\nSimpleDistribution loaded. Commands: SDIST, SDEXPORT, SDDEBUG")
)
(princ)
