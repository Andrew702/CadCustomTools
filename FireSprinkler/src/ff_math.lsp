;;; ==========================================================================
;;; FireSprinkler/src/ff_math.lsp - Validation, Area, NFPA 13 Sprinklers
;;; ==========================================================================

;; Shared helpers used here live in common/ct_math.lsp (ct-valid-number-p, ct-valid-uint-p, ct-floor, ct-ceil, ct-round-val, ct-calc-area).

;; --------------------------------------------------------------------------
;; NFPA 13 Sprinkler Count (always integer rounded UP; >= 1 for positive area)
;;   Sprinklers = ceil(Final Area / Coverage Area per Sprinkler)
;; --------------------------------------------------------------------------
(defun ff-calc-sprinklers (areaM2 covArea / ratio)
  (if (or (<= (float areaM2) 0.0) (<= (float covArea) 0.0))
    0
    (progn
      (setq ratio (/ (float areaM2) (float covArea)))
      (max 1 (ct-ceil (- ratio 1e-9)))
    )
  )
)

;; --------------------------------------------------------------------------
;; Label Formatting (shared by MTEXT creation and Dialog live preview)
;;   sep: "\\P" for multi-line MTEXT, " | " for preview, " " for single-line
;; --------------------------------------------------------------------------
(defun ff-format-label (roomName areaM2 prec sprCount extra sep / out)
  (setq out
    (strcat roomName sep
            "Area: " (rtos areaM2 2 prec) "m2" sep
            "Sprinklers: " (itoa sprCount))
  )
  (if (and extra (/= extra ""))
    (setq out (strcat out sep extra))
  )
  out
)

;; --------------------------------------------------------------------------
;; Extract numeric area from plain MTEXT containing "Area: <num>" (fallback)
;; Returns float > 0.0 or nil.
;; --------------------------------------------------------------------------
(defun ff-extract-area-from-text (txt / up pos sub len i ch numStr val)
  (if (not (eq (type txt) 'STR))
    nil
    (progn
      (setq up  (strcase txt)
            pos (vl-string-search "AREA:" up)
      )
      (if pos
        (progn
          (setq sub (vl-string-left-trim " \t" (substr txt (+ pos 6)))
                len (strlen sub)
                i   1
                numStr ""
          )
          (while (<= i len)
            (setq ch (substr sub i 1))
            (if (or (and (>= (ascii ch) 48) (<= (ascii ch) 57))
                    (= ch ".")
                    (and (= i 1) (or (= ch "+") (= ch "-"))))
              (setq numStr (strcat numStr ch)
                    i      (1+ i))
              (setq i (1+ len))
            )
          )
          (if (and (ct-valid-number-p numStr) (> (setq val (atof numStr)) 0.0))
            val
            nil
          )
        )
        nil
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Append "Sprinklers: <N>" to an existing MTEXT string, or update it in-place
;; if "Sprinklers:" is already present.
;; --------------------------------------------------------------------------
(defun ff-append-or-replace-sprinklers (txt sprCount preferMultiline
                                        / up pos prefix after len i ch sep)
  (setq up  (strcase txt)
        pos (vl-string-search "SPRINKLERS:" up)
  )
  (if pos
    (progn
      (setq prefix (if (> pos 0) (substr txt 1 pos) "")
            after  (substr txt (+ pos 12))
            len    (strlen after)
            i      1
      )
      ;; Skip leading spaces and existing integer digits after "Sprinklers:"
      (while (and (<= i len) (or (= (substr after i 1) " ") (= (substr after i 1) "\t")))
        (setq i (1+ i))
      )
      (while (and (<= i len)
                  (>= (ascii (substr after i 1)) 48)
                  (<= (ascii (substr after i 1)) 57))
        (setq i (1+ i))
      )
      (strcat prefix "Sprinklers: " (itoa sprCount)
              (if (<= i len) (substr after i) ""))
    )
    (progn
      (setq sep (if (or preferMultiline (vl-string-search "\\P" txt) (vl-string-search "\\p" txt))
                  "\\P"
                  " "))
      (strcat txt sep "Sprinklers: " (itoa sprCount))
    )
  )
)

(princ)
