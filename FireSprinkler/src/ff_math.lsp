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
;; NFPA 13 Pipe Schedule (steel), per hazard class.
;;   Row: (maxSprinklers inchLabel mmLabel); the first row whose max >= count
;;   gives the size. Above the last row -> ">" + largest size.
;; --------------------------------------------------------------------------
(setq *ff-pipe-tables*
  (list
    (cons "Light"
      '((2 "1\""     "25mm") (3 "1-1/4\"" "32mm") (5 "1-1/2\"" "40mm")
        (10 "2\""    "50mm") (30 "2-1/2\"" "65mm") (60 "3\""    "80mm")
        (100 "3-1/2\"" "90mm"))
    )
    (cons "Ordinary"
      '((2 "1\""     "25mm") (3 "1-1/4\"" "32mm") (5 "1-1/2\"" "40mm")
        (10 "2\""    "50mm") (20 "2-1/2\"" "65mm") (40 "3\""    "80mm")
        (65 "3-1/2\"" "90mm") (100 "4\""  "100mm") (160 "5\""  "125mm")
        (275 "6\""   "150mm"))
    )
    (cons "Extra"
      '((1 "1\""     "25mm") (2 "1-1/4\"" "32mm") (5 "1-1/2\"" "40mm")
        (8 "2\""     "50mm") (15 "2-1/2\"" "65mm") (27 "3\""    "80mm")
        (40 "3-1/2\"" "90mm") (55 "4\""   "100mm") (90 "5\""   "125mm")
        (150 "6\""   "150mm"))
    )
  )
)

;; Schedule used for sizing: the hazard itself, or customSched for "Custom"
(defun ff-pipe-schedule (hazard customSched)
  (if (= hazard "Custom") customSched hazard)
)

;; Pipe size label for sprCount on schedule ("Light"/"Ordinary"/"Extra"),
;; unit "inch" or "mm". "" when count <= 0 or schedule unknown.
(defun ff-calc-pipe-size (sprCount schedule unit / rows found col)
  (setq rows (cdr (assoc schedule *ff-pipe-tables*))
        col  (if (= unit "mm") 2 1)
  )
  (cond
    ((or (null rows) (null sprCount) (<= sprCount 0)) "")
    (T
     (foreach r rows
       (if (and (null found) (<= sprCount (car r)))
         (setq found (nth col r))
       )
     )
     (if found
       found
       (strcat ">" (nth col (last rows)))
     )
    )
  )
)

;; T when the pipe label is an over-schedule ">" value
(defun ff-pipe-over-p (pipeSize)
  (and pipeSize (> (strlen pipeSize) 0) (= (substr pipeSize 1 1) ">"))
)

;; --------------------------------------------------------------------------
;; Label Formatting (shared by MTEXT creation and Dialog live preview)
;;   sep: "\P" for multi-line MTEXT, " | " for preview, " " for single-line
;;   pipeSize: "" omits the Pipe line
;;   isPreview: non-nil for ASCII-safe DCL preview ("phi "), nil for MTEXT
;;              (\U+03D5 phi, same symbol HvacRoom uses)
;; --------------------------------------------------------------------------
(defun ff-format-label (roomName areaM2 prec sprCount pipeSize extra sep isPreview / out)
  (setq out
    (strcat roomName sep
            "Area: " (rtos areaM2 2 prec) "m2" sep
            "Sprinklers: " (itoa sprCount))
  )
  (if (and pipeSize (/= pipeSize ""))
    (setq out (strcat out sep "Pipe: " (if isPreview "phi " "\\U+03D5 ") pipeSize))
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

(princ)
