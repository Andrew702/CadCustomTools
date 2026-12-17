;;; ==========================================================================
;;; DwgClean/src/dcl_dialog.lsp - DWGCLEAN preview dialog (dcl_dialog.dcl)
;;; ==========================================================================
;;; Lists every change the plan would make; nothing is applied until Apply.
;;; Mixed layers keep their LAYER row off unless selected in the "mixed" list
;;; (confirmed 2026-12-17). Export list writes <dwg>_dcl_preview.csv.

;; Count moves per (how oldLayer target where-kind): ((key . n) ...)
(defun dcl-move-groups (moves / out k)
  (foreach m moves
    (setq k (list (nth 2 m) (nth 5 m) (nth 1 m)
                  (if (wcmatch (nth 4 m) "Block:*") "in blocks" "")
                  (if (= (nth 2 m) "rule") (strcat "line " (itoa (nth 3 m))) "actions file")))
    (setq out (dcl-bump k 1 out)))
  (reverse out)
)

;; Preview rows: list of (kind source target detail)
(defun dcl-preview-rows (plan ticked errs / out lg ins)
  (setq ins (cdr (assoc "inserts" plan)))
  (foreach e errs (setq out (cons (list "ERROR" e "" "") out)))
  (foreach g (dcl-move-groups (cdr (assoc "moves" plan)))
    (setq out (cons (list (if (= (car (car g)) "rule") "move (rule)" "move (actions)")
                          (nth 1 (car g)) (strcat "-> " (nth 2 (car g)))
                          (strcat (itoa (cdr g)) " obj " (nth 3 (car g)) " " (nth 4 (car g))))
                    out)))
  (setq lg (dcl-layer-plan (cdr (assoc "layers" plan)) ticked))
  (foreach g lg
    (cond
      ((= (cadr g) "conflict")
       (foreach s (caddr g) (setq out (cons (list "CONFLICT" s (strcat "-> " (car g)) "target layer is renamed itself") out))))
      ((= (cadr g) "case")
       (setq out (cons (list "rename" (car (caddr g)) (strcat "-> " (car g)) "letter case") out)))
      (T
       (setq out (cons (list (if (= (cadr g) "rename") "rename" "merge") (car (caddr g)) (strcat "-> " (car g)) "") out))
       (foreach s (cdr (caddr g)) (setq out (cons (list "merge" s (strcat "-> " (car g)) "") out))))))
  (foreach l (cdr (assoc "layers" plan))
    (cond
      ((and (= (nth 2 l) "map") (nth 4 l) (not (member (strcase (car l)) ticked)))
       (setq out (cons (list "skip (mixed)" (car l) (strcat "-> " (nth 1 l))
                             (strcat "has " (apply 'strcat (mapcar '(lambda (c) (strcat c " ")) (nth 5 l)))))
                       out)))
      ((= (nth 2 l) "keep")
       (setq out (cons (list "properties" (car l) "" (strcat "line " (itoa (nth 3 l)))) out)))))
  (foreach op (cdr (assoc "blocks" plan))
    (cond
      ((= (car op) "dup")
       (foreach m (cadddr op)
         (setq out (cons (list "dup block" m (strcat "-> " (cadr op)) (strcat (itoa (dcl-cnt-of m ins)) " inserts")) out)))
       (if (not (dcl-same-name-p (cadr op) (caddr op)))
         (setq out (cons (list "rename block" (cadr op) (strcat "-> " (caddr op)) "duplicate survivor") out))))
      ((= (car op) "rename")
       (setq out (cons (list "rename block" (cadr op) (strcat "-> " (caddr op)) (cadddr op)) out)))
      ((= (car op) "redirect")
       (setq out (cons (list "redirect" (cadr op) (strcat "-> " (caddr op)) (strcat (itoa (dcl-cnt-of (cadr op) ins)) " inserts")) out)))
      (T (setq out (cons (list "CONFLICT" (cadr op) (strcat "-> " (caddr op)) (cadddr op)) out)))))
  (foreach a (cdr (assoc "lost" plan))
    (setq out (cons (list "LOST value" (strcat (car a) " " (cadr a)) (caddr a) (cadddr a)) out)))
  (foreach l (cdr (assoc "layers" plan))
    (if (and (= (nth 2 l) "none") (> (nth 6 l) 0))
      (setq out (cons (list "unmapped" (car l) "" (strcat (itoa (nth 6 l)) " obj")) out))))
  (foreach s (cdr (assoc "skipped" plan)) (setq out (cons (list "note" s "" "") out)))
  (reverse out)
)

(defun dcl-pad (s n) (if (> (strlen s) n) (strcat (substr s 1 (- n 1)) "~") s))

(defun dcl-row-text (r)
  (strcat (dcl-pad (nth 0 r) 14) "\t" (dcl-pad (nth 1 r) 30) "\t" (dcl-pad (nth 2 r) 30) "\t" (nth 3 r))
)

(defun dcl-summary (rows / cnt)
  (foreach r rows (setq cnt (dcl-bump (nth 0 r) 1 cnt)))
  (if cnt
    (apply 'strcat (mapcar '(lambda (c) (strcat (car c) ": " (itoa (cdr c)) "   ")) (reverse cnt)))
    "Nothing to change.")
)

;; Write the preview rows to <dwg>_dcl_preview.csv; returns the path or nil
(defun dcl-preview-export (rows / path fp)
  (setq path (strcat (getvar "DWGPREFIX") (dcl-dwg-stem) "_dcl_preview.csv"))
  (if (setq fp (open path "w"))
    (progn
      (write-line "Kind,Source,Target,Detail" fp)
      (foreach r rows (write-line (strcat (ct-csv-escape (nth 0 r)) "," (ct-csv-escape (nth 1 r)) ","
                                          (ct-csv-escape (if (wcmatch (nth 2 r) "-> *") (substr (nth 2 r) 4) (nth 2 r))) ","
                                          (ct-csv-escape (nth 3 r))) fp))
      (close fp)
      path))
)

;; Refill the change list (reads dcl-dialog's plan / ticked / errs: dynamic scope)
(defun dcl-dlg-refresh (/ rows)
  (setq rows (dcl-preview-rows plan ticked errs))
  (ct-dlg-fill-list "changes" (mapcar 'dcl-row-text rows))
  (set_tile "summary" (dcl-summary rows))
)

;; Show the preview. Returns (status ticked byLayer): status 1 = Apply, 0 = Cancel
(defun dcl-dialog (plan errs std / dclId mixed ticked byLayer status rows)
  (setq mixed (mapcar 'car (vl-remove-if-not '(lambda (l) (and (= (nth 2 l) "map") (nth 4 l)))
                                             (cdr (assoc "layers" plan))))
        ticked nil byLayer nil)
  (setq dclId (load_dialog (strcat *dcl-root-dir* "src/dcl_dialog.dcl")))
  (if (or (< dclId 0) (not (new_dialog "dwgclean" dclId)))
    (progn (if (>= dclId 0) (unload_dialog dclId)) (princ "\nDwgClean: can't open src/dcl_dialog.dcl") (list 0 nil nil))
    (progn
      (set_tile "std" (strcat "Standard: " (if std (strcat (car std) " (" (cdr std) ")") "none")))
      (ct-dlg-fill-list "mixed" mixed)
      (set_tile "note" (if mixed "Mixed: objects of more than one kind." "No mixed layers."))
      (dcl-dlg-refresh)
      (action_tile "mixed"
        "(setq ticked (mapcar '(lambda (i) (strcase (nth i mixed))) (read (strcat \"(\" $value \")\")))) (dcl-dlg-refresh)")
      (action_tile "bylayer" "(setq byLayer (= $value \"1\"))")
      (action_tile "export"
        "(set_tile \"note\" (if (setq rows (dcl-preview-rows plan ticked errs)) (if (dcl-preview-export rows) \"Saved <dwg>_dcl_preview.csv next to the drawing.\" \"Could not write the preview CSV.\") \"\"))")
      (action_tile "accept" "(done_dialog 1)")
      (action_tile "cancel" "(done_dialog 0)")
      (setq status (start_dialog))
      (unload_dialog dclId)
      (list status ticked byLayer)))
)

(princ)
