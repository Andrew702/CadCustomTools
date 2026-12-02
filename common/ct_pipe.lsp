;;; ==========================================================================
;;; common/ct_pipe.lsp - Chilled water pipe sizing table (EDRC-STD-H-PD-001)
;;; ==========================================================================
;;; Shared by HvacRoom (room tag pipe size) and ChwNet (network segment sizes),
;;; so both tools size the same flow to the same pipe.
;;;   <= 4" (100mm): frictional loss of 4 ft of water / 100 ft
;;;   >= 5" (125mm): water velocity restricted to 8 fps (2.4 m/s)
;;; Entry format: (maxGpm mmLabel inchLabel)

(setq *ct-pipe-table*
  '(
    (2.0     "15mm"  "1/2\"")
    (4.0     "20mm"  "3/4\"")
    (7.0     "25mm"  "1\"")
    (15.0    "32mm"  "1 1/4\"")
    (23.0    "40mm"  "1 1/2\"")
    (45.0    "50mm"  "2\"")
    (73.0    "65mm"  "2 1/2\"")
    (130.0   "80mm"  "3\"")
    (268.0   "100mm" "4\"")
    (499.0   "125mm" "5\"")
    (721.0   "150mm" "6\"")
    (1248.0  "200mm" "8\"")
    (1967.0  "250mm" "10\"")
    (2818.0  "300mm" "12\"")
    (3436.0  "350mm" "14\"")
    (4552.0  "400mm" "16\"")
    (5824.0  "450mm" "18\"")
    (7253.0  "500mm" "20\"")
    (10593.0 "600mm" "24\"")
    (14533.0 "700mm" "28\"")
    (16745.0 "750mm" "30\"")
  )
)

;; Size labels for a dialog dropdown ("mm" or "inch")
(defun ct-pipe-size-labels (unit)
  (mapcar
    '(lambda (row) (if (= unit "inch") (caddr row) (cadr row)))
    *ct-pipe-table*
  )
)

;; Table index of the smallest pipe that carries gpm, clamped below by minIdx.
;; Returns nil when gpm exceeds the largest entry.
(defun ct-pipe-index (gpm minIdx / n idx foundIdx)
  (setq n        (length *ct-pipe-table*)
        idx      0
        foundIdx nil
  )
  (if (or (not (numberp minIdx)) (< minIdx 0))
    (setq minIdx 0)
  )
  (if (>= minIdx n)
    (setq minIdx (1- n))
  )
  (while (and (< idx n) (null foundIdx))
    (if (<= (float gpm) (car (nth idx *ct-pipe-table*)))
      (setq foundIdx idx)
      (setq idx (1+ idx))
    )
  )
  (if (and foundIdx (< foundIdx minIdx))
    (setq foundIdx minIdx)
  )
  foundIdx
)

;; Label of a table index; nil index = overflow label
(defun ct-pipe-label (idx unit / row)
  (if (null idx)
    (if (= unit "inch") ">30\"" ">750mm")
    (progn
      (setq row (nth idx *ct-pipe-table*))
      (if (= unit "inch") (caddr row) (cadr row))
    )
  )
)

;; Pipe size label for gpm ("mm" or "inch"), clamped below by minIdx
(defun ct-pipe-size (gpm minIdx unit)
  (ct-pipe-label (ct-pipe-index gpm minIdx) unit)
)

(princ)
