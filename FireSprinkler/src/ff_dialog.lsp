;;; ==========================================================================
;;; FireSprinkler/src/ff_dialog.lsp - Dialog Initialization, Callbacks & Check
;;; ==========================================================================

;; Shared helpers used here live in common/ct_dialog.lsp (ct-dlg-list-index, ct-dlg-fill-list, ct-dlg-get-round-mode, ct-dlg-get-preset) and common/ct_rtypes.lsp (ct-rtypes-load, ct-dlg-rtype-fill, ct-dlg-rtype-get, ct-rtype-allowed-p).

;; Callback: Room Type picked - Start Number follows that type's counter
(defun ff-dlg-on-rtype ()
  (set_tile "startnum" (itoa (ff-get-count (ct-dlg-rtype-get "rtype" *ff-dlg-rtypes*))))
  (ff-dlg-update-preview)
)

;; Helper: read currently selected NFPA 13 hazard class
(defun ff-dlg-get-hazard ()
  (cond
    ((= (get_tile "h_light") "1") "Light")
    ((= (get_tile "h_ord")   "1") "Ordinary")
    ((= (get_tile "h_extra") "1") "Extra")
    (T "Custom")
  )
)

;; Helper: selected pipe size unit
(defun ff-dlg-get-pipe-unit ()
  (if (= (get_tile "pu_mm") "1") "mm" "inch")
)

;; Helper: schedule chosen in the custom_sched popup
(defun ff-dlg-get-custom-sched (/ idx)
  (setq idx (atoi (get_tile "custom_sched")))
  (if (< idx (length *ff-sched-names*))
    (nth idx *ff-sched-names*)
    "Ordinary"
  )
)

;; Enable the custom pipe schedule popup only for the Custom hazard
(defun ff-dlg-sync-sched ()
  (mode_tile "custom_sched" (if (= (ff-dlg-get-hazard) "Custom") 0 1))
)

;; Callback: unit preset radio clicked
(defun ff-dlg-on-preset (preset)
  (cond
    ((= preset "mm") (set_tile "factor" "1e-6"))
    ((= preset "cm") (set_tile "factor" "1e-4"))
    ((= preset "m")  (set_tile "factor" "1"))
    ((= preset "custom") (mode_tile "factor" 2))
  )
  (ff-dlg-update-preview)
)

;; Callback: factor edit_box modified manually
(defun ff-dlg-on-factor (/ fStr)
  (setq fStr (strcase (vl-string-trim " \t" (get_tile "factor")) T))
  (cond
    ((or (= fStr "1e-6") (= fStr "0.000001")) (set_tile "p_mm" "1"))
    ((or (= fStr "1e-4") (= fStr "0.0001"))   (set_tile "p_cm" "1"))
    ((or (= fStr "1")    (= fStr "1.0"))      (set_tile "p_m"  "1"))
    (T (set_tile "p_custom" "1"))
  )
  (ff-dlg-update-preview)
)

;; Callback: NFPA 13 hazard class radio clicked
(defun ff-dlg-on-hazard (haz)
  (cond
    ((= haz "Light")    (set_tile "cov_area" "18.6"))
    ((= haz "Ordinary") (set_tile "cov_area" "12.1"))
    ((= haz "Extra")    (set_tile "cov_area" "9.3"))
    ((= haz "Custom")   (mode_tile "cov_area" 2))
  )
  (ff-dlg-sync-sched)
  (ff-dlg-update-preview)
)

;; Callback: coverage area edit_box modified manually
(defun ff-dlg-on-cov (/ cStr cVal)
  (setq cStr (vl-string-trim " \t" (get_tile "cov_area")))
  (if (ct-valid-number-p cStr)
    (progn
      (setq cVal (atof cStr))
      (cond
        ((equal cVal 18.6 1e-6) (set_tile "h_light" "1"))
        ((equal cVal 12.1 1e-6) (set_tile "h_ord"   "1"))
        ((equal cVal 9.3  1e-6) (set_tile "h_extra" "1"))
        (T                      (set_tile "h_custom" "1"))
      )
    )
    (set_tile "h_custom" "1")
  )
  (ff-dlg-sync-sched)
  (ff-dlg-update-preview)
)

;; Callback: update live label preview inside dialog
(defun ff-dlg-update-preview (/ rt sn ex prStr pr ml sep biasStr bias rmode
                                covStr cov sampleArea sprCount pipeSize)
  (setq rt      (ct-dlg-rtype-get "rtype" *ff-dlg-rtypes*)
        sn      (vl-string-trim " \t" (get_tile "startnum"))
        ex      (get_tile "extra")
        prStr   (vl-string-trim " \t" (get_tile "prec"))
        ml      (get_tile "multiline")
        biasStr (vl-string-trim " \t" (get_tile "bias"))
        rmode   (ct-dlg-get-round-mode)
        covStr  (vl-string-trim " \t" (get_tile "cov_area"))
  )
  (setq pr   (if (ct-valid-uint-p prStr) (min 6 (atoi prStr)) *ff-prec*)
        bias (if (ct-valid-number-p biasStr) (atof biasStr) 0.0)
        cov  (if (and (ct-valid-number-p covStr) (> (atof covStr) 0.0))
               (atof covStr)
               *ff-cov-area*)
  )
  (if (= rt "") (setq rt "Room"))
  (if (= sn "") (setq sn "1"))
  (setq sep (if (= ml "1") " | " " "))

  ;; Sample scaled area = 24.53 m2 before bias and rounding
  (setq sampleArea (ct-calc-area 24.53 1.0 bias pr rmode)
        sprCount   (ff-calc-sprinklers sampleArea cov)
        pipeSize   (ff-calc-pipe-size sprCount
                     (ff-pipe-schedule (ff-dlg-get-hazard) (ff-dlg-get-custom-sched))
                     (ff-dlg-get-pipe-unit))
  )

  (set_tile "preview"
    (ff-format-label (strcat rt "#" sn) sampleArea pr sprCount pipeSize ex sep T)
  )
)

;; Validate all dialog fields and persist to session globals
(defun ff-dlg-validate-and-save (/ rt snStr htStr fStr bStr prStr covStr
                                   sn ht fac bias pr cov mIdx bIdx)
  (set_tile "error" "")
  (setq rt     (ct-dlg-rtype-get "rtype" *ff-dlg-rtypes*)
        snStr  (vl-string-trim " \t" (get_tile "startnum"))
        htStr  (vl-string-trim " \t" (get_tile "height"))
        fStr   (vl-string-trim " \t" (get_tile "factor"))
        bStr   (vl-string-trim " \t" (get_tile "bias"))
        prStr  (vl-string-trim " \t" (get_tile "prec"))
        covStr (vl-string-trim " \t" (get_tile "cov_area"))
  )
  (cond
    ((not (ct-rtype-allowed-p rt *ff-dlg-rtype-rows*))
     (set_tile "error" "Pick a Room Type from the list (common/room_types.csv).")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "rtype") (cons "value" rt)))
     nil
    )
    ((not (ct-valid-uint-p snStr))
     (set_tile "error" "Start Number must be a non-negative integer.")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "startnum") (cons "value" snStr)))
     nil
    )
    ((or (not (ct-valid-number-p htStr)) (<= (atof htStr) 0.0))
     (set_tile "error" "Font Size must be a number greater than 0.")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "height") (cons "value" htStr)))
     nil
    )
    ((or (not (ct-valid-number-p fStr)) (<= (atof fStr) 0.0))
     (set_tile "error" "Scale Factor must be a number greater than 0 (e.g. 1e-6 or 1e-2).")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "factor") (cons "value" fStr)))
     nil
    )
    ((not (ct-valid-number-p bStr))
     (set_tile "error" "Area Bias must be a valid number (positive, 0, or negative).")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "bias") (cons "value" bStr)))
     nil
    )
    ((or (not (ct-valid-uint-p prStr)) (> (atoi prStr) 6))
     (set_tile "error" "Decimals must be an integer between 0 and 6.")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "prec") (cons "value" prStr)))
     nil
    )
    ((or (not (ct-valid-number-p covStr)) (<= (atof covStr) 0.0))
     (set_tile "error" "Area per Sprinkler must be a number greater than 0.")
     (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "cov_area") (cons "value" covStr)))
     nil
    )
    (T
     (setq sn   (atoi snStr)
           ht   (atof htStr)
           fac  (atof fStr)
           bias (atof bStr)
           pr   (atoi prStr)
           cov  (atof covStr)
           mIdx (atoi (get_tile "mtext_layer"))
           bIdx (atoi (get_tile "bndry_layer"))
     )
     (setq *ff-rtype*       rt
           *ff-num*         sn
           *ff-extra*       (get_tile "extra")
           *ff-height*      ht
           *ff-preset*      (ct-dlg-get-preset)
           *ff-factor*      fac
           *ff-factor-str*  fStr
           *ff-bias*        bias
           *ff-round-mode*  (ct-dlg-get-round-mode)
           *ff-prec*        pr
           *ff-hazard*      (ff-dlg-get-hazard)
           *ff-cov-area*    cov
           *ff-cov-str*     covStr
           *ff-pipe-unit*   (ff-dlg-get-pipe-unit)
           *ff-custom-sched* (ff-dlg-get-custom-sched)
           *ff-multiline*   (get_tile "multiline")
           *ff-fast-bndry*  (get_tile "fastbndry")
           *ff-mtext-layer* (if (and *ff-dlg-layers* (< mIdx (length *ff-dlg-layers*)))
                              (nth mIdx *ff-dlg-layers*)
                              "<Current>")
           *ff-bndry-layer* (if (and *ff-dlg-layers* (< bIdx (length *ff-dlg-layers*)))
                              (nth bIdx *ff-dlg-layers*)
                              "<Current>")
     )
     T
    )
  )
)

;; Show modal dialog (returns: 1 = Pick Rooms, 2 = Export CSV, 3 = Append, 0 = Cancel)
(defun ff-show-dialog (/ dclPath dclId rc)
  (setq dclPath (strcat *ff-root-dir* "src/ff_dialog.dcl"))
  (if (not (findfile dclPath))
    (progn
      (ff-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      0
    )
    (progn
      (setq dclId (load_dialog dclPath))
      (if (not (new_dialog "ffsprinkler_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (ff-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize FireSprinkler dialog.")
          0
        )
        (progn
          ;; Build local layer list (excluding Xref layers)
          (setq *ff-dlg-layers* (ct-get-local-layers))
          (ct-dlg-fill-list "mtext_layer" *ff-dlg-layers*)
          (ct-dlg-fill-list "bndry_layer" *ff-dlg-layers*)
          (ct-dlg-fill-list "custom_sched" *ff-sched-names*)

          ;; Room Type list (re-read so edits to the CSV apply at once)
          (setq *ff-dlg-rtype-rows* (ct-rtypes-load)
                *ff-dlg-rtypes*     (ct-dlg-rtype-fill "rtype" *ff-rtype* *ff-dlg-rtype-rows*))
          (if (null *ff-dlg-rtype-rows*)
            (set_tile "error" "common/room_types.csv not found: only the current Room Type is offered.")
          )

          ;; Populate tiles from session state
          (set_tile "startnum"    (itoa (ff-get-count *ff-rtype*)))
          (set_tile "height"      (rtos *ff-height* 2 2))
          (set_tile "extra"       *ff-extra*)
          (set_tile "factor"      *ff-factor-str*)
          (set_tile "bias"        (rtos *ff-bias* 2 4))
          (set_tile "prec"        (itoa *ff-prec*))
          (set_tile "cov_area"    *ff-cov-str*)
          (set_tile "multiline"   *ff-multiline*)
          (set_tile "fastbndry"   *ff-fast-bndry*)
          (set_tile "mtext_layer" (itoa (ct-dlg-list-index *ff-mtext-layer* *ff-dlg-layers*)))
          (set_tile "bndry_layer" (itoa (ct-dlg-list-index *ff-bndry-layer* *ff-dlg-layers*)))
          (set_tile "custom_sched" (itoa (ct-dlg-list-index *ff-custom-sched* *ff-sched-names*)))
          (set_tile (if (= *ff-pipe-unit* "mm") "pu_mm" "pu_inch") "1")

          (cond
            ((= *ff-preset* "mm") (set_tile "p_mm" "1"))
            ((= *ff-preset* "cm") (set_tile "p_cm" "1"))
            ((= *ff-preset* "m")  (set_tile "p_m"  "1"))
            (T                    (set_tile "p_custom" "1"))
          )
          (cond
            ((= *ff-round-mode* "up")   (set_tile "rnd_up"   "1"))
            ((= *ff-round-mode* "down") (set_tile "rnd_down" "1"))
            (T                          (set_tile "rnd_near" "1"))
          )
          (cond
            ((= *ff-hazard* "Light")    (set_tile "h_light"  "1"))
            ((= *ff-hazard* "Ordinary") (set_tile "h_ord"    "1"))
            ((= *ff-hazard* "Extra")    (set_tile "h_extra"  "1"))
            (T                          (set_tile "h_custom" "1"))
          )

          ;; Initial enable/disable state
          (ff-dlg-sync-sched)
          (ff-dlg-update-preview)

          ;; Wire tile callbacks
          (action_tile "rtype"     "(ff-dlg-on-rtype)")
          (action_tile "startnum"  "(ff-dlg-update-preview)")
          (action_tile "extra"     "(ff-dlg-update-preview)")
          (action_tile "p_mm"      "(ff-dlg-on-preset \"mm\")")
          (action_tile "p_cm"      "(ff-dlg-on-preset \"cm\")")
          (action_tile "p_m"       "(ff-dlg-on-preset \"m\")")
          (action_tile "p_custom"  "(ff-dlg-on-preset \"custom\")")
          (action_tile "factor"    "(ff-dlg-on-factor)")
          (action_tile "bias"      "(ff-dlg-update-preview)")
          (action_tile "rnd_near"  "(ff-dlg-update-preview)")
          (action_tile "rnd_up"    "(ff-dlg-update-preview)")
          (action_tile "rnd_down"  "(ff-dlg-update-preview)")
          (action_tile "prec"      "(ff-dlg-update-preview)")
          (action_tile "h_light"   "(ff-dlg-on-hazard \"Light\")")
          (action_tile "h_ord"     "(ff-dlg-on-hazard \"Ordinary\")")
          (action_tile "h_extra"   "(ff-dlg-on-hazard \"Extra\")")
          (action_tile "h_custom"  "(ff-dlg-on-hazard \"Custom\")")
          (action_tile "cov_area"  "(ff-dlg-on-cov)")
          (action_tile "custom_sched" "(ff-dlg-update-preview)")
          (action_tile "pu_inch"   "(ff-dlg-update-preview)")
          (action_tile "pu_mm"     "(ff-dlg-update-preview)")
          (action_tile "multiline" "(ff-dlg-update-preview)")

          (action_tile "pick"   "(if (ff-dlg-validate-and-save) (done_dialog 1))")
          (action_tile "append" "(if (ff-dlg-validate-and-save) (done_dialog 3))")
          (action_tile "export" "(done_dialog 2)")
          (action_tile "cancel" "(done_dialog 0)")

          (setq rc (start_dialog))
          (unload_dialog dclId)
          rc
        )
      )
    )
  )
)

(princ)
