;;; ==========================================================================
;;; SimpleDistribution/src/sd_export.lsp - SDEXPORT count CSV
;;; ==========================================================================
;;; Counts the block inserts placed by the tool (XDATA app "SDIST_DATA") and
;;; writes one CSV with two tables:
;;;   Totals: Block, Layer, Count        (per block name and insert layer)
;;;   Lines:  Line handle, Line layer, Length, Mode, Spacing, Block, Count
;;;           (per source line and block; "(deleted)" when the line is gone)
;;; XDATA order after the app name: srcHandle, blockName, mode, lineLength,
;;; spacingUsed, sideCode.
;;; The open file is kept in *sd-export-fp* so the command's *error* closes it.

(setq *sd-export-fp* nil)

;; XDATA of one insert -> (srcHandle blockName mode length spacing sideCode),
;; or nil when missing / malformed
(defun sd-xd-parse (ent / xd items vals ok)
  (setq xd (assoc -3 (entget ent '("SDIST_DATA"))))
  (if (and xd (setq xd (assoc "SDIST_DATA" (cdr xd))))
    (progn
      (setq items (cdr xd))
      (if (= (length items) 6)
        (progn
          (setq vals (mapcar 'cdr items))
          (setq ok (and (= (car (nth 0 items)) 1000)
                        (= (car (nth 1 items)) 1000)
                        (= (car (nth 2 items)) 1000)
                        (= (car (nth 3 items)) 1040)
                        (= (car (nth 4 items)) 1040)
                        (= (car (nth 5 items)) 1070)
                        (= (type (nth 0 vals)) 'STR)
                        (= (type (nth 1 vals)) 'STR)
                        (= (type (nth 2 vals)) 'STR)
                        (numberp (nth 3 vals))
                        (numberp (nth 4 vals))
                        (= (type (nth 5 vals)) 'INT)))
          (if ok vals nil))
        nil))
    nil)
)

;; Every tool insert in model space: list of (insertLayer . parsedList)
(defun sd-export-collect (/ ss i ent p out)
  (setq ss (ssget "_X" '((0 . "INSERT") (410 . "Model") (-3 ("SDIST_DATA")))))
  (if ss
    (progn
      (setq i 0)
      (while (< i (sslength ss))
        (setq ent (ssname ss i)
              p   (sd-xd-parse ent))
        (if p
          (setq out (cons (cons (cdr (assoc 8 (entget ent))) p) out)))
        (setq i (1+ i)))))
  (reverse out)
)

;; Case-insensitive "a before b" on lists of strings, compared in order
(defun sd-key< (a b / r)
  (while (and a b (null r) (= (strcase (car a)) (strcase (car b))))
    (setq a (cdr a) b (cdr b)))
  (cond ((null a) (and b T))
        ((null b) nil)
        (T (< (strcase (car a)) (strcase (car b)))))
)

;; Writes the count CSV to path. Returns (("inserts" . n) ("totals" . rows)
;; ("lines" . rows)), or nil when the file cannot be opened.
(defun sd-export-csv (path / data tot lns key hit ent lay nTot nLn)
  (cond
    ((null (setq *sd-export-fp* (open path "w"))) nil)
    (T
     (setq data (sd-export-collect))
     ;; group: tot = ((blockName layer) . count), lns = ((handle block) count . parsed)
     (foreach d data
       (setq key (list (cadr (cdr d)) (car d)))
       (if (setq hit (assoc key tot))
         (setq tot (subst (cons key (1+ (cdr hit))) hit tot))
         (setq tot (cons (cons key 1) tot)))
       (setq key (list (cadr d) (caddr d)))
       (if (setq hit (assoc key lns))
         (setq lns (subst (cons key (cons (1+ (cadr hit)) (cddr hit))) hit lns))
         (setq lns (cons (cons key (cons 1 (cdr d))) lns))))
     (setq tot (vl-sort tot '(lambda (a b) (sd-key< (car a) (car b)))))
     (setq lns (vl-sort lns '(lambda (a b) (sd-key< (car a) (car b)))))
     (write-line "Totals" *sd-export-fp*)
     (write-line "Block,Layer,Count" *sd-export-fp*)
     (foreach r tot
       (write-line (strcat (ct-csv-escape (car (car r))) ","
                           (ct-csv-escape (cadr (car r))) ","
                           (itoa (cdr r)))
                   *sd-export-fp*))
     (write-line "" *sd-export-fp*)
     (write-line "Lines" *sd-export-fp*)
     (write-line "Line handle,Line layer,Length,Mode,Spacing,Block,Count" *sd-export-fp*)
     (foreach r lns
       ;; r = ((handle block) count handle block mode length spacing side)
       (setq ent (handent (car (car r))))
       (setq lay (if (and ent (entget ent))
                   (cdr (assoc 8 (entget ent)))
                   "(deleted)"))
       (write-line (strcat (ct-csv-escape (car (car r))) ","
                           (ct-csv-escape lay) ","
                           (ct-csv-escape (ct-num-str (ct-round-val (nth 5 r) 1 "nearest"))) ","
                           (ct-csv-escape (nth 4 r)) ","
                           (ct-csv-escape (ct-num-str (ct-round-val (nth 6 r) 1 "nearest"))) ","
                           (ct-csv-escape (cadr (car r))) ","
                           (itoa (cadr r)))
                   *sd-export-fp*))
     (setq nTot (length tot) nLn (length lns))
     (close *sd-export-fp*)
     (setq *sd-export-fp* nil)
     (list (cons "inserts" (length data))
           (cons "totals" nTot)
           (cons "lines" nLn))))
)

(princ)
