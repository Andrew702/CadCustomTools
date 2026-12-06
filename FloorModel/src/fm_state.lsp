;;; ==========================================================================
;;; FloorModel/src/fm_state.lsp - Constants, record helpers and dialog state
;;; ==========================================================================

;; Element roles (plan items 8, 29-41). Order = order in the FMROLE / FMLAYERS lists.
(setq *fm-roles* '("column" "shear wall" "wall" "exterior wall" "core" "stair"
                   "lift" "existing shaft" "beam" "no-shaft zone"))

(setq *fm-units*  '("mm" "cm" "m"))
(setq *fm-plants* '("roof" "basement"))

(setq *fm-floor-layer* "FM-FLOOR"
      *fm-role-layer*  "FM-ROLE")

;; Tag XDATA apps -> tool name, in name/type priority order (plan item 30)
(setq *fm-tag-apps* '(("ROOMTAG_DATA"     . "HvacRoom")
                      ("ROOMAREA_DATA"    . "RoomTag")
                      ("FFSPRINKLER_DATA" . "FireSprinkler")))

;; Space types (upper case) that also become elements (plan, Reading the drawing)
(setq *fm-type-roles* '(("STAIR" . "stair") ("LIFT" . "lift") ("SHAFT" . "existing shaft")))

;; Open dialog id, unloaded by the commands' *error* handlers
(if (not (boundp '*fm-dlg-id*)) (setq *fm-dlg-id* nil))
;; Layer map rows with an unknown role, from the last fm-layer-map-load
(if (not (boundp '*fm-layermap-bad*)) (setq *fm-layermap-bad* nil))
;; JSON file being written, closed by the commands' *error* handlers
(if (not (boundp '*fm-json-fp*)) (setq *fm-json-fp* nil))
(if (not (boundp '*fm-json-tmp*)) (setq *fm-json-tmp* nil))

;; Value of key in an alist record
(defun fm-get (rec key) (cdr (assoc key rec)))

;; Metres per drawing unit, or nil for an unknown unit name
(defun fm-units-factor (u)
  (cond ((= u "mm") 0.001) ((= u "cm") 0.01) ((= u "m") 1.0) (T nil))
)

;; Capitalised word for labels and dialogs ("roof" -> "Roof")
(defun fm-cap (s)
  (if (and (= (type s) 'STR) (> (strlen s) 0))
    (strcat (strcase (substr s 1 1)) (substr s 2))
    ""
  )
)

;; Make layer name (with ACI color) if it doesn't exist. Returns name.
(defun fm-ensure-layer (name color)
  (if (not (tblsearch "LAYER" name))
    (entmake (list '(0 . "LAYER") '(100 . "AcDbSymbolTableRecord") '(100 . "AcDbLayerTableRecord")
                   (cons 2 name) '(70 . 0) (cons 62 color) '(6 . "Continuous")))
  )
  name
)

;; Layer name without the xref prefix ("Arch_L03|A-WALL" -> "A-WALL")
(defun fm-strip-xref (name / pos)
  (setq pos (ct-str-last-pos "|" name))
  (if pos (substr name (+ pos 2)) name)
)

(defun fm-unload-dialog ()
  (if *fm-dlg-id* (progn (unload_dialog *fm-dlg-id*) (setq *fm-dlg-id* nil)))
)

(princ)
