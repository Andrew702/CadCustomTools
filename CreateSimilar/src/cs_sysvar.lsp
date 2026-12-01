;;; ==========================================================================
;;; CreateSimilar/src/cs_sysvar.lsp - save / preset / restore sysvars
;;; The "current" settings (CLAYER, CECOLOR, ...) are preset from the source so
;;; the live preview already looks right; post-apply (cs_apply.lsp) then makes
;;; the result exact. Everything saved here is restored by cs-cleanup.
;;; ==========================================================================

;; Sysvars every CS run may touch. Unknown names (getvar -> nil) are skipped.
(setq *cs-sysvars*
  '("CMDECHO" "CLAYER" "CECOLOR" "CELTYPE" "CELTSCALE" "CELWEIGHT"
    "CETRANSPARENCY" "THICKNESS" "PLINEWID" "PLINEGEN"
    "TEXTSTYLE" "TEXTSIZE" "ATTREQ" "ATTDIA" "CMLEADERSTYLE"
    "HPNAME" "HPSCALE" "HPANG" "HPSPACE" "HPDOUBLE" "HPASSOC")
)

;; Returns ((name . value) ...) for every known sysvar in names.
(defun cs-sysvar-save (names / out v)
  (foreach n names
    (setq v (getvar n))
    (if v (setq out (cons (cons n v) out)))
  )
  (reverse out)
)

(defun cs-sysvar-restore (saved)
  (foreach p saved
    (vl-catch-all-apply 'setvar (list (car p) (cdr p)))
  )
)

;; Sets one sysvar. Returns T on success, nil if unknown or refused.
(defun cs-sysvar-set (name val)
  (and (getvar name)
       (not (vl-catch-all-error-p (vl-catch-all-apply 'setvar (list name val)))))
)

;; --------------------------------------------------------------------------
;; Source DXF -> sysvar values
;; --------------------------------------------------------------------------

;; CECOLOR candidates, best first: true color "RGB:r,g,b", then ACI / ByLayer / ByBlock.
(defun cs-cecolor-values (ed / c tc out)
  (setq c  (cdr (assoc 62 ed))
        tc (cdr (assoc 420 ed))
  )
  (if tc
    (setq out (list (strcat "RGB:"
                            (itoa (logand (lsh tc -16) 255)) ","
                            (itoa (logand (lsh tc -8) 255)) ","
                            (itoa (logand tc 255)))))
  )
  (append out
    (list
      (cond
        ((or (null c) (= c 256)) "BYLAYER")
        ((= c 0) "BYBLOCK")
        (T (itoa (abs c)))
      )
    )
  )
)

;; DXF 440: bit 0x02000000 = explicit alpha (low byte, 255 = opaque),
;; bit 0x01000000 = ByBlock, absent = ByLayer. CETRANSPARENCY takes a string.
(defun cs-transparency-value (ed / tr)
  (setq tr (cdr (assoc 440 ed)))
  (cond
    ((null tr) "ByLayer")
    ((= (logand tr 33554432) 33554432)
     ;; CETRANSPARENCY accepts 0..90; alpha < ~25 would give 91..100
     (itoa (min 90 (fix (+ 0.5 (* 100.0 (- 1.0 (/ (logand tr 255) 255.0))))))))
    ((= (logand tr 16777216) 16777216) "ByBlock")
    (T "ByLayer")
  )
)

;; General (every type) presets: ((name candidate1 candidate2 ...) ...)
(defun cs-general-presets (ed)
  (list
    (list "CLAYER"         (cdr (assoc 8 ed)))
    (cons "CECOLOR"        (cs-cecolor-values ed))
    (list "CELTYPE"        (if (assoc 6 ed) (cdr (assoc 6 ed)) "BYLAYER"))
    (list "CELTSCALE"      (if (assoc 48 ed) (cdr (assoc 48 ed)) 1.0))
    (list "CELWEIGHT"      (if (assoc 370 ed) (cdr (assoc 370 ed)) -1))
    (list "CETRANSPARENCY" (cs-transparency-value ed))
  )
)

;; Applies presets ((name cand1 cand2 ...) ...): first candidate that setvar
;; accepts wins. Returns (setNames failedNames).
(defun cs-sysvar-apply-presets (presets / ok okList failList)
  (foreach p presets
    (setq ok nil)
    (foreach v (cdr p)
      (if (and (not ok) v (cs-sysvar-set (car p) v))
        (setq ok T)
      )
    )
    (if ok
      (setq okList (cons (car p) okList))
      (setq failList (cons (car p) failList))
    )
  )
  (list (reverse okList) (reverse failList))
)

(princ)
