;;; ==========================================================================
;;; RoomTag/src/rg_export.lsp - Excel-Compatible CSV Export (Room Name, Type, Area)
;;; ==========================================================================

;; Shared helpers used here live in common/ct_export.lsp (ct-csv-escape, ct-compare-room-rows).

;; Export RoomTag tags (ROOMAREA_DATA) to CSV. The area column always holds
;; the stored area, also for tags whose label hides it.
(defun rg-do-export (/ ss scope entCount i e xd row rows skipped totalArea csvPath fp rowIdx)
  (princ "\nSelect room tags to export (or press Enter to export ALL): ")
  (setq ss    (ssget '((0 . "MTEXT") (-3 ("ROOMAREA_DATA"))))
        scope "selected"
  )
  (if (null ss)
    (setq ss    (ssget "_X" '((0 . "MTEXT") (-3 ("ROOMAREA_DATA"))))
          scope "all"
    )
  )
  (if (null ss)
    (progn
      (rg-log-event "INFO" "EXPORT_EMPTY" (list (cons "scope" scope)))
      (princ "\nNo ROOMTAG labels found in the drawing.")
    )
    (progn
      (setq entCount  (sslength ss)
            skipped   0
            totalArea 0.0
            i         0
      )
      (repeat entCount
        (setq e   (ssname ss i)
              xd  (cdr (assoc "ROOMAREA_DATA" (cdr (assoc -3 (entget e '("ROOMAREA_DATA"))))))
              row (rg-parse-xdata xd)
        )
        (if row
          (setq totalArea (+ totalArea (float (nth 2 row)))
                rows      (cons row rows))
          (setq skipped (1+ skipped))
        )
        (setq i (1+ i))
      )
      (setq rows    (vl-sort rows 'ct-compare-room-rows)
            csvPath (getfiled "Export Room Data to Excel (CSV)"
                              (strcat (getvar "DWGPREFIX") "RoomTags.csv")
                              "csv"
                              1))
      (cond
        ((null csvPath)
         (rg-log-event "INFO" "EXPORT_CANCELLED"
           (list (cons "scope"        scope)
                 (cons "entity_count" entCount)
                 (cons "parsed_rows"  (length rows))
                 (cons "skipped_rows" skipped))))
        ((null (setq fp (open csvPath "w")))
         (rg-log-event "ERROR" "EXPORT_ERROR"
           (list (cons "reason" "open_failed") (cons "csv_path" csvPath)))
         (princ (strcat "\nError: Could not open CSV file for writing: " csvPath)))
        (T
         (write-line "Room Name,Room Type,Area (m2)" fp)
         (setq rowIdx 1)
         (foreach r rows
           (write-line (strcat (ct-csv-escape (nth 0 r)) ","
                               (ct-csv-escape (nth 1 r)) ","
                               (rtos (nth 2 r) 2 *rg-prec*))
                       fp)
           (setq rowIdx (1+ rowIdx))
         )
         (if rows
           (write-line (strcat "TOTAL,,=SUM(C2:C" (itoa rowIdx) ")") fp)
         )
         (close fp)
         (rg-log-event "INFO" "EXPORT_COMPLETE"
           (list (cons "scope"        scope)
                 (cons "entity_count" entCount)
                 (cons "parsed_rows"  (length rows))
                 (cons "skipped_rows" skipped)
                 (cons "total_area"   totalArea)
                 (cons "csv_path"     csvPath)))
         (princ (strcat "\nExported " (itoa (length rows)) " rooms to: " csvPath)))
      )
    )
  )
)

(princ)
