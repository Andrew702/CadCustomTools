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

;; Output & layer options
(if (not *rt-multiline*)   (setq *rt-multiline*   "0"))          ; "1" = Multi-line, "0" = Single-line
(if (not *rt-keepbndry*)   (setq *rt-keepbndry*   "0"))          ; "1" = Keep area polyline, "0" = Delete
(if (not *rt-fast-bndry*)  (setq *rt-fast-bndry*  "0"))          ; "1" = Skip island detection in -boundary
(if (not *rt-mtext-layer*) (setq *rt-mtext-layer* "<Current>"))  ; Target layer for MTEXT
(if (not *rt-bndry-layer*) (setq *rt-bndry-layer* "<Current>"))  ; Target layer for persistent area polyline

;; --------------------------------------------------------------------------
;; Counter Helpers (per room type, case-insensitive)
;; --------------------------------------------------------------------------

(defun rt-get-count (rtype)     (ct-get-count *rt-counts* rtype))
(defun rt-set-count (rtype num) (setq *rt-counts* (ct-set-count *rt-counts* rtype num)))

(princ)
