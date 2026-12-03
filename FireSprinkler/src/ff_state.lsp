;;; ==========================================================================
;;; FireSprinkler/src/ff_state.lsp - Persistent Session State & Counters
;;; ==========================================================================

;; Initialize persistent session defaults (isolated *ff-* namespace)
(if (not *ff-counts*)      (setq *ff-counts*      nil))
(if (not *ff-rtype*)       (setq *ff-rtype*       "Room"))
(if (not *ff-num*)         (setq *ff-num*         1))
(if (not *ff-extra*)       (setq *ff-extra*       ""))
(if (not *ff-height*)      (setq *ff-height*      (if (> (getvar "TEXTSIZE") 0.0) (getvar "TEXTSIZE") 250.0)))

;; Area calculation defaults
(if (not *ff-preset*)      (setq *ff-preset*      "mm"))      ; "mm", "cm", "m", or "custom"
(if (not *ff-factor*)      (setq *ff-factor*      1e-6))      ; multiplier applied to raw CAD area
(if (not *ff-factor-str*)  (setq *ff-factor-str*  "1e-6"))    ; display string for factor input
(if (not *ff-bias*)        (setq *ff-bias*        0.0))       ; constant offset added after scaling
(if (not *ff-round-mode*)  (setq *ff-round-mode*  "nearest")) ; "nearest", "up", or "down"
(if (not *ff-prec*)        (setq *ff-prec*        2))         ; decimal places

;; NFPA 13 Sprinkler Hazard defaults (exact metric: Light=18.6, Ordinary=12.1, Extra=9.3 m2)
(if (not *ff-hazard*)      (setq *ff-hazard*      "Light"))   ; "Light", "Ordinary", "Extra", or "Custom"
(if (not *ff-cov-area*)    (setq *ff-cov-area*    18.6))      ; Coverage area per sprinkler (m2)
(if (not *ff-cov-str*)     (setq *ff-cov-str*     "18.6"))    ; Display string for coverage input

;; NFPA 13 pipe schedule (steel) options
(if (not *ff-pipe-unit*)    (setq *ff-pipe-unit*    "inch"))     ; "inch" or "mm"
(if (not *ff-custom-sched*) (setq *ff-custom-sched* "Ordinary")) ; schedule used when hazard = "Custom"
(setq *ff-sched-names* '("Light" "Ordinary" "Extra"))             ; custom_sched popup items

;; Output & layer options
(if (not *ff-multiline*)   (setq *ff-multiline*   "0"))          ; "1" = Multi-line, "0" = Single-line
(if (not *ff-fast-bndry*)  (setq *ff-fast-bndry*  "0"))          ; "1" = Skip island detection in -boundary
(if (not *ff-mtext-layer*) (setq *ff-mtext-layer* "<Current>"))  ; Target layer for MTEXT
(if (not *ff-bndry-layer*) (setq *ff-bndry-layer* "<Current>"))  ; Layer for the room boundary (always kept, linked to its tag)
;; FFEDIT
(if (not *ff-edit-recompute*) (setq *ff-edit-recompute* "1"))   ; "1" = count from area / coverage
;; *ff-edit-hand-count*     : T when the edited tag's count isn't ceil(area / coverage) (Recompute opens off)
;; *ff-edit-used-recompute* : the Recompute toggle of the last accepted edit (logged)
;; *ff-edit-dlg-id* : open FFEDIT dialog id (unloaded by *error*)
;; *ff-edit-result* : validated dialog values handed from OK to ff-edit-dialog
;; *ff-edit-extra*  : the edited tag's constant text, for the dialog preview
;; *ff-edit-rtypes* : type value of each Room type popup line
;; *ff-edit-bndry*  : (linkedBoundary . statusText) while the dialog is open (unhighlighted by *error*)
;; *ff-dlg-rtype-rows* : room_types.csv rows read when the dialog opened (nil = file missing)
;; *ff-dlg-rtypes*     : type value of each Room Type popup line

;; --------------------------------------------------------------------------
;; Counter Helpers (per room type, case-insensitive)
;; --------------------------------------------------------------------------

(defun ff-get-count (rtype)     (ct-get-count *ff-counts* rtype))
(defun ff-set-count (rtype num) (setq *ff-counts* (ct-set-count *ff-counts* rtype num)))

(princ)
