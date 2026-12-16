;;; ==========================================================================
;;; SimpleDistribution/src/sd_place.lsp - Lines, preview, inserts, XDATA
;;; ==========================================================================
;;; Placed inserts carry XDATA "SDIST_DATA" (order read by sd-xd-parse in
;;; sd_export.lsp): srcHandle, blockName, mode, lineLength, spacingUsed,
;;; sideCode. Re-running on a line erases that line's old inserts of the same
;;; block name only.
;;; Plan item: (ename handle layer L nRaw slid fallbackFlag spacing merged poses)

(setq *sd-xd-app* "SDIST_DATA")

(defun sd-ms () (vla-get-ModelSpace (vla-get-ActiveDocument (vlax-get-acad-object))))

(setq *sd-curve-filter*
  '((-4 . "<OR") (0 . "LINE") (0 . "LWPOLYLINE") (0 . "ARC") (0 . "SPLINE") (-4 . "OR>")))

;; Enames of a selection set
(defun sd-ss-list (ss / i out)
  (setq i 0)
  (if ss
    (repeat (sslength ss)
      (setq out (cons (ssname ss i) out)
            i   (1+ i))
    )
  )
  (reverse out)
)

;; Add every model-space curve on the layers of lines (no duplicates)
(defun sd-expand-by-layer (lines / lays e out)
  (foreach e lines
    (if (not (member (strcase (cdr (assoc 8 (entget e)))) lays))
      (setq lays (cons (strcase (cdr (assoc 8 (entget e)))) lays)))
  )
  (setq out (reverse lines))
  (foreach e (sd-ss-list (ssget "_X" (append *sd-curve-filter* '((410 . "Model")))))
    (if (and (member (strcase (cdr (assoc 8 (entget e)))) lays)
             (not (member e out)))
      (setq out (cons e out)))
  )
  (reverse out)
)

;; Plan for all lines: list of plan items (zero-length curves are left out).
;; Total count: the count is split over the non-zero lines by length and each
;; line is planned in mode "total" with its share (a 0 share stays in the
;; plan with no poses, so its old blocks are still replaced).
;; Start at the line ends (ends "1", not fixed): sd-net-plan lays the lines
;; out as one network; *sd-net-short* is set when a total is too small.
(defun sd-make-plan (lines cfg sidePt / out e ld sgn total shares lcfg)
  (setq *sd-net-short* nil)
  (if (and (= (sd-cfg cfg "ends") "1") (/= (sd-cfg cfg "mode") "fixed"))
    (sd-net-plan lines cfg sidePt) ; network layout (sd_net.lsp)
    (sd-make-plan-lines lines cfg sidePt))
)

;; Per-line plan (start at the line ends off, or fixed spacing)
(defun sd-make-plan-lines (lines cfg sidePt / out e ld sgn total shares lcfg)
  (setq total (= (sd-mode-word cfg) "total"))
  (if total
    (setq shares (sd-split-total
                   (mapcar 'sd-curve-len
                           (vl-remove-if-not '(lambda (x) (>= (sd-curve-len x) *sd-eps*)) lines))
                   (sd-cfg cfg "count"))))
  (foreach e lines
    (setq lcfg cfg)
    (if (and total (>= (sd-curve-len e) *sd-eps*))
      (setq lcfg   (sd-cfg-put (sd-cfg-put cfg "mode" "total") "count" (car shares))
            shares (cdr shares)))
    (if (setq ld (sd-line-dists e lcfg))
      (progn
        (setq sgn (if (and sidePt (= (sd-cfg cfg "pos") "side")) (sd-side-sign e sidePt) 1))
        (setq out (cons (append (list e (cdr (assoc 5 (entget e))) (cdr (assoc 8 (entget e))))
                                (cdr ld)
                                (list (sd-poses e (car ld) lcfg sgn)))
                        out))
      )
      (sd-log-event "WARN" "sd_line_skipped"
        (list (cons "handle" (sd-log-handle e)) (cons "reason" "zero_length")))
    )
  )
  (reverse out)
)

(defun sd-plan-count (plan / n it)
  (setq n 0)
  (foreach it plan (setq n (+ n (length (nth 9 it)))))
  n
)

;; Temporary preview: cross at each insert point, yellow tick along the block
;; X axis, cyan tick along its +Y (the side it faces). Cleared by (redraw).
(defun sd-preview (plan / sz vecs it pose p r yd col)
  (setq sz (/ (getvar "VIEWSIZE") 80.0))
  (foreach it plan
    (foreach pose (nth 9 it)
      (setq p   (car pose)
            r   (cadr pose)
            yd  (+ r (if (minusp (nth 3 pose)) (- (/ pi 2.0)) (/ pi 2.0)))
            col (if (= (nth 4 pose) 2) 3 1))
      (setq vecs (append vecs
                   (list col (trans (polar p (* 0.25 pi) sz) 0 1) (trans (polar p (* 1.25 pi) sz) 0 1)
                         col (trans (polar p (* 0.75 pi) sz) 0 1) (trans (polar p (* 1.75 pi) sz) 0 1)
                         2   (trans p 0 1) (trans (polar p r (* 2.0 sz)) 0 1)
                         4   (trans p 0 1) (trans (polar p yd (* 1.5 sz)) 0 1))))
    )
  )
  (if vecs (grvecs vecs))
)

;; Old inserts of blk linked to the line with handle h
(defun sd-old-inserts (h blk / out e v)
  (foreach e (sd-ss-list (ssget "_X" (list '(0 . "INSERT") (list -3 (list *sd-xd-app*)))))
    (if (and (setq v (sd-xd-parse e))
             (= (strcase (car v)) (strcase h))
             (= (strcase (cadr v)) (strcase blk)))
      (setq out (cons e out)))
  )
  out
)

;; Erase enames; returns (erased . failed) - inserts on locked layers fail
(defun sd-erase (enames / ok bad e r)
  (setq ok 0 bad 0)
  (foreach e enames
    (setq r (vl-catch-all-apply 'vla-Delete (list (vlax-ename->vla-object e))))
    (if (vl-catch-all-error-p r) (setq bad (1+ bad)) (setq ok (1+ ok)))
  )
  (cons ok bad)
)

;; Insert one pose; returns the ename or nil
(defun sd-insert (pose blk layer / o)
  (setq o (vl-catch-all-apply 'vla-InsertBlock
            (list (sd-ms) (vlax-3d-point (car pose)) blk
                  (nth 2 pose) (nth 3 pose) (nth 2 pose) (cadr pose))))
  (if (vl-catch-all-error-p o)
    nil
    (progn
      (if (and layer (/= layer "") (tblsearch "LAYER" layer))
        (vl-catch-all-apply 'vla-put-Layer (list o layer)))
      (vlax-vla-object->ename o))
  )
)

;; Returns the entmod result: nil when refused (e.g. insert on a locked layer)
(defun sd-put-xdata (e h blk mode L spacing side / ed)
  (if (not (tblsearch "APPID" *sd-xd-app*)) (regapp *sd-xd-app*))
  (setq ed (entget e))
  (entmod (append ed
            (list (list -3 (list *sd-xd-app*
                                 (cons 1000 h) (cons 1000 blk) (cons 1000 mode)
                                 (cons 1040 (float L)) (cons 1040 (float spacing))
                                 (cons 1070 side))))))
)

;; Replace + insert for the whole plan (caller opens the undo group).
;; Returns alist: erased, erase_failed, inserted, insert_failed.
(defun sd-apply-plan (plan cfg / blk lay mode erased eFail ins iFail it r e pose)
  (setq blk  (sd-cfg cfg "block")
        lay  (sd-cfg cfg "layer")
        mode (sd-mode-word cfg)
        erased 0 eFail 0 ins 0 iFail 0)
  (foreach it plan
    (setq r      (sd-erase (sd-old-inserts (nth 1 it) blk))
          erased (+ erased (car r))
          eFail  (+ eFail (cdr r)))
    (foreach pose (nth 9 it)
      (cond
        ((null (setq e (sd-insert pose blk lay)))
         (setq iFail (1+ iFail)))
        ((sd-put-xdata e (nth 1 it) blk (if (nth 6 it) "fallback" mode) (nth 3 it) (nth 7 it) (nth 4 pose))
         (setq ins (1+ ins)))
        (T
         ;; no XDATA (locked layer): a block re-run and SDEXPORT can't see is removed
         (vl-catch-all-apply 'vla-Delete (list (vlax-ename->vla-object e)))
         (setq iFail (1+ iFail))))
    )
  )
  (list (cons "erased" erased) (cons "erase_failed" eFail)
        (cons "inserted" ins) (cons "insert_failed" iFail))
)

(princ)
