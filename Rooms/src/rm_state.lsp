;;; ==========================================================================
;;; Rooms/src/rm_state.lsp - Session defaults and the drawing's area settings
;;; ==========================================================================
;;; Session globals hold the dialog defaults for new rooms, new sections and
;;; new views; a room keeps the inputs it was calculated with (ROOM_DATA).
;;; The dialog defaults are also saved per drawing (vlax-ldata "CT_ROOMS"
;;; keys "dlg_<name>", rm-dlg-settings-load / -save): every command loads
;;; the drawing's values, and a value the drawing doesn't have keeps the
;;; last-used session value (the built-in defaults below on a fresh load).
;;; The area conversion is one setting per drawing, stored with vlax-ldata
;;; under "CT_ROOMS" (rm-area-load / rm-area-save). Room numbers are read
;;; from the drawing (rm-next-num in rm_room.lsp), so there are no counters;
;;; a floor + room type can have a manual start number, also saved in the
;;; drawing (rm-start-num-get / rm-start-num-set).

;; Room type and text size for new views
(if (not *rm-rtype*)  (setq *rm-rtype*  "Cafe"))
(if (not *rm-floor*)  (setq *rm-floor*  ""))     ; floor of new rooms ("" = unassigned)
(if (not *rm-height*) (setq *rm-height* (if (> (getvar "TEXTSIZE") 0.0) (getvar "TEXTSIZE") 250.0)))

;; Views ROOMS shows on a new room ("1" = place that tag)
(if (not *rm-show-area-v*) (setq *rm-show-area-v* "1"))
(if (not *rm-show-hvac-v*) (setq *rm-show-hvac-v* "0"))
(if (not *rm-show-ff-v*)   (setq *rm-show-ff-v*   "0"))

;; View options given to new views (each view keeps its own afterwards)
(if (not *rm-extra*)     (setq *rm-extra*     ""))   ; constant text after the values
(if (not *rm-multiline*) (setq *rm-multiline* "0"))  ; "1" = parts on separate lines
(if (not *rm-show-area*) (setq *rm-show-area* "1"))  ; AREA view: "1" = "Area: x m2" shown
(if (not *rm-show-floor*) (setq *rm-show-floor* "0")) ; "1" = floor prefix on the name ("GF-Office#5")

;; HVAC defaults for a new HVAC section (CHW flow, pipe sizing, HAP walls)
(if (not *rm-chw-en*)          (setq *rm-chw-en*          "0"))
(if (not *rm-ton-factor*)      (setq *rm-ton-factor*      15.0))   ; m2 per ton
(if (not *rm-pipe-en*)         (setq *rm-pipe-en*         "0"))
(if (not *rm-pipe-unit*)       (setq *rm-pipe-unit*       "mm"))   ; "mm" or "inch"
(if (not *rm-pipe-min-idx*)    (setq *rm-pipe-min-idx*    0))      ; index into common/ct_pipe.lsp table
(if (not *rm-wall-en*)         (setq *rm-wall-en*         "0"))    ; "1" = pick exterior walls per room
(if (not *rm-wall-height*)     (setq *rm-wall-height*     3.0))    ; m
(if (not *rm-wall-min-edge*)   (setq *rm-wall-min-edge*   0.30))   ; m, shorter edges ignored
(if (not *rm-wall-height-str*) (setq *rm-wall-height-str* "3.0"))  ; text as typed
(if (not *rm-wall-min-str*)    (setq *rm-wall-min-str*    "0.30"))
;; *rm-north-ang* : (dwgFullName angle) session fallback for North (rm_hvac.lsp)
;; *rm-wall-osm*  : OSMODE saved while picking exterior walls (restored by *error*)

;; FF defaults for a new FF section (NFPA 13)
(if (not *rm-hazard*)       (setq *rm-hazard*       "Light"))     ; "Light" "Ordinary" "Extra" "Custom"
(if (not *rm-cov-area*)     (setq *rm-cov-area*     18.6))        ; m2 per sprinkler
(if (not *rm-cov-str*)      (setq *rm-cov-str*      "18.6"))
(if (not *rm-ff-pipe-unit*) (setq *rm-ff-pipe-unit* "inch"))      ; "inch" or "mm"
(if (not *rm-custom-sched*) (setq *rm-custom-sched* "Ordinary"))  ; schedule for the Custom hazard
(setq *rm-sched-names* '("Light" "Ordinary" "Extra"))

;; Layers (layer choice: "<Current>" or a layer name, see ct-resolve-layer)
(if (not *rm-layer-area*)  (setq *rm-layer-area*  "<Current>"))
(if (not *rm-layer-hvac*)  (setq *rm-layer-hvac*  "<Current>"))
(if (not *rm-layer-ff*)    (setq *rm-layer-ff*    "<Current>"))
(if (not *rm-bndry-layer*) (setq *rm-bndry-layer* "<Current>"))

;; Picking
(if (not *rm-fast-bndry*)    (setq *rm-fast-bndry*    "0"))  ; "1" = skip island detection
(if (not *rm-upd-keep-name*) (setq *rm-upd-keep-name* "1"))  ; UPdate: "1" = name kept, "0" = next number

;; Dialog / edit scratch globals
;; *rm-dlg-layers* *rm-dlg-rtype-rows* *rm-dlg-rtypes* : ROOMS dialog lists
;; *rm-dlg-next* : next room name shown in the ROOMS dialog (preview)
;; *rm-dlg-starts* *rm-dlg-start-key* : Start Number edits per (floor type) (ROOMS dialog)
;; *rm-dlg-id*   : open ROOMS dialog id (unloaded by c:ROOMS's *error*)
;; *rm-edit-dlg-id* *rm-edit-result* *rm-edit-rtypes* *rm-edit-bndry* *rm-edit-ctx* : ROOMSEDIT
;; *rm-mass-dlg-id* *rm-mass-result* *rm-mass-rtypes* *rm-mass-rtype-rows* : ROOMSMASS
;; (*rm-mass-groups* : ROOMSMASS Change ticks and their tiles, rm_mass.lsp)

;; --------------------------------------------------------------------------
;; Drawing area settings (vlax-ldata "CT_ROOMS")
;; Session copies: *rm-preset* *rm-factor* *rm-factor-str* *rm-bias*
;;                 *rm-round-mode* *rm-prec*
;; --------------------------------------------------------------------------

(defun rm-ldata-get (key / v)
  (setq v (vl-catch-all-apply 'vlax-ldata-get (list "CT_ROOMS" key)))
  (if (vl-catch-all-error-p v) nil v)
)

(defun rm-ldata-put (key val)
  (not (vl-catch-all-error-p (vl-catch-all-apply 'vlax-ldata-put (list "CT_ROOMS" key val))))
)

;; Drawing value of key when it has the expected kind ('STR, 'NUM, 'INT), else dflt
(defun rm-ldata-or (key kind dflt / v)
  (setq v (rm-ldata-get key))
  (cond
    ((and (eq kind 'STR) (= (type v) 'STR)) v)
    ((and (eq kind 'NUM) (numberp v)) (float v))
    ((and (eq kind 'INT) (= (type v) 'INT)) v)
    (T dflt)
  )
)

;; Load this drawing's area settings into the session copies (defaults when
;; the drawing has none). Called at the start of every Rooms command, since
;; another drawing may have been active before.
(defun rm-area-load ()
  (setq *rm-preset*     (rm-ldata-or "preset"     'STR "mm")
        *rm-factor*     (rm-ldata-or "factor"     'NUM 1e-6)
        *rm-factor-str* (rm-ldata-or "factor_str" 'STR "1e-6")
        *rm-bias*       (rm-ldata-or "bias"       'NUM 0.0)
        *rm-round-mode* (rm-ldata-or "round_mode" 'STR "nearest")
        *rm-prec*       (rm-ldata-or "prec"       'INT 2))
  (if (<= *rm-factor* 0.0) (setq *rm-factor* 1e-6 *rm-factor-str* "1e-6"))
  (if (or (< *rm-prec* 0) (> *rm-prec* 6)) (setq *rm-prec* 2))
  (if (not (member *rm-round-mode* '("nearest" "up" "down"))) (setq *rm-round-mode* "nearest"))
  T
)

;; Save the session copies into the drawing. Returns T when every key was written.
(defun rm-area-save ()
  (and (rm-ldata-put "preset"     *rm-preset*)
       (rm-ldata-put "factor"     (float *rm-factor*))
       (rm-ldata-put "factor_str" *rm-factor-str*)
       (rm-ldata-put "bias"       (float *rm-bias*))
       (rm-ldata-put "round_mode" *rm-round-mode*)
       (rm-ldata-put "prec"       *rm-prec*))
)

;; --------------------------------------------------------------------------
;; Manual start numbers (vlax-ldata "CT_ROOMS" "start_nums"): an alist
;; (key . N), key = rm-start-key: "<TYPE>" for the unassigned floor (the
;; format before floors) or "<FLOOR>|<TYPE>", uppercase. A floor + type with
;; no entry is numbered automatically (highest + 1); with one, the next room
;; takes N even if that name exists, and N moves up per room
;; (rm-start-num-step, rm_room.lsp).
;; --------------------------------------------------------------------------

;; Start-number key of floor + rtype
(defun rm-start-key (floor rtype)
  (if (or (null floor) (= floor ""))
    (strcase rtype)
    (strcat (strcase floor) "|" (strcase rtype)))
)

;; The drawing's start-number alist (nil when none or malformed)
(defun rm-start-nums (/ v)
  (setq v (rm-ldata-get "start_nums"))
  (if (and v (listp v)
           (vl-every '(lambda (e) (and (= (type e) 'LIST) (= (type (car e)) 'STR)
                                       (= (type (cdr e)) 'INT) (> (cdr e) 0)))
                     v))
    v
    nil)
)

;; Start number of floor + rtype, or nil (automatic)
(defun rm-start-num-get (floor rtype / e)
  (if (setq e (assoc (rm-start-key floor rtype) (rm-start-nums))) (cdr e))
)

;; Set (n > 0) or clear (n nil) the start number of floor + rtype in the
;; drawing. Returns T when saved.
(defun rm-start-num-set (floor rtype n / key lst)
  (setq key (rm-start-key floor rtype)
        lst (vl-remove-if '(lambda (e) (= (car e) key)) (rm-start-nums)))
  (if n (setq lst (cons (cons key n) lst)))
  (if lst
    (rm-ldata-put "start_nums" lst)
    (not (vl-catch-all-error-p (vl-catch-all-apply 'vlax-ldata-delete (list "CT_ROOMS" "start_nums")))))
)

;; rm-start-num-set, then report and log it (source "dialog" or "prompt").
;; Returns T when saved.
(defun rm-start-num-save (floor rtype n source / ok)
  (setq ok (rm-start-num-set floor rtype n))
  (rm-log-event (if ok "INFO" "WARN") "START_NUM_SET"
    (list (cons "floor" (if floor floor "")) (cons "rtype" rtype) (cons "start_num" (if n n 0))
          (cons "source" source) (cons "success" (rm-log-bool ok))))
  (if (not ok)
    (princ (strcat "\nWarning: the start number for " (rm-floor-label floor rtype)
                   " could not be saved in the drawing.")))
  ok
)

;; "GF-Office" / "Office" for messages
(defun rm-floor-label (floor rtype)
  (if (or (null floor) (= floor "")) rtype (strcat floor "-" rtype))
)

;; --------------------------------------------------------------------------
;; Dialog defaults per drawing (vlax-ldata "CT_ROOMS" "dlg_<name>")
;; --------------------------------------------------------------------------

;; (name global check): check = 'STR, 'FLAG ("0" / "1"), 'POS (number > 0),
;; 'NUMSTR (text of a number > 0), 'IDX (integer >= 0), 'FLOOR
;; (rm-floor-valid), or a list of allowed strings
(setq *rm-dlg-settings*
  '(("rtype"         *rm-rtype*           STR)
    ("floor"         *rm-floor*           FLOOR)
    ("height"        *rm-height*          POS)
    ("show_area_v"   *rm-show-area-v*     FLAG)
    ("show_hvac_v"   *rm-show-hvac-v*     FLAG)
    ("show_ff_v"     *rm-show-ff-v*       FLAG)
    ("extra"         *rm-extra*           STR)
    ("multiline"     *rm-multiline*       FLAG)
    ("show_area"     *rm-show-area*       FLAG)
    ("show_floor"    *rm-show-floor*      FLAG)
    ("chw_en"        *rm-chw-en*          FLAG)
    ("ton_factor"    *rm-ton-factor*      POS)
    ("pipe_en"       *rm-pipe-en*         FLAG)
    ("pipe_unit"     *rm-pipe-unit*       ("mm" "inch"))
    ("pipe_min_idx"  *rm-pipe-min-idx*    IDX)
    ("wall_en"       *rm-wall-en*         FLAG)
    ("wall_height"   *rm-wall-height*     POS)
    ("wall_min_edge" *rm-wall-min-edge*   POS)
    ("wall_h_str"    *rm-wall-height-str* NUMSTR)
    ("wall_min_str"  *rm-wall-min-str*    NUMSTR)
    ("hazard"        *rm-hazard*          ("Light" "Ordinary" "Extra" "Custom"))
    ("cov_area"      *rm-cov-area*        POS)
    ("cov_str"       *rm-cov-str*         NUMSTR)
    ("ff_pipe_unit"  *rm-ff-pipe-unit*    ("inch" "mm"))
    ("custom_sched"  *rm-custom-sched*    ("Light" "Ordinary" "Extra"))
    ("layer_area"    *rm-layer-area*      STR)
    ("layer_hvac"    *rm-layer-hvac*      STR)
    ("layer_ff"      *rm-layer-ff*        STR)
    ("bndry_layer"   *rm-bndry-layer*     STR)
    ("fast_bndry"    *rm-fast-bndry*      FLAG)
    ("upd_keep_name" *rm-upd-keep-name*   FLAG)))

;; Stored value v when it passes check, else nil (numbers come back as reals,
;; 'IDX as an integer)
(defun rm-dlg-setting-ok (v check)
  (cond
    ((eq check 'STR)   (if (= (type v) 'STR) v))
    ((eq check 'FLAG)  (if (member v '("0" "1")) v))
    ((eq check 'POS)   (if (and (numberp v) (> v 0)) (float v)))
    ((eq check 'NUMSTR) (if (and (= (type v) 'STR) (ct-valid-number-p v) (> (atof v) 0.0)) v))
    ((eq check 'IDX)   (if (and (= (type v) 'INT) (>= v 0)) v))
    ((eq check 'FLOOR) (if (and (= (type v) 'STR) (rm-floor-valid v)) (rm-floor-valid v)))
    ((listp check)     (if (and (= (type v) 'STR) (member v check)) v))
  )
)

;; Number text / number pairs: loaded together or not at all, so the dialog
;; box and the value used never disagree
(setq *rm-dlg-pairs* '(("wall_h_str" . "wall_height") ("wall_min_str" . "wall_min_edge")
                       ("cov_str" . "cov_area")))

;; Load the drawing's saved dialog defaults into the session globals. A key
;; the drawing doesn't have (or with a bad value) keeps the session value.
;; Returns the number of values loaded (also kept in *rm-dlg-loaded* for
;; the ROOMS log).
(defun rm-dlg-settings-load (/ vals n v pair other)
  (foreach e *rm-dlg-settings*
    (if (setq v (rm-dlg-setting-ok (rm-ldata-get (strcat "dlg_" (car e))) (caddr e)))
      (setq vals (cons (cons (car e) v) vals)))
  )
  (setq n 0)
  (foreach e *rm-dlg-settings*
    ;; other = the key paired with this one (or returns T, not the pair, so cond)
    (setq pair  (cond ((assoc (car e) *rm-dlg-pairs*))
                      ((vl-some '(lambda (p) (if (= (cdr p) (car e)) (cons (cdr p) (car p)))) *rm-dlg-pairs*)))
          other (if pair (cdr pair)))
    (if (and (assoc (car e) vals) (or (null other) (assoc other vals)))
      (progn (set (cadr e) (cdr (assoc (car e) vals))) (setq n (1+ n))))
  )
  (setq *rm-dlg-loaded* n)
)

;; Save every dialog default into the drawing. Returns T when all were written.
(defun rm-dlg-settings-save (/ ok v)
  (setq ok T)
  (foreach e *rm-dlg-settings*
    (setq v (eval (cadr e)))
    (if (not (rm-ldata-put (strcat "dlg_" (car e)) (if (eq (caddr e) 'POS) (float v) v)))
      (setq ok nil))
  )
  ok
)

;; The settings that change a room's area, to detect a change in the dialog
(defun rm-area-sig ()
  (list (float *rm-factor*) (float *rm-bias*) *rm-round-mode* *rm-prec*)
)

;; m2 area from a raw CAD area with the drawing's settings
(defun rm-calc-area (rawArea)
  (ct-calc-area rawArea *rm-factor* *rm-bias* *rm-prec* *rm-round-mode*)
)

(princ)
