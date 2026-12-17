;;; ==========================================================================
;;; DwgClean/src/dcl_csv.lsp - Standards CSV, actions CSV and name matching
;;; ==========================================================================
;;; Standards file: <dwg folder>/dwgclean.csv when it exists (project
;;; standard), else DwgClean/standards.csv. Columns (header row starts with
;;; "Type"; blank lines and lines starting with # are skipped; "," or ";"):
;;;   Type        LAYER | BLOCK | OBJECT
;;;   Old         name pattern (* and ? wildcards, case-insensitive). LAYER: the
;;;               layer, BLOCK: the block (a dynamic block's own name), OBJECT:
;;;               the layer the objects are on now
;;;   Match       OBJECT rows only: <types>[:<pattern>], e.g. INSERT:*DOOR*,
;;;               TEXT,MTEXT,DIMENSION  HATCH:AR-CONC  COLOR:1
;;;   New         the standard name (target layer for OBJECT rows)
;;;   Color       ACI 1-255 or R,G,B (LAYER rows; empty = leave as is)
;;;   Linetype    loaded from zwcadiso.lin / zwcad.lin when missing
;;;   Lineweight  mm (0.25) or "Default"
;;;   Plot        Y / N
;;;   Description
;;; The first matching row wins. Several rows may share a New name; the
;;; layer properties come from the first of them.
;;; Row = (type old match new color ltype lweight plot desc lineNo)
;;;   match  = (kinds pattern) for OBJECT rows; kinds = ("TEXT" "MTEXT") or ("COLOR")
;;;   color  = nil | (aci n) | (rgb r g b);  lweight = nil | int (mm*100, -3 = Default)
;;;   plot   = nil | "Y" | "N"
;;; Actions file <dwg folder>/<dwg name>_dcl_actions.csv: Handle,Target,Reason
;;; (written by Claude from a DCLEXPORT; the DWGCLEAN preview is the review).

(setq *dcl-std-name*     "standards.csv"
      *dcl-project-name* "dwgclean.csv")

(setq *dcl-lweights* '(0 5 9 13 15 18 20 25 30 35 40 50 53 60 70 80 90 100 106 120 140 158 200 211))

(defun dcl-row-type  (r) (nth 0 r))
(defun dcl-row-old   (r) (nth 1 r))
(defun dcl-row-match (r) (nth 2 r))
(defun dcl-row-new   (r) (nth 3 r))
(defun dcl-row-color (r) (nth 4 r))
(defun dcl-row-ltype (r) (nth 5 r))
(defun dcl-row-lw    (r) (nth 6 r))
(defun dcl-row-plot  (r) (nth 7 r))
(defun dcl-row-desc  (r) (nth 8 r))
(defun dcl-row-line  (r) (nth 9 r))

;; --------------------------------------------------------------------------
;; Paths
;; --------------------------------------------------------------------------

;; Drawing name without extension
(defun dcl-dwg-stem () (vl-filename-base (getvar "DWGNAME")))

;; (path . "project"|"shared") of the standards file in use, or nil
(defun dcl-std-path (/ p)
  (cond
    ((and (= (getvar "DWGTITLED") 1)
          (findfile (setq p (strcat (getvar "DWGPREFIX") *dcl-project-name*))))
     (cons p "project"))
    ((and *dcl-root-dir* (findfile (setq p (strcat *dcl-root-dir* *dcl-std-name*))))
     (cons p "shared"))
    (T nil)
  )
)

(defun dcl-actions-path ()
  (strcat (getvar "DWGPREFIX") (dcl-dwg-stem) "_dcl_actions.csv")
)

;; --------------------------------------------------------------------------
;; Names and wildcards
;; --------------------------------------------------------------------------

;; Pattern has a * or ? wildcard
(defun dcl-wild-p (pat)
  (or (vl-string-search "*" pat) (vl-string-search "?" pat))
)

;; CSV pattern -> upper-case wcmatch pattern: only * and ? stay special
(defun dcl-pat->wc (pat / i ch out)
  (setq i 1 out "" pat (strcase pat))
  (while (<= i (strlen pat))
    (setq ch (substr pat i 1))
    (setq out (strcat out (if (member ch '("#" "@" "." "~" "[" "]" "-" "," "`")) (strcat "`" ch) ch)))
    (setq i (1+ i)))
  out
)

;; name matches a CSV pattern (case-insensitive; exact compare without wildcards)
(defun dcl-name-match-p (name pat)
  (and name pat
       (if (dcl-wild-p pat)
         (wcmatch (strcase name) (dcl-pat->wc pat))
         (= (strcase name) (strcase pat))))
)

(defun dcl-same-name-p (a b) (and a b (= (strcase a) (strcase b))))

;; A name ZWCAD accepts for a layer or block. \U+XXXX escapes (non-ASCII
;; characters as LISP sees them) are allowed.
(defun dcl-valid-name-p (name / s pos)
  (setq s name)
  (while (setq pos (vl-string-search "\\U+" (strcase s)))
    (setq s (strcat (substr s 1 pos) "U" (substr s (+ pos 8)))))
  (and (> (strlen name) 0)
       (< (strlen name) 256)
       (not (vl-some '(lambda (c) (vl-string-search c s))
                     '("<" ">" "/" "\\" "\"" ":" ";" "?" "*" "|" "," "=" "`"))))
)

;; --------------------------------------------------------------------------
;; Field parsing (each returns (value) on success or (nil . "message"))
;; --------------------------------------------------------------------------

(defun dcl-int-str-p (s) (and (> (strlen s) 0) (ct-valid-uint-p s)))

(defun dcl-parse-color (s / parts)
  (cond
    ((= s "") (list nil))
    ((and (dcl-int-str-p s) (<= 1 (atoi s) 255)) (list (list 'aci (atoi s))))
    ((and (= (length (setq parts (ct-csv-split s ","))) 3)
          (vl-every 'dcl-int-str-p parts)
          (vl-every '(lambda (x) (<= 0 (atoi x) 255)) parts))
     (list (cons 'rgb (mapcar 'atoi parts))))
    (T (cons nil (strcat "bad Color '" s "' (ACI 1-255 or R,G,B)")))
  )
)

(defun dcl-parse-lw (s / v)
  (cond
    ((= s "") (list nil))
    ((= (strcase s) "DEFAULT") (list -3))
    ((and (ct-valid-number-p s)
          (member (setq v (fix (+ 0.5 (* 100.0 (atof s))))) *dcl-lweights*))
     (list v))
    (T (cons nil (strcat "bad Lineweight '" s "' (mm, e.g. 0.25, or Default)")))
  )
)

(defun dcl-parse-plot (s)
  (cond
    ((= s "") (list nil))
    ((member (strcase s) '("Y" "YES")) (list "Y"))
    ((member (strcase s) '("N" "NO")) (list "N"))
    (T (cons nil (strcat "bad Plot '" s "' (Y or N)")))
  )
)

;; Match column -> ((kinds pattern)) ; kinds upper-case
(defun dcl-parse-match (s / pos kinds pat)
  (if (= s "")
    (cons nil "OBJECT row needs a Match (e.g. INSERT:*DOOR* or TEXT,MTEXT)")
    (progn
      (if (setq pos (vl-string-search ":" s))
        (setq pat (vl-string-trim " " (substr s (+ pos 2))) s (substr s 1 pos))
        (setq pat ""))
      (setq kinds (vl-remove "" (mapcar '(lambda (k) (strcase (vl-string-trim " " k))) (ct-csv-split s ","))))
      (cond
        ((null kinds) (cons nil "Match has no object type"))
        ((and (member "COLOR" kinds) (> (length kinds) 1))
         (cons nil "COLOR can't be combined with object types"))
        ((and (member "COLOR" kinds)
              (not (or (member (strcase pat) '("BYLAYER" "BYBLOCK"))
                       (and (dcl-int-str-p pat) (<= 0 (atoi pat) 256)))))
         (cons nil "COLOR:<n> needs an ACI number, ByLayer or ByBlock"))
        ((and (/= pat "") (not (member "COLOR" kinds))
              (vl-some '(lambda (k) (not (member k '("INSERT" "HATCH")))) kinds))
         (cons nil "a :pattern only goes with INSERT (block name) or HATCH (pattern name)"))
        (T (list (list kinds pat)))
      )
    )
  )
)

;; --------------------------------------------------------------------------
;; Loading
;; --------------------------------------------------------------------------

;; Read a CSV file -> list of (lineNo . fields) after the header row, which is
;; the first row whose first field is headerWord (an Excel byte-order mark in
;; front of it is ignored). Returns (rows . header) or nil when unreadable.
(defun dcl-read-csv (path headerWord / fp line n sep fields header out)
  (if (and path (setq fp (open path "r")))
    (progn
      (setq n 0)
      (while (setq line (read-line fp))
        (setq n (1+ n) line (vl-string-trim " \t\r\n" line))
        (if (and (/= line "") (/= (substr line 1 1) "#"))
          (if header
            (setq out (cons (cons n (ct-csv-split line sep)) out))
            (progn
              (setq sep (ct-csv-sep line) fields (ct-csv-split line sep))
              ;; an Excel "CSV UTF-8" byte-order mark sits in front of the first
              ;; header word: store the word itself so field lookups work
              (if (wcmatch (strcase (car fields)) (strcat "*" (strcase headerWord)))
                (setq header (cons (strcase headerWord) (mapcar 'strcase (cdr fields)))))))))
      (close fp)
      (cons (reverse out) header))
  )
)

;; Field by header name ("" when the column or the value is missing)
(defun dcl-field (fields header name / i)
  (setq i (vl-position name header))
  (if (and i (nth i fields)) (nth i fields) "")
)

;; Load the standards file -> (rows errors) ; errors = list of "line n: msg"
(defun dcl-std-load (path / data header rows errs typ old new col lw plot m f err)
  (setq data (dcl-read-csv path "TYPE"))
  (cond
    ((null data) (list nil (list (strcat "can't read " (if path path "standards file")))))
    ((null (cdr data)) (list nil (list "no header row starting with Type")))
    (T
     (setq header (cdr data))
     (foreach rec (car data)
       (setq f   (cdr rec)
             err nil
             typ (strcase (dcl-field f header "TYPE"))
             old (dcl-field f header "OLD")
             new (dcl-field f header "NEW")
             col (dcl-parse-color (dcl-field f header "COLOR"))
             lw  (dcl-parse-lw (dcl-field f header "LINEWEIGHT"))
             plot (dcl-parse-plot (dcl-field f header "PLOT"))
             m   (if (= typ "OBJECT") (dcl-parse-match (dcl-field f header "MATCH")) (list nil)))
       (cond
         ((not (member typ '("LAYER" "BLOCK" "OBJECT"))) (setq err (strcat "Type '" typ "' is not LAYER, BLOCK or OBJECT")))
         ((= old "") (setq err "Old is empty"))
         ((= new "") (setq err "New is empty"))
         ((not (dcl-valid-name-p new)) (setq err (strcat "New '" new "' is not a valid name")))
         ((and (= typ "OBJECT") (null (car m))) (setq err (cdr m)))
         ((and (/= typ "BLOCK") (null (car col)) (cdr col)) (setq err (cdr col)))
         ((and (/= typ "BLOCK") (null (car lw)) (cdr lw)) (setq err (cdr lw)))
         ((and (/= typ "BLOCK") (null (car plot)) (cdr plot)) (setq err (cdr plot)))
       )
       (if err
         (setq errs (cons (strcat "line " (itoa (car rec)) ": " err) errs))
         (setq rows (cons (list typ old (car m) new
                                (if (= typ "BLOCK") nil (car col))
                                (if (= typ "BLOCK") "" (dcl-field f header "LINETYPE"))
                                (if (= typ "BLOCK") nil (car lw))
                                (if (= typ "BLOCK") nil (car plot))
                                (dcl-field f header "DESCRIPTION")
                                (car rec))
                          rows))))
     (list (reverse rows) (reverse errs)))
  )
)

;; First row of rtype whose Old matches name, or nil
(defun dcl-first-row (rows rtype name / found)
  (foreach r rows
    (if (and (null found) (= (dcl-row-type r) rtype) (dcl-name-match-p name (dcl-row-old r)))
      (setq found r)))
  found
)

;; First LAYER or OBJECT row whose New is name (its properties are the layer's)
(defun dcl-props-row (rows name / found)
  (foreach r rows
    (if (and (null found) (/= (dcl-row-type r) "BLOCK") (dcl-same-name-p (dcl-row-new r) name))
      (setq found r)))
  found
)

;; Load the actions file -> (actions errors); action = (handle target reason lineNo)
(defun dcl-actions-load (path / data header acts errs h tg f)
  (setq data (if (findfile path) (dcl-read-csv path "HANDLE")))
  (cond
    ((null data) (list nil nil))
    ((null (cdr data)) (list nil (list "actions file: no header row starting with Handle")))
    (T
     (setq header (cdr data))
     (foreach rec (car data)
       (setq f (cdr rec)
             h (strcase (dcl-field f header "HANDLE"))
             tg (dcl-field f header "TARGET"))
       (cond
         ((or (= h "") (null (handent h)) (null (assoc 8 (entget (handent h)))))
          (setq errs (cons (strcat "actions line " (itoa (car rec)) ": no object with handle '" h "'") errs)))
         ((not (dcl-valid-name-p tg))
          (setq errs (cons (strcat "actions line " (itoa (car rec)) ": Target '" tg "' is not a valid layer name") errs)))
         (T (setq acts (cons (list h tg (dcl-field f header "REASON") (car rec)) acts)))))
     (list (reverse acts) (reverse errs)))
  )
)

(princ)
