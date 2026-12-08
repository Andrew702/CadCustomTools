;;; ==========================================================================
;;; tools/zwcad_test/make_btu_boxes.lsp - builds one BTU meter box block
;;; ==========================================================================
;;; Dev tooling, loaded by make_btu_boxes.py into a blank drawing after
;;; ChwNet (uses cn-ensure-block, cn-block-ext and *cn-root-dir*). Never
;;; loaded by a tool. Layout (docs/plans/chwnet-btu-box-guide-plan.md):
;;;   +X along the branch, from the header toward the unit; base point = box
;;;   centre, midway between the pipe axes; rectangle +-L/2 x +-W/2; supply
;;;   axis at side x spacing/2, return axis opposite; valve length
;;;   (L - 3 gap) / 2: BM then BV on the return axis from -L/2 + gap, GV
;;;   centred on the supply axis; labels on the outer side of each pipe, W/8
;;;   high or less so they end at the box edge; everything on layer 0.

;; Stop the build with a readable message (the Python side reports the failed file)
(defun zwt-bb-fail (msg) (princ (strcat "\nmake_btu_boxes: " msg)) (exit))

;; Nested valve insert entity list for block name at near edge x, axis y,
;; length vlen. Returns (dxf centreX halfWidth).
(defun zwt-bb-valve (name x y vlen / ext s)
  (setq ext (cn-block-ext name))
  (if (<= (- (caddr ext) (car ext)) 1e-9)
    (zwt-bb-fail (strcat "valve block " name " not loaded or has no length")))
  (setq s (/ vlen (- (caddr ext) (car ext))))
  (list (list '(0 . "INSERT") '(100 . "AcDbEntity") '(8 . "0") '(100 . "AcDbBlockReference")
              (cons 2 name) (list 10 (- x (* s (car ext))) y 0.0)
              (cons 41 s) (cons 42 s) (cons 43 s) '(50 . 0.0))
        (+ x (* 0.5 vlen))
        (* s (max (abs (cadr ext)) (abs (cadddr ext)))))
)

;; Label MTEXT entity list
(defun zwt-bb-label (text x y h)
  (list '(0 . "MTEXT") '(100 . "AcDbEntity") '(8 . "0") '(100 . "AcDbMText")
        (list 10 x y 0.0) (cons 40 h) '(71 . 5) (cons 1 text) '(50 . 0.0))
)

;; Build block bname (L x W, pipe spacing sp, gap, side 1 = supply on +Y,
;; -1 = supply on -Y) and write it to outPath with -WBLOCK. Appends one line
;; to reportPath: name, valve length, widest valve half-thickness, label outer
;; edge and half width (labels fit when edge <= half width). Returns T when
;; the file exists afterwards.
(defun zwt-btu-box (bname L W sp gap side outPath reportPath / vlen ys yr h gv bm bv off ok fd f
                      hw edge)
  (foreach v '("Gate Valve" "BTU Meter" "Balancing Valve")
    (if (not (cn-ensure-block v (strcat *cn-root-dir* "blocks/" v ".dwg")))
      (princ (strcat "\nmissing valve block " v)))
  )
  (setq vlen (/ (- L (* 3.0 gap)) 2.0)
        ys   (* side 0.5 sp)
        yr   (- ys)
        gv   (zwt-bb-valve "Gate Valve" (* -0.5 vlen) ys vlen)
        bm   (zwt-bb-valve "BTU Meter" (+ (* -0.5 L) gap) yr vlen)
        bv   (zwt-bb-valve "Balancing Valve" (+ (* -0.5 L) gap vlen gap) yr vlen)
        hw   (max (caddr gv) (caddr bm) (caddr bv))
        ;; label height W/8, shrunk so the outer label (centre at axis +
        ;; half-thickness + h, half a height tall) ends at the box edge
        ;; (Andrew 2026-12-08)
        h    (min (/ W 8.0) (/ (- (* 0.5 W) (* 0.5 sp) hw) 1.5))
        off  (+ hw h)
        edge (+ (* 0.5 sp) off (* 0.5 h)))
  (entmake (list '(0 . "BLOCK") (cons 2 bname) '(70 . 0) '(10 0.0 0.0 0.0)))
  (entmake (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") '(8 . "0") '(100 . "AcDbPolyline")
                 '(90 . 4) '(70 . 1)
                 (list 10 (* -0.5 L) (* -0.5 W)) (list 10 (* 0.5 L) (* -0.5 W))
                 (list 10 (* 0.5 L) (* 0.5 W)) (list 10 (* -0.5 L) (* 0.5 W))))
  (foreach v (list gv bm bv) (entmake (car v)))
  ;; labels on the outer side of each pipe (sign of its axis)
  (entmake (zwt-bb-label "GV" (cadr gv) (+ ys (* side off)) h))
  (entmake (zwt-bb-label "BM" (cadr bm) (- yr (* side off)) h))
  (entmake (zwt-bb-label "BV" (cadr bv) (- yr (* side off)) h))
  (setq ok (entmake '((0 . "ENDBLK"))))
  (if ok
    (progn
      (setq fd (getvar "FILEDIA"))
      (setvar "FILEDIA" 0)
      (command "_.-WBLOCK" outPath bname)
      (setvar "FILEDIA" fd)
    )
  )
  (if (setq f (open reportPath "a"))
    (progn
      (write-line (strcat bname "," (rtos vlen 2 1) "," (rtos hw 2 1) "," (rtos edge 2 1) ","
                          (rtos (* 0.5 W) 2 1))
                  f)
      (close f)
    )
  )
  (and ok (findfile outPath) T)
)

(princ)
