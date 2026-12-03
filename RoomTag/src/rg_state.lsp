;;; ==========================================================================
;;; RoomTag/src/rg_state.lsp - Persistent Session State & Room Counter Helpers
;;; ==========================================================================

;; Initialize persistent session defaults (only if not already set)
(if (not *rg-counts*)     (setq *rg-counts*     nil))
(if (not *rg-rtype*)      (setq *rg-rtype*      "Cafe"))
(if (not *rg-num*)        (setq *rg-num*        1))
(if (not *rg-extra*)      (setq *rg-extra*      ""))
(if (not *rg-height*)     (setq *rg-height*     (if (> (getvar "TEXTSIZE") 0.0) (getvar "TEXTSIZE") 250.0)))

;; Area calculation defaults
(if (not *rg-show-area*)  (setq *rg-show-area*  "1"))       ; "1" = "Area: x m2" in the label, "0" = name only
(if (not *rg-preset*)     (setq *rg-preset*     "mm"))      ; "mm", "cm", "m", or "custom"
(if (not *rg-factor*)     (setq *rg-factor*     1e-6))      ; multiplier applied to raw CAD area
(if (not *rg-factor-str*) (setq *rg-factor-str* "1e-6"))    ; display string for factor input
(if (not *rg-bias*)       (setq *rg-bias*       0.0))       ; constant offset added after scaling
(if (not *rg-round-mode*) (setq *rg-round-mode* "nearest")) ; "nearest", "up", or "down"
(if (not *rg-prec*)       (setq *rg-prec*       2))         ; decimal places

;; Update mode (ROOMTAG [UPdate]): "1" = updated tags keep their name,
;; "0" = they get the dialog's Room Type and next number
(if (not *rg-upd-keep-name*) (setq *rg-upd-keep-name* "1"))

;; ROOMTAGEDIT
;; *rg-edit-dlg-id* : open ROOMTAGEDIT dialog id (unloaded by *error*)
;; *rg-edit-result* : validated dialog values handed from OK to rg-edit-dialog
;; *rg-edit-extra*  : the edited tag's constant text, for the dialog preview
;; *rg-edit-rtypes* : type value of each Room type popup line
;; *rg-edit-bndry*  : (linkedBoundary . statusText) while the dialog is open (unhighlighted by *error*)

;; Output & layer options
(if (not *rg-multiline*)   (setq *rg-multiline*   "0"))          ; "1" = Multi-line, "0" = Single-line
(if (not *rg-fast-bndry*)  (setq *rg-fast-bndry*  "0"))          ; "1" = Skip island detection in -boundary
(if (not *rg-mtext-layer*) (setq *rg-mtext-layer* "<Current>"))  ; Target layer for MTEXT
(if (not *rg-bndry-layer*) (setq *rg-bndry-layer* "<Current>"))  ; Layer for the room boundary (always kept, linked to its tag)
;; *rg-dlg-rtype-rows* : room_types.csv rows read when the dialog opened (nil = file missing)
;; *rg-dlg-rtypes*     : type value of each Room Type popup line

;; --------------------------------------------------------------------------
;; Counter Helpers (per room type, case-insensitive)
;; --------------------------------------------------------------------------

(defun rg-get-count (rtype)     (ct-get-count *rg-counts* rtype))
(defun rg-set-count (rtype num) (setq *rg-counts* (ct-set-count *rg-counts* rtype num)))

(princ)
