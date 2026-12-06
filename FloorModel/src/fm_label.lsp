;;; ==========================================================================
;;; FloorModel/src/fm_label.lsp - Labels of Floor Configs and FM-ROLE shapes
;;; ==========================================================================
;;; A shape (Floor Config outline or FM-ROLE polyline) and its label MTEXT are
;;; linked both ways with FloorModel's own XDATA, never TAGBNDRY_DATA, so the
;;; tag tools never take a shape for a room boundary:
;;;   shape: its app (FMCONFIG_DATA / FMROLE_DATA) ends with (1005 . labelHandle)
;;;   label: FMLABEL_DATA (1005 . shapeHandle)
;;; A link counts only when both sides agree (a copied label or shape is ignored).

;; Items of a shape's app without the label link
(defun fm-shape-items (shape app)
  (vl-remove-if '(lambda (it) (= (car it) 1005)) (ct-xdata-items shape app))
)

;; Label of shape (both sides agree), or nil
(defun fm-label-of (shape app / it lab it2)
  (if (and shape (entget shape)
           (setq it (assoc 1005 (ct-xdata-items shape app)))
           (setq lab (handent (cdr it)))
           (entget lab)
           (setq it2 (assoc 1005 (ct-xdata-items lab "FMLABEL_DATA")))
           (= (strcase (cdr it2)) (strcase (ct-bndry-handle shape))))
    lab
    nil
  )
)

;; Shape a label belongs to (both sides agree), or nil
(defun fm-label-shape (lab / it s)
  (if (and lab (entget lab)
           (setq it (assoc 1005 (ct-xdata-items lab "FMLABEL_DATA")))
           (setq s (handent (cdr it)))
           (entget s)
           (or (equal (fm-label-of s "FMCONFIG_DATA") lab)
               (equal (fm-label-of s "FMROLE_DATA") lab)))
    s
    nil
  )
)

;; Write shape's app items and its label text. The linked label is rewritten;
;; without one, a new MTEXT is made at WCS point pt (attach, layer name,
;; height in drawing units). Returns T when the data and the label were both
;; written, nil otherwise (the data is still written if it can be).
(defun fm-label-put (shape app items text pt attach layer height / lab ok)
  (regapp app)
  (regapp "FMLABEL_DATA")
  (setq lab (fm-label-of shape app))
  (if lab
    (setq ok (not (vl-catch-all-error-p
                    (vl-catch-all-apply 'vla-put-TextString (list (vlax-ename->vla-object lab) text)))))
    (setq lab (ct-create-tag-mtext (trans (list (car pt) (cadr pt) 0.0) 0 1) height text attach layer
                (list "FMLABEL_DATA" (cons 1005 (ct-bndry-handle shape))))
          ok  (and lab T))
  )
  (and (ct-replace-xdata-app shape (cons app (append items (if lab (list (cons 1005 (ct-bndry-handle lab)))))))
       ok)
)

;; Top-left of a polygon's bbox (WCS)
(defun fm-top-left (pts / bb)
  (setq bb (fm-bbox pts))
  (list (car (car bb)) (cadr (cadr bb)))
)

(princ)
