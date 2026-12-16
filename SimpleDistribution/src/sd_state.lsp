;;; ==========================================================================
;;; SimpleDistribution/src/sd_state.lsp - per-drawing settings (dictionary CT_SIMPLEDIST)
;;; ==========================================================================

(defun sd-ldata-get (key / v)
  (setq v (vl-catch-all-apply 'vlax-ldata-get (list "CT_SIMPLEDIST" key)))
  (if (vl-catch-all-error-p v) nil v)
)

(defun sd-ldata-put (key val)
  (if val
    (vl-catch-all-apply 'vlax-ldata-put (list "CT_SIMPLEDIST" key val))
    (vl-catch-all-apply 'vlax-ldata-delete (list "CT_SIMPLEDIST" key))
  )
  val
)

;; Default settings (string keys)
;;   block    block name to insert
;;   scale    block scale (real)
;;   layer    "" = current layer
;;   mode     "max" / "count" / "fixed"
;;   spacing  distance between blocks (real)
;;   count    number of blocks (int): per line, or over all lines when ctotal is "1"
;;   ctotal   "1" = count mode splits count over all lines by length
;;   start    distance from the line start to the first block (real)
;;   ends     "1" = max / count / total start at the line ends (no half gaps)
;;   endoff   with ends: distance from each line end to the end blocks (real)
;;   clear    corner clearance: positions closer to a polyline corner slide away (real, 0 = off)
;;   pos      "center" / "side" / "both"
;;   offset   offset from the line (real)
;;   orient2  second-side orientation: "rot180" / "mirror" / "same"
;;   xrot     extra rotation in degrees: 0 / 90 / 180 / 270 (int)
;;   bylayer  "1" = add all curves on the selected lines' layers
(defun sd-defaults ()
  (list
    (cons "block"   "")
    (cons "scale"   1.0)
    (cons "layer"   "")
    (cons "mode"    "max")
    (cons "spacing" 3000.0)
    (cons "count"   3)
    (cons "ctotal"  "0")
    (cons "start"   1500.0)
    (cons "ends"    "0")
    (cons "endoff"  0.0)
    (cons "clear"   300.0)
    (cons "pos"     "center")
    (cons "offset"  0.0)
    (cons "orient2" "rot180")
    (cons "xrot"    0)
    (cons "bylayer" "0")
  )
)

;; Defaults overlaid with stored values of the same type
(defun sd-settings-load (/ stored out pr sv)
  (setq stored (sd-ldata-get "settings")
        out    nil
  )
  (foreach pr (sd-defaults)
    (setq sv (assoc (car pr) stored))
    (if (and sv (= (type (cdr sv)) (type (cdr pr))))
      (setq out (cons sv out))
      (setq out (cons pr out))
    )
  )
  (reverse out)
)

(defun sd-settings-save (cfg)
  (sd-ldata-put "settings" cfg)
  cfg
)

(defun sd-cfg (cfg key)
  (cdr (assoc key cfg))
)

(defun sd-cfg-put (cfg key val / old)
  (setq old (assoc key cfg))
  (if old
    (subst (cons key val) old cfg)
    (append cfg (list (cons key val)))
  )
)

(princ)
