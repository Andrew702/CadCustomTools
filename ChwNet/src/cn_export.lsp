;;; ==========================================================================
;;; ChwNet/src/cn_export.lsp - CHWNETEXPORT: pipe and fitting BOQ (CSV)
;;; ==========================================================================
;;; Re-sizes both networks from the roots and terminals stored by CHWNET
;;; (cn-size-network with doTag nil: no tag is touched), then writes one
;;; Excel-compatible CSV with two tables:
;;;   pipes:    Service, Size, Length (m), Runs  (+ =SUM total per service)
;;;             drawn pipe only (bridged gaps left out); runs without flow are
;;;             "no flow"; pipe not reached from the root, or in a loop, is
;;;             "unsized"
;;;   fittings: Service, Block, Label, Count     (blocks.csv rows whose insert
;;;             lies within *cn-gap-tol* of a pipe of the sized network, plus
;;;             the valves of the BTU meter boxes near it: GV for supply, BM
;;;             and BV for return, and one "BTU meter box <size>" row per size
;;;             under supply; cn-boq-boxes)
;;; The open file is kept in *cn-export-fp* so the command's *error* can close it.

;; Drawing units -> metres from INSUNITS; nil when unitless / unsupported
(defun cn-unit-m (/ u)
  (setq u (getvar "INSUNITS"))
  (cond ((= u 1) 0.0254) ((= u 2) 0.3048) ((= u 4) 0.001) ((= u 5) 0.01)
        ((= u 6) 1.0) ((= u 14) 0.1) (T nil))
)

;; Pipe rows of one service: list of (size lengthDrawingUnits runs), in table
;; order, then overflow, "no flow", "unsized". Runs made only of bridged gaps
;; (no drawn length) are not counted.
(defun cn-boq-pipe-rows (res / labels row al out)
  (foreach ri (cdr (assoc "run_info" res))
    (if (> (caddr ri) 0.0)
      (if (setq row (assoc (car ri) al))
        (setq al (subst (list (car ri) (+ (cadr row) (caddr ri)) (1+ (caddr row))) row al))
        (setq al (cons (list (car ri) (caddr ri) 1) al))
      )
    )
  )
  (setq labels (ct-pipe-size-labels *cn-pipe-unit*))
  (foreach lbl labels
    (if (setq row (assoc lbl al)) (setq out (cons row out)))
  )
  ;; overflow label (above the largest table size)
  (foreach row al
    (if (and (/= (car row) "") (not (member (car row) labels)))
      (setq out (cons row out)))
  )
  (if (setq row (assoc "" al)) (setq out (cons (list "no flow" (cadr row) (caddr row)) out)))
  (if (> (cdr (assoc "unsized_len" res)) 0.0)
    (setq out (cons (list "unsized" (cdr (assoc "unsized_len" res)) 0) out))
  )
  (reverse out)
)

;; Sizes of the BTU meter boxes (BTU-BOX-<size>-A/B inserts, any layer) whose
;; centre lies within half their pipe spacing + *cn-gap-tol* of a pipe of the
;; sized network res: list of size names, one per box
(defun cn-boq-boxes (res / segs sizes ss i e nm sz row tol p near out)
  (setq segs  (cdr (assoc "net_segs" res))
        sizes (cn-load-box-sizes)
        ss    (ssget "_X" '((0 . "INSERT") (2 . "BTU-BOX-*") (410 . "Model")))
        i     0)
  (if (and ss segs)
    (repeat (sslength ss)
      (setq e    (ssname ss i)
            i    (1+ i)
            nm   (cdr (assoc 2 (entget e)))
            sz   (if (> (strlen nm) 10) (substr nm 9 (- (strlen nm) 10)) "")
            row  (vl-some '(lambda (r) (if (= (strcase (car r)) (strcase sz)) r)) sizes)
            tol  (+ (if row (* 0.5 (nth 3 row)) 0.0) *cn-gap-tol* 1.0)
            p    (cn-pt2 (cdr (assoc 10 (entget e))))
            near nil)
      (foreach sg segs
        (if (and (not near) (<= (distance p (cadr (cn-foot p (car sg) (cadr sg)))) tol))
          (setq near T))
      )
      (if near (setq out (cons sz out)))
    )
  )
  (reverse out)
)

;; Fittings of svc on layer near the sized network: list of (block label count)
(defun cn-boq-fittings (svc layer res fits / segs ss i e o nm p rows row near boxes)
  (setq segs (cdr (assoc "net_segs" res)))
  ;; one row per distinct block of this service, in blocks.csv order
  (foreach ft fits
    (if (and (= (car ft) svc) (not (assoc (strcase (cadr ft)) rows)))
      (setq rows (append rows (list (list (strcase (cadr ft)) (cadr ft) (if (nth 5 ft) (nth 5 ft) "") 0))))
    )
  )
  (setq ss (ssget "_X" (list '(0 . "INSERT") (cons 8 (cn-wc-escape layer)) '(410 . "Model")))
        i  0)
  (if (and ss segs)
    (repeat (sslength ss)
      (setq e  (ssname ss i)
            o  (vlax-ename->vla-object e)
            nm (vl-catch-all-apply 'vla-get-EffectiveName (list o))
            nm (strcase (if (vl-catch-all-error-p nm) (cdr (assoc 2 (entget e))) nm))
            i  (1+ i))
      (if (setq row (assoc nm rows))
        (progn
          (setq p    (cn-pt2 (cdr (assoc 10 (entget e))))
                near nil)
          (foreach sg segs
            (if (and (not near) (<= (distance p (cadr (cn-foot p (car sg) (cadr sg)))) *cn-gap-tol*))
              (setq near T))
          )
          (if near
            (setq rows (subst (list (car row) (cadr row) (caddr row) (1+ (cadddr row))) row rows)))
        )
      )
    )
  )
  ;; BTU meter boxes: their valves, and one row per box size under supply
  (setq boxes (cn-boq-boxes res))
  (if boxes
    (progn
      (foreach v (if (= svc "S") '(("Gate Valve" "GV")) '(("BTU Meter" "BM") ("Balancing Valve" "BV")))
        (setq rows (append rows (list (list (strcase (car v)) (car v) (cadr v) (length boxes))))))
      (if (= svc "S")
        (foreach sz (vl-sort (cn-boq-unique boxes) '<)
          (setq rows (append rows (list (list "" (strcat "BTU meter box " sz) ""
                                              (length (vl-remove-if-not '(lambda (b) (= b sz)) boxes))))))))
    )
  )
  (mapcar 'cdr rows)
)

;; Unique strings of lst
(defun cn-boq-unique (lst / out)
  (foreach x lst (if (not (member x out)) (setq out (cons x out))))
  out
)

;; Warnings of one sized service that make its BOQ doubtful, or ""
(defun cn-boq-warn (res / out)
  (setq out "")
  (if (> (cdr (assoc "loops" res)) 0)
    (setq out (strcat out "; " (itoa (cdr (assoc "loops" res))) " LOOP edge(s) (yellow, counted as unsized)")))
  (if (> (cdr (assoc "open_unloaded" res)) 0)
    (setq out (strcat out "; " (itoa (cdr (assoc "open_unloaded" res))) " open end(s) without a terminal (red X)")))
  (if (> (cdr (assoc "unmatched" res)) 0)
    (setq out (strcat out "; " (itoa (cdr (assoc "unmatched" res))) " terminal(s) not near an open end (magenta X)")))
  out
)

;; Size both networks and write the BOQ to path. rootS / rootR may be nil
;; (that service is skipped). Returns a stats alist; it has an "error" key
;; ("no_services" / "open_failed") when nothing was written.
(defun cn-export-boq (path rootS rootR / tf flows fits unitM svcs skipped resS resR rowIdx first
                        pipeRows fitRows lenTotal fitTotal sizeRows stats w)
  (setq tf    (cn-terminal-flows (cn-get-terminals))
        flows (car tf)
        fits  (cn-load-fittings)
        unitM (cn-unit-m))
  (if (> (cadr tf) 0)
    (princ (strcat "\nWarning: " (itoa (cadr tf)) " terminal(s) link to no Rooms room (erased, or an old HvacRoom tag) (0 gpm)."))
  )
  (if (null unitM)
    (progn
      (princ (if (= (getvar "INSUNITS") 0)
               "\nWarning: drawing units not set (INSUNITS 0); lengths assume millimetres."
               (strcat "\nWarning: unsupported INSUNITS " (itoa (getvar "INSUNITS")) "; lengths assume millimetres.")))
      (setq unitM 0.001))
  )
  (if rootS (setq resS (cn-size-network "S" *cn-s-layer* rootS flows nil)))
  (if rootR (setq resR (cn-size-network "R" *cn-r-layer* rootR flows nil)))
  (foreach sv (list (list "Supply" "S" *cn-s-layer* rootS resS) (list "Return" "R" *cn-r-layer* rootR resR))
    (cond
      ((null (nth 3 sv))
       (princ (strcat "\n" (car sv) " skipped: no root picked."))
       (setq skipped (cons (strcat (cadr sv) ":no_root") skipped)))
      ((or (null (nth 4 sv)) (assoc "error" (nth 4 sv)))
       (princ (strcat "\n" (car sv) " skipped: no pipes on layer " (caddr sv) "."))
       (setq skipped (cons (strcat (cadr sv) ":no_pipes") skipped)))
      (T
       (setq svcs (append svcs (list (list (car sv) (cadr sv) (caddr sv) (nth 4 sv)))))
       (if (/= (setq w (cn-boq-warn (nth 4 sv))) "")
         (princ (strcat "\n" (car sv) " warning" (substr w 2))))
      )
    )
  )
  (setq skipped (reverse skipped))
  (cond
    ((null svcs)
     (list (cons "error" "no_services") (cons "skipped" skipped)))
    ((null (setq *cn-export-fp* (open path "w")))
     (list (cons "error" "open_failed") (cons "skipped" skipped)))
    (T
     ;; fixed decimals in the CSV whatever the drawing's DIMZIN
     (setq *cn-dimzin* (getvar "DIMZIN"))
     (setvar "DIMZIN" 0)
     (write-line (strcat "CHW PIPE BOQ," (ct-csv-escape (getvar "DWGNAME"))
                         ",EDRC-STD-H-PD-001," *cn-pipe-unit*) *cn-export-fp*)
     (write-line "Service,Size,Length (m),Runs" *cn-export-fp*)
     (setq rowIdx 2)
     (foreach sv svcs
       (setq pipeRows (cn-boq-pipe-rows (cadddr sv))
             first    (1+ rowIdx)
             lenTotal 0.0
             sizeRows 0)
       (foreach r pipeRows
         (write-line (strcat (car sv) "," (ct-csv-escape (car r)) ","
                             (rtos (* (cadr r) unitM) 2 2) "," (itoa (caddr r))) *cn-export-fp*)
         (setq rowIdx   (1+ rowIdx)
               lenTotal (+ lenTotal (* (cadr r) unitM)))
         (if (not (member (car r) '("no flow" "unsized"))) (setq sizeRows (1+ sizeRows)))
       )
       (write-line (strcat (car sv) ",TOTAL,"
                           (if pipeRows (strcat "=SUM(C" (itoa first) ":C" (itoa rowIdx) ")") "0")
                           ",") *cn-export-fp*)
       (setq rowIdx (1+ rowIdx)
             stats  (cons (cons (strcat (strcase (cadr sv) T) "_length_m") lenTotal) stats)
             stats  (cons (cons (strcat (strcase (cadr sv) T) "_sizes") sizeRows) stats))
     )
     (write-line "" *cn-export-fp*)
     (write-line "Service,Block,Label,Count" *cn-export-fp*)
     (foreach sv svcs
       (setq fitRows  (cn-boq-fittings (cadr sv) (caddr sv) (cadddr sv) fits)
             fitTotal 0)
       (foreach r fitRows
         (write-line (strcat (car sv) "," (ct-csv-escape (car r)) "," (ct-csv-escape (cadr r))
                             "," (itoa (caddr r))) *cn-export-fp*)
         ;; a box row repeats its GV / BM / BV: not counted again
         (if (not (wcmatch (car r) "BTU meter box *")) (setq fitTotal (+ fitTotal (caddr r))))
       )
       (setq stats (cons (cons (strcat (strcase (cadr sv) T) "_fittings") fitTotal) stats))
     )
     (close *cn-export-fp*)
     (setq *cn-export-fp* nil)
     (setvar "DIMZIN" *cn-dimzin*)
     (setq *cn-dimzin* nil)
     (append (list (cons "csv_path" path) (cons "unit_m" unitM)
                   (cons "services" (length svcs)) (cons "skipped" skipped)
                   (cons "terminals" (length flows)) (cons "missing_tags" (cadr tf)))
             (reverse stats)))
  )
)

(princ)
