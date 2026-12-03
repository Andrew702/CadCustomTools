;;; ==========================================================================
;;; src/rt_state.lsp - Persistent Session State & Room Counter Helpers
;;; ==========================================================================

;; Initialize persistent session defaults (only if not already set)
(if (not *rt-counts*)     (setq *rt-counts*     nil))
(if (not *rt-rtype*)      (setq *rt-rtype*      "Cafe"))
(if (not *rt-num*)        (setq *rt-num*        1))
(if (not *rt-extra*)      (setq *rt-extra*      ""))
(if (not *rt-height*)     (setq *rt-height*     (if (> (getvar "TEXTSIZE") 0.0) (getvar "TEXTSIZE") 250.0)))

;; Area calculation defaults
(if (not *rt-preset*)     (setq *rt-preset*     "mm"))      ; "mm", "cm", "m", or "custom"
(if (not *rt-factor*)     (setq *rt-factor*     1e-6))      ; multiplier applied to raw CAD area
(if (not *rt-factor-str*) (setq *rt-factor-str* "1e-6"))    ; display string for factor input
(if (not *rt-bias*)       (setq *rt-bias*       0.0))       ; constant offset added after scaling
(if (not *rt-round-mode*) (setq *rt-round-mode* "nearest")) ; "nearest", "up", or "down"
(if (not *rt-prec*)       (setq *rt-prec*       2))         ; decimal places

;; Chilled Water Flow (AC) & Pipe Sizing defaults
(if (not *rt-chw-en*)       (setq *rt-chw-en*       "0"))    ; "1" = Enabled, "0" = Disabled
(if (not *rt-ton-factor*)   (setq *rt-ton-factor*   15.0))   ; Area Ton Factor (m2/ton)
(if (not *rt-pipe-en*)      (setq *rt-pipe-en*      "0"))    ; "1" = Show pipe diameter, "0" = Disabled
(if (not *rt-pipe-unit*)    (setq *rt-pipe-unit*    "mm"))   ; "mm" or "inch"
(if (not *rt-pipe-min-idx*) (setq *rt-pipe-min-idx* 0))      ; 0-based index into pipe sizing table (0 = 15mm / 1/2")

;; Exterior wall areas for Carrier HAP (see src/rt_walls.lsp)
(if (not *rt-wall-en*)       (setq *rt-wall-en*       "0"))   ; "1" = pick exterior walls per room
(if (not *rt-wall-height*)   (setq *rt-wall-height*   3.0))   ; wall height (m)
(if (not *rt-wall-min-edge*) (setq *rt-wall-min-edge* 0.30))  ; edges shorter than this (m) are ignored
(if (not *rt-wall-height-str*) (setq *rt-wall-height-str* "3.0"))  ; text as typed (no rounding on reopen)
(if (not *rt-wall-min-str*)    (setq *rt-wall-min-str*    "0.30"))
;; *rt-north-ang* : (dwgFullName angle) session fallback for North (the drawing copy lives in vlax-ldata)
;; *rt-wall-osm*  : OSMODE saved while picking exterior walls (restored by *error*)

;; Update mode (HVACROOM [UPdate]): "1" = updated tags keep their name,
;; "0" = they get the dialog's Room Type and next number
(if (not *rt-upd-keep-name*) (setq *rt-upd-keep-name* "1"))

;; HVACEDIT: "1" = recompute GPM from area / ton factor (remembered between edits)
(if (not *rt-edit-recompute*) (setq *rt-edit-recompute* "1"))
;; *rt-edit-dlg-id* : open HVACEDIT dialog id (unloaded by *error*)
;; *rt-edit-result* : validated dialog values handed from OK to rt-edit-dialog
;; *rt-edit-extra*  : the edited tag's constant text, for the dialog preview
;; *rt-edit-rtypes* : type value of each Room type popup line
;; *rt-edit-bndry*  : (linkedBoundary . statusText) while the dialog is open (unhighlighted by *error*)

;; Output & layer options
(if (not *rt-multiline*)   (setq *rt-multiline*   "0"))          ; "1" = Multi-line, "0" = Single-line
(if (not *rt-fast-bndry*)  (setq *rt-fast-bndry*  "0"))          ; "1" = Skip island detection in -boundary
(if (not *rt-mtext-layer*) (setq *rt-mtext-layer* "<Current>"))  ; Target layer for MTEXT
(if (not *rt-bndry-layer*) (setq *rt-bndry-layer* "<Current>"))  ; Layer for the room boundary (always kept, linked to its tag)
;; *rt-dlg-rtype-rows* : room_types.csv rows read when the dialog opened (nil = file missing)
;; *rt-dlg-rtypes*     : type value of each Room Type popup line

;; --------------------------------------------------------------------------
;; Counter Helpers (per room type, case-insensitive)
;; --------------------------------------------------------------------------

(defun rt-get-count (rtype)     (ct-get-count *rt-counts* rtype))
(defun rt-set-count (rtype num) (setq *rt-counts* (ct-set-count *rt-counts* rtype num)))

(princ)
