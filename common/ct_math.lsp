;;; ==========================================================================
;;; common/ct_math.lsp - Numeric validation, rounding & area pipeline (shared, ct- namespace)
;;; ==========================================================================

(defun ct-valid-number-p (str / s len idx ch hasDigit hasDot hasExp expDigits)
  (if (not (eq (type str) 'STR))
    nil
    (progn
      (setq s (vl-string-trim " \t" str)
            len (strlen s)
            idx 1
            hasDigit nil
            hasDot nil
            hasExp nil
            expDigits nil
      )
      (if (= len 0)
        nil
        (progn
          ;; Optional leading sign
          (setq ch (substr s idx 1))
          (if (or (= ch "+") (= ch "-"))
            (setq idx (1+ idx))
          )
          ;; Mantissa digits and optional single decimal point
          (while (and (<= idx len) (not hasExp))
            (setq ch (substr s idx 1))
            (cond
              ((and (>= (ascii ch) 48) (<= (ascii ch) 57))
               (setq hasDigit T
                     idx (1+ idx))
              )
              ((and (= ch ".") (not hasDot))
               (setq hasDot T
                     idx (1+ idx))
              )
              ((or (= ch "e") (= ch "E"))
               (setq hasExp T
                     idx (1+ idx))
              )
              (T
               (setq hasDigit nil
                     idx (1+ len)) ; Force failure on invalid char
              )
            )
          )
          ;; Optional exponent part
          (if (and hasDigit hasExp)
            (progn
              (if (<= idx len)
                (progn
                  (setq ch (substr s idx 1))
                  (if (or (= ch "+") (= ch "-"))
                    (setq idx (1+ idx))
                  )
                )
              )
              (while (<= idx len)
                (setq ch (substr s idx 1))
                (if (and (>= (ascii ch) 48) (<= (ascii ch) 57))
                  (setq expDigits T
                        idx (1+ idx))
                  (setq expDigits nil
                        idx (1+ len)) ; Force failure
                )
              )
              expDigits
            )
            hasDigit
          )
        )
      )
    )
  )
)

(defun ct-valid-uint-p (str / s len idx ch ok)
  (if (not (eq (type str) 'STR))
    nil
    (progn
      (setq s (vl-string-trim " \t" str)
            len (strlen s)
            idx 1
            ok (> len 0)
      )
      (while (and ok (<= idx len))
        (setq ch (ascii (substr s idx 1)))
        (if (and (>= ch 48) (<= ch 57))
          (setq idx (1+ idx))
          (setq ok nil)
        )
      )
      ok
    )
  )
)

(defun ct-floor (x / f)
  (setq f (fix x))
  (if (< x f) (1- f) f)
)

(defun ct-ceil (x / f)
  (setq f (fix x))
  (if (> x f) (1+ f) f)
)

(defun ct-round-val (val prec mode / mult scaled eps roundedInt)
  (if (< prec 0) (setq prec 0))
  (setq mult   (expt 10.0 prec)
        scaled (* (float val) mult)
        eps    1e-9
  )
  (setq roundedInt
    (cond
      ((= mode "up")
       (ct-ceil (- scaled eps))
      )
      ((= mode "down")
       (ct-floor (+ scaled eps))
      )
      (T
       (if (>= scaled 0.0)
         (fix (+ scaled 0.5 eps))
         (fix (- scaled 0.5 eps))
       )
      )
    )
  )
  (/ (float roundedInt) mult)
)

(defun ct-calc-area (rawArea factor bias prec roundMode / scaled biased)
  (setq scaled (* (float rawArea) (float factor))
        biased (+ scaled (float bias))
  )
  (ct-round-val biased prec roundMode)
)

;; Number as text without rounding it (up to 8 decimals, trailing zeros
;; trimmed), e.g. for prefilling a dialog edit box
(defun ct-num-str (x / s)
  (setq s (rtos (float x) 2 8))
  (if (vl-string-search "." s)
    (setq s (vl-string-right-trim "." (vl-string-right-trim "0" s))))
  (cond ((= s "") "0") ((= (substr s 1 1) ".") (strcat "0" s)) (T s))
)

(princ)
