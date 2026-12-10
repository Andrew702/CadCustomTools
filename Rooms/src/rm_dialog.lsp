;;; ==========================================================================
;;; Rooms/src/rm_dialog.lsp - ROOMS dialog: defaults, drawing area settings
;;; ==========================================================================
;;; Shared helpers: common/ct_dialog.lsp (ct-dlg-list-index, ct-dlg-fill-list,
;;; ct-dlg-get-round-mode, ct-dlg-get-preset), common/ct_rtypes.lsp,
;;; common/ct_pipe.lsp (ct-pipe-size-labels). The area box edits the drawing's
;;; own settings (saved with rm-area-save); everything else sets the defaults
;;; (saved in the drawing too, rm-dlg-settings-save)
;;; for new rooms, sections and tags.

;; Selected HVAC pipe unit / FF pipe unit / hazard / custom schedule
(defun rm-dlg-pipe-unit ()    (if (= (get_tile "pipe_u_in") "1") "inch" "mm"))
(defun rm-dlg-ff-pipe-unit () (if (= (get_tile "ff_pu_mm") "1") "mm" "inch"))
(defun rm-dlg-hazard ()
  (cond ((= (get_tile "h_light") "1") "Light")
        ((= (get_tile "h_ord")   "1") "Ordinary")
        ((= (get_tile "h_extra") "1") "Extra")
        (T "Custom"))
)
(defun rm-dlg-custom-sched (/ idx)
  (setq idx (atoi (get_tile "custom_sched")))
  (if (< idx (length *rm-sched-names*)) (nth idx *rm-sched-names*) "Ordinary")
)

;; Select the radio of a hazard (shared with ROOMSEDIT, same keys)
(defun rm-dlg-set-hazard (haz)
  (set_tile (cond ((= haz "Light") "h_light") ((= haz "Ordinary") "h_ord")
                  ((= haz "Extra") "h_extra") (T "h_custom")) "1")
)

;; Enable / disable dependent tiles
(defun rm-dlg-sync (/ chwOn pipeOn wallOn)
  (setq chwOn  (= (get_tile "chw_en") "1")
        pipeOn (and chwOn (= (get_tile "pipe_en") "1"))
        wallOn (= (get_tile "wall_en") "1"))
  (mode_tile "tonfactor" (if chwOn 0 1))
  (mode_tile "pipe_en"   (if chwOn 0 1))
  (foreach k '("pipe_u_mm" "pipe_u_in" "min_pipe") (mode_tile k (if pipeOn 0 1)))
  (mode_tile "wall_h"   (if wallOn 0 1))
  (mode_tile "wall_min" (if wallOn 0 1))
  (mode_tile "custom_sched" (if (= (rm-dlg-hazard) "Custom") 0 1))
)

;; Selected room type ("Room" when blank, as rm-new-room names it)
(defun rm-dlg-rt (/ rt)
  (setq rt (ct-dlg-rtype-get "rtype" *rm-dlg-rtypes*))
  (if (= rt "") "Room" rt)
)

;; Start Number text: 0 when blank (automatic), N for a whole number 1..999999,
;; nil when invalid
(defun rm-dlg-start-val (str / s)
  (setq s (vl-string-trim " \t" str))
  (cond
    ((= s "") 0)
    ((and (ct-valid-uint-p s) (<= (strlen s) 6) (> (atoi s) 0)) (atoi s))
    (T nil))
)

;; Floor typed in the dialog (trimmed), or nil when invalid
(defun rm-dlg-floor () (rm-floor-valid (get_tile "floor")))

;; Start Number edits are kept per (floor type) while the dialog is open:
;; *rm-dlg-starts* = (((floor type) . N-or-0) ...), *rm-dlg-start-key* = the
;; (floor type) the box shows. Saved in the drawing on OK (rm-dlg-start-save).
;; Keys compare case-insensitively (rm-start-key).
(defun rm-dlg-start-find (key)
  (vl-some '(lambda (e) (if (= (rm-start-key (car (car e)) (cadr (car e)))
                               (rm-start-key (car key) (cadr key)))
                          e))
           *rm-dlg-starts*)
)

(defun rm-dlg-start-load (key / e n)
  (setq *rm-dlg-start-key* key
        e (rm-dlg-start-find key)
        n (if e (cdr e) (rm-start-num-get (car key) (cadr key))))
  (set_tile "start_num" (if (and n (> n 0)) (itoa n) ""))
)

;; Keep the box's value for *rm-dlg-start-key*. Returns nil when it is invalid.
(defun rm-dlg-start-commit (/ v old)
  (if (setq v (rm-dlg-start-val (get_tile "start_num")))
    (progn
      (setq old (rm-dlg-start-find *rm-dlg-start-key*))
      (setq *rm-dlg-starts* (cons (cons *rm-dlg-start-key* v)
                                  (if old (vl-remove old *rm-dlg-starts*) *rm-dlg-starts*)))))
  v
)

;; Save every changed start number in the drawing
(defun rm-dlg-start-save (/ new old k)
  (foreach e *rm-dlg-starts*
    (setq k   (car e)
          new (if (> (cdr e) 0) (cdr e))
          old (rm-start-num-get (car k) (cadr k)))
    (if (not (equal new old))
      (rm-start-num-save (car k) (cadr k) new "dialog"))
  )
)

;; (floor type) the dialog shows now; an invalid floor keeps the last key's floor
(defun rm-dlg-key (/ f)
  (setq f (rm-dlg-floor))
  (list (if f f (if *rm-dlg-start-key* (car *rm-dlg-start-key*) "")) (rm-dlg-rt))
)

;; Show the next room name for the selected floor + type (*rm-dlg-next*
;; caches it for the preview, so the drawing is scanned once per change)
(defun rm-dlg-set-next (/ key v)
  (setq key (rm-dlg-key)
        v   (rm-dlg-start-val (get_tile "start_num"))
        *rm-dlg-next* (strcat (cadr key) "#"
                              (itoa (rm-next-num-from (car key) (cadr key)
                                      (cond ((null v) (rm-start-num-get (car key) (cadr key)))
                                            ((> v 0) v))))))
  (set_tile "next_txt" (strcat "Next: " (rm-floor-label (car key) *rm-dlg-next*)))
)

;; Room Type or Floor changed: keep the Start Number typed for the old
;; (floor type), show the one of the new
(defun rm-dlg-on-key (/ old)
  (setq old *rm-dlg-start-key*)
  (if (null (rm-dlg-floor))
    ;; invalid floor: keep the box as typed until the floor is fixed
    (set_tile "error" "Floor: at most 10 letters, digits, spaces, dashes or dots.")
    (progn
      (if (rm-dlg-start-commit)
        (set_tile "error" "")
        (set_tile "error" (strcat "Start Number for " (rm-floor-label (car old) (cadr old))
                                  " was not a whole number > 0: not kept.")))
      (rm-dlg-start-load (rm-dlg-key))
      (rm-dlg-set-next)
      (rm-dlg-update-preview)))
)

(defun rm-dlg-on-preset (preset)
  (cond
    ((= preset "mm") (set_tile "factor" "1e-6"))
    ((= preset "cm") (set_tile "factor" "1e-4"))
    ((= preset "m")  (set_tile "factor" "1"))
    ((= preset "custom") (mode_tile "factor" 2))
  )
  (rm-dlg-update-preview)
)

(defun rm-dlg-on-factor (/ fStr)
  (setq fStr (strcase (vl-string-trim " \t" (get_tile "factor")) T))
  (cond
    ((or (= fStr "1e-6") (= fStr "0.000001")) (set_tile "p_mm" "1"))
    ((or (= fStr "1e-4") (= fStr "0.0001"))   (set_tile "p_cm" "1"))
    ((or (= fStr "1")    (= fStr "1.0"))      (set_tile "p_m"  "1"))
    (T (set_tile "p_custom" "1"))
  )
  (rm-dlg-update-preview)
)

(defun rm-dlg-on-hazard (haz)
  (cond
    ((= haz "Light")    (set_tile "cov_area" "18.6"))
    ((= haz "Ordinary") (set_tile "cov_area" "12.1"))
    ((= haz "Extra")    (set_tile "cov_area" "9.3"))
    ((= haz "Custom")   (mode_tile "cov_area" 2))
  )
  (rm-dlg-sync)
  (rm-dlg-update-preview)
)

(defun rm-dlg-on-cov (/ cStr cVal)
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
  (rm-dlg-sync)
  (rm-dlg-update-preview)
)

(defun rm-dlg-on-pipe-unit (/ curIdx)
  (setq curIdx (atoi (get_tile "min_pipe")))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (rm-dlg-pipe-unit)))
  (set_tile "min_pipe" (itoa curIdx))
  (rm-dlg-update-preview)
)

;; Live preview of the three tags for a sample raw area of 24.53 m2, built
;; from the tiles as they are (invalid numbers fall back to the saved values)
(defun rm-dlg-update-preview (/ rt prStr biasStr bias tfStr covStr area data vd
                                *rm-prec* *rm-chw-en* *rm-ton-factor* *rm-pipe-en*
                                *rm-pipe-unit* *rm-pipe-min-idx* *rm-hazard* *rm-cov-area*
                                *rm-custom-sched* *rm-ff-pipe-unit*)
  ;; the rm- defaults are shadowed (declared local) so rm-hvac-new / rm-ff-new
  ;; read the tiles without changing the session values
  (setq rt      (ct-dlg-rtype-get "rtype" *rm-dlg-rtypes*)
        prStr   (vl-string-trim " \t" (get_tile "prec"))
        biasStr (vl-string-trim " \t" (get_tile "bias"))
        tfStr   (vl-string-trim " \t" (get_tile "tonfactor"))
        covStr  (vl-string-trim " \t" (get_tile "cov_area")))
  (setq *rm-prec*         (if (ct-valid-uint-p prStr) (min 6 (atoi prStr)) 2)
        bias              (if (ct-valid-number-p biasStr) (atof biasStr) 0.0)
        *rm-chw-en*       (if (and (= (get_tile "chw_en") "1") (ct-valid-number-p tfStr) (> (atof tfStr) 0.0)) "1" "0")
        *rm-ton-factor*   (if (= *rm-chw-en* "1") (atof tfStr) 15.0)
        *rm-pipe-en*      (get_tile "pipe_en")
        *rm-pipe-unit*    (rm-dlg-pipe-unit)
        *rm-pipe-min-idx* (atoi (get_tile "min_pipe"))
        *rm-hazard*       (rm-dlg-hazard)
        *rm-cov-area*     (if (and (ct-valid-number-p covStr) (> (atof covStr) 0.0)) (atof covStr) 18.6)
        *rm-custom-sched* (rm-dlg-custom-sched)
        *rm-ff-pipe-unit* (rm-dlg-ff-pipe-unit))
  (if (= rt "") (setq rt "Room"))
  (setq area (ct-calc-area 24.53 1.0 bias *rm-prec* (ct-dlg-get-round-mode))
        data (list (cons "name" (if *rm-dlg-next* *rm-dlg-next* (strcat rt "#1")))
                   (cons "type" rt)
                   (cons "floor" (if (rm-dlg-floor) (rm-dlg-floor) "")) (cons "raw_area" 24.53) (cons "area" area)
                   (cons "hvac" (rm-hvac-new area nil))
                   (cons "ff"   (rm-ff-new area)))
        vd   (list (cons "multiline" (= (get_tile "multiline") "1"))
                   (cons "extra"     (get_tile "extra"))
                   (cons "show_area" (= (get_tile "show_area") "1"))
                   (cons "show_floor" (= (get_tile "show_floor") "1"))))
  (set_tile "preview_area" (strcat "Area: " (rm-view-label data (cons (cons "type" "AREA") vd) T)))
  (set_tile "preview_hvac" (strcat "HVAC: " (rm-view-label data (cons (cons "type" "HVAC") vd) T)))
  (set_tile "preview_ff"   (strcat "FF:   " (rm-view-label data (cons (cons "type" "FF") vd) T)))
)

(defun rm-dlg-fail (field value msg)
  (set_tile "error" msg)
  (rm-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Layer choice of a layer popup
(defun rm-dlg-layer (key / idx)
  (setq idx (atoi (get_tile key)))
  (if (and *rm-dlg-layers* (< idx (length *rm-dlg-layers*))) (nth idx *rm-dlg-layers*) "<Current>")
)

;; Validate every tile; on success store the session defaults and the
;; drawing's area settings. Returns T when the dialog may close.
(defun rm-dlg-validate-and-save (/ rt htStr fStr bStr prStr tfStr whStr wmStr covStr snStr chwEn wallEn)
  (set_tile "error" "")
  (setq rt     (ct-dlg-rtype-get "rtype" *rm-dlg-rtypes*)
        htStr  (vl-string-trim " \t" (get_tile "height"))
        fStr   (vl-string-trim " \t" (get_tile "factor"))
        bStr   (vl-string-trim " \t" (get_tile "bias"))
        prStr  (vl-string-trim " \t" (get_tile "prec"))
        tfStr  (vl-string-trim " \t" (get_tile "tonfactor"))
        whStr  (vl-string-trim " \t" (get_tile "wall_h"))
        wmStr  (vl-string-trim " \t" (get_tile "wall_min"))
        covStr (vl-string-trim " \t" (get_tile "cov_area"))
        snStr  (vl-string-trim " \t" (get_tile "start_num"))
        chwEn  (= (get_tile "chw_en") "1")
        wallEn (= (get_tile "wall_en") "1"))
  (cond
    ((not (ct-rtype-allowed-p rt *rm-dlg-rtype-rows*))
     (rm-dlg-fail "rtype" rt "Pick a Room Type from the list (common/room_types.csv)."))
    ((null (rm-dlg-floor))
     (rm-dlg-fail "floor" (get_tile "floor") "Floor: at most 10 letters, digits, spaces, dashes or dots (blank = unassigned)."))
    ((null (rm-dlg-start-val snStr))
     (rm-dlg-fail "start_num" snStr "Start Number must be a whole number greater than 0 (blank = automatic)."))
    ((or (not (ct-valid-number-p htStr)) (<= (atof htStr) 0.0))
     (rm-dlg-fail "height" htStr "Font Size must be a number greater than 0."))
    ((> (strlen (get_tile "extra")) 200)
     (rm-dlg-fail "extra" "" "Constant Text can be at most 200 characters."))
    ((or (not (ct-valid-number-p fStr)) (<= (atof fStr) 0.0))
     (rm-dlg-fail "factor" fStr "Scale Factor must be a number greater than 0 (e.g. 1e-6 or 1e-2)."))
    ((not (ct-valid-number-p bStr))
     (rm-dlg-fail "bias" bStr "Area Bias must be a valid number (positive, 0, or negative)."))
    ((or (not (ct-valid-uint-p prStr)) (> (atoi prStr) 6))
     (rm-dlg-fail "prec" prStr "Decimals must be an integer between 0 and 6."))
    ((and chwEn (or (not (ct-valid-number-p tfStr)) (<= (atof tfStr) 0.0)))
     (rm-dlg-fail "tonfactor" tfStr "Area Ton Factor must be a number greater than 0."))
    ((and wallEn (or (not (ct-valid-number-p whStr)) (<= (atof whStr) 0.0)))
     (rm-dlg-fail "wall_h" whStr "Wall Height must be a number greater than 0 (m)."))
    ((and wallEn (or (not (ct-valid-number-p wmStr)) (<= (atof wmStr) 0.0)))
     (rm-dlg-fail "wall_min" wmStr "Min Edge must be a number greater than 0 (m)."))
    ((or (not (ct-valid-number-p covStr)) (<= (atof covStr) 0.0))
     (rm-dlg-fail "cov_area" covStr "Area per Sprinkler must be a number greater than 0."))
    (T
     (setq *rm-rtype*        rt
           *rm-height*       (atof htStr)
           *rm-show-area-v*  (get_tile "show_area_v")
           *rm-show-hvac-v*  (get_tile "show_hvac_v")
           *rm-show-ff-v*    (get_tile "show_ff_v")
           *rm-extra*        (get_tile "extra")
           *rm-multiline*    (get_tile "multiline")
           *rm-show-area*    (get_tile "show_area")
           *rm-show-floor*   (get_tile "show_floor")
           *rm-floor*        (rm-dlg-floor)
           *rm-preset*       (ct-dlg-get-preset)
           *rm-factor*       (atof fStr)
           *rm-factor-str*   fStr
           *rm-bias*         (atof bStr)
           *rm-round-mode*   (ct-dlg-get-round-mode)
           *rm-prec*         (atoi prStr)
           *rm-chw-en*       (if chwEn "1" "0")
           *rm-pipe-en*      (get_tile "pipe_en")
           *rm-pipe-unit*    (rm-dlg-pipe-unit)
           *rm-pipe-min-idx* (atoi (get_tile "min_pipe"))
           *rm-wall-en*      (if wallEn "1" "0")
           *rm-hazard*       (rm-dlg-hazard)
           *rm-cov-area*     (atof covStr)
           *rm-cov-str*      covStr
           *rm-custom-sched* (rm-dlg-custom-sched)
           *rm-ff-pipe-unit* (rm-dlg-ff-pipe-unit)
           *rm-layer-area*   (rm-dlg-layer "layer_area")
           *rm-layer-hvac*   (rm-dlg-layer "layer_hvac")
           *rm-layer-ff*     (rm-dlg-layer "layer_ff")
           *rm-bndry-layer*  (rm-dlg-layer "bndry_layer")
           *rm-fast-bndry*   (get_tile "fastbndry")
           *rm-upd-keep-name* (get_tile "upd_keepname"))
     ;; disabled fields keep the last valid value
     (if (and (ct-valid-number-p tfStr) (> (atof tfStr) 0.0)) (setq *rm-ton-factor* (atof tfStr)))
     (if (and (ct-valid-number-p whStr) (> (atof whStr) 0.0))
       (setq *rm-wall-height* (atof whStr) *rm-wall-height-str* whStr))
     (if (and (ct-valid-number-p wmStr) (> (atof wmStr) 0.0))
       (setq *rm-wall-min-edge* (atof wmStr) *rm-wall-min-str* wmStr))
     (setq *rm-dlg-start-key* (rm-dlg-key))  ; the box applies to the floor + type shown
     (rm-dlg-start-commit)
     (rm-dlg-start-save)
     (if (not (and (rm-area-save) (rm-dlg-settings-save)))
       (princ "\nWarning: the Rooms settings could not be saved in the drawing."))
     T
    )
  )
)

;; Show the ROOMS dialog. Returns 1 = Pick Rooms, 2 = Export CSV,
;; 4 = Set North (the caller picks it and reopens the dialog), 0 = Cancel.
(defun rm-show-dialog (/ dclPath dclId rc)
  (setq dclPath (strcat *rm-root-dir* "src/rm_dialog.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      0
    )
    (progn
      (setq dclId       (load_dialog dclPath)
            *rm-dlg-id* dclId) ; unloaded by c:ROOMS's *error* if a callback fails
      (if (not (new_dialog "rooms_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *rm-dlg-id* nil)
          (rm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the Rooms dialog.")
          0
        )
        (progn
          (setq *rm-dlg-layers* (ct-get-local-layers))
          (foreach k '("layer_area" "layer_hvac" "layer_ff" "bndry_layer")
            (ct-dlg-fill-list k *rm-dlg-layers*))
          (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels *rm-pipe-unit*))
          (ct-dlg-fill-list "custom_sched" *rm-sched-names*)
          (setq *rm-dlg-rtype-rows* (ct-rtypes-load)
                *rm-dlg-rtypes*     (ct-dlg-rtype-fill "rtype" *rm-rtype* *rm-dlg-rtype-rows*))
          (if (null *rm-dlg-rtype-rows*)
            (set_tile "error" "common/room_types.csv not found: only the current Room Type is offered."))

          (set_tile "floor"        *rm-floor*)
          (set_tile "show_floor"   *rm-show-floor*)
          (setq *rm-dlg-starts* nil *rm-dlg-start-key* nil)
          (rm-dlg-start-load (rm-dlg-key))
          (rm-dlg-set-next)
          (set_tile "height"       (rtos *rm-height* 2 2))
          (set_tile "show_area_v"  *rm-show-area-v*)
          (set_tile "show_hvac_v"  *rm-show-hvac-v*)
          (set_tile "show_ff_v"    *rm-show-ff-v*)
          (set_tile "extra"        *rm-extra*)
          (set_tile "multiline"    *rm-multiline*)
          (set_tile "show_area"    *rm-show-area*)
          (set_tile "factor"       *rm-factor-str*)
          (set_tile "bias"         (rtos *rm-bias* 2 4))
          (set_tile "prec"         (itoa *rm-prec*))
          (set_tile "chw_en"       *rm-chw-en*)
          (set_tile "tonfactor"    (rtos *rm-ton-factor* 2 4))
          (set_tile "pipe_en"      *rm-pipe-en*)
          (set_tile "min_pipe"     (itoa *rm-pipe-min-idx*))
          (set_tile "wall_en"      *rm-wall-en*)
          (set_tile "wall_h"       *rm-wall-height-str*)
          (set_tile "wall_min"     *rm-wall-min-str*)
          (set_tile "north_txt"    (strcat "North: " (rm-north-text)))
          (set_tile "cov_area"     *rm-cov-str*)
          (set_tile "custom_sched" (itoa (ct-dlg-list-index *rm-custom-sched* *rm-sched-names*)))
          (set_tile "fastbndry"    *rm-fast-bndry*)
          (set_tile "upd_keepname" *rm-upd-keep-name*)
          (set_tile "layer_area"   (itoa (ct-dlg-list-index *rm-layer-area*  *rm-dlg-layers*)))
          (set_tile "layer_hvac"   (itoa (ct-dlg-list-index *rm-layer-hvac*  *rm-dlg-layers*)))
          (set_tile "layer_ff"     (itoa (ct-dlg-list-index *rm-layer-ff*    *rm-dlg-layers*)))
          (set_tile "bndry_layer"  (itoa (ct-dlg-list-index *rm-bndry-layer* *rm-dlg-layers*)))
          (set_tile (if (= *rm-pipe-unit* "inch") "pipe_u_in" "pipe_u_mm") "1")
          (set_tile (if (= *rm-ff-pipe-unit* "mm") "ff_pu_mm" "ff_pu_inch") "1")
          (rm-dlg-set-hazard *rm-hazard*)
          (cond ((= *rm-preset* "mm") (set_tile "p_mm" "1"))
                ((= *rm-preset* "cm") (set_tile "p_cm" "1"))
                ((= *rm-preset* "m")  (set_tile "p_m"  "1"))
                (T                    (set_tile "p_custom" "1")))
          (cond ((= *rm-round-mode* "up")   (set_tile "rnd_up"   "1"))
                ((= *rm-round-mode* "down") (set_tile "rnd_down" "1"))
                (T                          (set_tile "rnd_near" "1")))

          (rm-dlg-sync)
          (rm-dlg-update-preview)

          (action_tile "rtype" "(rm-dlg-on-key)")
          (action_tile "floor" "(rm-dlg-on-key)")
          (action_tile "start_num" "(rm-dlg-set-next) (rm-dlg-update-preview)")
          (foreach k '("extra" "multiline" "show_area" "show_floor" "bias" "rnd_near" "rnd_up" "rnd_down"
                       "prec" "tonfactor" "min_pipe" "custom_sched" "ff_pu_inch" "ff_pu_mm")
            (action_tile k "(rm-dlg-update-preview)"))
          (foreach k '("chw_en" "pipe_en")
            (action_tile k "(rm-dlg-sync) (rm-dlg-update-preview)"))
          (action_tile "wall_en"   "(rm-dlg-sync)")
          (action_tile "p_mm"      "(rm-dlg-on-preset \"mm\")")
          (action_tile "p_cm"      "(rm-dlg-on-preset \"cm\")")
          (action_tile "p_m"       "(rm-dlg-on-preset \"m\")")
          (action_tile "p_custom"  "(rm-dlg-on-preset \"custom\")")
          (action_tile "factor"    "(rm-dlg-on-factor)")
          (action_tile "pipe_u_mm" "(rm-dlg-on-pipe-unit)")
          (action_tile "pipe_u_in" "(rm-dlg-on-pipe-unit)")
          (action_tile "h_light"   "(rm-dlg-on-hazard \"Light\")")
          (action_tile "h_ord"     "(rm-dlg-on-hazard \"Ordinary\")")
          (action_tile "h_extra"   "(rm-dlg-on-hazard \"Extra\")")
          (action_tile "h_custom"  "(rm-dlg-on-hazard \"Custom\")")
          (action_tile "cov_area"  "(rm-dlg-on-cov)")
          (action_tile "set_north" "(if (rm-dlg-validate-and-save) (done_dialog 4))")
          (action_tile "pick"      "(if (rm-dlg-validate-and-save) (done_dialog 1))")
          ;; Apply: check and save the settings in the drawing, dialog stays open
          (action_tile "apply"     "(if (rm-dlg-validate-and-save) (set_tile \"error\" \"Settings applied and saved in the drawing.\"))")
          (action_tile "export"    "(done_dialog 2)")
          (action_tile "cancel"    "(done_dialog 0)")

          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *rm-dlg-id* nil)
          rc
        )
      )
    )
  )
)

(princ)
