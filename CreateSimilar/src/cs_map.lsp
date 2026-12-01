;;; ==========================================================================
;;; CreateSimilar/src/cs_map.lsp - source entity -> creation spec
;;;
;;; Spec (alist):
;;;   "kind"    "command" (start the draw command) or "copy" (COPY fallback)
;;;   "label"   readable type, e.g. "LWPOLYLINE", "3D POLYLINE"
;;;   "cmd"     command name for "command" specs, e.g. "_.PLINE"
;;;   "presets" type sysvar presets ((name cand1 cand2 ...) ...)
;;;   "props"   VLA properties copied from source after creation
;;;   "reason"  why a "copy" spec falls back (unsupported / planned / xref / mesh / minsert / anonymous)
;;;   "run"     optional runner symbol (cs_types.lsp) used instead of plain "cmd"
;;;   "post"    optional list of post-apply symbols (cs_types.lsp)
;;;   "types"   optional DXF types the command may legitimately create (default:
;;;             the source's type). Other new objects are by-products (e.g. a
;;;             LEADER's MTEXT) and get the general props only.
;;;
;;; Phase 1: curves. Phase 2: TEXT, MTEXT, INSERT. Phase 3: dimensions, LEADER,
;;; MULTILEADER. Phase 4: HATCH (gradients skipped), TABLE, WIPEOUT.
;;; Types in *cs-planned-types* would use the COPY fallback with reason
;;; "planned" until their spec exists (empty now that all phases are done).
;;; ==========================================================================

(setq *cs-planned-types* nil)

(defun cs-spec-command (label cmd presets props)
  (list
    (cons "kind"    "command")
    (cons "label"   label)
    (cons "cmd"     cmd)
    (cons "presets" presets)
    (cons "props"   props)
    (cons "reason"  "")
  )
)

;; "skip": nothing is created (CS_SKIPPED), e.g. gradient hatches.
(defun cs-spec-skip (label reason)
  (cs-spec-put (cs-spec-put (cs-spec-copy label reason) "kind" "skip") "cmd" "")
)

(defun cs-spec-copy (label reason)
  (list
    (cons "kind"    "copy")
    (cons "label"   label)
    (cons "cmd"     "_.COPY")
    (cons "presets" nil)
    (cons "props"   nil)
    (cons "reason"  reason)
  )
)

(defun cs-spec-get (spec key) (cdr (assoc key spec)))

(defun cs-spec-put (spec key val)
  (if (assoc key spec)
    (subst (cons key val) (assoc key spec) spec)
    (append spec (list (cons key val)))
  )
)

;; INSERT of an Xref (block table record flag 4)
(defun cs-xref-insert-p (ed / blk)
  (and (= (cdr (assoc 0 ed)) "INSERT")
       (setq blk (tblsearch "BLOCK" (cdr (assoc 2 ed))))
       (= (logand (cdr (assoc 70 blk)) 4) 4))
)

(defun cs-thickness-preset (ed)
  (list "THICKNESS" (if (assoc 39 ed) (cdr (assoc 39 ed)) 0.0))
)

(defun cs-map-source (ed / typ flags)
  (setq typ (cdr (assoc 0 ed)))
  (cond
    ((= typ "LINE")
     (cs-spec-command "LINE" "_.LINE" (list (cs-thickness-preset ed)) '("Thickness")))
    ((= typ "ARC")
     (cs-spec-command "ARC" "_.ARC" (list (cs-thickness-preset ed)) '("Thickness")))
    ((= typ "CIRCLE")
     (cs-spec-command "CIRCLE" "_.CIRCLE" (list (cs-thickness-preset ed)) '("Thickness")))
    ((= typ "POINT")
     (cs-spec-command "POINT" "_.POINT" (list (cs-thickness-preset ed)) '("Thickness")))
    ((= typ "ELLIPSE")                    ; PELLIPSE=1 draws a POLYLINE
     (cs-spec-put (cs-spec-command "ELLIPSE" "_.ELLIPSE" nil nil)
       "types" '("ELLIPSE" "POLYLINE")))
    ((= typ "SPLINE")
     (cs-spec-command "SPLINE" "_.SPLINE" nil nil))
    ((= typ "XLINE")
     (cs-spec-command "XLINE" "_.XLINE" nil nil))
    ((= typ "RAY")
     (cs-spec-command "RAY" "_.RAY" nil nil))
    ((= typ "LWPOLYLINE")
     (setq flags (cdr (assoc 70 ed)))
     (cs-spec-put
     (cs-spec-command "LWPOLYLINE" "_.PLINE"
       (list
         (list "PLINEWID" (if (assoc 43 ed) (cdr (assoc 43 ed)) 0.0))
         (list "PLINEGEN" (if (= (logand flags 128) 128) 1 0))
         (cs-thickness-preset ed)
       )
       '("ConstantWidth" "Elevation" "Thickness" "LinetypeGeneration"))
     "types" '("LWPOLYLINE" "POLYLINE")))   ; PLINETYPE 0 draws a POLYLINE
    ((= typ "POLYLINE")
     (setq flags (cdr (assoc 70 ed)))
     (cond
       ((= (logand flags 8) 8)
        (cs-spec-command "3D POLYLINE" "_.3DPOLY" nil nil))
       ((/= (logand flags 80) 0)          ; 16 polygon mesh, 64 polyface mesh
        (cs-spec-copy "MESH" "mesh"))
       (T                                 ; old-style 2D polyline -> PLINE
        (cs-spec-put
        (cs-spec-command "2D POLYLINE" "_.PLINE"
          (list
            (list "PLINEWID" (if (assoc 40 ed) (cdr (assoc 40 ed)) 0.0))
            (list "PLINEGEN" (if (= (logand flags 128) 128) 1 0))
            (cs-thickness-preset ed)
          )
          '("Elevation" "Thickness" "LinetypeGeneration"))
        "types" '("LWPOLYLINE" "POLYLINE")))
     ))
    ((cs-xref-insert-p ed)
     (cs-spec-copy "XREF" "xref"))
    ((= typ "TEXT")
     (cs-spec-put
       (cs-spec-command "TEXT" "_.TEXT"
         (list (list "TEXTSTYLE" (cdr (assoc 7 ed)))
               (list "TEXTSIZE"  (cdr (assoc 40 ed))))
         (cs-text-props ed))
       "run" 'cs-run-text))
    ((= typ "MTEXT")
     (cs-spec-put
       (cs-spec-command "MTEXT" "_.MTEXT"
         (list (list "TEXTSTYLE" (cdr (assoc 7 ed)))
               (list "TEXTSIZE"  (cdr (assoc 40 ed))))
         '("StyleName" "Height" "Rotation" "AttachmentPoint" "LineSpacingFactor"
           "LineSpacingStyle" "DrawingDirection"))
       "post" '(cs-copy-mtext-bg)))
    ((and (= typ "INSERT")
          (not (cs-insertable-name-p (cs-block-name (vlax-ename->vla-object (cdr (assoc -1 ed))) ed))))
     (cs-spec-copy "BLOCK" "anonymous"))
    ((= typ "INSERT")
     (if (cs-insert-block-p ed)
       (cs-spec-put
         (cs-spec-put
           (cs-spec-command "BLOCK" "_.-INSERT"
             (list (list "ATTREQ" 1) (list "ATTDIA" 0))
             '("XScaleFactor" "YScaleFactor" "ZScaleFactor" "Rotation"))
           "run" 'cs-run-insert)
         "post" '(cs-copy-dyn-props cs-match-attribs))
       (cs-spec-copy "MINSERT" "minsert")))
    ((member typ '("DIMENSION" "ARC_DIMENSION" "LARGE_RADIAL_DIMENSION"))
     (cs-spec-put
       (cs-spec-put
         (cs-spec-command "DIMENSION" (cs-dim-command ed) nil '("StyleName"))
         "types" '("DIMENSION" "ARC_DIMENSION" "LARGE_RADIAL_DIMENSION"))
       "post" '(cs-copy-dim-overrides)))
    ((= typ "LEADER")
     (cs-spec-put
       (cs-spec-command "LEADER" "_.LEADER" nil '("StyleName"))
       "post" '(cs-copy-dim-overrides)))
    ((= typ "MULTILEADER")
     (cs-spec-command "MULTILEADER" "_.MLEADER"
       (if (cs-mleader-style ed) (list (list "CMLEADERSTYLE" (cs-mleader-style ed))))
       *cs-mleader-props*))
    ((and (= typ "HATCH") (cs-gradient-hatch-p ed))
     (cs-spec-skip "GRADIENT HATCH" "gradient"))
    ((= typ "HATCH")
     (cs-spec-put
       (cs-spec-command "HATCH" "_.-HATCH" (cs-hatch-presets ed)
         '("PatternScale" "PatternAngle" "PatternSpace" "PatternDouble"
           "ISOPenWidth" "Origin" "BackgroundColor"))
       "post" '(cs-hatch-pattern cs-hatch-evaluate)))
    ((= typ "ACAD_TABLE")                 ; Direction: rotation from the source
     (cs-spec-put
       (cs-spec-command "TABLE" "" nil '("FlowDirection" "Direction"))
       "run" 'cs-run-table))
    ((= typ "WIPEOUT")
     (cs-spec-command "WIPEOUT" "_.WIPEOUT" nil nil))
    ((member typ *cs-planned-types*)
     (cs-spec-copy typ "planned"))
    (T
     (cs-spec-copy typ "unsupported"))
  )
)

(princ)
