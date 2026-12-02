;;; ==========================================================================
;;; src/rt_math.lsp - Number Validation, Area/CHW Calculations & Formatting
;;; ==========================================================================

;; Shared helpers used here live in common/ct_math.lsp (ct-valid-number-p, ct-valid-uint-p, ct-floor, ct-ceil, ct-round-val, ct-calc-area).

;; --------------------------------------------------------------------------
;; Chilled Water Flow (GPM):
;;   GPM = (Final Area / Area Ton Factor) * 2.4
;; --------------------------------------------------------------------------
(defun rt-calc-chw (areaM2 tonFactor prec / rawGpm)
  (setq rawGpm (* (/ (float areaM2) (float tonFactor)) 2.4))
  (ct-round-val rawGpm prec "nearest")
)

;; Pipe sizing (EDRC-STD-H-PD-001) lives in common/ct_pipe.lsp: ct-pipe-size, ct-pipe-size-labels.

;; --------------------------------------------------------------------------
;; Label Formatting (shared by MTEXT creation and Dialog live preview)
;;   sep:       "\\P" for multi-line MTEXT, " | " for preview, " " for single-line
;;   pipeStr:   pipe size string (e.g. "25mm" or "1\"") or nil/""
;;   isPreview: non-nil for ASCII-safe DCL preview, nil for MTEXT (\U+03D5 phi)
;; --------------------------------------------------------------------------
(defun rt-format-label (roomName areaM2 prec extra sep chwEnabled chwGpm pipeStr isPreview / out phiSym)
  (setq out (strcat roomName sep "Area: " (rtos areaM2 2 prec) "m2"))
  (if chwEnabled
    (progn
      (setq out (strcat out sep "CHW: " (rtos chwGpm 2 prec) " gpm"))
      (if (and pipeStr (/= pipeStr ""))
        (progn
          (setq phiSym (if isPreview "phi " "\\U+03D5 "))
          (setq out (strcat out " | " phiSym pipeStr))
        )
      )
    )
  )
  (if (and extra (/= extra ""))
    (setq out (strcat out sep extra))
  )
  out
)

(princ)
