;;; ==========================================================================
;;; Rooms/src/rm_export.lsp - One CSV with every room (area, HVAC and FF columns)
;;; ==========================================================================
;; Fixed 20 columns A..T (Floor first); HVAC / FF cells stay empty for rooms
;; without that section. Rows sort by floor (numbers numerically), then type
;; and number. Shared helpers live in common/ct_export.lsp (ct-csv-escape,
;; ct-compare-room-rows, ct-col-letter); room data in common/ct_room.lsp.

;; Join a list of cell strings with commas
(defun rm-export-join (cells / out)
  (setq out (car cells))
  (foreach c (cdr cells) (setq out (strcat out "," c)))
  out
)

;; Header line: 20 fixed columns (wall headers built from *rm-sector-names*)
(defun rm-export-header (/ cells)
  (setq cells (list "Floor" "Room Name" "Room Type" "Area (m2)" "CHW Flow (gpm)" "CHW Pipe" "Wall Height (m)"))
  (foreach nm *rm-sector-names*
    (setq cells (append cells (list (strcat nm " Wall (m2)"))))
  )
  (setq cells (append cells (list "Hazard" "Area per Sprinkler (m2)" "Sprinklers" "FF Schedule" "FF Pipe")))
  (rm-export-join cells)
)

;; Row for one room's data:
;;   (name line area gpm sprinklers hasHvac hasFf floor)
;; name = first item (sort key); line = the full CSV line; gpm = CHW Flow written (0.0 if empty).
(defun rm-export-row (data / name rtype area hvac ff gpm spr cells walls)
  (setq name  (ct-room-get data "name")
        rtype (ct-room-get data "type")
        area  (ct-room-get data "area")
        hvac  (ct-room-get data "hvac")
        ff    (ct-room-get data "ff")
        gpm   0.0
        spr   0
        cells (list (ct-csv-escape (ct-room-floor data)) (ct-csv-escape name) (ct-csv-escape rtype)
                    (rtos area 2 *rm-prec*))
  )
  ;; CHW Flow, CHW Pipe
  (if (and hvac (ct-room-get hvac "chw_en"))
    (progn
      (setq gpm   (float (ct-room-get hvac "gpm"))
            cells (append cells (list (rtos gpm 2 *rm-prec*)))
      )
      (setq cells
        (append cells
          (list (if (ct-room-get hvac "pipe_en")
                  (ct-csv-escape (ct-room-get hvac "pipe_size"))
                  ""))
        )
      )
    )
    (setq cells (append cells (list "" "")))
  )
  ;; Wall height + 8 sector areas
  (setq walls (if hvac (ct-room-get hvac "walls")))
  (if walls
    (progn
      (setq cells (append cells (list (rtos (car walls) 2 2))))
      (foreach a (cdr walls)
        (setq cells (append cells (list (rtos a 2 *rm-prec*))))
      )
    )
    (setq cells (append cells (list "" "" "" "" "" "" "" "" "")))
  )
  ;; Fire sprinkler cells
  (if ff
    (progn
      (setq spr (ct-room-get ff "spr_count"))
      (setq cells
        (append cells
          (list (ct-csv-escape (ct-room-get ff "hazard"))
                (rtos (ct-room-get ff "cov_area") 2 2)
                (itoa spr)
                (ct-csv-escape (ct-room-get ff "schedule"))
                (ct-csv-escape (ct-room-get ff "pipe_size")))
        )
      )
    )
    (setq cells (append cells (list "" "" "" "" "")))
  )
  (list name (rm-export-join cells) (float area) gpm spr (if hvac T nil) (if ff T nil)
        (ct-room-floor data))
)

;; Floor sort rank: 0 unassigned, 1 whole number, 2 text
(defun rm-export-floor-rank (f)
  (cond ((= f "") 0) ((and (ct-valid-uint-p f) (<= (strlen f) 9)) 1) (T 2))
)

;; Row order: unassigned floor first, then whole-number floors (as numbers),
;; then text floors (case-insensitive); within a floor, type and number
;; (ct-compare-room-rows)
(defun rm-export-compare (a b / fa fb ra rb)
  (setq fa (strcase (nth 7 a))
        fb (strcase (nth 7 b))
        ra (rm-export-floor-rank fa)
        rb (rm-export-floor-rank fb))
  (cond
    ((/= ra rb) (< ra rb))
    ((= fa fb) (ct-compare-room-rows a b))
    ((and (= ra 1) (/= (atoi fa) (atoi fb))) (< (atoi fa) (atoi fb)))
    (T (< fa fb)))
)

;; Export rooms (selected, or all) to an Excel-compatible CSV
(defun rm-do-export (/ ss scope i b rooms rows data row skipped entCount
                       csvPath fp rowIdx total col hvacRows ffRows
                       totalArea totalGpm totalSpr)
  (princ "\nSelect rooms to export (tags or boundaries; Enter = ALL rooms in the drawing): ")
  (setq ss    (ssget)
        scope "selected"
        rooms nil
  )
  (if ss
    (progn
      (setq i 0)
      (repeat (sslength ss)
        (setq b (ct-room-of (ssname ss i)))
        (if (and b (not (member b rooms)))
          (setq rooms (cons b rooms))
        )
        (setq i (1+ i))
      )
      (setq rooms (reverse rooms))
    )
  )
  (if (null rooms)
    (setq rooms (ct-room-all T)
          scope "all"
    )
  )
  (if (null rooms)
    (progn
      (rm-log-event "INFO" "EXPORT_EMPTY" (list (cons "scope" scope)))
      (princ "\nNo rooms found in the drawing.")
    )
    (progn
      (setq entCount  (length rooms)
            rows      nil
            skipped   0
            hvacRows  0
            ffRows    0
            totalArea 0.0
            totalGpm  0.0
            totalSpr  0
      )
      (foreach b rooms
        (setq data (ct-room-data b))
        (if data
          (progn
            (setq row       (rm-export-row data)
                  rows      (cons row rows)
                  totalArea (+ totalArea (nth 2 row))
                  totalGpm  (+ totalGpm (nth 3 row))
                  totalSpr  (+ totalSpr (nth 4 row))
            )
            (if (nth 5 row) (setq hvacRows (1+ hvacRows)))
            (if (nth 6 row) (setq ffRows (1+ ffRows)))
          )
          (setq skipped (1+ skipped))
        )
      )
      (setq rows (vl-sort rows 'rm-export-compare))
      (setq csvPath (getfiled "Export Rooms to Excel (CSV)"
                              (strcat (getvar "DWGPREFIX") "Rooms.csv")
                              "csv"
                              1))
      (if csvPath
        (progn
          (setq fp (open csvPath "w"))
          (if (null fp)
            (progn
              (rm-log-event "ERROR" "EXPORT_ERROR"
                (list (cons "reason" "open_failed") (cons "csv_path" csvPath))
              )
              (princ (strcat "\nError: Could not open CSV file for writing: " csvPath))
            )
            (progn
              (write-line (rm-export-header) fp)
              (foreach r rows
                (write-line (cadr r) fp)
              )
              ;; TOTAL row: area (D), CHW flow (E), wall columns (H..O), sprinklers (R)
              (setq rowIdx (+ (length rows) 1)
                    total  (strcat "TOTAL,,,=SUM(D2:D" (itoa rowIdx) "),=SUM(E2:E" (itoa rowIdx) "),,")
                    col    7
              )
              (repeat 8
                (setq total (strcat total ",=SUM(" (ct-col-letter col) "2:"
                                    (ct-col-letter col) (itoa rowIdx) ")")
                      col   (1+ col)
                )
              )
              (setq total (strcat total ",,,=SUM(R2:R" (itoa rowIdx) "),,"))
              (write-line total fp)
              (close fp)
              (rm-log-event "INFO" "EXPORT_COMPLETE"
                (list
                  (cons "scope"            scope)
                  (cons "entity_count"     entCount)
                  (cons "parsed_rows"      (length rows))
                  (cons "skipped_rows"     skipped)
                  (cons "hvac_rows"        hvacRows)
                  (cons "ff_rows"          ffRows)
                  (cons "total_area"       totalArea)
                  (cons "total_gpm"        totalGpm)
                  (cons "total_sprinklers" totalSpr)
                  (cons "csv_path"         csvPath)
                )
              )
              (princ (strcat "\nExported " (itoa (length rows)) " rooms to: " csvPath))
            )
          )
        )
        (rm-log-event "INFO" "EXPORT_CANCELLED"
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
