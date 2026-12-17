;;; probe_dcl_flags_old.lsp - the pre-2026-12-17 flag functions under zwt-old- names, for timing and
;;; equivalence checks against DwgClean/src/dcl_flags.lsp (probe only, not loaded by the tool)
(defun zwt-old-seg-buckets (infos / bk k g out)
  (foreach i infos
    (setq k (fix (/ (* 180.0 (car i)) pi)))
    (if (setq g (assoc k bk)) (setq bk (subst (cons k (cons i (cdr g))) g bk)) (setq bk (cons (list k i) bk))))
  (foreach g bk
    (setq out (cons (cons (car g) (vl-sort (cdr g) '(lambda (a b) (< (caddr a) (caddr b))))) out)))
  out
)
(defun zwt-old-bucket-pair (bk k / own nxt)
  (setq own (mapcar '(lambda (i) (cons T i)) (cdr (assoc k bk)))
        nxt (mapcar '(lambda (i) (cons nil i)) (cdr (assoc (1+ k) bk))))
  (vl-sort (append own nxt) '(lambda (a b) (< (caddr (cdr a)) (caddr (cdr b)))))
)
(defun zwt-old-flag-wall (bk mm / lo hi minOv n smp tail a b rest dist ov)
  (setq lo (/ 100.0 mm) hi (/ 400.0 mm) minOv (/ 500.0 mm) n 0)
  (foreach g bk
    (setq tail (zwt-old-bucket-pair bk (car g)))
    (while tail
      (setq a (car tail) rest (cdr tail))
      (while (and rest (<= (- (caddr (cdar rest)) (caddr (cdr a))) hi))
        (setq b (car rest))
        ;; count a pair once: k+1 / k+1 pairs belong to bucket k+1's own walk
        (if (and (or (car a) (car b)) (dcl-parallel-p (cdr a) (cdr b)))
          (progn
            (setq dist (- (caddr (cdr b)) (caddr (cdr a))))
            (if (>= dist lo)
              (progn
                (setq ov (- (min (nth 4 (cdr a)) (nth 4 (cdr b))) (max (nth 3 (cdr a)) (nth 3 (cdr b)))))
                (if (>= ov minOv)
                  (setq n (1+ n) smp (dcl-add-sample (nth 5 (cdr a)) (dcl-add-sample (nth 5 (cdr b)) smp))))))))
        (setq rest (cdr rest)))
      (setq tail (cdr tail))))
  (list "wall" n (reverse smp))
)
(defun zwt-old-flag-window (bk mm / lo hi minL maxL n smp tail a rest grp below)
  (setq lo (/ 100.0 mm) hi (/ 400.0 mm) minL (/ 300.0 mm) maxL (/ 3000.0 mm) n 0)
  (foreach g bk
    (setq tail (cdr g) below nil)
    (while tail
      (setq a (car tail) rest (cdr tail) grp (list a))
      (if (and (>= (cadr a) minL) (<= (cadr a) maxL))
        (progn
          (while (and rest (<= (- (caddr (car rest)) (caddr a)) hi))
            (if (dcl-twin-p a (car rest)) (setq grp (cons (car rest) grp)))
            (setq rest (cdr rest)))
          (if (and (<= 2 (length grp) 4)
                   (>= (- (apply 'max (mapcar 'caddr grp)) (caddr a)) lo)
                   (not (vl-some '(lambda (b) (and (< (- (caddr a) (caddr b)) hi) (dcl-twin-p a b))) below)))
            (setq n (1+ n) smp (dcl-add-sample (nth 5 a) smp)))))
      (setq below (cons a below) tail (cdr tail))
      ;; keep only the lines within reach below
      (setq below (vl-remove-if '(lambda (b) (> (- (caddr a) (caddr b)) hi)) below))))
  (list "window" n (reverse smp))
)
(defun zwt-old-flag-door (dl mm / arcs segs n smp c r sw)
  (setq n 0)
  (foreach d dl
    (cond
      ((= (cdr (assoc 0 d)) "ARC") (setq arcs (cons d arcs)))
      (T (setq segs (append (vl-remove-if-not
                              '(lambda (sg) (<= (/ 600.0 mm 1.02) (distance (car sg) (cadr sg)) (/ 1200.0 mm 0.98)))
                              (dcl-segments d))
                            segs)))))
  (foreach d arcs
    (setq c (dcl-pt2 d (cdr (assoc 10 d))) r (cdr (assoc 40 d))
          sw (- (cdr (assoc 51 d)) (cdr (assoc 50 d))))
    (if (< sw 0) (setq sw (+ sw (* 2 pi))))
    (if (and (>= (* r mm) 600.0) (<= (* r mm) 1200.0)
             (>= sw (* pi (/ 60.0 180.0))) (<= sw (* pi (/ 120.0 180.0)))
             (vl-some '(lambda (s)
                         (and (< (abs (- (distance (car s) (cadr s)) r)) (* 0.01 r))
                              (or (< (distance (car s) c) (* 0.01 r)) (< (distance (cadr s) c) (* 0.01 r)))))
                      segs))
      (setq n (1+ n) smp (dcl-add-sample (cdr (assoc 5 d)) smp))))
  (list "door" n (reverse smp))
)
(defun zwt-old-group-count (lst / out p)
  (foreach k lst
    (if (setq p (assoc k out)) (setq out (subst (cons k (1+ (cdr p))) p out)) (setq out (cons (cons k 1) out))))
  out
)
(princ)
