;;; ==========================================================================
;;; src/rt_export.lsp - Excel-Compatible CSV Export (Area, CHW Flow, Pipe Size)
;;; ==========================================================================

;; Shared helpers used here live in common/ct_export.lsp (ct-csv-escape, ct-room-sort-key, ct-compare-room-rows).

;; Parse a single MTEXT entity's ROOMTAG_DATA XDATA into a row list:
;;   (roomName rtype areaM2 chwEnabled chwGpm pipeEnabled pipeSize walls)
;; walls = (heightM aN aNE aE aSE aS aSW aW aNW) or nil (see rt-xdata-walls).
;; Backward-compatible with v1 (3-item) and v1.1 (6-item) tags; item 8 (1005
;; link on HVACAPPEND tags, v3+) is ignored here.
(defun rt-parse-xdata (xd / name rtype area chwEn chwGpm pipeEn pipeSize)
  (if (and xd (>= (length xd) 3))
    (progn
      (setq name  (cdr (nth 0 xd))
            rtype (cdr (nth 1 xd))
            area  (cdr (nth 2 xd))
      )
      (if (>= (length xd) 5)
        (setq chwEn  (= (cdr (nth 3 xd)) 1)
              chwGpm (cdr (nth 4 xd))
        )
        (setq chwEn  nil
              chwGpm 0.0
        )
      )
      (if (>= (length xd) 8)
        (setq pipeEn   (= (cdr (nth 6 xd)) 1)
              pipeSize (cdr (nth 7 xd))
        )
        (setq pipeEn   nil
              pipeSize ""
        )
      )
      (list name rtype area chwEn chwGpm pipeEn pipeSize (rt-xdata-walls xd))
    )
    nil
  )
)

;; Export tagged rooms to Excel-compatible CSV
;; Spreadsheet column letter for 0-based index (A..Z, enough for this export)
(defun rt-col-letter (idx) (chr (+ 65 idx)))

(defun rt-do-export (/ ss scope entCount i e edata xd row rows skipped
                       hasChw hasPipe hasWalls totalArea totalGpm csvPath fp rowIdx line
                       header total col)
  (princ "\nSelect room tags to export (or press Enter to export ALL): ")
  (setq ss    (ssget '((0 . "MTEXT") (-3 ("ROOMTAG_DATA"))))
        scope "selected"
  )
  (if (null ss)
    (setq ss    (ssget "_X" '((0 . "MTEXT") (-3 ("ROOMTAG_DATA"))))
          scope "all"
    )
  )
  (if (null ss)
    (progn
      (rt-log-event "INFO" "EXPORT_EMPTY" (list (cons "scope" scope)))
      (princ "\nNo HVACROOM labels found in the drawing.")
    )
    (progn
      (setq entCount  (sslength ss)
            rows      nil
            skipped   0
            totalArea 0.0
            totalGpm  0.0
            hasChw    (= *rt-chw-en* "1")
            hasPipe   (and (= *rt-chw-en* "1") (= *rt-pipe-en* "1"))
            i         0
      )
      (repeat entCount
        (setq e     (ssname ss i)
              edata (entget e '("ROOMTAG_DATA"))
              xd    (cdr (assoc "ROOMTAG_DATA" (cdr (assoc -3 edata))))
              row   (rt-parse-xdata xd)
        )
        (if row
          (progn
            (setq totalArea (+ totalArea (float (nth 2 row))))
            (if (nth 3 row)
              (setq hasChw   T
                    totalGpm (+ totalGpm (float (nth 4 row)))
              )
            )
            (if (nth 5 row) (setq hasPipe T hasChw T))
            (if (nth 7 row) (setq hasWalls T))
            (setq rows (cons row rows))
          )
          (setq skipped (1+ skipped))
        )
        (setq i (1+ i))
      )
      (setq rows (vl-sort rows 'ct-compare-room-rows))
      (setq csvPath (getfiled "Export HVAC Room Data to Excel (CSV)"
                              (strcat (getvar "DWGPREFIX") "HvacRooms.csv")
                              "csv"
                              1))
      (if csvPath
        (progn
          (setq fp (open csvPath "w"))
          (if (null fp)
            (progn
              (rt-log-event "ERROR" "EXPORT_ERROR"
                (list (cons "reason" "open_failed") (cons "csv_path" csvPath))
              )
              (princ (strcat "\nError: Could not open CSV file for writing: " csvPath))
            )
            (progn
              (setq header "Room Name,Room Type,Area (m2)")
              (if hasChw  (setq header (strcat header ",CHW Flow (gpm)")))
              (if hasPipe (setq header (strcat header ",Pipe Size")))
              (if hasWalls
                (progn
                  (setq header (strcat header ",Wall Height (m)"))
                  (foreach nm *rt-sector-names*
                    (setq header (strcat header "," nm " Wall (m2)"))
                  )
                )
              )
              (write-line header fp)
              (setq rowIdx 1)
              (foreach r rows
                (setq line
                  (strcat (ct-csv-escape (nth 0 r)) ","
                          (ct-csv-escape (nth 1 r)) ","
                          (rtos (nth 2 r) 2 *rt-prec*))
                )
                (if hasChw
                  (setq line
                    (strcat line ","
                            (if (nth 3 r)
                              (rtos (nth 4 r) 2 *rt-prec*)
                              ""
                            ))
                  )
                )
                (if hasPipe
                  (setq line
                    (strcat line ","
                            (if (nth 5 r)
                              (ct-csv-escape (nth 6 r))
                              ""
                            ))
                  )
                )
                ;; Wall height + 8 sector areas; empty cells for tags without walls
                (if hasWalls
                  (if (nth 7 r)
                    (progn
                      (setq line (strcat line "," (rtos (car (nth 7 r)) 2 2)))
                      (foreach a (cdr (nth 7 r))
                        (setq line (strcat line "," (rtos a 2 *rt-prec*)))
                      )
                    )
                    (setq line (strcat line ",,,,,,,,,"))
                  )
                )
                (write-line line fp)
                (setq rowIdx (1+ rowIdx))
              )
              ;; TOTAL row: sums for area, CHW and each wall sector column
              (setq total (strcat "TOTAL,,=SUM(C2:C" (itoa rowIdx) ")")
                    col   3
              )
              (if hasChw
                (setq total (strcat total ",=SUM(D2:D" (itoa rowIdx) ")")
                      col   4
                )
              )
              (if hasPipe
                (setq total (strcat total ",")
                      col   5
                )
              )
              (if hasWalls
                (progn
                  (setq total (strcat total ",")  ; wall height column: no total
                        col   (1+ col)
                  )
                  (repeat 8
                    (setq total   (strcat total ",=SUM(" (rt-col-letter col) "2:"
                                          (rt-col-letter col) (itoa rowIdx) ")")
                          col     (1+ col)
                    )
                  )
                )
              )
              (write-line total fp)
              (close fp)
              (rt-log-event "INFO" "EXPORT_COMPLETE"
                (list
                  (cons "scope"        scope)
                  (cons "entity_count" entCount)
                  (cons "parsed_rows"  (length rows))
                  (cons "skipped_rows" skipped)
                  (cons "has_chw"      (rt-log-bool hasChw))
                  (cons "has_pipe"     (rt-log-bool hasPipe))
                  (cons "has_walls"    (rt-log-bool hasWalls))
                  (cons "total_area"   totalArea)
                  (cons "total_gpm"    totalGpm)
                  (cons "csv_path"     csvPath)
                )
              )
              (princ (strcat "\nExported " (itoa (length rows)) " rooms to: " csvPath))
            )
          )
        )
        (rt-log-event "INFO" "EXPORT_CANCELLED"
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
