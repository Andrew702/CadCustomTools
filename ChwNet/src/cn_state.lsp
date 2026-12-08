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
;; Branches...: return point offset along the header, fittings, valve box
(if (not (boundp '*cn-ret-offset*)) (setq *cn-ret-offset* 480.0))  ; mm
(if (not (boundp '*cn-fit-scale*))  (setq *cn-fit-scale*  1.657))  ; NOVA drawing's tie-in scale
;; Valves (blocks.csv rows without length_mm): length along the pipe at scale 1
(setq *cn-fit-len* 200.0)   ; mm (Andrew, 2026-12-02: all valves the same size)
(if (not (boundp '*cn-fit-start*))  (setq *cn-fit-start*  300.0))  ; mm, header -> first inline fitting
(if (not (boundp '*cn-fit-gap*))    (setq *cn-fit-gap*    150.0))  ; mm, clear gap between fittings
(if (not (boundp '*cn-vtag-layer*))  (setq *cn-vtag-layer*  "CHWValveTags")) ; valve labels (GV/BM/BV)
(if (not (boundp '*cn-vtag-height*)) (setq *cn-vtag-height* 0.0))   ; 0 = BTU meter box width / 8
(if (not (boundp '*cn-box*))        (setq *cn-box*        "1"))     ; BTU meter box: the valves are placed inside it
(if (not (boundp '*cn-box-len*))    (setq *cn-box-len*    600.0))   ; mm along the branch (> 0)
(if (not (boundp '*cn-box-wid*))    (setq *cn-box-wid*    400.0))   ; mm across the supply/return pair (> 0)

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
