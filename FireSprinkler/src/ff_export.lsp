;;; ==========================================================================
;;; FireSprinkler/src/ff_export.lsp - Natural-Sorted CSV Export (NFPA 13)
;;; ==========================================================================

;; Shared helpers used here live in common/ct_export.lsp (ct-csv-escape, ct-room-sort-key, ct-compare-room-rows).

;; Parse FFSPRINKLER_DATA XDATA into a row list:
;;   (roomName rtype areaM2 hazardLabel covArea sprCount pipeSize)
;; pipeSize is item 7 (v3+); older 6-item tags give "".
(defun ff-parse-xdata (xd)
  (if (and xd (>= (length xd) 6))
    (list
      (cdr (nth 0 xd))
      (cdr (nth 1 xd))
      (cdr (nth 2 xd))
      (cdr (nth 3 xd))
      (cdr (nth 4 xd))
      (cdr (nth 5 xd))
      (if (and (>= (length xd) 8) (eq (type (cdr (nth 7 xd))) 'STR))
        (cdr (nth 7 xd))
        "")
    )
    nil
  )
)

;; Export tagged rooms to Excel-compatible CSV
(defun ff-do-export (/ ss scope entCount i e edata xd row rows skipped
                       totalArea totalSpr csvPath fp rowIdx line)
  (princ "\nSelect FireSprinkler tags to export (or press Enter to export ALL): ")
  (setq ss    (ssget '((0 . "MTEXT") (-3 ("FFSPRINKLER_DATA"))))
        scope "selected"
  )
  (if (null ss)
    (setq ss    (ssget "_X" '((0 . "MTEXT") (-3 ("FFSPRINKLER_DATA"))))
          scope "all"
    )
  )
  (if (null ss)
    (progn
      (ff-log-event "INFO" "EXPORT_EMPTY" (list (cons "scope" scope)))
      (princ "\nNo FFSPRINKLER labels found in the drawing.")
    )
    (progn
      (setq entCount  (sslength ss)
            rows      nil
            skipped   0
            totalArea 0.0
            totalSpr  0
            i         0
      )
      (repeat entCount
        (setq e     (ssname ss i)
              edata (entget e '("FFSPRINKLER_DATA"))
              xd    (cdr (assoc "FFSPRINKLER_DATA" (cdr (assoc -3 edata))))
              row   (ff-parse-xdata xd)
        )
        (if row
          (setq totalArea (+ totalArea (float (nth 2 row)))
                totalSpr  (+ totalSpr (nth 5 row))
                rows      (cons row rows)
          )
          (setq skipped (1+ skipped))
        )
        (setq i (1+ i))
      )
      (setq rows (vl-sort rows 'ct-compare-room-rows))
      (setq csvPath (getfiled "Export Fire Sprinkler Schedule to Excel (CSV)"
                              (strcat (getvar "DWGPREFIX") "FireSprinklers.csv")
                              "csv"
                              1))
      (if csvPath
        (progn
          (setq fp (open csvPath "w"))
          (if (null fp)
            (progn
              (ff-log-event "ERROR" "EXPORT_ERROR"
                (list (cons "reason" "open_failed") (cons "csv_path" csvPath))
              )
              (princ (strcat "\nError: Could not open CSV file for writing: " csvPath))
            )
            (progn
              (write-line "Room Name,Room Type,Area (m2),Hazard,Sprinklers,Pipe Size" fp)
              (setq rowIdx 1)
              (foreach r rows
                (setq line
                  (strcat (ct-csv-escape (nth 0 r)) ","
                          (ct-csv-escape (nth 1 r)) ","
                          (rtos (nth 2 r) 2 *ff-prec*) ","
                          (ct-csv-escape (nth 3 r)) ","
                          (itoa (nth 5 r)) ","
                          (ct-csv-escape (nth 6 r)))
                )
                (write-line line fp)
                (setq rowIdx (1+ rowIdx))
              )
              (write-line
                (strcat "TOTAL,,=SUM(C2:C" (itoa rowIdx) "),,=SUM(E2:E" (itoa rowIdx) "),")
                fp
              )
              (close fp)
              (ff-log-event "INFO" "EXPORT_COMPLETE"
                (list
                  (cons "scope"            scope)
                  (cons "entity_count"     entCount)
                  (cons "parsed_rows"      (length rows))
                  (cons "skipped_rows"     skipped)
                  (cons "total_area"       totalArea)
                  (cons "total_sprinklers" totalSpr)
                  (cons "csv_path"         csvPath)
                )
              )
              (princ (strcat "\nExported " (itoa (length rows)) " rooms to: " csvPath))
            )
          )
        )
        (ff-log-event "INFO" "EXPORT_CANCELLED"
          (list
            (cons "scope"        scope)
            (cons "entity_count" entCount)
            (cons "parsed_rows"  (length rows))
            (cons "skipped_rows" skipped)
          )
        )
      )
    )
  )
)

(princ)
