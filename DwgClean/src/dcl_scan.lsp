;;; ==========================================================================
;;; DwgClean/src/dcl_scan.lsp - Read the drawing and build the change plan
;;; ==========================================================================
;;; Nothing here changes the drawing. dcl-scan returns the plan alist:
;;;   "moves"    ((ename target how lineOrReason where oldLayer) ...)  how = "handle" | "rule"
;;;   "layers"   ((name target kind rowLine mixed cats count) ...)  kind = "map" | "keep" | "none"
;;;   "blocks"   ((op src target detail) ...)  op = "dup" "rename" "redirect" "conflict"
;;;   "lost"     ((handle block tag value) ...) attribute values a redirect drops
;;;   "attsync"  block names that need ATTSYNC after redirects
;;;   "errors"   messages (bad CSV rows, actions file problems)
;;;   "skipped"  notes (xref, layer 0, dynamic blocks never merged ...)
;;; dcl-layer-plan turns "layers" + the layers ticked in the preview into
;;; rename / merge groups.
;;; Never touched: xref-dependent layers and blocks (DXF 70 bit 16), layer 0,
;;; Defpoints. OBJECT rules never move objects on layer 0 or Defpoints.

(setq *dcl-cat-annot* '("TEXT" "MTEXT" "DIMENSION" "ARC_DIMENSION" "LEADER" "MULTILEADER" "TOLERANCE" "ATTDEF")
      *dcl-cat-geom*  '("LINE" "LWPOLYLINE" "POLYLINE" "ARC" "CIRCLE" "ELLIPSE" "SPLINE" "POINT" "XLINE"
                        "RAY" "HATCH" "SOLID" "TRACE" "3DFACE" "MLINE" "REGION" "WIPEOUT"))

;; --------------------------------------------------------------------------
;; Small helpers
;; --------------------------------------------------------------------------

(defun dcl-dxf (code d) (cdr (assoc code d)))

;; alist counter: increment key by n
(defun dcl-bump (key n al / p)
  (if (setq p (assoc key al))
    (subst (cons key (+ n (cdr p))) p al)
    (cons (cons key n) al))
)

;; ((key . count) ...) of a list of strings. acad_strlsort is a native sort
;; that keeps repeats (a vl-sort with a lambda costs ~14 s on 50k keys); runs
;; of one key are counted, and a key met again after another run is added to
;; its entry. Falls back to the alist counter if the sort fails or returns nil.
(defun dcl-count-keys (keys / sorted cur n out p)
  (setq sorted (if keys (vl-catch-all-apply 'acad_strlsort (list keys))))
  (if (vl-catch-all-error-p sorted) (setq sorted nil))
  (if (and keys (null sorted))
    (foreach k keys (setq out (dcl-bump k 1 out)))
    (progn
      (foreach k sorted
        (if (and cur (= k cur))
          (setq n (1+ n))
          (progn
            (if cur (setq out (if (setq p (assoc cur out)) (subst (cons cur (+ n (cdr p))) p out) (cons (cons cur n) out))))
            (setq cur k n 1))))
      (if cur (setq out (if (setq p (assoc cur out)) (subst (cons cur (+ n (cdr p))) p out) (cons (cons cur n) out))))))
  out
)

(defun dcl-cat (typ)
  (cond
    ((member typ *dcl-cat-annot*) "annotation")
    ((= typ "INSERT") "block")
    ((member typ *dcl-cat-geom*) "geometry")
    ((= typ "VIEWPORT") nil)
    (T "other"))
)

;; Layer never touched: 0, Defpoints, xref-dependent
(defun dcl-layer-fixed-p (name / d)
  (or (member (strcase name) '("0" "DEFPOINTS"))
      (and (setq d (tblsearch "LAYER" name)) (/= 0 (logand 16 (dcl-dxf 70 d)))))
)

;; Every layer name in table order
(defun dcl-all-layers (/ d out)
  (setq d (tblnext "LAYER" T))
  (while d (setq out (cons (dcl-dxf 2 d) out) d (tblnext "LAYER")))
  (reverse out)
)

;; Every block record name (anonymous included, layouts and xrefs excluded)
(defun dcl-all-blocks (/ d out n f)
  (setq d (tblnext "BLOCK" T))
  (while d
    (setq n (dcl-dxf 2 d) f (dcl-dxf 70 d))
    (if (and (= 0 (logand f (+ 4 16 32)))
             (not (wcmatch (strcase n) "`*MODEL_SPACE,`*PAPER_SPACE*")))
      (setq out (cons n out)))
    (setq d (tblnext "BLOCK")))
  (reverse out)
)

;; Entities of model space and every layout (no sub-entities)
(defun dcl-space-ents (/ ss i out)
  (if (setq ss (ssget "_X"))
    (progn
      (setq i (sslength ss))
      (while (> i 0) (setq i (1- i) out (cons (ssname ss i) out)))))
  out
)

;; Entities inside a block definition
(defun dcl-block-ents (name / e out)
  (if (setq e (tblobjname "BLOCK" name)) (setq e (entnext e)))
  (while e (setq out (cons e out) e (entnext e)))
  (reverse out)
)

;; ATTRIBs / VERTEXes after an INSERT or POLYLINE (not the SEQEND)
(defun dcl-subents (e / d n out)
  (setq d (entget e))
  (if (or (and (= (dcl-dxf 0 d) "INSERT") (= (dcl-dxf 66 d) 1))
          (= (dcl-dxf 0 d) "POLYLINE"))
    (progn
      (setq n (entnext e))
      (while (and n (member (dcl-dxf 0 (entget n)) '("ATTRIB" "VERTEX")))
        (setq out (cons n out) n (entnext n)))))
  (reverse out)
)

;; Block name of an insert; for a dynamic block's *U copy its real name
(defun dcl-ins-name (e / n r)
  (setq n (dcl-dxf 2 (entget e)))
  (if (wcmatch n "`**")
    (progn
      (setq r (vl-catch-all-apply 'vla-get-EffectiveName (list (vlax-ename->vla-object e))))
      (if (vl-catch-all-error-p r) n r))
    n)
)

;; Attributes of an insert: ((handle tag value) ...)
(defun dcl-ins-attribs (e / out d)
  (foreach s (dcl-subents e)
    (setq d (entget s))
    (if (= (dcl-dxf 0 d) "ATTRIB")
      (setq out (cons (list (dcl-dxf 5 d) (strcase (dcl-dxf 2 d)) (dcl-dxf 1 d)) out))))
  (reverse out)
)

;; --------------------------------------------------------------------------
;; OBJECT rules
;; --------------------------------------------------------------------------

;; Entity matches a Match spec (kinds pattern)
(defun dcl-match-ent-p (m d e / kinds pat typ c)
  (setq kinds (car m) pat (cadr m) typ (dcl-dxf 0 d))
  (cond
    ((equal kinds '("COLOR"))
     (setq c (if (assoc 62 d) (dcl-dxf 62 d) 256))
     (= c (cond ((= (strcase pat) "BYLAYER") 256) ((= (strcase pat) "BYBLOCK") 0) (T (atoi pat)))))
    ((not (or (member typ kinds)
              (and (= typ "MULTILEADER") (member "MLEADER" kinds))
              (and (member typ '("LWPOLYLINE" "POLYLINE")) (vl-some '(lambda (k) (member k '("PLINE" "POLYLINE" "LWPOLYLINE"))) kinds))))
     nil)
    ((= pat "") T)
    ((= typ "INSERT") (dcl-name-match-p (dcl-ins-name e) pat))
    ((= typ "HATCH") (dcl-name-match-p (dcl-dxf 2 d) pat))
    (T T))
)

;; First OBJECT row for an entity, or nil
(defun dcl-object-row (objRows d e / lay found)
  (setq lay (dcl-dxf 8 d))
  (foreach r objRows
    (if (and (null found)
             (dcl-name-match-p lay (dcl-row-old r))
             (dcl-match-ent-p (dcl-row-match r) d e))
      (setq found r)))
  found
)

;; --------------------------------------------------------------------------
;; Scan
;; --------------------------------------------------------------------------

;; rows / actions: loaded CSV rows and handle actions. Returns the plan.
(defun dcl-scan (rows actions / objRows spaceEnts blkNames plainBlks moved moves e d lay row
                   where layers cats counts inBlk name entry mixed lrow skipped
                   insCount dyn dups ops lost attsync virtual taken surv base cnt tgt
                   srcTags tgtTags members b plan r2 idx srcNow keys ckeys cat)
  ;; moved objects in a selection set: ssmemb is fast on big drawings
  (setq moved (ssadd))
  (setq objRows (vl-remove-if-not '(lambda (r) (= (dcl-row-type r) "OBJECT")) rows)
        spaceEnts (dcl-space-ents)
        blkNames (dcl-all-blocks))

  ;; ---- 1. handle actions (first: they are the explicit decisions)
  (foreach a actions
    (setq e (handent (car a)))
    (if (and e (setq d (entget e)) (assoc 8 d))
      (if (dcl-same-name-p (dcl-dxf 8 d) (cadr a))
        (setq skipped (cons (strcat "actions: " (car a) " is already on " (cadr a)) skipped))
        (setq moved (progn (vl-catch-all-apply 'ssadd (list e moved)) moved)
              moves (cons (list e (cadr a) "handle" (caddr a) "" (dcl-dxf 8 d)) moves)))))

  ;; ---- 2. OBJECT rules: model / paper space, then plain block definitions
  (if objRows
    (progn
      (foreach e spaceEnts
        (setq d (entget e) lay (dcl-dxf 8 d))
        (if (and (not (ssmemb e moved))
                 (not (dcl-layer-fixed-p lay))
                 (setq row (dcl-object-row objRows d e))
                 (not (dcl-same-name-p lay (dcl-row-new row))))
          (setq moves (cons (list e (dcl-row-new row) "rule" (dcl-row-line row)
                                  (if (= (dcl-dxf 67 d) 1) (strcat "Paper:" (dcl-dxf 410 d)) "Model") lay)
                            moves))))
      (foreach b blkNames
        (if (and (not (wcmatch b "`**")) (not (dcl-blk-dynamic-p b)))
          (foreach e (dcl-block-ents b)
            (setq d (entget e) lay (dcl-dxf 8 d))
            (if (and (not (ssmemb e moved))
                     (not (dcl-layer-fixed-p lay))
                     (setq row (dcl-object-row objRows d e))
                     (not (dcl-same-name-p lay (dcl-row-new row))))
              (setq moves (cons (list e (dcl-row-new row) "rule" (dcl-row-line row) (strcat "Block:" b) lay)
                                moves))))))))
  (setq moves (reverse moves))

  ;; ---- 3. what stays on each layer (space objects not moved)
  ;; (objects inside block definitions are not in the spaces; ssadd may refuse them)
  (foreach m moves (if (not (wcmatch (nth 4 m) "Block:*")) (vl-catch-all-apply 'ssadd (list (car m) moved))))
  ;; (counted with one sort each: a running alist is quadratic on big drawings)
  (foreach e spaceEnts
    (if (not (ssmemb e moved))
      (progn
        (setq d (entget e) lay (strcase (dcl-dxf 8 d)))
        (setq keys (cons lay keys))
        (if (setq cat (dcl-cat (dcl-dxf 0 d)))
          (setq ckeys (cons (strcat lay "|" cat) ckeys))))))
  (setq counts (dcl-count-keys keys) cats (dcl-count-keys ckeys) keys nil ckeys nil)
  (foreach b blkNames
    (foreach e (dcl-block-ents b)
      (setq keys (cons (strcase (dcl-dxf 8 (entget e))) keys))))
  (setq inBlk (dcl-count-keys keys) keys nil)

  ;; ---- 4. layers
  (foreach name (dcl-all-layers)
    (cond
      ((dcl-layer-fixed-p name) nil)
      (T
       (setq lrow  (dcl-first-row rows "LAYER" name)
             mixed (vl-remove-if-not
                     '(lambda (c) (assoc (strcat (strcase name) "|" c) cats))
                     '("annotation" "block" "geometry" "other")))
       (setq entry
         (list name
               (if lrow (dcl-row-new lrow) "")
               (cond ((null lrow) "none")
                     ((dcl-same-name-p (dcl-row-new lrow) name) "keep")
                     (T "map"))
               (if lrow (dcl-row-line lrow) 0)
               (> (length mixed) 1)
               mixed
               (+ (if (assoc (strcase name) counts) (cdr (assoc (strcase name) counts)) 0)
                  (if (assoc (strcase name) inBlk) (cdr (assoc (strcase name) inBlk)) 0))))
       (setq layers (cons entry layers)))))
  (setq layers (reverse layers))

  ;; ---- 5. blocks: insert counts by (real) name
  (foreach e spaceEnts
    (if (= (dcl-dxf 0 (entget e)) "INSERT")
      (setq keys (cons (strcase (dcl-ins-name e)) keys))))
  (foreach b blkNames
    (foreach e (dcl-block-ents b)
      (if (= (dcl-dxf 0 (entget e)) "INSERT")
        (setq keys (cons (strcase (dcl-ins-name e)) keys)))))
  (setq insCount (dcl-count-keys keys) keys nil)
  (setq plainBlks (vl-remove-if '(lambda (n) (or (wcmatch n "`**") (dcl-blk-dynamic-p n))) blkNames)
        dyn       (vl-remove-if '(lambda (n) (or (wcmatch n "`**") (not (dcl-blk-dynamic-p n)))) blkNames))
  (if dyn (setq skipped (cons (strcat "dynamic blocks are renamed only, never merged: " (itoa (length dyn))) skipped)))

  ;; virtual block names after the run (upper case), to check renames
  (setq virtual (mapcar 'strcase (append plainBlks dyn)))

  ;; ---- 6. duplicate blocks
  (foreach g (dcl-blk-dup-groups plainBlks)
    (setq base (car g) members (cadr g) surv nil)
    (foreach m members (if (dcl-same-name-p m base) (setq surv m)))
    (if (null surv)
      (progn
        (setq surv (car members))
        (foreach m members
          (if (> (dcl-cnt-of m insCount) (dcl-cnt-of surv insCount)) (setq surv m)))))
    ;; survivor takes the base name when it is free (or held by a member)
    (setq tgt (if (and (not (dcl-same-name-p surv base))
                       (or (not (member (strcase base) virtual))
                           (vl-some '(lambda (m) (dcl-same-name-p m base)) members)))
                base surv))
    (setq ops (cons (list "dup" surv tgt (vl-remove surv members)) ops))
    (setq virtual (vl-remove-if '(lambda (v) (vl-some '(lambda (m) (= v (strcase m))) members)) virtual)
          virtual (cons (strcase tgt) virtual)))

  ;; ---- 7. BLOCK rows on the names left after the merge
  (foreach n (append plainBlks dyn)
    (setq b (dcl-dup-final-name n ops))
    (if (and b (setq row (dcl-first-row rows "BLOCK" b)))
      (cond
        ((= (dcl-row-new row) b) nil)
        ((dcl-same-name-p (dcl-row-new row) b)
         (setq ops (cons (list "rename" b (dcl-row-new row) "case") ops)))
        ((not (member (strcase (dcl-row-new row)) virtual))
         (setq ops (cons (list "rename" b (dcl-row-new row) (if (member n dyn) "dynamic" "")) ops)
               virtual (cons (strcase (dcl-row-new row)) (vl-remove (strcase b) virtual))))
        ((or (member n dyn) (dcl-blk-dynamic-p (dcl-row-new row)))
         (setq ops (cons (list "conflict" b (dcl-row-new row) "dynamic block: not redirected") ops)))
        ;; chain: the target is itself sent elsewhere by a BLOCK row
        ((and (setq r2 (dcl-first-row rows "BLOCK" (dcl-row-new row)))
              (not (dcl-same-name-p (dcl-row-new r2) (dcl-row-new row))))
         (setq ops (cons (list "conflict" b (dcl-row-new row)
                               (strcat "target is itself renamed (line " (itoa (dcl-row-line r2)) ")")) ops)))
        ;; the target holds this block (nested): redirecting would make it hold itself
        ((vl-some '(lambda (x) (dcl-blk-contains-p (dcl-rename-source (dcl-row-new row) ops) x))
                  (dcl-now-names b ops))
         (setq ops (cons (list "conflict" b (dcl-row-new row) "target holds this block: not redirected") ops)))
        (T
         (setq ops (cons (list "redirect" b (dcl-row-new row) "") ops)
               virtual (vl-remove (strcase b) virtual))))))
  (setq ops (reverse ops))

  ;; ---- 8. attribute values a redirect drops (target taken from the drawing
  ;; when it exists, else from the block that is renamed to it)
  ;; the source is read under its names in the drawing now (a duplicate survivor
  ;; renamed to its base name, plus the copies merged into it)
  (foreach op ops
    (if (= (car op) "redirect")
      (progn
        (setq srcNow  (dcl-now-names (cadr op) ops)
              srcTags (dcl-blk-tags (car srcNow))
              tgtTags (dcl-blk-tags (dcl-rename-source (caddr op) ops)))
        (if (not (equal (vl-sort srcTags '<) (vl-sort tgtTags '<)))
          (progn
            (if (not (member (strcase (caddr op)) attsync))
              (setq attsync (cons (strcase (caddr op)) attsync)))
            (if (null idx) (setq idx (dcl-insert-index spaceEnts blkNames)))
            (foreach p idx
              (if (member (car p) (mapcar 'strcase srcNow))
                (foreach a (dcl-ins-attribs (cdr p))
                  (if (and (not (member (cadr a) tgtTags)) (/= (caddr a) ""))
                    (setq lost (cons (list (dcl-dxf 5 (entget (cdr p))) (cadr op) (cadr a) (caddr a)) lost)))))))))))

  (setq plan (list (cons "moves" moves) (cons "layers" layers) (cons "blocks" ops)
                   (cons "lost" (reverse lost)) (cons "attsync" attsync)
                   (cons "skipped" (reverse skipped)) (cons "inserts" insCount)))
  plan
)

(defun dcl-cnt-of (name al / p) (if (setq p (assoc (strcase name) al)) (cdr p) 0))

;; Name a block has after the duplicate merge (nil when it is merged away)
(defun dcl-dup-final-name (n ops / out)
  (setq out n)
  (foreach op ops
    (if (= (car op) "dup")
      (cond
        ((dcl-same-name-p n (cadr op)) (setq out (caddr op)))
        ((vl-some '(lambda (m) (dcl-same-name-p n m)) (cadddr op)) (setq out nil)))))
  out
)

;; Block in the drawing now whose definition becomes target (a rename source), else target
(defun dcl-rename-source (target ops / out)
  (setq out target)
  (foreach op ops
    (if (and (member (car op) '("rename" "dup")) (dcl-same-name-p (caddr op) target))
      (setq out (cadr op))))
  out
)

;; Every insert (space and nested) as (NAMEUPPER . ename), real name for dynamic copies
(defun dcl-insert-index (spaceEnts blkNames / out)
  (foreach e spaceEnts
    (if (= (dcl-dxf 0 (entget e)) "INSERT") (setq out (cons (cons (strcase (dcl-ins-name e)) e) out))))
  (foreach b blkNames
    (foreach e (dcl-block-ents b)
      (if (= (dcl-dxf 0 (entget e)) "INSERT") (setq out (cons (cons (strcase (dcl-ins-name e)) e) out)))))
  (reverse out)
)

;; Names in the drawing now that end up as block name after the duplicate merge
(defun dcl-now-names (name ops / out)
  (foreach op ops
    (if (and (null out) (= (car op) "dup") (dcl-same-name-p (caddr op) name))
      (setq out (cons (cadr op) (cadddr op)))))
  (if out out (list name))
)

;; Block outer holds an insert of block inner, directly or nested deeper
(defun dcl-blk-contains-p (outer inner / seen todo n found)
  (setq todo (list outer))
  (while (and todo (not found))
    (setq n (car todo) todo (cdr todo))
    (if (not (member (strcase n) seen))
      (progn
        (setq seen (cons (strcase n) seen))
        (foreach e (dcl-block-ents n)
          (if (= (dcl-dxf 0 (entget e)) "INSERT")
            (if (dcl-same-name-p (dcl-dxf 2 (entget e)) inner)
              (setq found T)
              (setq todo (cons (dcl-dxf 2 (entget e)) todo))))))))
  found
)

;; --------------------------------------------------------------------------
;; Layer plan (after the preview's ticks)
;; --------------------------------------------------------------------------

;; layers: plan "layers"; ticked: upper-case names of mixed layers to apply.
;; Returns ((target kind sources) ...) kind = "rename" (first source renamed,
;; others merged) | "merge" (all merged into the existing target) | "case"
;; | "conflict" (target is itself renamed away: chain), plus skipped mixed.
(defun dcl-layer-plan (layers ticked / applied groups tgt g out srcNames)
  (foreach l layers
    (cond
      ((and (= (nth 2 l) "keep") (/= (car l) (nth 1 l)))
       (setq out (cons (list (nth 1 l) "case" (list (car l))) out)))
      ((and (= (nth 2 l) "map")
            (or (not (nth 4 l)) (member (strcase (car l)) ticked)))
       (setq applied (cons l applied)))))
  (setq applied (reverse applied)
        srcNames (mapcar '(lambda (l) (strcase (car l))) applied))
  (foreach l applied
    (setq tgt (strcase (nth 1 l)))
    (if (setq g (assoc tgt groups))
      (setq groups (subst (cons tgt (append (cdr g) (list l))) g groups))
      (setq groups (cons (list tgt l) groups))))
  (foreach g (reverse groups)
    (setq tgt (nth 1 (cadr g)))
    (cond
      ((member (strcase tgt) srcNames)
       (setq out (cons (list tgt "conflict" (mapcar 'car (cdr g))) out)))
      ((tblsearch "LAYER" tgt)
       (setq out (cons (list tgt "merge" (mapcar 'car (cdr g))) out)))
      (T
       (setq out (cons (list tgt "rename" (mapcar 'car (cdr g))) out)))))
  (reverse out)
)

(princ)
