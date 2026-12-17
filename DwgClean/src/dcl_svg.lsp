;;; ==========================================================================
;;; DwgClean/src/dcl_svg.lsp - SVG pictures of the drawing for DCLEXPORT
;;; ==========================================================================
;;; One SVG per layer (that layer's model-space objects) plus background.svg
;;; (every model-space object), all with the same viewBox so the viewer can
;;; stack them. Model coordinates are kept: a root <g transform="scale(1,-1)">
;;; flips Y, strokes don't scale. Inserts and dimensions use <use> of a
;;; <defs> group per block. Element ids are "h<handle>".
;;; Drawn: LINE, LWPOLYLINE / 2D POLYLINE (bulges as arcs), CIRCLE, ARC,
;;; ELLIPSE, SPLINE (fit / control points), TEXT, MTEXT (format codes
;;; stripped), ATTRIB, HATCH (polyline / line / arc loops), SOLID / TRACE /
;;; 3DFACE, LEADER, INSERT, DIMENSION. Skipped: points, images, regions,
;;; solids, multileaders, viewports.
;;; Files are ASCII: non-ASCII text becomes XML character references.

(defun dcl-num (x / s)
  (setq s (rtos x 2 3))
  (cond ((= (substr s 1 1) ".") (setq s (strcat "0" s)))
        ((= (substr s 1 2) "-.") (setq s (strcat "-0." (substr s 3)))))
  s
)

;; XML text: & < > " escaped, \U+XXXX -> &#xXXXX;, bytes > 127 -> &#n;
(defun dcl-xml (s / i ch c out)
  (setq i 1 out "")
  (while (<= i (strlen s))
    (setq ch (substr s i 1) c (ascii ch))
    (cond
      ((and (= ch "\\") (wcmatch (strcase (substr s i 3)) "\\U+") (>= (strlen s) (+ i 6))
            (wcmatch (strcase (substr s (+ i 3) 4)) "[0-9A-F][0-9A-F][0-9A-F][0-9A-F]"))
       (setq out (strcat out "&#x" (substr s (+ i 3) 4) ";") i (+ i 6)))
      ((= ch "&") (setq out (strcat out "&amp;")))
      ((= ch "<") (setq out (strcat out "&lt;")))
      ((= ch ">") (setq out (strcat out "&gt;")))
      ((= ch "\"") (setq out (strcat out "&quot;")))
      ((> c 127) (setq out (strcat out "&#" (itoa c) ";")))
      ((< c 32) (setq out (strcat out " ")))
      (T (setq out (strcat out ch))))
    (setq i (1+ i)))
  out
)

;; MTEXT / TEXT contents without format codes
(defun dcl-plain-text (s / i ch out)
  (setq s (vl-string-subst " " "\\P" s) i 1 out "")
  (while (setq i (vl-string-search "\\P" s)) (setq s (vl-string-subst " " "\\P" s)))
  (setq i 1)
  (while (<= i (strlen s))
    (setq ch (substr s i 1))
    (cond
      ((and (= ch "\\") (wcmatch (substr s (1+ i) 1) "[ACcFfHhQqTtWwpLlOoKk]"))
       ;; \X...; codes: skip to the ;  (\L \O \K have no ;)
       (if (wcmatch (substr s (1+ i) 1) "[LlOoKk]")
         (setq i (1+ i))
         (setq i (if (vl-string-search ";" s i) (1+ (vl-string-search ";" s i)) (strlen s)))))
      ((and (= ch "\\") (wcmatch (strcase (substr s i 3)) "\\U+")) (setq out (strcat out (substr s i 7)) i (+ i 6)))
      ((= ch "\\") (setq out (strcat out (substr s (1+ i) 1)) i (1+ i)))
      ((member ch '("{" "}")) nil)
      ((and (= ch "%") (= (substr s i 3) "%%c")) (setq out (strcat out "\\U+00D8") i (+ i 2)))
      ((and (= ch "%") (= (substr s i 3) "%%d")) (setq out (strcat out "\\U+00B0") i (+ i 2)))
      ((and (= ch "%") (= (substr s i 3) "%%p")) (setq out (strcat out "\\U+00B1") i (+ i 2)))
      (T (setq out (strcat out ch))))
    (setq i (1+ i)))
  out
)

;; bbox accumulator *dcl-bb* = (minx miny maxx maxy) or nil
(defun dcl-bb-add (p)
  (if (and p (numberp (car p)) (numberp (cadr p)))
    (setq *dcl-bb* (if *dcl-bb*
                     (list (min (car *dcl-bb*) (car p)) (min (cadr *dcl-bb*) (cadr p))
                           (max (caddr *dcl-bb*) (car p)) (max (cadddr *dcl-bb*) (cadr p)))
                     (list (car p) (cadr p) (car p) (cadr p)))))
)

(defun dcl-xy (p) (strcat (dcl-num (car p)) "," (dcl-num (cadr p))))

;; Path for points with bulges: pts = ((pt bulge) ...), mirrored = OCS x flipped
(defun dcl-bulge-path (pts closed / out i a b p q ang r n)
  (setq out (strcat "M" (dcl-xy (car (car pts)))) n (length pts) i 0)
  (foreach v pts (dcl-bb-add (car v)))
  (while (< i (if closed n (1- n)))
    (setq a (nth i pts) q (car (nth (rem (1+ i) n) pts)) p (car a) b (cadr a))
    (if (equal b 0.0 1e-9)
      (setq out (strcat out " L" (dcl-xy q)))
      (progn
        (setq ang (* 4.0 (atan (abs b)))
              r   (/ (distance p q) (* 2.0 (sin (/ ang 2.0)))))
        (setq out (strcat out " A" (dcl-num r) "," (dcl-num r) " 0 " (if (> ang pi) "1" "0")
                          " " (if (> b 0) "1" "0") " " (dcl-xy q)))))
    (setq i (1+ i)))
  (if closed (strcat out " Z") out)
)

;; LWPOLYLINE / POLYLINE vertices as ((pt bulge) ...), x flipped for OCS (0 0 -1)
(defun dcl-poly-verts (d e / out flip v vd)
  (setq flip (and (assoc 210 d) (< (cadddr (assoc 210 d)) 0)))
  (if (= (cdr (assoc 0 d)) "LWPOLYLINE")
    (foreach p d
      (cond
        ((= (car p) 10) (setq out (cons (list (list (if flip (- (cadr p)) (cadr p)) (caddr p)) 0.0) out)))
        ((and (= (car p) 42) out)
         (setq out (cons (list (car (car out)) (if flip (- (cdr p)) (cdr p))) (cdr out))))))
    (foreach v (dcl-subents e)
      (setq vd (entget v))
      (if (= (cdr (assoc 0 vd)) "VERTEX")
        (setq out (cons (list (dcl-pt2 d (cdr (assoc 10 vd)))
                              (if (assoc 42 vd) (if flip (- (cdr (assoc 42 vd))) (cdr (assoc 42 vd))) 0.0))
                        out)))))
  (reverse out)
)

(defun dcl-arc-path (c r a0 a1 / sw p q)
  (setq sw (- a1 a0))
  (if (<= sw 0) (setq sw (+ sw (* 2 pi))))
  (setq p (polar c a0 r) q (polar c a1 r))
  (dcl-bb-add (list (- (car c) r) (- (cadr c) r))) (dcl-bb-add (list (+ (car c) r) (+ (cadr c) r)))
  (strcat "M" (dcl-xy p) " A" (dcl-num r) "," (dcl-num r) " 0 " (if (> sw pi) "1" "0") " 1 " (dcl-xy q))
)

(defun dcl-pts-path (pts closed / out)
  (foreach p pts (dcl-bb-add p))
  (setq out (strcat "M" (dcl-xy (car pts))))
  (foreach p (cdr pts) (setq out (strcat out " L" (dcl-xy p))))
  (if closed (strcat out " Z") out)
)

(defun dcl-ellipse-pts (d / c maj ratio t0 t1 mn n i tt out)
  (setq c (cdr (assoc 10 d)) maj (cdr (assoc 11 d)) ratio (cdr (assoc 40 d))
        t0 (cdr (assoc 41 d)) t1 (cdr (assoc 42 d)))
  (if (<= t1 t0) (setq t1 (+ t1 (* 2 pi))))
  (setq mn (list (* -1 ratio (cadr maj)) (* ratio (car maj))) n 32 i 0)
  (while (<= i n)
    (setq tt (+ t0 (* (- t1 t0) (/ (float i) n))))
    (setq out (cons (list (+ (car c) (* (cos tt) (car maj)) (* (sin tt) (car mn)))
                          (+ (cadr c) (* (cos tt) (cadr maj)) (* (sin tt) (cadr mn))))
                    out))
    (setq i (1+ i)))
  (reverse out)
)

;; Text element at p, height h, rotation ang (rad)
(defun dcl-svg-text (id p h ang txt)
  (dcl-bb-add p)
  (strcat "<text" id " font-size=\"" (dcl-num h) "\" transform=\"translate(" (dcl-xy p) ") rotate("
          (dcl-num (/ (* 180.0 ang) pi)) ") scale(1,-1)\">" (dcl-xml txt) "</text>")
)

;; HATCH boundary path (polyline, line and arc edges; spline / ellipse edges skipped)
(defun dcl-hatch-path (d / l out typ nv pts hasB edges et c r a0 a1 ccw p)
  (setq l d out "")
  (while (setq l (member (assoc 92 l) l))
    (setq typ (cdr (car l)) l (cdr l))
    (if (= 2 (logand 2 typ))
      (progn
        (setq hasB (cdr (assoc 72 l)) nv (cdr (assoc 93 l)) pts nil
              l (member (assoc 10 l) l))
        (repeat nv
          (setq p (cdr (car l)) l (cdr l))
          (if (and (= hasB 1) (= (car (car l)) 42))
            (setq pts (cons (list p (cdr (car l))) pts) l (cdr l))
            (setq pts (cons (list p 0.0) pts))))
        (if pts (setq out (strcat out " " (dcl-bulge-path (reverse pts) T)))))
      (progn
        (setq edges (cdr (assoc 93 l)) l (member (assoc 93 l) l))
        (repeat edges
          (setq l (member (assoc 72 l) l) et (cdr (car l)))
          (cond
            ((= et 1)
             (setq out (strcat out " " (dcl-pts-path (list (cdr (assoc 10 l)) (cdr (assoc 11 l))) nil))))
            ((= et 2)
             (setq c (cdr (assoc 10 l)) r (cdr (assoc 40 l))
                   a0 (* pi (/ (cdr (assoc 50 l)) 180.0)) a1 (* pi (/ (cdr (assoc 51 l)) 180.0))
                   ccw (cdr (assoc 73 l)))
             (setq out (strcat out " " (if (= ccw 0) (dcl-arc-path c r (- a1) (- a0)) (dcl-arc-path c r a0 a1)))))
            (T nil))
          (setq l (cdr l))))))
  (if (/= out "") out)
)

;; SVG element of one entity, or nil. id = "" or " id=\"h..\"".
;; *dcl-svg-used* collects block names a <use> refers to.
(defun dcl-svg-ent (e d id / typ p c r a0 a1 pts s txt h ang dir sx sy sz rot bn)
  (setq typ (cdr (assoc 0 d)))
  (cond
    ((= typ "LINE")
     (dcl-bb-add (cdr (assoc 10 d))) (dcl-bb-add (cdr (assoc 11 d)))
     (strcat "<line" id " x1=\"" (dcl-num (cadr (assoc 10 d))) "\" y1=\"" (dcl-num (caddr (assoc 10 d)))
             "\" x2=\"" (dcl-num (cadr (assoc 11 d))) "\" y2=\"" (dcl-num (caddr (assoc 11 d))) "\"/>"))
    ((member typ '("LWPOLYLINE" "POLYLINE"))
     (if (and (setq pts (dcl-poly-verts d e)) (= 0 (logand (cdr (assoc 70 d)) (+ 16 64))))
       (strcat "<path" id " d=\"" (dcl-bulge-path pts (= 1 (logand 1 (cdr (assoc 70 d))))) "\"/>")))
    ((= typ "CIRCLE")
     (setq c (dcl-pt2 d (cdr (assoc 10 d))) r (cdr (assoc 40 d)))
     (dcl-bb-add (list (- (car c) r) (- (cadr c) r))) (dcl-bb-add (list (+ (car c) r) (+ (cadr c) r)))
     (strcat "<circle" id " cx=\"" (dcl-num (car c)) "\" cy=\"" (dcl-num (cadr c)) "\" r=\"" (dcl-num r) "\"/>"))
    ((= typ "ARC")
     (setq c (dcl-pt2 d (cdr (assoc 10 d))) r (cdr (assoc 40 d)) a0 (cdr (assoc 50 d)) a1 (cdr (assoc 51 d)))
     ;; mirrored OCS: angles reflect (a -> pi - a) and the direction flips
     (if (and (assoc 210 d) (< (cadddr (assoc 210 d)) 0))
       (setq p (- pi a1) a1 (- pi a0) a0 p))
     (strcat "<path" id " d=\"" (dcl-arc-path c r a0 a1) "\"/>"))
    ((= typ "ELLIPSE")
     (strcat "<path" id " d=\"" (dcl-pts-path (dcl-ellipse-pts d) nil) "\"/>"))
    ((= typ "SPLINE")
     (setq pts (mapcar 'cdr (vl-remove-if-not '(lambda (x) (= (car x) 11)) d)))
     (if (null pts) (setq pts (mapcar 'cdr (vl-remove-if-not '(lambda (x) (= (car x) 10)) d))))
     (if (cdr pts) (strcat "<path" id " d=\"" (dcl-pts-path pts nil) "\"/>")))
    ((= typ "LEADER")
     (setq pts (mapcar 'cdr (vl-remove-if-not '(lambda (x) (= (car x) 10)) d)))
     (if (cdr pts) (strcat "<path" id " d=\"" (dcl-pts-path pts nil) "\"/>")))
    ((member typ '("SOLID" "TRACE" "3DFACE"))
     (strcat "<path" id " class=\"f\" d=\""
             (dcl-pts-path (if (= typ "3DFACE")
                             (mapcar '(lambda (k) (cdr (assoc k d))) '(10 11 12 13))
                             (mapcar '(lambda (k) (cdr (assoc k d))) '(10 11 13 12)))
                           T) "\"/>"))
    ((= typ "HATCH")
     (if (setq s (dcl-hatch-path d)) (strcat "<path" id " class=\"f\" d=\"" s "\"/>")))
    ((member typ '("TEXT" "ATTRIB"))
     ;; justified text sits on its alignment point (11); vertical code: 73 TEXT, 74 ATTRIB
     (setq h (cdr (assoc (if (= typ "ATTRIB") 74 73) d))
           p (if (or (/= 0 (cdr (assoc 72 d))) (and h (/= 0 h))) (cdr (assoc 11 d)) (cdr (assoc 10 d))))
     (if (not (and (= typ "ATTRIB") (= 1 (logand 1 (cdr (assoc 70 d))))))
       (dcl-svg-text id (dcl-pt2 d p) (cdr (assoc 40 d)) (cdr (assoc 50 d)) (dcl-plain-text (cdr (assoc 1 d))))))
    ((= typ "MTEXT")
     (setq txt "")
     (foreach x d (if (member (car x) '(3 1)) (setq txt (strcat txt (cdr x)))))
     (setq dir (cdr (assoc 11 d))
           ang (cond ((assoc 50 d) (cdr (assoc 50 d))) (dir (angle '(0 0) dir)) (T 0.0)))
     (dcl-svg-text id (cdr (assoc 10 d)) (cdr (assoc 40 d)) ang (dcl-plain-text txt)))
    ((= typ "INSERT")
     (setq bn (cdr (assoc 2 d)) p (cdr (assoc 10 d))
           sx (if (assoc 41 d) (cdr (assoc 41 d)) 1.0) sy (if (assoc 42 d) (cdr (assoc 42 d)) 1.0)
           rot (cdr (assoc 50 d)))
     (if (not (member (strcase bn) *dcl-svg-used*)) (setq *dcl-svg-used* (cons (strcase bn) *dcl-svg-used*)))
     (dcl-bb-add (dcl-pt2 d p))
     (setq s (strcat "<use" id " href=\"#" (dcl-def-id bn) "\" transform=\""
                     (if (and (assoc 210 d) (< (cadddr (assoc 210 d)) 0)) "scale(-1,1) " "")
                     "translate(" (dcl-xy p) ") rotate(" (dcl-num (/ (* 180.0 rot) pi)) ") scale("
                     (dcl-num sx) "," (dcl-num sy) ")\"/>"))
     (foreach a (dcl-subents e)
       (if (setq txt (dcl-svg-ent a (entget a) "")) (setq s (strcat s txt))))
     s)
    ((= typ "DIMENSION")
     (setq bn (cdr (assoc 2 d)))
     (if (and bn (tblsearch "BLOCK" bn))
       (progn
         (if (not (member (strcase bn) *dcl-svg-used*)) (setq *dcl-svg-used* (cons (strcase bn) *dcl-svg-used*)))
         (dcl-bb-add (cdr (assoc 10 d)))
         (strcat "<use" id " href=\"#" (dcl-def-id bn) "\"/>"))))
    (T nil))
)

;; defs id of a block name (stable within one export): b0, b1, ...
(defun dcl-def-id (name / p)
  (if (setq p (assoc (strcase name) *dcl-def-ids*))
    (cdr p)
    (progn
      (setq p (strcat "b" (itoa (length *dcl-def-ids*))))
      (setq *dcl-def-ids* (cons (cons (strcase name) p) *dcl-def-ids*))
      p))
)

;; One block's <g> lines and the blocks it nests, rendered once per export
;; (*dcl-def-cache*: (NAME lines . nested)); every SVG file that uses the block
;; writes the cached lines (a block pasted as a whole floor can be used by many
;; layers)
(defun dcl-def-render (n / k base lines s)
  (if (setq k (assoc (strcase n) *dcl-def-cache*))
    (cdr k)
    (progn
      (setq *dcl-svg-used* nil base (cdr (assoc 10 (tblsearch "BLOCK" n))))
      (setq lines (list (strcat "<g id=\"" (dcl-def-id n) "\" transform=\"translate("
                                (dcl-num (- (car base))) "," (dcl-num (- (cadr base))) ")\">")))
      (foreach e (dcl-block-ents n)
        (if (setq s (dcl-svg-ent e (entget e) "")) (setq lines (cons s lines))))
      (setq k (cons (reverse (cons "</g>" lines)) *dcl-svg-used*))
      (if *dcl-def-caching* (setq *dcl-def-cache* (cons (cons (strcase n) k) *dcl-def-cache*)))
      k))
)

;; <defs> for the blocks in names and the blocks they nest (bbox not touched)
(defun dcl-svg-defs (names fp / done todo n bb r)
  (setq todo names bb *dcl-bb*)
  (write-line "<defs>" fp)
  (while todo
    (setq n (car todo) todo (cdr todo))
    (if (and (not (member (strcase n) done)) (tblsearch "BLOCK" n))
      (progn
        (setq done (cons (strcase n) done) r (dcl-def-render n))
        (foreach s (car r) (write-line s fp))
        (setq todo (append todo (vl-remove-if '(lambda (x) (member (strcase x) done)) (cdr r)))))))
  (write-line "</defs>" fp)
  (setq *dcl-bb* bb)
)

;; Write one SVG file: elements (strings), used block names, viewBox bb, style
(defun dcl-svg-write (path elems used bb stroke / fp w h)
  (setq w (max 1e-6 (- (caddr bb) (car bb))) h (max 1e-6 (- (cadddr bb) (cadr bb))))
  (if (setq fp (open path "w"))
    (progn
      (write-line "<?xml version=\"1.0\" encoding=\"us-ascii\"?>" fp)
      (write-line (strcat "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\""
                          (dcl-num (car bb)) " " (dcl-num (- (cadddr bb))) " " (dcl-num w) " " (dcl-num h)
                          "\" width=\"1600\" height=\"" (itoa (fix (max 1.0 (min 16000.0 (* 1600.0 (/ h w)))))) "\">") fp)
      (write-line (strcat "<style>*{fill:none;stroke:" stroke ";stroke-width:1;vector-effect:non-scaling-stroke}"
                          "text{fill:" stroke ";stroke:none;font-family:Arial}"
                          ".f{fill:" stroke ";fill-opacity:0.15}</style>") fp)
      (dcl-svg-defs used fp)
      (write-line "<g transform=\"scale(1,-1)\">" fp)
      (foreach s elems (write-line s fp))
      (write-line "</g></svg>" fp)
      (close fp)
      T))
)

(princ)
