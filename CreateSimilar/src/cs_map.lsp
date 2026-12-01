;;; ==========================================================================
;;; CreateSimilar/src/cs_map.lsp - source entity -> creation spec
;;;
;;; Spec (alist):
;;;   "kind"    "command" (start the draw command) or "copy" (COPY fallback)
;;;   "label"   readable type, e.g. "LWPOLYLINE", "3D POLYLINE"
;;;   "cmd"     command name for "command" specs, e.g. "_.PLINE"
;;;   "presets" type sysvar presets ((name cand1 cand2 ...) ...)
;;;   "props"   VLA properties copied from source after creation
;;;   "reason"  why a "copy" spec falls back (unsupported / planned / xref / mesh)
;;;
;;; Phase 1 handles curves. Types listed in *cs-planned-types* get their own
;;; spec in a later phase; until then they use the COPY fallback.
;;; ==========================================================================

(setq *cs-planned-types*
  '("TEXT" "MTEXT" "INSERT"                                 ; phase 2
    "DIMENSION" "ARC_DIMENSION" "LEADER" "MULTILEADER"      ; phase 3
    "HATCH" "TABLE" "ACAD_TABLE" "WIPEOUT")                 ; phase 4
)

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
    ((= typ "ELLIPSE")
     (cs-spec-command "ELLIPSE" "_.ELLIPSE" nil nil))
    ((= typ "SPLINE")
     (cs-spec-command "SPLINE" "_.SPLINE" nil nil))
    ((= typ "XLINE")
     (cs-spec-command "XLINE" "_.XLINE" nil nil))
    ((= typ "RAY")
     (cs-spec-command "RAY" "_.RAY" nil nil))
    ((= typ "LWPOLYLINE")
     (setq flags (cdr (assoc 70 ed)))
     (cs-spec-command "LWPOLYLINE" "_.PLINE"
       (list
         (list "PLINEWID" (if (assoc 43 ed) (cdr (assoc 43 ed)) 0.0))
         (list "PLINEGEN" (if (= (logand flags 128) 128) 1 0))
         (cs-thickness-preset ed)
       )
       '("ConstantWidth" "Elevation" "Thickness" "LinetypeGeneration")))
    ((= typ "POLYLINE")
     (setq flags (cdr (assoc 70 ed)))
     (cond
       ((= (logand flags 8) 8)
        (cs-spec-command "3D POLYLINE" "_.3DPOLY" nil nil))
       ((/= (logand flags 80) 0)          ; 16 polygon mesh, 64 polyface mesh
        (cs-spec-copy "MESH" "mesh"))
       (T                                 ; old-style 2D polyline -> PLINE
        (cs-spec-command "2D POLYLINE" "_.PLINE"
          (list
            (list "PLINEWID" (if (assoc 40 ed) (cdr (assoc 40 ed)) 0.0))
            (list "PLINEGEN" (if (= (logand flags 128) 128) 1 0))
            (cs-thickness-preset ed)
          )
          '("Elevation" "Thickness" "LinetypeGeneration")))
     ))
    ((cs-xref-insert-p ed)
     (cs-spec-copy "XREF" "xref"))
    ((member typ *cs-planned-types*)
     (cs-spec-copy typ "planned"))
    (T
     (cs-spec-copy typ "unsupported"))
  )
)

(princ)
