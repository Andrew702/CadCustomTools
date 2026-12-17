;;; ==========================================================================
;;; DwgClean/src/dcl_apply.lsp - Apply a plan to the drawing
;;; ==========================================================================
;;; Runs inside DWGCLEAN (one command = one U). Order:
;;;   1. note every layer's lock (*dcl-lock-states*) and unlock them all (ZWCAD
;;;      can't relayer an object on a locked layer); the steps run inside
;;;      vl-catch-all-apply so the locks always come back (dcl-relock)
;;;   2. object moves (actions file, then OBJECT rules)
;;;   3. layer groups: case renames, rename first source / merge the rest,
;;;      delete the emptied old layers
;;;   4. blocks: duplicate merges, then renames and redirects; ATTSYNC on
;;;      targets whose attribute tags differ; emptied definitions deleted
;;;   5. standard layer properties (colour, linetype, lineweight, plot, description)
;;;   6. optional: objects on standard layers back to ByLayer
;;;   7. locks back: an existing layer keeps its own, a new layer takes the
;;;      first old layer's state (lock / freeze / on)
;;; ZWCAD 2024 probe 2026-12-17: renaming a block onto a taken name makes a
;;; duplicate and a layer rename onto a taken name silently does nothing, so
;;; every target name is checked here first.

(defun dcl-doc () (vla-get-ActiveDocument (vlax-get-acad-object)))

(defun dcl-try (fn args / r)
  (setq r (vl-catch-all-apply fn args))
  (if (vl-catch-all-error-p r) (cons 'err (vl-catch-all-error-message r)) (list r))
)
(defun dcl-err-p (r) (and (consp r) (eq (car r) 'err)))

(defun dcl-layer-obj (name / r)
  (setq r (dcl-try 'vla-Item (list (vla-get-Layers (dcl-doc)) name)))
  (if (dcl-err-p r) nil (car r))
)

(defun dcl-block-obj (name / r)
  (setq r (dcl-try 'vla-Item (list (vla-get-Blocks (dcl-doc)) name)))
  (if (dcl-err-p r) nil (car r))
)

;; Exact table name for a case-insensitive name, or nil
(defun dcl-table-name (table name / d)
  (if (setq d (tblsearch table name)) (cdr (assoc 2 d)))
)

;; (name lock freeze on) of every layer
(defun dcl-layer-states (/ out o)
  (foreach n (dcl-all-layers)
    (if (setq o (dcl-layer-obj n))
      (setq out (cons (list (strcase n) (vla-get-Lock o) (vla-get-Freeze o) (vla-get-LayerOn o)) out))))
  out
)

;; Make layer name when missing; a new layer copies freeze / on of layer fromName
;; (its lock comes back in dcl-relock).
;; Returns T when it was created. *dcl-new-layers* collects (name . fromUpper).
(defun dcl-ensure-layer (name fromName / o st)
  (if (tblsearch "LAYER" name)
    nil
    (progn
      (setq o (vla-Add (vla-get-Layers (dcl-doc)) name))
      (if (and fromName (setq st (assoc (strcase fromName) *dcl-lock-states*)))
        (progn
          (if (/= (strcase name) (strcase (getvar "CLAYER"))) (dcl-try 'vla-put-Freeze (list o (nth 2 st))))
          (dcl-try 'vla-put-LayerOn (list o (nth 3 st)))))
      (setq *dcl-new-layers* (cons (cons (strcase name) (if fromName (strcase fromName))) *dcl-new-layers*))
      T))
)

;; Put entity e (and its attributes / vertices that were on the same layer) on layer new
(defun dcl-relayer (e new / d old n)
  (setq d (entget e) old (cdr (assoc 8 d)))
  (if (entmod (subst (cons 8 new) (assoc 8 d) d))
    (progn
      (foreach s (dcl-subents e)
        (setq n (entget s))
        (if (dcl-same-name-p (cdr (assoc 8 n)) old)
          (entmod (subst (cons 8 new) (assoc 8 n) n))))
      (entupd e)
      T))
)

;; One pass over every entity (spaces, all block definitions, sub-entities):
;; move objects whose layer is a key of lmap ((OLDUPPER . new) ...). Returns count.
(defun dcl-relayer-map (lmap / n e d p fn)
  (setq n 0)
  (setq fn '(lambda (e / d p)
              (setq d (entget e))
              (if (setq p (assoc (strcase (cdr (assoc 8 d))) lmap))
                (if (entmod (subst (cons 8 (cdr p)) (assoc 8 d) d)) (setq n (1+ n))))))
  (foreach e (dcl-space-ents)
    (apply fn (list e))
    (foreach s (dcl-subents e) (apply fn (list s))))
  (foreach b (dcl-all-blocks)
    (foreach e (dcl-block-ents b)
      (apply fn (list e))
      (foreach s (dcl-subents e) (apply fn (list s)))))
  n
)

;; One pass over every insert (spaces and nested): point inserts whose block is
;; a key of amap ((SRCUPPER . target) ...) at the target. Returns count.
(defun dcl-redirect-map (amap / n fn)
  (setq n 0)
  (setq fn '(lambda (e / d p)
              (setq d (entget e))
              (if (and (= (cdr (assoc 0 d)) "INSERT") (setq p (assoc (strcase (cdr (assoc 2 d))) amap)))
                (if (entmod (subst (cons 2 (cdr p)) (assoc 2 d) d))
                  (progn (entupd e) (setq n (1+ n)))))))
  (if amap
    (progn
      (foreach e (dcl-space-ents) (apply fn (list e)))
      (foreach b (dcl-all-blocks)
        (foreach e (dcl-block-ents b) (apply fn (list e))))))
  n
)

(defun dcl-delete-block (name / o)
  (if (setq o (dcl-block-obj name))
    (not (dcl-err-p (dcl-try 'vla-Delete (list o)))))
)

;; Rename a block or layer when the new name is free (or only differs in case).
;; Returns nil on success, else a problem string. ZWCAD 2024 makes a duplicate
;; block on a rename onto a taken name (case-only too), so a block whose name
;; only changes case goes through a temporary name.
(defun dcl-rename (table old new / o cur caseOnly tmp i)
  (setq cur (dcl-table-name table new) caseOnly (dcl-same-name-p old new))
  (cond
    ((null (tblsearch table old)) (strcat table " " old " no longer exists"))
    ((and cur (not caseOnly)) (strcat table " " new " already exists"))
    ((null (setq o (if (= table "LAYER") (dcl-layer-obj old) (dcl-block-obj old))))
     (strcat "can't open " table " " old))
    ((and caseOnly (= table "BLOCK"))
     (setq i 0)
     (while (tblsearch "BLOCK" (setq tmp (strcat "DCL_TMP_" (itoa i)))) (setq i (1+ i)))
     (if (or (dcl-err-p (dcl-try 'vla-put-Name (list o tmp)))
             (dcl-err-p (dcl-try 'vla-put-Name (list o new))))
       (strcat "rename " old " -> " new " failed")
       (if (= (dcl-table-name table new) new) nil (strcat "rename " old " -> " new " did not take"))))
    (T
     (if (dcl-err-p (dcl-try 'vla-put-Name (list o new)))
       (strcat "rename " old " -> " new " failed")
       (if (and (dcl-same-name-p (dcl-table-name table new) new)
                (or caseOnly (not (tblsearch table old))))
         nil
         (strcat "rename " old " -> " new " did not take")))))
)

(defun dcl-find-lin ()
  (cond ((findfile "zwcadiso.lin")) ((findfile "zwcad.lin")) (T nil))
)

;; Standard properties of a props row on layer name. Returns problem strings.
(defun dcl-set-props (name row / o c tc lin probs)
  (if (and row (setq o (dcl-layer-obj name)))
    (progn
      (setq c (dcl-row-color row))
      (cond
        ((null c))
        ((eq (car c) 'aci)
         (if (dcl-err-p (dcl-try 'vla-put-Color (list o (cadr c))))
           (setq probs (cons (strcat name ": colour not set") probs))))
        (T
         (setq tc (dcl-try 'vla-GetInterfaceObject (list (vlax-get-acad-object) "ZWCAD.AcCmColor.24")))
         (if (or (dcl-err-p tc)
                 (dcl-err-p (dcl-try 'vla-SetRGB (list (car tc) (nth 1 c) (nth 2 c) (nth 3 c))))
                 (dcl-err-p (dcl-try 'vla-put-TrueColor (list o (car tc)))))
           (setq probs (cons (strcat name ": true colour not set") probs)))))
      (if (/= (dcl-row-ltype row) "")
        (progn
          (if (and (not (tblsearch "LTYPE" (dcl-row-ltype row))) (setq lin (dcl-find-lin)))
            (dcl-try 'vla-Load (list (vla-get-Linetypes (dcl-doc)) (dcl-row-ltype row) lin)))
          (if (or (not (tblsearch "LTYPE" (dcl-row-ltype row)))
                  (dcl-err-p (dcl-try 'vla-put-Linetype (list o (dcl-table-name "LTYPE" (dcl-row-ltype row))))))
            (setq probs (cons (strcat name ": linetype " (dcl-row-ltype row) " not found, left as is") probs)))))
      (if (dcl-row-lw row)
        (if (dcl-err-p (dcl-try 'vla-put-Lineweight (list o (dcl-row-lw row))))
          (setq probs (cons (strcat name ": lineweight not set") probs))))
      (if (dcl-row-plot row)
        (dcl-try 'vla-put-Plottable (list o (if (= (dcl-row-plot row) "Y") :vlax-true :vlax-false))))
      (if (/= (dcl-row-desc row) "") (dcl-try 'vla-put-Description (list o (dcl-row-desc row))))))
  probs
)

;; Objects on layers (upper-case names) back to ByLayer colour / linetype /
;; lineweight, in the spaces and inside plain blocks. ByBlock values are kept
;; (they are how a block takes its insert's properties). Returns count changed.
(defun dcl-bylayer (layers / n fn)
  (setq n 0)
  (setq fn '(lambda (e / d o c lt lw)
              (setq d (entget e) c (cdr (assoc 62 d)) lt (cdr (assoc 6 d)) lw (cdr (assoc 370 d)))
              (if (and (member (strcase (cdr (assoc 8 d))) layers)
                       (not (member (cdr (assoc 0 d)) '("VERTEX" "SEQEND" "ATTDEF")))
                       (or (and c (not (member c '(0 256)))) (assoc 420 d)
                           (and lt (not (member (strcase lt) '("BYLAYER" "BYBLOCK"))))
                           (and lw (not (member lw '(-1 -2)))))
                       (not (dcl-err-p (setq o (dcl-try 'vlax-ename->vla-object (list e))))))
                (progn
                  (setq o (car o))
                  (if (or (and c (not (member c '(0 256)))) (assoc 420 d)) (dcl-try 'vla-put-Color (list o 256)))
                  (if (and lt (not (member (strcase lt) '("BYLAYER" "BYBLOCK")))) (dcl-try 'vla-put-Linetype (list o "ByLayer")))
                  (if (and lw (not (member lw '(-1 -2)))) (dcl-try 'vla-put-Lineweight (list o -1)))
                  (setq n (1+ n))))))
  (foreach e (dcl-space-ents) (apply fn (list e)))
  (foreach b (dcl-all-blocks)
    (if (not (wcmatch b "`**"))
      (foreach e (dcl-block-ents b) (apply fn (list e)))))
  n
)

;; Locks back (also from DWGCLEAN's *error*): layers that existed keep their
;; own lock, new layers take the lock of the old layer they came from.
(defun dcl-relock (/ st o)
  (foreach n2 (dcl-all-layers)
    (setq st (assoc (strcase n2) *dcl-lock-states*))
    (if (and st (eq (nth 1 st) :vlax-true) (setq o (dcl-layer-obj n2)))
      (dcl-try 'vla-put-Lock (list o :vlax-true))))
  (foreach nl *dcl-new-layers*
    (if (and (cdr nl) (setq st (assoc (cdr nl) *dcl-lock-states*)) (eq (nth 1 st) :vlax-true)
             (setq o (dcl-layer-obj (car nl))))
      (dcl-try 'vla-put-Lock (list o :vlax-true))))
  (setq *dcl-lock-states* nil *dcl-new-layers* nil)
)

;; Apply. ticked: upper-case mixed layers whose LAYER row applies; byLayer: T/nil.
;; Returns result alist (counts, "problems", "error" when it stopped midway).
;; Locks always come back, even after an error or Esc.
(defun dcl-apply (plan rows ticked byLayer / r)
  (setq *dcl-new-layers* nil
        *dcl-lock-states* (dcl-layer-states)
        *dcl-apply-res* nil)
  (setq r (vl-catch-all-apply 'dcl-apply-steps (list plan rows ticked byLayer)))
  (dcl-relock)
  (if (vl-catch-all-error-p r)
    (append (if *dcl-apply-res* *dcl-apply-res* (dcl-apply-result 0 0 0 0 0 0 0 0 0 0 nil))
            (list (cons "error" (vl-catch-all-error-message r))))
    r)
)

(defun dcl-apply-result (nMoved renamed merged deleted blkRen redir defsDel nSync nProps nByl probs)
  (list (cons "moved" nMoved) (cons "layers_renamed" renamed) (cons "objects_relayered" merged)
        (cons "layers_deleted" deleted) (cons "blocks_renamed" blkRen) (cons "inserts_redirected" redir)
        (cons "blocks_deleted" defsDel) (cons "attsync" nSync) (cons "props_set" nProps)
        (cons "bylayer" nByl) (cons "problems" (reverse probs)))
)

;; Run ATTSYNC on block name (current name)
(defun dcl-attsync (name / oldEcho)
  (setq oldEcho (getvar "CMDECHO"))
  (setvar "CMDECHO" 0)
  (vl-catch-all-apply '(lambda () (command "_.ATTSYNC" "_N" name)
                                   (while (> (getvar "CMDACTIVE") 0) (command ""))))
  (setvar "CMDECHO" oldEcho)
)

(defun dcl-apply-steps (plan rows ticked byLayer / probs nMoved lgroups lmap renamed merged
                          deleted keepFail targets rr tgt srcs first redir defsDel blkRen
                          nSync nProps nByl o handDone amap pend syncs)
  (setq nMoved 0 renamed 0 merged 0 deleted 0 blkRen 0 redir 0 defsDel 0 nSync 0 nProps 0 nByl 0
        syncs (cdr (assoc "attsync" plan)))

  ;; 1. unlock everything (dcl-relock puts the locks back)
  (foreach st *dcl-lock-states*
    (if (eq (nth 1 st) :vlax-true) (dcl-try 'vla-put-Lock (list (dcl-layer-obj (car st)) :vlax-false))))

  ;; 2. object moves (an object an actions-file row moved is not moved again by a rule)
  (setq handDone (mapcar '(lambda (m) (cdr (assoc 5 (entget (car m)))))
                         (vl-remove-if-not '(lambda (m) (and (= (nth 2 m) "handle") (entget (car m))))
                                           (cdr (assoc "moves" plan)))))
  (foreach m (cdr (assoc "moves" plan))
    (if (and (entget (car m))
             (or (= (nth 2 m) "handle") (not (member (cdr (assoc 5 (entget (car m)))) handDone))))
      (if (not (dcl-valid-name-p (nth 1 m)))
        (setq probs (cons (strcat "bad target layer " (nth 1 m)) probs))
        (progn
          (dcl-ensure-layer (nth 1 m) (nth 5 m))
          (if (dcl-relayer (car m) (dcl-table-name "LAYER" (nth 1 m)))
            (setq nMoved (1+ nMoved))
            (setq probs (cons (strcat "could not move " (cdr (assoc 5 (entget (car m))))) probs)))))))
  (foreach m (cdr (assoc "moves" plan))
    (if (not (member (strcase (nth 1 m)) targets)) (setq targets (cons (strcase (nth 1 m)) targets))))
  (setq *dcl-apply-res* (dcl-apply-result nMoved 0 0 0 0 0 0 0 0 0 probs))

  ;; 3. layers
  (setq lgroups (dcl-layer-plan (cdr (assoc "layers" plan)) ticked))
  (foreach g lgroups
    (setq tgt (car g) srcs (vl-remove-if-not '(lambda (s) (tblsearch "LAYER" s)) (caddr g)))
    (cond
      ((= (cadr g) "conflict")
       (setq probs (cons (strcat "layer " tgt " is itself renamed: skipped " (itoa (length srcs)) " layer(s)") probs)))
      ((= (cadr g) "case")
       (if (setq rr (dcl-rename "LAYER" (car srcs) tgt)) (setq probs (cons rr probs)) (setq renamed (1+ renamed))))
      ((and srcs (not (tblsearch "LAYER" tgt))
            (setq first (car srcs) rr (dcl-rename "LAYER" first tgt)))
       ;; the first old layer could not take the new name: the whole group stays
       (setq probs (cons (strcat rr ": " (itoa (length srcs)) " layer(s) left as they are") probs)))
      (T
       (if (and srcs first (dcl-same-name-p first (car srcs)) (dcl-same-name-p (dcl-table-name "LAYER" tgt) tgt)
                (not (tblsearch "LAYER" first)))
         (setq renamed (1+ renamed)
               *dcl-lock-states* (cons (cons (strcase tgt) (cdr (assoc (strcase first) *dcl-lock-states*))) *dcl-lock-states*)
               *dcl-new-layers* (cons (cons (strcase tgt) (strcase first)) *dcl-new-layers*)
               srcs (cdr srcs)))
       (foreach s srcs
         (if (not (dcl-same-name-p s tgt))
           (setq lmap (cons (cons (strcase s) (dcl-table-name "LAYER" tgt)) lmap))))))
    (setq first nil)
    (if (and (/= (cadr g) "conflict") (tblsearch "LAYER" tgt) (not (member (strcase tgt) targets)))
      (setq targets (cons (strcase tgt) targets))))
  (if lmap
    (progn
      (setq merged (dcl-relayer-map lmap))
      (foreach p lmap
        (if (= (strcase (getvar "CLAYER")) (car p))
          (if (dcl-err-p (dcl-try 'setvar (list "CLAYER" (cdr p))))
            (progn (dcl-try 'setvar (list "CLAYER" "0"))
                   (setq probs (cons (strcat "current layer " (car p) " merged away; " (cdr p) " is frozen, current layer is now 0") probs)))))
        (if (and (setq o (dcl-layer-obj (car p))) (not (dcl-err-p (dcl-try 'vla-Delete (list o)))))
          (setq deleted (1+ deleted))
          (setq keepFail (cons (car p) keepFail))))))
  ;; keep rows: properties too
  (foreach l (cdr (assoc "layers" plan))
    (if (and (= (nth 2 l) "keep") (not (member (strcase (nth 1 l)) targets)))
      (setq targets (cons (strcase (nth 1 l)) targets))))
  (setq *dcl-apply-res* (dcl-apply-result nMoved renamed merged deleted 0 0 0 0 0 0 probs))

  ;; 4. blocks: duplicates in one pass, then renames / redirects in order
  ;; (pending redirects are carried out before each rename, so a rename never
  ;; pulls a target away from under them)
  (foreach op (cdr (assoc "blocks" plan))
    (if (= (car op) "dup")
      (foreach m (cadddr op) (setq amap (cons (cons (strcase m) (cadr op)) amap)))))
  (setq redir (dcl-redirect-map amap))
  (foreach op (cdr (assoc "blocks" plan))
    (if (= (car op) "dup")
      (progn
        (foreach m (cadddr op)
          (if (dcl-delete-block m) (setq defsDel (1+ defsDel)) (setq probs (cons (strcat "block " m " not deleted") probs))))
        (if (not (dcl-same-name-p (cadr op) (caddr op)))
          (if (setq rr (dcl-rename "BLOCK" (cadr op) (caddr op))) (setq probs (cons rr probs)) (setq blkRen (1+ blkRen)))))))
  (setq pend nil)
  (foreach op (append (vl-remove-if '(lambda (op) (= (car op) "dup")) (cdr (assoc "blocks" plan))) (list (list "flush")))
    (if (and pend (member (car op) '("rename" "flush")))
      (progn
        (setq redir (+ redir (dcl-redirect-map (mapcar '(lambda (x) (cons (strcase (car x)) (cdr x))) pend))))
        (foreach x pend
          (if (dcl-delete-block (car x)) (setq defsDel (1+ defsDel))
            (setq probs (cons (strcat "block " (car x) " not deleted") probs)))
          (if (member (strcase (cdr x)) syncs)
            (progn (dcl-attsync (cdr x)) (setq nSync (1+ nSync) syncs (vl-remove (strcase (cdr x)) syncs)))))
        (setq pend nil)))
    (cond
      ((= (car op) "rename")
       (if (setq rr (dcl-rename "BLOCK" (cadr op) (caddr op))) (setq probs (cons rr probs)) (setq blkRen (1+ blkRen))))
      ((= (car op) "redirect")
       (if (not (tblsearch "BLOCK" (caddr op)))
         (setq probs (cons (strcat "block " (caddr op) " missing: " (cadr op) " not redirected") probs))
         (setq pend (append pend (list (cons (cadr op) (dcl-table-name "BLOCK" (caddr op))))))))
      (T nil)))
  (setq *dcl-apply-res* (dcl-apply-result nMoved renamed merged deleted blkRen redir defsDel nSync 0 0 probs))

  ;; 5. properties
  (foreach t2 targets
    (if (tblsearch "LAYER" t2)
      (progn
        (setq rr (dcl-set-props (dcl-table-name "LAYER" t2) (dcl-props-row rows t2)))
        (if (dcl-props-row rows t2) (setq nProps (1+ nProps)))
        (setq probs (append rr probs)))))

  ;; 6. ByLayer
  (if byLayer (setq nByl (dcl-bylayer targets)))

  (if keepFail
    (setq probs (cons (strcat "old layers still in use, not deleted: "
                              (apply 'strcat (mapcar '(lambda (x) (strcat x " ")) keepFail)))
                      probs)))
  (dcl-apply-result nMoved renamed merged deleted blkRen redir defsDel nSync nProps nByl probs)
)

(princ)
