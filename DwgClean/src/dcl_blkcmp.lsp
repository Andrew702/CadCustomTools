;;; ==========================================================================
;;; DwgClean/src/dcl_blkcmp.lsp - Block names, signatures and duplicates
;;; ==========================================================================
;;; Two block definitions are duplicates when (confirmed 2026-12-17):
;;;   - their names are copy variants of one base name: Door, Door_3, Door-3,
;;;     Door(3), Xref$0$Door (bound xref); paste copies A$C<hex> join any group;
;;;   - and their contents match: same base point, same entity types and
;;;     count, coordinates within *dcl-blk-tol* (0.001 drawing units), same
;;;     layers inside, same attribute tags. Colour / linetype / lineweight are
;;;     ignored; nested inserts compare by base name AND the nested block's own
;;;     contents (Frame_1 holding Glass_1 equals Frame_2 holding Glass_2 only
;;;     when the glass blocks match too). A group where one copy holds another
;;;     never merges (that would make a block hold itself).
;;; Anonymous (*), xref (bit 4), xref-dependent (bit 16) and dynamic blocks
;;; never take part.

(setq *dcl-blk-tol* 0.001)

;; DXF codes left out of an entity's signature
(setq *dcl-sig-drop* '(-1 5 330 360 102 100 62 6 370 420 430 440 48 284 390 347 60 67 410))

;; Name without a bound-xref prefix "<xref>$<n>$"
(defun dcl-blk-unbind (name / i n j)
  (setq i 1 n (strlen name))
  (while (< i n)
    (if (= (substr name i 1) "$")
      (progn
        (setq j (1+ i))
        (while (and (<= j n) (wcmatch (substr name j 1) "#")) (setq j (1+ j)))
        (if (and (> j (1+ i)) (<= j n) (= (substr name j 1) "$") (< j n))
          (setq name (substr name (1+ j)) n (strlen name) i 0))))
    (setq i (1+ i)))
  name
)

;; Base name: bound-xref prefix and a copy suffix (_3, -3, (3), " (3)") removed
(defun dcl-blk-base (name / s)
  (setq s (dcl-blk-unbind name))
  (cond
    ((wcmatch s "*_#,*_##,*_###,*-#,*-##,*-###")
     (vl-string-right-trim "_-" (vl-string-right-trim "0123456789" s)))
    ((wcmatch s "*(#),*(##),*(###)")
     (vl-string-right-trim " " (substr s 1 (vl-string-position (ascii "(") s nil T))))
    (T s)
  )
)

;; Paste copy name A$C<hex>
(defun dcl-blk-paste-p (name)
  (and (wcmatch (strcase name) "A$C*")
       (> (strlen name) 3)
       (vl-every '(lambda (c) (wcmatch (chr c) "#,[A-F]")) (vl-string->list (strcase (substr name 4)))))
)

;; Block table record dxf of a name (or nil)
(defun dcl-blk-rec (name) (tblsearch "BLOCK" name))

;; Can take part in renames / merges (not anonymous, xref, xref-dependent)
(defun dcl-blk-plain-p (name / d f)
  (and (setq d (dcl-blk-rec name))
       (setq f (cdr (assoc 70 d)))
       (= 0 (logand f (+ 1 4 16 32))))
)

(defun dcl-blk-dynamic-p (name / r)
  (setq r (vl-catch-all-apply
            '(lambda () (vla-get-IsDynamicBlock (vla-Item (vla-get-Blocks (vla-get-ActiveDocument (vlax-get-acad-object))) name)))))
  (and (not (vl-catch-all-error-p r)) (= r :vlax-true))
)

;; Signature of one entity: its DXF pairs minus handles, owners, colours and linetypes
(defun dcl-ent-sig (d / typ out)
  (setq typ (cdr (assoc 0 d)))
  (cond
    ((= typ "ATTDEF")
     (list (assoc 0 d) (cons 2 (strcase (cdr (assoc 2 d)))) (cons 8 (strcase (cdr (assoc 8 d))))))
    (T
     (foreach p d
       (cond
         ((member (car p) *dcl-sig-drop*))
         ((= (type (cdr p)) 'ENAME))
         ((and (= (car p) 2) (= typ "INSERT"))
          (setq out (cons (cons 2 (list (strcase (dcl-blk-base (cdr p))) (dcl-blk-sig-cached (cdr p)))) out)))
         ((and (= (car p) 2) (= typ "DIMENSION")))
         ((= (car p) 8) (setq out (cons (cons 8 (strcase (cdr p))) out)))
         (T (setq out (cons p out)))))
     (reverse out))
  )
)

;; Signature of a nested block, cached for one dup search (*dcl-sig-cache*);
;; a block already being read higher up (a cycle) counts by name only
(defun dcl-blk-sig-cached (name / p s)
  (cond
    ((setq p (assoc (strcase name) *dcl-sig-cache*)) (cdr p))
    ((member (strcase name) *dcl-sig-stack*) (strcase name))
    (T
     (setq *dcl-sig-stack* (cons (strcase name) *dcl-sig-stack*))
     (setq s (dcl-blk-sig name))
     (setq *dcl-sig-stack* (cdr *dcl-sig-stack*))
     (setq *dcl-sig-cache* (cons (cons (strcase name) s) *dcl-sig-cache*))
     s))
)

;; Sort key of an entity signature: type + first point (0.1 rounding)
(defun dcl-sig-key (sig / p)
  (setq p (cdr (assoc 10 sig)))
  (strcat (cdr (assoc 0 sig)) "|"
          (if (and p (numberp (car p))) (strcat (rtos (car p) 2 1) "," (rtos (cadr p) 2 1)) ""))
)

;; Signature of a block definition: (basePoint entitySigs...) sorted, or nil
(defun dcl-blk-sig (name / rec e sigs i)
  (if (setq rec (tblobjname "BLOCK" name))
    (progn
      (setq e (entnext rec))
      (while e
        (setq sigs (cons (dcl-ent-sig (entget e)) sigs)
              e    (entnext e)))
      ;; a running index keeps equal entities apart (vl-sort may drop equal elements)
      (setq i 0)
      (cons (cdr (assoc 10 (entget rec)))
            (mapcar 'cddr
                    (vl-sort (mapcar '(lambda (s) (setq i (1+ i)) (cons (dcl-sig-key s) (cons i s))) sigs)
                             '(lambda (a b) (< (car a) (car b))))))))
)

(defun dcl-blk-same-p (sigA sigB)
  (and sigA sigB (= (length sigA) (length sigB)) (equal sigA sigB *dcl-blk-tol*))
)

;; Attribute tags of a block definition (upper case)
(defun dcl-blk-tags (name / e d out)
  (if (setq e (tblobjname "BLOCK" name)) (setq e (entnext e)))
  (while e
    (setq d (entget e))
    (if (= (cdr (assoc 0 d)) "ATTDEF") (setq out (cons (strcase (cdr (assoc 2 d))) out)))
    (setq e (entnext e)))
  (reverse out)
)

;; Duplicate groups among blocks (list of names that can take part).
;; Returns list of (base members) where members (2 or more) share contents.
(defun dcl-blk-dup-groups (names / byBase base key g paste sigs out cl members found)
  ;; group by base name; paste copies kept apart
  (foreach n names
    (if (dcl-blk-paste-p n)
      (setq paste (cons n paste))
      (progn
        (setq key (strcase (dcl-blk-base n)))
        (if (setq g (assoc key byBase))
          (setq byBase (subst (cons key (append (cdr g) (list n))) g byBase))
          (setq byBase (cons (list key n) byBase))))))
  (setq *dcl-sig-cache* nil *dcl-sig-stack* nil)
  (setq sigs (mapcar '(lambda (n) (cons (strcase n) (dcl-blk-sig-cached n))) names))
  ;; within each base group: clusters of equal signature
  (foreach g byBase
    (setq members (cdr g))
    (while members
      (setq cl (list (car members)))
      (foreach m (cdr members)
        (if (dcl-blk-same-p (cdr (assoc (strcase (car members)) sigs)) (cdr (assoc (strcase m) sigs)))
          (setq cl (append cl (list m)))))
      (setq members (vl-remove-if '(lambda (m) (member m cl)) (cdr members)))
      (setq out (cons (list (dcl-blk-base (car cl)) cl) out))))
  ;; paste copies join the first cluster with the same contents
  (foreach p paste
    (setq found nil)
    (setq out (mapcar '(lambda (c)
                         (if (and (not found)
                                  (dcl-blk-same-p (cdr (assoc (strcase (car (cadr c))) sigs))
                                                  (cdr (assoc (strcase p) sigs))))
                           (progn (setq found T) (list (car c) (append (cadr c) (list p))))
                           c))
                      out)))
  ;; a copy that holds another copy of its group leaves the group
  (setq out (mapcar '(lambda (c / mem)
                       (setq mem (cadr c))
                       (list (car c)
                             (vl-remove-if '(lambda (m) (vl-some '(lambda (o) (and (not (eq o m)) (dcl-blk-contains-p m o))) mem))
                                           mem)))
                    out))
  (vl-remove-if '(lambda (c) (< (length (cadr c)) 2)) (reverse out))
)

(princ)
