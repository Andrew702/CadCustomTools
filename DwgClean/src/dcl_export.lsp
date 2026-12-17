;;; ==========================================================================
;;; DwgClean/src/dcl_export.lsp - DCLEXPORT: per-layer profiles + pictures
;;; ==========================================================================
;;; Writes <dwg folder>/dwgclean/<dwg name>/ (files only, the drawing is not
;;; changed):
;;;   profile.json     drawing info, the standards file in use, one profile per
;;;                    layer (counts by type, top blocks, colours, linetypes,
;;;                    hatch patterns, text samples, categories, mixed, geometry
;;;                    flags with sample handles, current CSV match, OBJECT rule
;;;                    and actions hits, extents, tiles, objects when <= 300),
;;;                    blocks (inserts, dynamic, duplicate groups)
;;;   background.svg   every model-space object
;;;   layers/L<n>.svg  one layer's model-space objects (same viewBox)
;;;   layers.js        DCL = {...} summary the viewer reads
;;;   viewer.html      copied from DwgClean/viewer.html
;;; Names keep LISP's form (non-ASCII as \U+XXXX); JSON bytes > 127 become \u00XX.

(setq *dcl-tile-max* 20000
      *dcl-list-max* 300)

(defun dcl-hex2 (n / h) (setq h "0123456789ABCDEF") (strcat (substr h (1+ (/ n 16)) 1) (substr h (1+ (rem n 16)) 1)))
;; 4 hex digits (codes above 255 too)
(defun dcl-hex4 (n) (strcat (dcl-hex2 (/ n 256)) (dcl-hex2 (rem n 256))))

;; JSON text with every byte > 127 as \u00XX (files stay ASCII). Works on the
;; char-code list: a strcat per character is quadratic on long lines.
(defun dcl-ascii (s / codes out)
  (setq codes (vl-string->list s))
  (if (vl-some '(lambda (c) (> c 127)) codes)
    (progn
      ;; built with a loop: (apply 'append ...) on a long line overflows the LISP stack
      (foreach c (reverse codes)
        (if (> c 127)
          (setq out (append (vl-string->list (strcat "\\u" (dcl-hex4 c))) out))
          (setq out (cons c out))))
      (vl-list->string out))
    s)
)

(defun dcl-json (v) (dcl-ascii (ct-log-json-val v)))

;; ((key . n) ...) sorted by count, top k (a JSON object {"key": n, ...})
(defun dcl-top (al k / s out)
  (setq s (mapcar '(lambda (i) (nth i al)) (vl-sort-i (mapcar 'cdr al) '>)))
  (while (and s (> k 0)) (setq out (cons (car s) out) s (cdr s) k (1- k)))
  (reverse out)
)

;; ((LAYERUPPER (e . d) ...) ...) of the space objects, grouped with one sort
;; (elements hold distinct enames, so vl-sort keeps them all)
(defun dcl-group-by-layer (ents / pairs out cur grp)
  (setq pairs (vl-sort (mapcar '(lambda (e / d) (setq d (entget e)) (cons (strcase (cdr (assoc 8 d))) (cons e d))) ents)
                       '(lambda (a b) (< (car a) (car b)))))
  (foreach p (reverse pairs)
    (if (/= (car p) cur)
      (progn (if cur (setq out (cons (cons cur grp) out))) (setq cur (car p) grp nil)))
    (setq grp (cons (cdr p) grp)))
  (if cur (setq out (cons (cons cur grp) out)))
  out
)

(defun dcl-bb-union (a b)
  (cond ((null a) b) ((null b) a)
        (T (list (min (car a) (car b)) (min (cadr a) (cadr b)) (max (caddr a) (caddr b)) (max (cadddr a) (cadddr b))))))

;; Tile boxes for a layer with more than *dcl-tile-max* objects
(defun dcl-tiles (bb n / k i j w h out)
  (if (and bb (> n *dcl-tile-max*))
    (progn
      (setq k (fix (+ 0.999 (sqrt (/ (float n) *dcl-tile-max*))))
            w (/ (- (caddr bb) (car bb)) k) h (/ (- (cadddr bb) (cadr bb)) k) i 0)
      (repeat k
        (setq j 0)
        (repeat k
          (setq out (cons (list (+ (car bb) (* i w)) (+ (cadr bb) (* j h))
                                (+ (car bb) (* (1+ i) w)) (+ (cadr bb) (* (1+ j) h))) out)
                j (1+ j)))
        (setq i (1+ i)))
      (reverse out)))
)

;; Stage timer: (stage . ms since t0) added to the alist
(defun dcl-ms-lap (stage al t0) (cons (cons stage (- (getvar "MILLISECS") t0)) al))

;; A point to show an object by: insertion / start / centre
(defun dcl-ent-point (d / p)
  (setq p (cond ((assoc 10 d) (cdr (assoc 10 d))) (T nil)))
  (if (and p (numberp (car p))) (list (car p) (cadr p)))
)

;; Profile of one layer -> (alist elems usedBlocks bb)
(defun dcl-layer-profile (name ents lrow plan inBlk / types blocks colors ltypes pats texts objs
                           elems used bb d typ m nModel nPaper hits acts lay flags txt prof nEnts t0)
  (setq *dcl-bb* nil *dcl-svg-used* nil nModel 0 nPaper 0 hits 0 acts 0 nEnts (length ents))
  (foreach p ents
    (setq d (cdr p) typ (cdr (assoc 0 d)))
    (setq types (dcl-bump typ 1 types))
    (if (= (cdr (assoc 67 d)) 1)
      (setq nPaper (1+ nPaper))
      (progn
        (setq nModel (1+ nModel))
        (if (setq m (dcl-svg-ent (car p) d (strcat " id=\"h" (cdr (assoc 5 d)) "\"")))
          (setq elems (cons m elems)))))
    (if (= typ "INSERT") (setq blocks (dcl-bump (dcl-ins-name (car p)) 1 blocks)))
    (setq colors (dcl-bump (if (assoc 420 d) (strcat "rgb:" (itoa (cdr (assoc 420 d))))
                             (itoa (if (assoc 62 d) (cdr (assoc 62 d)) 256))) 1 colors))
    (if (assoc 6 d) (setq ltypes (dcl-bump (cdr (assoc 6 d)) 1 ltypes)))
    (if (= typ "HATCH") (setq pats (dcl-bump (cdr (assoc 2 d)) 1 pats)))
    (if (and (member typ '("TEXT" "MTEXT")) (< (length texts) 3))
      (progn
        (setq txt "")
        (foreach x d (if (member (car x) '(3 1)) (setq txt (strcat txt (cdr x)))))
        (setq txt (dcl-plain-text txt))
        (setq texts (cons (if (> (strlen txt) 80) (substr txt 1 80) txt) texts))))
    (if (<= nEnts *dcl-list-max*)
      (setq objs (cons (list (cdr (assoc 5 d)) typ (dcl-ent-point d)) objs))))
  (setq bb *dcl-bb* used *dcl-svg-used*)
  ;; move counts and the layer entry: precomputed per export (dcl-export adds
  ;; "move_counts" / "layers_u" to the plan), else looked up here
  (if (assoc "move_counts" plan)
    (setq hits (dcl-cnt-of (strcat (strcase name) "|RULE") (cdr (assoc "move_counts" plan)))
          acts (dcl-cnt-of (strcat (strcase name) "|HANDLE") (cdr (assoc "move_counts" plan))))
    (foreach mv (cdr (assoc "moves" plan))
      (if (dcl-same-name-p (nth 5 mv) name)
        (if (= (nth 2 mv) "handle") (setq acts (1+ acts)) (setq hits (1+ hits))))))
  (setq lay (assoc (strcase name) (if (assoc "layers_u" plan) (cdr (assoc "layers_u" plan))
                                    (mapcar '(lambda (l) (cons (strcase (car l)) l)) (cdr (assoc "layers" plan)))))
        lay (cdr lay))
  (setq t0 (getvar "MILLISECS") flags (dcl-layer-flags ents)
        *dcl-ms-flags* (+ (if *dcl-ms-flags* *dcl-ms-flags* 0) (- (getvar "MILLISECS") t0)))
  (setq prof
    (list (cons "name" name)
          (cons "count" (length ents)) (cons "model" nModel) (cons "paper" nPaper)
          (cons "in_blocks" (if (assoc (strcase name) inBlk) (cdr (assoc (strcase name) inBlk)) 0))
          (cons "types" (dcl-top types 50))
          (cons "blocks" (dcl-top blocks 5))
          (cons "colors" (dcl-top colors 10))
          (cons "linetypes" (dcl-top ltypes 10))
          (cons "hatch_patterns" (dcl-top pats 10))
          (cons "text_samples" (reverse texts))
          (cons "categories" (if lay (nth 5 lay) nil))
          (cons "mixed" (if (and lay (nth 4 lay)) 'true 'false))
          (cons "flags" (mapcar '(lambda (f) (list (cons "flag" (car f)) (cons "count" (cadr f)) (cons "handles" (caddr f)))) flags))
          (cons "csv" (if lrow (list (cons "line" (dcl-row-line lrow)) (cons "new" (dcl-row-new lrow))) nil))
          (cons "object_rule_moves" hits)
          (cons "actions_moves" acts)
          (cons "extents" bb)
          (cons "tiles" (dcl-tiles bb nModel))
          (cons "objects" (if (<= nEnts *dcl-list-max*) (reverse objs) "too many: see the SVG"))))
  (list prof elems used bb)
)

;; Write the export. rows / errs / std from the standards file. Returns
;; (folder layerCount objectCount msByStage) or a string (problem).
(defun dcl-export (rows errs std / dir ldir plan byLayer inBlk lname p e d stem fp results all
                     bbAll i lp props js n viewer nObj lrow ldef bad t0 ms)
  (cond
    ((/= (getvar "DWGTITLED") 1) "save the drawing first: the export goes next to it")
    (T
     (setq stem (dcl-dwg-stem)
           dir  (strcat (getvar "DWGPREFIX") "dwgclean\\"))
     (vl-mkdir dir)
     (setq dir (strcat dir stem "\\")) (vl-mkdir dir)
     (setq ldir (strcat dir "layers\\")) (vl-mkdir ldir)
     (setq *dcl-def-ids* nil *dcl-def-cache* nil *dcl-def-caching* nil *dcl-blk-kind* nil
           *dcl-ms-flags* 0 t0 (getvar "MILLISECS"))
     (setq plan (dcl-scan rows (car (dcl-actions-load (dcl-actions-path)))))
     (setq plan (append plan
                  (list (cons "move_counts" (dcl-count-keys (mapcar '(lambda (mv) (strcat (strcase (nth 5 mv)) (if (= (nth 2 mv) "handle") "|HANDLE" "|RULE")))
                                                                    (cdr (assoc "moves" plan)))))
                        (cons "layers_u" (mapcar '(lambda (l) (cons (strcase (car l)) l)) (cdr (assoc "layers" plan)))))))
     (setq ms (dcl-ms-lap "scan" ms t0) t0 (getvar "MILLISECS"))
     ;; objects by layer
     (setq byLayer (dcl-group-by-layer (dcl-space-ents)))
     (foreach b (dcl-all-blocks)
       (foreach e (dcl-block-ents b)
         (setq inBlk (cons (strcase (cdr (assoc 8 (entget e)))) inBlk))))
     (setq inBlk (dcl-count-keys inBlk))
     (setq ms (dcl-ms-lap "group" ms t0) t0 (getvar "MILLISECS"))
     ;; profiles + svg elements
     (setq i 0 nObj 0)
     (foreach ln (dcl-all-layers)
       (setq i (1+ i)
             lrow (dcl-first-row rows "LAYER" ln)
             p (dcl-layer-profile ln (cdr (assoc (strcase ln) byLayer)) lrow plan inBlk)
             nObj (+ nObj (cdr (assoc "count" (car p))))
             bbAll (dcl-bb-union bbAll (cadddr p)))
       (setq results (cons (list ln (strcat "L" (itoa i) ".svg") p) results)))
     (setq results (reverse results))
     (setq ms (dcl-ms-lap "profiles" ms t0) t0 (getvar "MILLISECS") ms (cons (cons "flags" *dcl-ms-flags*) ms))
     (if (null bbAll) (setq bbAll '(0.0 0.0 1.0 1.0)))
     (setq *dcl-def-cache* nil *dcl-def-caching* T)
     ;; pictures
     (foreach r results
       (dcl-svg-write (strcat ldir (cadr r)) (cadr (caddr r)) (caddr (caddr r)) bbAll "#111"))
     (setq all nil ldef nil)
     (foreach r results
       (setq all (append (cadr (caddr r)) all)
             ldef (append (caddr (caddr r)) ldef)))
     (dcl-svg-write (strcat dir "background.svg") all ldef bbAll "#888")
     (setq all nil)
     (setq ms (dcl-ms-lap "pictures" ms t0) t0 (getvar "MILLISECS"))
     ;; profile.json
     (if (not (setq fp (open (strcat dir "profile.json") "w")))
       (setq bad (strcat "can't write " dir "profile.json")))
     (if fp
       (progn
         (write-line "{" fp)
         (write-line (strcat "\"dwg\":" (dcl-json (getvar "DWGNAME")) ",") fp)
         (write-line (strcat "\"folder\":" (dcl-json (getvar "DWGPREFIX")) ",") fp)
         (write-line (strcat "\"exported\":" (dcl-json (menucmd "M=$(edtime,$(getvar,date),YYYY-MO-DD HH:MM:SS)")) ",") fp)
         (write-line (strcat "\"insunits\":" (itoa (getvar "INSUNITS")) ",\"mm_per_unit\":" (dcl-json (dcl-mm-per-unit)) ",") fp)
         (write-line (strcat "\"standard\":" (dcl-json (list (cons "path" (if std (car std) "")) (cons "source" (if std (cdr std) "none"))
                                                           (cons "rows" (length rows)) (cons "errors" errs))) ",") fp)
         (write-line (strcat "\"extents\":" (dcl-json bbAll) ",") fp)
         (write-line (strcat "\"skipped\":" (dcl-json (cdr (assoc "skipped" plan))) ",") fp)
         (write-line (strcat "\"blocks\":" (dcl-json (dcl-export-blocks plan)) ",") fp)
         (write-line "\"layers\":[" fp)
         (setq n 0)
         (foreach r results
           (setq props (dcl-layer-table-props (car r)))
           (write-line (strcat (if (> n 0) "," "")
                               (dcl-json (append (car (caddr r)) props (list (cons "svg" (strcat "layers/" (cadr r)))))))
                       fp)
           (setq n (1+ n)))
         (write-line "]}" fp)
         (close fp)))
     ;; layers.js for the viewer
     (if (not (setq fp (open (strcat dir "layers.js") "w")))
       (setq bad (strcat "can't write " dir "layers.js")))
     (if fp
       (progn
         (write-line (strcat "var DCL={\"dwg\":" (dcl-json (getvar "DWGNAME")) ",\"extents\":" (dcl-json bbAll) ",\"layers\":[") fp)
         (setq n 0)
         (foreach r results
           (setq lp (car (caddr r)))
           (write-line (strcat (if (> n 0) "," "")
                               (dcl-json (list (cons "name" (car r)) (cons "file" (strcat "layers/" (cadr r)))
                                               (cons "count" (cdr (assoc "count" lp)))
                                               (cons "mixed" (cdr (assoc "mixed" lp)))
                                               (cons "flags" (mapcar '(lambda (f) (strcat (cdr (assoc "flag" f)) " " (itoa (cdr (assoc "count" f)))))
                                                                     (cdr (assoc "flags" lp))))
                                               (cons "csv" (if (cdr (assoc "csv" lp)) (cdr (assoc "new" (cdr (assoc "csv" lp)))) ""))
                                               (cons "extents" (cdr (assoc "extents" lp)))
                                               (cons "tiles" (cdr (assoc "tiles" lp))))))
                       fp)
           (setq n (1+ n)))
         (write-line "]};" fp)
         (close fp)))
     (setq viewer (strcat *dcl-root-dir* "viewer.html"))
     (if (findfile viewer)
       (progn
         (if (findfile (strcat dir "viewer.html")) (vl-file-delete (strcat dir "viewer.html")))
         (vl-file-copy viewer (strcat dir "viewer.html"))))
     (setq *dcl-def-cache* nil *dcl-def-caching* nil)
     (setq ms (dcl-ms-lap "json" ms t0) t0 (getvar "MILLISECS"))
     (if bad bad (list dir (length results) nObj (reverse ms)))))
)

;; Layer table properties for the profile
(defun dcl-layer-table-props (name / d o)
  (setq d (tblsearch "LAYER" name) o (dcl-layer-obj name))
  (list (cons "layer_color" (abs (cdr (assoc 62 d))))
        (cons "layer_linetype" (cdr (assoc 6 d)))
        (cons "on" (if (> (cdr (assoc 62 d)) 0) 'true 'false))
        (cons "frozen" (if (= 1 (logand 1 (cdr (assoc 70 d)))) 'true 'false))
        (cons "locked" (if (= 4 (logand 4 (cdr (assoc 70 d)))) 'true 'false))
        (cons "xref" (if (= 16 (logand 16 (cdr (assoc 70 d)))) 'true 'false))
        (cons "description" (if o (vla-get-Description o) "")))
)

;; Blocks for the profile: name, inserts, dynamic, duplicate group
(defun dcl-export-blocks (plan / out ins dups)
  (setq ins (cdr (assoc "inserts" plan)))
  (foreach op (cdr (assoc "blocks" plan))
    (if (= (car op) "dup") (setq dups (cons (cons (cadr op) (cadddr op)) dups))))
  (foreach b (dcl-all-blocks)
    (if (not (wcmatch b "`**"))
      (setq out (cons (list (cons "name" b) (cons "inserts" (dcl-cnt-of b ins))
                            (cons "dynamic" (if (dcl-blk-dynamic-p b) 'true 'false))
                            (cons "tags" (dcl-blk-tags b))
                            (cons "duplicate_of" (vl-some '(lambda (g) (if (vl-some '(lambda (m) (dcl-same-name-p m b)) (cdr g)) (car g))) dups)))
                      out))))
  (reverse out)
)

(princ)
