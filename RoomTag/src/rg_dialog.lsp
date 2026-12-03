;;; ==========================================================================
;;; RoomTag/src/rg_dialog.lsp - Modal Dialog Initialization, Callbacks & Validation
;;; ==========================================================================

;; Shared helpers used here live in common/ct_dialog.lsp (ct-dlg-list-index,
;; ct-dlg-fill-list, ct-dlg-get-round-mode, ct-dlg-get-preset) and common/ct_rtypes.lsp
;; (ct-rtypes-load, ct-dlg-rtype-fill, ct-dlg-rtype-get, ct-rtype-allowed-p).

;; Callback: Room Type picked - Start Number follows that type's counter
(defun rg-dlg-on-rtype ()
  (set_tile "startnum" (itoa (rg-get-count (ct-dlg-rtype-get "rtype" *rg-dlg-rtypes*))))
  (rg-dlg-update-preview)
)

;; Callback: preset radio button clicked
(defun rg-dlg-on-preset (preset)
  (cond
    ((= preset "mm") (set_tile "factor" "1e-6"))
    ((= preset "cm") (set_tile "factor" "1e-4"))
    ((= preset "m")  (set_tile "factor" "1"))
    ((= preset "custom") (mode_tile "factor" 2))
  )
  (rg-dlg-update-preview)
)

;; Callback: factor edit_box modified manually
(defun rg-dlg-on-factor (/ fStr)
  (setq fStr (strcase (vl-string-trim " \t" (get_tile "factor")) T))
  (cond
    ((or (= fStr "1e-6") (= fStr "0.000001")) (set_tile "p_mm" "1"))
    ((or (= fStr "1e-4") (= fStr "0.0001"))   (set_tile "p_cm" "1"))
    ((or (= fStr "1")    (= fStr "1.0"))      (set_tile "p_m"  "1"))
    (T (set_tile "p_custom" "1"))
  )
  (rg-dlg-update-preview)
)

;; Callback: update live label preview inside dialog
(defun rg-dlg-update-preview (/ rt sn ex prStr pr sep biasStr bias sampleArea)
  (setq rt      (ct-dlg-rtype-get "rtype" *rg-dlg-rtypes*)
        sn      (vl-string-trim " \t" (get_tile "startnum"))
        ex      (get_tile "extra")
        prStr   (vl-string-trim " \t" (get_tile "prec"))
        biasStr (vl-string-trim " \t" (get_tile "bias"))
  )
  (setq pr   (if (ct-valid-uint-p prStr) (min 6 (atoi prStr)) *rg-prec*)
        bias (if (ct-valid-number-p biasStr) (atof biasStr) 0.0)
        sep  (if (= (get_tile "multiline") "1") " | " " ")
  )
  (if (= rt "") (setq rt "Room"))
  (if (= sn "") (setq sn "1"))
  ;; Sample scaled area = 24.53 m2 before bias and rounding
  (setq sampleArea (ct-calc-area 24.53 1.0 bias pr (ct-dlg-get-round-mode)))
  (set_tile "preview"
    (rg-format-label (strcat rt "#" sn) sampleArea pr ex sep (= (get_tile "show_area") "1"))
  )
)

(defun rg-dlg-fail (field value msg)
  (set_tile "error" msg)
  (rg-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Validate all dialog fields and persist to session globals
(defun rg-dlg-validate-and-save (/ rt snStr htStr fStr bStr prStr mIdx bIdx)
  (set_tile "error" "")
  (setq rt    (ct-dlg-rtype-get "rtype" *rg-dlg-rtypes*)
        snStr (vl-string-trim " \t" (get_tile "startnum"))
        htStr (vl-string-trim " \t" (get_tile "height"))
        fStr  (vl-string-trim " \t" (get_tile "factor"))
        bStr  (vl-string-trim " \t" (get_tile "bias"))
        prStr (vl-string-trim " \t" (get_tile "prec"))
  )
  (cond
    ((not (ct-rtype-allowed-p rt *rg-dlg-rtype-rows*))
     (rg-dlg-fail "rtype" rt "Pick a Room Type from the list (common/room_types.csv)."))
    ((not (ct-valid-uint-p snStr))
     (rg-dlg-fail "startnum" snStr "Start Number must be a non-negative integer."))
    ((or (not (ct-valid-number-p htStr)) (<= (atof htStr) 0.0))
     (rg-dlg-fail "height" htStr "Font Size must be a number greater than 0."))
    ((or (not (ct-valid-number-p fStr)) (<= (atof fStr) 0.0))
     (rg-dlg-fail "factor" fStr "Scale Factor must be a number greater than 0 (e.g. 1e-6 or 1e-2)."))
    ((not (ct-valid-number-p bStr))
     (rg-dlg-fail "bias" bStr "Area Bias must be a valid number (positive, 0, or negative)."))
    ((or (not (ct-valid-uint-p prStr)) (> (atoi prStr) 6))
     (rg-dlg-fail "prec" prStr "Decimals must be an integer between 0 and 6."))
    (T
     (setq mIdx (atoi (get_tile "mtext_layer"))
           bIdx (atoi (get_tile "bndry_layer")))
     (setq *rg-rtype*         rt
           *rg-num*           (atoi snStr)
           *rg-extra*         (get_tile "extra")
           *rg-height*        (atof htStr)
           *rg-show-area*     (get_tile "show_area")
           *rg-preset*        (ct-dlg-get-preset)
           *rg-factor*        (atof fStr)
           *rg-factor-str*    fStr
           *rg-bias*          (atof bStr)
           *rg-round-mode*    (ct-dlg-get-round-mode)
           *rg-prec*          (atoi prStr)
           *rg-multiline*     (get_tile "multiline")
           *rg-fast-bndry*    (get_tile "fastbndry")
           *rg-upd-keep-name* (get_tile "upd_keepname")
           *rg-mtext-layer*   (if (and *rg-dlg-layers* (< mIdx (length *rg-dlg-layers*)))
                                (nth mIdx *rg-dlg-layers*)
                                "<Current>")
           *rg-bndry-layer*   (if (and *rg-dlg-layers* (< bIdx (length *rg-dlg-layers*)))
                                (nth bIdx *rg-dlg-layers*)
                                "<Current>")
     )
     T
    )
  )
)

;; Show modal dialog (returns: 1 = Pick Rooms, 2 = Export CSV, 0 = Cancel)
(defun rg-show-dialog (/ dclPath dclId rc)
  (setq dclPath (strcat *rg-root-dir* "src/rg_dialog.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rg-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      0
    )
    (progn
      (setq dclId (load_dialog dclPath))
      (if (not (new_dialog "roomtag_rg_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (rg-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the RoomTag dialog.")
          0
        )
        (progn
          ;; Build local layer list (excluding Xref layers)
          (setq *rg-dlg-layers* (ct-get-local-layers))
          (ct-dlg-fill-list "mtext_layer" *rg-dlg-layers*)
          (ct-dlg-fill-list "bndry_layer" *rg-dlg-layers*)

          ;; Room Type list (re-read so edits to the CSV apply at once)
          (setq *rg-dlg-rtype-rows* (ct-rtypes-load)
                *rg-dlg-rtypes*     (ct-dlg-rtype-fill "rtype" *rg-rtype* *rg-dlg-rtype-rows*))
          (if (null *rg-dlg-rtype-rows*)
            (set_tile "error" "common/room_types.csv not found: only the current Room Type is offered.")
          )

          ;; Populate tiles from session state
          (set_tile "startnum"     (itoa (rg-get-count *rg-rtype*)))
          (set_tile "height"       (rtos *rg-height* 2 2))
          (set_tile "extra"        *rg-extra*)
          (set_tile "show_area"    *rg-show-area*)
          (set_tile "factor"       *rg-factor-str*)
          (set_tile "bias"         (rtos *rg-bias* 2 4))
          (set_tile "prec"         (itoa *rg-prec*))
          (set_tile "multiline"    *rg-multiline*)
          (set_tile "fastbndry"    *rg-fast-bndry*)
          (set_tile "upd_keepname" *rg-upd-keep-name*)
          (set_tile "mtext_layer"  (itoa (ct-dlg-list-index *rg-mtext-layer* *rg-dlg-layers*)))
          (set_tile "bndry_layer"  (itoa (ct-dlg-list-index *rg-bndry-layer* *rg-dlg-layers*)))
          (cond
            ((= *rg-preset* "mm") (set_tile "p_mm" "1"))
            ((= *rg-preset* "cm") (set_tile "p_cm" "1"))
            ((= *rg-preset* "m")  (set_tile "p_m"  "1"))
            (T                    (set_tile "p_custom" "1"))
          )
          (cond
            ((= *rg-round-mode* "up")   (set_tile "rnd_up"   "1"))
            ((= *rg-round-mode* "down") (set_tile "rnd_down" "1"))
            (T                          (set_tile "rnd_near" "1"))
          )

          (rg-dlg-update-preview)

          ;; Wire tile callbacks
          (action_tile "rtype"     "(rg-dlg-on-rtype)")
          (foreach k '("startnum" "extra" "show_area" "bias" "rnd_near" "rnd_up" "rnd_down" "prec" "multiline")
            (action_tile k "(rg-dlg-update-preview)")
          )
          (action_tile "p_mm"      "(rg-dlg-on-preset \"mm\")")
          (action_tile "p_cm"      "(rg-dlg-on-preset \"cm\")")
          (action_tile "p_m"       "(rg-dlg-on-preset \"m\")")
          (action_tile "p_custom"  "(rg-dlg-on-preset \"custom\")")
          (action_tile "factor"    "(rg-dlg-on-factor)")

          (action_tile "pick"   "(if (rg-dlg-validate-and-save) (done_dialog 1))")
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
