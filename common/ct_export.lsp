;;; ==========================================================================
;;; common/ct_export.lsp - CSV escaping & natural room-name sorting (shared, ct- namespace)
;;; ==========================================================================

;; Escape CSV field per RFC-4180 (handles commas and inch quotes like 1")
(defun ct-csv-escape (str)
  (if (or (vl-string-search "," str) (vl-string-search "\"" str))
    (strcat "\"" (vl-string-subst "\"\"" "\"" str) "\"")
    str
  )
)

;; Separator of a CSV file from its header line: ";" when the line has a ";"
;; and no "," (Excel on a ";" list-separator locale), else ","
(defun ct-csv-sep (line)
  (if (and (vl-string-search ";" line) (not (vl-string-search "," line))) ";" ",")
)

;; Split one CSV line on sep (RFC-4180 quoting: "a,b" is one field, "" inside
;; quotes is a literal quote). Fields are trimmed of spaces and tabs.
(defun ct-csv-split (line sep / i len ch inQ cur out)
  (setq i 1 len (strlen line) inQ nil cur "" out nil)
  (while (<= i len)
    (setq ch (substr line i 1))
    (cond
      ((and inQ (= ch "\"") (= (substr line (1+ i) 1) "\""))
       (setq cur (strcat cur "\"") i (1+ i)))
      ((= ch "\"") (setq inQ (not inQ)))
      ((and (not inQ) (= ch sep))
       (setq out (cons (vl-string-trim " \t" cur) out) cur ""))
      (T (setq cur (strcat cur ch)))
    )
    (setq i (1+ i))
  )
  (reverse (cons (vl-string-trim " \t" cur) out))
)

;; Build a natural sort key from a room name like "Cafe#12":
;;   (upperPrefix hasNum numVal upperFullName)
;; Splits on the last "#" so "Cafe#2" sorts before "Cafe#10".
(defun ct-room-sort-key (name / up pos prefix numStr)
  (setq up  (strcase name)
        pos (vl-string-position (ascii "#") up nil T)
  )
  (if pos
    (progn
      (setq prefix (if (> pos 0) (substr up 1 pos) "")
            numStr (substr up (+ pos 2))
      )
      (if (ct-valid-uint-p numStr)
        (list prefix T (atoi numStr) up)
        (list up nil 0 up)
      )
    )
    (list up nil 0 up)
  )
)

;; Natural comparator for exported room rows (sorts by room type, then numeric #)
(defun ct-compare-room-rows (a b / ka kb)
  (setq ka (ct-room-sort-key (car a))
        kb (ct-room-sort-key (car b))
  )
  (cond
    ((< (nth 0 ka) (nth 0 kb)) T)
    ((> (nth 0 ka) (nth 0 kb)) nil)
    ((and (nth 1 ka) (nth 1 kb)) (< (nth 2 ka) (nth 2 kb)))
    (T (< (nth 3 ka) (nth 3 kb)))
  )
)

;; Spreadsheet column letter for a 0-based index (A..Z)
(defun ct-col-letter (idx) (chr (+ 65 idx)))

;; Last occurrence of pat in s (0-based), or nil
(defun ct-str-last-pos (pat s / pos nxt)
  (setq nxt (vl-string-search pat s))
  (while nxt
    (setq pos nxt
          nxt (vl-string-search pat s (1+ pos))))
  pos
)

(princ)
