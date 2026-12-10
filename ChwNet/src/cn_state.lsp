;;; ==========================================================================
;;; ChwNet/src/cn_state.lsp - Session defaults (*cn-*) and per-drawing storage
;;; ==========================================================================
;;; Session globals keep their values across reloads. Terminals and network
;;; roots belong to the drawing: they are kept with vlax-ldata in the
;;; "CT_CHWNET" dictionary so a later CHWNET run re-sizes without re-picking.

(if (not (boundp '*cn-s-layer*))    (setq *cn-s-layer*    "AC-CHW-PIPE-S-SD"))
(if (not (boundp '*cn-r-layer*))    (setq *cn-r-layer*    "AC-CHW-PIPE-R-SD"))
(if (not (boundp '*cn-tag-layer*))  (setq *cn-tag-layer*  "CHWTags"))
(if (not (boundp '*cn-gap-tol*))    (setq *cn-gap-tol*    100.0))   ; mm, bridges broken pipes
(if (not (boundp '*cn-match-rad*))  (setq *cn-match-rad*  1000.0))  ; mm, terminal -> open pipe end
(if (not (boundp '*cn-height*))     (setq *cn-height*     (getvar "TEXTSIZE")))
(if (not (boundp '*cn-prec*))       (setq *cn-prec*       1))       ; gpm decimals on tags
(if (not (boundp '*cn-pipe-unit*))  (setq *cn-pipe-unit*  "mm"))
(if (not (boundp '*cn-pipe-min-idx*)) (setq *cn-pipe-min-idx* 0))
(if (not (boundp '*cn-tag-svc*))    (setq *cn-tag-svc*    "S"))     ; size tags on one service: "S" / "R"
(if (not (boundp '*cn-tag-tiein*))  (setq *cn-tag-tiein*  "0"))     ; tag tie-in runs (unit -> first tee)?
(if (not (boundp '*cn-mark-layer*)) (setq *cn-mark-layer* "CHWMarkers")) ; persistent markers, created no-plot
(if (not (boundp '*cn-mark-on*))    (setq *cn-mark-on*    "1"))     ; "0" = no markers (zwtest)
;; "1" = marker layer on, "0" = off (dialog "Show markers"); kept per drawing
;; in ldata "mark_vis", read when the dialog opens
(if (not (boundp '*cn-mark-vis*))   (setq *cn-mark-vis*   "1"))
;; Branches...: BTU meter box (blocks/box_sizes.csv, one block per size) and
;; the tie-in geometry (cn_branch.lsp)
(if (not (boundp '*cn-box-size*))   (setq *cn-box-size*   "600x400")) ; row of box_sizes.csv
(if (not (boundp '*cn-ret-offset*)) (setq *cn-ret-offset* 200.0))  ; mm, = the box size's pipe spacing (shown, logged)
(if (not (boundp '*cn-fit-start*))  (setq *cn-fit-start*  300.0))  ; mm, header -> box near edge (no guide)
(if (not (boundp '*cn-u-width*))    (setq *cn-u-width*    600.0))  ; mm, U tie-ins: box legs <-> unit legs
(if (not (boundp '*cn-vtag-layer*)) (setq *cn-vtag-layer* "CHWValveTags")) ; layer of the box inserts
;; Guide > Draw layer ("<Current>" = the current layer; a named one is created
;; plottable when missing). *cn-old-clayer*: the layer to put back while Draw runs.
(if (not (boundp '*cn-guide-layer*)) (setq *cn-guide-layer* "<Current>"))
(setq *cn-old-clayer* nil)
;; Flow arrows (blocks.csv rows without length_mm): length along the pipe, and
;; the gap between several arrow rows of one service
(setq *cn-fit-len* 200.0
      *cn-fit-gap* 150.0)

;; Endpoints closer than this are the same node (drawing units, mm)
(setq *cn-snap-tol* 1.0)

;; --------------------------------------------------------------------------
;; Drawing storage (vlax-ldata "CT_CHWNET")
;; --------------------------------------------------------------------------
(defun cn-ldata-get (key / v)
  (setq v (vl-catch-all-apply 'vlax-ldata-get (list "CT_CHWNET" key)))
  (if (vl-catch-all-error-p v) nil v)
)

(defun cn-ldata-put (key val)
  (if val
    (vl-catch-all-apply 'vlax-ldata-put (list "CT_CHWNET" key val))
    (vl-catch-all-apply 'vlax-ldata-delete (list "CT_CHWNET" key))
  )
  val
)

;; Marker visibility of this drawing ("1" unless stored "0"); refreshes the global
(defun cn-mark-vis-load ()
  (setq *cn-mark-vis* (if (= (cn-ldata-get "mark_vis") "0") "0" "1"))
)

;; --------------------------------------------------------------------------
;; Dialog settings per drawing (vlax-ldata "CT_CHWNET" "dlg_<name>"), as in
;; Rooms (rm-dlg-settings-*): saved by every dialog button that passes
;; validation (Apply included), loaded at the start of CHWNET / CHWNETEXPORT.
;; A key the drawing doesn't have, or a bad value, keeps the session value.
;; "Show markers" is not here: it is the marker layer's own on/off state
;; (plus ldata "mark_vis" for a layer not created yet).
;; --------------------------------------------------------------------------

;; (name global check): check = 'STR, 'FLAG ("0" / "1"), 'POS (number > 0),
;; 'NONNEG (number >= 0), 'PIPEIDX (row of *ct-pipe-table*), 'PREC (integer
;; 0..4), or a list of allowed strings
(setq *cn-dlg-settings*
  '(("s_layer"      *cn-s-layer*      STR)
    ("r_layer"      *cn-r-layer*      STR)
    ("tag_layer"    *cn-tag-layer*    STR)
    ("vtag_layer"   *cn-vtag-layer*   STR)
    ("guide_layer"  *cn-guide-layer*  STR)
    ("mark_layer"   *cn-mark-layer*   STR)
    ("gap_tol"      *cn-gap-tol*      NONNEG)
    ("match_rad"    *cn-match-rad*    POS)
    ("height"       *cn-height*       POS)
    ("prec"         *cn-prec*         PREC)
    ("pipe_unit"    *cn-pipe-unit*    ("mm" "inch"))
    ("pipe_min_idx" *cn-pipe-min-idx* PIPEIDX)
    ("tag_svc"      *cn-tag-svc*      ("S" "R"))
    ("tag_tiein"    *cn-tag-tiein*    FLAG)
    ("box_size"     *cn-box-size*     STR)
    ("ret_offset"   *cn-ret-offset*   POS)
    ("fit_start"    *cn-fit-start*    NONNEG)
    ("u_width"      *cn-u-width*      POS)))

;; Stored value v when it passes check, else nil (numbers come back as reals,
;; 'PIPEIDX / 'PREC as integers)
(defun cn-dlg-setting-ok (v check)
  (cond
    ((eq check 'STR)    (if (and (= (type v) 'STR) (/= v "")) v))
    ((eq check 'FLAG)   (if (member v '("0" "1")) v))
    ((eq check 'POS)    (if (and (numberp v) (> v 0)) (float v)))
    ((eq check 'NONNEG) (if (and (numberp v) (>= v 0)) (float v)))
    ((eq check 'PIPEIDX) (if (and (= (type v) 'INT) (>= v 0) (< v (length *ct-pipe-table*))) v))
    ((eq check 'PREC)   (if (and (= (type v) 'INT) (<= 0 v 4)) v))
    ((listp check)      (if (and (= (type v) 'STR) (member v check)) v))
  )
)

;; Load the drawing's saved dialog settings into the session globals.
;; box_size and ret_offset (the box's pipe spacing) load together or not at
;; all. Returns the number of values loaded (also *cn-dlg-loaded*, logged).
(defun cn-dlg-settings-load (/ vals n v)
  (foreach e *cn-dlg-settings*
    (if (setq v (cn-dlg-setting-ok (cn-ldata-get (strcat "dlg_" (car e))) (caddr e)))
      (setq vals (cons (cons (car e) v) vals)))
  )
  (if (not (and (assoc "box_size" vals) (assoc "ret_offset" vals)))
    (setq vals (vl-remove-if '(lambda (p) (member (car p) '("box_size" "ret_offset"))) vals)))
  (setq n 0)
  (foreach e *cn-dlg-settings*
    (if (assoc (car e) vals)
      (progn (set (cadr e) (cdr (assoc (car e) vals))) (setq n (1+ n))))
  )
  (setq *cn-dlg-loaded* n)
)

;; Save every dialog setting into the drawing. Returns T when all were written
;; (nil when the drawing refused one, e.g. read-only).
(defun cn-dlg-settings-save (/ ok v)
  (setq ok T)
  (foreach e *cn-dlg-settings*
    (setq v (eval (cadr e)))
    (if (and v
             (vl-catch-all-error-p
               (vl-catch-all-apply 'vlax-ldata-put
                 (list "CT_CHWNET" (strcat "dlg_" (car e))
                       (if (member (caddr e) '(POS NONNEG)) (float v) v)))))
      (setq ok nil))
  )
  ok
)

;; Terminals: list of (x y tagHandle gpmOverride [rx ry])
;;   tagHandle   a Rooms tag or room boundary handle; "" when the flow was typed
;;   gpmOverride typed flow, or -1.0 when the flow comes from the room
;;   rx ry       return branch start (Branches...); the return network matches
;;               this point instead of (x y)
(defun cn-get-terminals () (cn-ldata-get "terminals"))
(defun cn-set-terminals (terms) (cn-ldata-put "terminals" terms))

;; Network root (riser end) per service "S" / "R": (x y) or nil
(defun cn-get-root (svc) (cn-ldata-get (strcat "root_" svc)))
(defun cn-set-root (svc pt)
  (cn-ldata-put (strcat "root_" svc) (list (float (car pt)) (float (cadr pt))))
)

(princ)
