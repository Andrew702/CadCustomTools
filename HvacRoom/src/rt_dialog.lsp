;;; ==========================================================================
;;; src/rt_dialog.lsp - Modal Dialog Initialization, Callbacks & Validation
;;; ==========================================================================

;; Shared helpers used here live in common/ct_dialog.lsp (ct-dlg-list-index, ct-dlg-fill-list, ct-dlg-get-round-mode, ct-dlg-get-preset) and common/ct_rtypes.lsp (ct-rtypes-load, ct-dlg-rtype-fill, ct-dlg-rtype-get, ct-rtype-allowed-p).

;; Helper: read currently selected pipe unit ("mm" or "inch")
(defun rt-dlg-get-pipe-unit ()
  (if (= (get_tile "pipe_u_in") "1") "inch" "mm")
)

;; Helper: synchronize enabled/disabled state of CHW & Pipe Sizing tiles
(defun rt-dlg-sync-pipe-modes (/ chwOn pipeOn)
  (setq chwOn  (= (get_tile "chw_en") "1")
        pipeOn (and chwOn (= (get_tile "pipe_en") "1"))
  )
  (mode_tile "tonfactor" (if chwOn  0 1))
  (mode_tile "pipe_en"   (if chwOn  0 1))
  (mode_tile "pipe_u_mm" (if pipeOn 0 1))
  (mode_tile "pipe_u_in" (if pipeOn 0 1))
  (mode_tile "min_pipe"  (if pipeOn 0 1))
)

;; Helper: enable wall height / min edge only when wall areas are on
(defun rt-dlg-sync-wall-modes (/ on)
  (setq on (= (get_tile "wall_en") "1"))
  (mode_tile "wall_h"   (if on 0 1))
  (mode_tile "wall_min" (if on 0 1))
)

;; Callback: preset radio button clicked
(defun rt-dlg-on-preset (preset)
  (cond
    ((= preset "mm") (set_tile "factor" "1e-6"))
    ((= preset "cm") (set_tile "factor" "1e-4"))
    ((= preset "m")  (set_tile "factor" "1"))
    ((= preset "custom") (mode_tile "factor" 2))
  )
  (rt-dlg-update-preview)
)

;; Callback: factor edit_box modified manually
(defun rt-dlg-on-factor (/ fStr)
  (setq fStr (strcase (vl-string-trim " \t" (get_tile "factor")) T))
  (cond
    ((or (= fStr "1e-6") (= fStr "0.000001")) (set_tile "p_mm" "1"))
    ((or (= fStr "1e-4") (= fStr "0.0001"))   (set_tile "p_cm" "1"))
    ((or (= fStr "1")    (= fStr "1.0"))      (set_tile "p_m"  "1"))
    (T (set_tile "p_custom" "1"))
  )
  (rt-dlg-update-preview)
)

;; Callback: Room Type picked - Start Number follows that type's counter
(defun rt-dlg-on-rtype ()
  (set_tile "startnum" (itoa (rt-get-count (ct-dlg-rtype-get "rtype" *rt-dlg-rtypes*))))
  (rt-dlg-update-preview)
)

;; Callback: Chilled Water toggle changed
(defun rt-dlg-on-chw-toggle ()
  (rt-dlg-sync-pipe-modes)
  (rt-dlg-update-preview)
)

;; Callback: Show Pipe Diameter toggle changed
(defun rt-dlg-on-pipe-toggle ()
  (rt-dlg-sync-pipe-modes)
  (rt-dlg-update-preview)
)

;; Callback: Pipe unit radio changed (refresh Min Dia labels while keeping index)
(defun rt-dlg-on-pipe-unit (/ curIdx)
  (setq curIdx (atoi (get_tile "min_pipe")))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (rt-dlg-get-pipe-unit)))
  (set_tile "min_pipe" (itoa curIdx))
  (rt-dlg-update-preview)
)

;; Callback: update live label preview inside dialog
(defun rt-dlg-update-preview (/ rt sn ex prStr pr ml sep biasStr bias rmode
                                sampleArea chwEn tfStr tf chwGpm pipeEn pipeStr)
  (setq rt      (ct-dlg-rtype-get "rtype" *rt-dlg-rtypes*)
        sn      (vl-string-trim " \t" (get_tile "startnum"))
        ex      (get_tile "extra")
        prStr   (vl-string-trim " \t" (get_tile "prec"))
        ml      (get_tile "multiline")
        biasStr (vl-string-trim " \t" (get_tile "bias"))
        rmode   (ct-dlg-get-round-mode)
        chwEn   (= (get_tile "chw_en") "1")
        tfStr   (vl-string-trim " \t" (get_tile "tonfactor"))
        pipeEn  (= (get_tile "pipe_en") "1")
  )
  (setq pr   (if (ct-valid-uint-p prStr) (min 6 (atoi prStr)) *rt-prec*)
        bias (if (ct-valid-number-p biasStr) (atof biasStr) 0.0)
  )
  (if (= rt "") (setq rt "Room"))
  (if (= sn "") (setq sn "1"))
  (setq sep (if (= ml "1") " | " " "))

  ;; Sample scaled area = 24.53 m2 before bias and rounding
  (setq sampleArea (ct-calc-area 24.53 1.0 bias pr rmode))

  (if (and chwEn (ct-valid-number-p tfStr) (> (atof tfStr) 0.0))
    (progn
      (setq tf     (atof tfStr)
            chwGpm (rt-calc-chw sampleArea tf pr)
      )
      (setq pipeStr
        (if pipeEn
          (ct-pipe-size chwGpm (atoi (get_tile "min_pipe")) (rt-dlg-get-pipe-unit))
          nil
        )
      )
    )
    (setq chwEn   nil
          chwGpm  0.0
          pipeStr nil
    )
  )

  (set_tile "preview"
    (rt-format-label (strcat rt "#" sn) sampleArea pr ex sep chwEn chwGpm pipeStr T)
  )
)

;; Validate all dialog fields and persist to session globals
(defun rt-dlg-validate-and-save (/ rt snStr htStr fStr bStr prStr tfStr
                                   sn ht fac bias pr chwEn tf mIdx bIdx
                                   wallEn whStr wmStr)
  (set_tile "error" "")
  (setq rt    (ct-dlg-rtype-get "rtype" *rt-dlg-rtypes*)
        snStr (vl-string-trim " \t" (get_tile "startnum"))
        htStr (vl-string-trim " \t" (get_tile "height"))
        fStr  (vl-string-trim " \t" (get_tile "factor"))
        bStr  (vl-string-trim " \t" (get_tile "bias"))
        prStr (vl-string-trim " \t" (get_tile "prec"))
        chwEn (= (get_tile "chw_en") "1")
        tfStr (vl-string-trim " \t" (get_tile "tonfactor"))
        wallEn (= (get_tile "wall_en") "1")
        whStr (vl-string-trim " \t" (get_tile "wall_h"))
        wmStr (vl-string-trim " \t" (get_tile "wall_min"))
  )
  (cond
    ((not (ct-rtype-allowed-p rt *rt-dlg-rtype-rows*))
     (set_tile "error" "Pick a Room Type from the list (common/room_types.csv).")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "rtype") (cons "value" rt)))
     nil
    )
    ((not (ct-valid-uint-p snStr))
     (set_tile "error" "Start Number must be a non-negative integer.")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "startnum") (cons "value" snStr)))
     nil
    )
    ((or (not (ct-valid-number-p htStr)) (<= (atof htStr) 0.0))
     (set_tile "error" "Font Size must be a number greater than 0.")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "height") (cons "value" htStr)))
     nil
    )
    ((or (not (ct-valid-number-p fStr)) (<= (atof fStr) 0.0))
     (set_tile "error" "Scale Factor must be a number greater than 0 (e.g. 1e-6 or 1e-2).")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "factor") (cons "value" fStr)))
     nil
    )
    ((not (ct-valid-number-p bStr))
     (set_tile "error" "Area Bias must be a valid number (positive, 0, or negative).")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "bias") (cons "value" bStr)))
     nil
    )
    ((or (not (ct-valid-uint-p prStr)) (> (atoi prStr) 6))
     (set_tile "error" "Decimals must be an integer between 0 and 6.")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "prec") (cons "value" prStr)))
     nil
    )
    ((and chwEn (or (not (ct-valid-number-p tfStr)) (<= (atof tfStr) 0.0)))
     (set_tile "error" "Area Ton Factor must be a number greater than 0.")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "tonfactor") (cons "value" tfStr)))
     nil
    )
    ((and wallEn (or (not (ct-valid-number-p whStr)) (<= (atof whStr) 0.0)))
     (set_tile "error" "Wall Height must be a number greater than 0 (m).")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "wall_h") (cons "value" whStr)))
     nil
    )
    ((and wallEn (or (not (ct-valid-number-p wmStr)) (<= (atof wmStr) 0.0)))
     (set_tile "error" "Min Edge must be a number greater than 0 (m).")
     (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" "wall_min") (cons "value" wmStr)))
     nil
    )
    (T
     (setq sn   (atoi snStr)
           ht   (atof htStr)
           fac  (atof fStr)
           bias (atof bStr)
           pr   (atoi prStr)
           tf   (if (and (ct-valid-number-p tfStr) (> (atof tfStr) 0.0))
                  (atof tfStr)
                  *rt-ton-factor*)
           mIdx (atoi (get_tile "mtext_layer"))
           bIdx (atoi (get_tile "bndry_layer"))
     )
     (setq *rt-rtype*        rt
           *rt-num*          sn
           *rt-extra*        (get_tile "extra")
           *rt-height*       ht
           *rt-preset*       (ct-dlg-get-preset)
           *rt-factor*       fac
           *rt-factor-str*   fStr
           *rt-bias*         bias
           *rt-round-mode*   (ct-dlg-get-round-mode)
           *rt-prec*         pr
           *rt-chw-en*       (if chwEn "1" "0")
           *rt-ton-factor*   tf
           *rt-pipe-en*      (get_tile "pipe_en")
           *rt-pipe-unit*    (rt-dlg-get-pipe-unit)
           *rt-pipe-min-idx* (atoi (get_tile "min_pipe"))
           *rt-multiline*    (get_tile "multiline")
           *rt-fast-bndry*   (get_tile "fastbndry")
           *rt-wall-en*      (if wallEn "1" "0")
           *rt-upd-keep-name* (get_tile "upd_keepname")
           *rt-mtext-layer*  (if (and *rt-dlg-layers* (< mIdx (length *rt-dlg-layers*)))
                               (nth mIdx *rt-dlg-layers*)
                               "<Current>")
           *rt-bndry-layer*  (if (and *rt-dlg-layers* (< bIdx (length *rt-dlg-layers*)))
                               (nth bIdx *rt-dlg-layers*)
                               "<Current>")
     )
     ;; Disabled fields keep the last valid value (and its typed text)
     (if (and (ct-valid-number-p whStr) (> (atof whStr) 0.0))
       (setq *rt-wall-height*     (atof whStr)
             *rt-wall-height-str* whStr)
     )
     (if (and (ct-valid-number-p wmStr) (> (atof wmStr) 0.0))
       (setq *rt-wall-min-edge* (atof wmStr)
             *rt-wall-min-str*  wmStr)
     )
     T
    )
  )
)

;; Show modal dialog (returns: 1 = Pick Rooms, 2 = Export CSV, 3 = Append to Sprinkler Tags,
;; 4 = Set North (caller picks it and reopens the dialog), 0 = Cancel)
(defun rt-show-dialog (/ dclPath dclId rc)
  (setq dclPath (strcat *rt-root-dir* "src/rt_dialog.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rt-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      0
    )
    (progn
      (setq dclId (load_dialog dclPath))
      (if (not (new_dialog "roomtag_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (rt-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize HVAC Room dialog.")
          0
        )
        (progn
          ;; Build local layer list (excluding Xref layers)
          (setq *rt-dlg-layers* (ct-get-local-layers))
          (ct-dlg-fill-list "mtext_layer" *rt-dlg-layers*)
          (ct-dlg-fill-list "bndry_layer" *rt-dlg-layers*)

          ;; Populate Min Pipe Diameter dropdown
          (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels *rt-pipe-unit*))

          ;; Room Type list (re-read so edits to the CSV apply at once)
          (setq *rt-dlg-rtype-rows* (ct-rtypes-load)
                *rt-dlg-rtypes*     (ct-dlg-rtype-fill "rtype" *rt-rtype* *rt-dlg-rtype-rows*))
          (if (null *rt-dlg-rtype-rows*)
            (set_tile "error" "common/room_types.csv not found: only the current Room Type is offered.")
          )

          ;; Populate tiles from session state
          (set_tile "startnum"    (itoa (rt-get-count *rt-rtype*)))
          (set_tile "height"      (rtos *rt-height* 2 2))
          (set_tile "extra"       *rt-extra*)
          (set_tile "factor"      *rt-factor-str*)
          (set_tile "bias"        (rtos *rt-bias* 2 4))
          (set_tile "prec"        (itoa *rt-prec*))
          (set_tile "chw_en"      *rt-chw-en*)
          (set_tile "tonfactor"   (rtos *rt-ton-factor* 2 4))
          (set_tile "pipe_en"     *rt-pipe-en*)
          (set_tile "min_pipe"    (itoa *rt-pipe-min-idx*))
          (set_tile "multiline"   *rt-multiline*)
          (set_tile "fastbndry"   *rt-fast-bndry*)
          (set_tile "wall_en"     *rt-wall-en*)
          (set_tile "upd_keepname" *rt-upd-keep-name*)
          (set_tile "wall_h"      *rt-wall-height-str*)
          (set_tile "wall_min"    *rt-wall-min-str*)
          (set_tile "north_txt"   (strcat "North: " (rt-north-text)))
          (set_tile "mtext_layer" (itoa (ct-dlg-list-index *rt-mtext-layer* *rt-dlg-layers*)))
          (set_tile "bndry_layer" (itoa (ct-dlg-list-index *rt-bndry-layer* *rt-dlg-layers*)))

          (if (= *rt-pipe-unit* "inch")
            (set_tile "pipe_u_in" "1")
            (set_tile "pipe_u_mm" "1")
          )

          (cond
            ((= *rt-preset* "mm") (set_tile "p_mm" "1"))
            ((= *rt-preset* "cm") (set_tile "p_cm" "1"))
            ((= *rt-preset* "m")  (set_tile "p_m"  "1"))
            (T                    (set_tile "p_custom" "1"))
          )
          (cond
            ((= *rt-round-mode* "up")   (set_tile "rnd_up"   "1"))
            ((= *rt-round-mode* "down") (set_tile "rnd_down" "1"))
            (T                          (set_tile "rnd_near" "1"))
          )

          ;; Initial enable/disable states
          (rt-dlg-sync-pipe-modes)
          (rt-dlg-sync-wall-modes)
          (rt-dlg-update-preview)

          ;; Wire tile callbacks
          (action_tile "rtype"     "(rt-dlg-on-rtype)")
          (action_tile "startnum"  "(rt-dlg-update-preview)")
          (action_tile "extra"     "(rt-dlg-update-preview)")
          (action_tile "p_mm"      "(rt-dlg-on-preset \"mm\")")
          (action_tile "p_cm"      "(rt-dlg-on-preset \"cm\")")
          (action_tile "p_m"       "(rt-dlg-on-preset \"m\")")
          (action_tile "p_custom"  "(rt-dlg-on-preset \"custom\")")
          (action_tile "factor"    "(rt-dlg-on-factor)")
          (action_tile "bias"      "(rt-dlg-update-preview)")
          (action_tile "rnd_near"  "(rt-dlg-update-preview)")
          (action_tile "rnd_up"    "(rt-dlg-update-preview)")
          (action_tile "rnd_down"  "(rt-dlg-update-preview)")
          (action_tile "prec"      "(rt-dlg-update-preview)")
          (action_tile "chw_en"    "(rt-dlg-on-chw-toggle)")
          (action_tile "tonfactor" "(rt-dlg-update-preview)")
          (action_tile "pipe_en"   "(rt-dlg-on-pipe-toggle)")
          (action_tile "pipe_u_mm" "(rt-dlg-on-pipe-unit)")
          (action_tile "pipe_u_in" "(rt-dlg-on-pipe-unit)")
          (action_tile "min_pipe"  "(rt-dlg-update-preview)")
          (action_tile "multiline" "(rt-dlg-update-preview)")
          (action_tile "wall_en"   "(rt-dlg-sync-wall-modes)")
          (action_tile "set_north" "(if (rt-dlg-validate-and-save) (done_dialog 4))")

          (action_tile "pick"   "(if (rt-dlg-validate-and-save) (done_dialog 1))")
          (action_tile "append" "(if (rt-dlg-validate-and-save) (done_dialog 3))")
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
