;;; ==========================================================================
;;; FloorModel/src/fm_layers.lsp - Layer map (<dwg>_layers.csv) and FMLAYERS
;;; ==========================================================================
;;; The map names layers without their "XREF|" prefix (plan item 35):
;;;   Layer,Role
;;;   A-WALL,wall
;;;   S-COLS,column
;;; Only mapped layers are written. Roles are FloorModel's role names.

;; Path of the map next to the DWG, or nil for a drawing never saved
(defun fm-layer-map-path ()
  (if (= (getvar "DWGTITLED") 1)
    (strcat (getvar "DWGPREFIX") (vl-filename-base (getvar "DWGNAME")) "_layers.csv")
    nil
  )
)

;; Canonical role name for text r (case-insensitive), or nil
(defun fm-role-name (r / found)
  (foreach x *fm-roles*
    (if (and (null found) (= (type r) 'STR) (= (strcase x) (strcase (vl-string-trim " " r)))) (setq found x))
  )
  found
)

;; Read the map: ((LAYER . role) ...) with upper-case layer keys, or nil
(defun fm-layer-map-load (/ path fp line cols role out bad)
  (setq path (fm-layer-map-path)
        *fm-layermap-bad* nil)
  (if (and path (findfile path) (setq fp (open path "r")))
    (progn
      (while (setq line (read-line fp))
        (setq line (vl-string-trim " \t\r\n" line))
        (if (and (/= line "") (/= (substr line 1 1) "#"))
          (progn
            (setq cols (ct-rtypes-split line))
            (cond
              ((and (cadr cols) (= (strcase (cadr cols)) "ROLE")) nil) ; header
              ((or (null (cadr cols)) (= (cadr cols) "")) nil)
              ((setq role (fm-role-name (cadr cols)))
               (if (not (assoc (strcase (car cols)) out))
                 (setq out (cons (cons (strcase (car cols)) role) out))))
              (T (setq bad (cons (car cols) bad)))
            )
          )
        )
      )
      (close fp)
      (setq *fm-layermap-bad* (reverse bad))
      (if bad
        (fm-log-event "WARN" "LAYERMAP_BAD_ROLE" (list (cons "layers" (reverse bad)) (cons "path" path))))
      (reverse out)
    )
    nil
  )
)

;; Write rows ((name role) ...) (role nil = not mapped). Returns T on success.
(defun fm-layer-map-save (path rows / fp)
  (if (setq fp (open path "w"))
    (progn
      (write-line "Layer,Role" fp)
      (foreach r (vl-sort (vl-remove-if-not '(lambda (r) (nth 1 r)) rows)
                          '(lambda (a b) (< (strcase (car a)) (strcase (car b)))))
        (write-line (strcat (ct-csv-escape (car r)) "," (nth 1 r)) fp)
      )
      (close fp)
      T
    )
    nil
  )
)

;; --------------------------------------------------------------------------
;; FMLAYERS
;; Dialog rows *fm-lay-rows*: (name count origins role), name without prefix
;; --------------------------------------------------------------------------

;; Walk callback: count one object per layer (name without prefix) and its origin
(defun fm-count-ent (e lay m origin / key cur o)
  (setq key (strcase (fm-strip-xref lay))
        o   (if origin origin "(drawing)")
        cur (assoc key *fm-lay-count*))
  (if cur
    (setq *fm-lay-count*
      (subst (list key (nth 1 cur) (1+ (nth 2 cur)) (if (member o (nth 3 cur)) (nth 3 cur) (append (nth 3 cur) (list o))))
             cur *fm-lay-count*))
    (setq *fm-lay-count* (cons (list key (fm-strip-xref lay) 1 (list o)) *fm-lay-count*))
  )
)

;; Upper-case names of the tools' own layers: FM-FLOOR, FM-ROLE and the
;; layers holding room boundaries and room tags
(defun fm-tool-layers (/ out ss i lay)
  (setq out (list (strcase *fm-floor-layer*) (strcase *fm-role-layer*)))
  (foreach app (cons "BNDRYTAGS_DATA" (mapcar 'car *fm-tag-apps*))
    (setq ss (ssget "_X" (list (list -3 (list app))))
          i  0)
    (if ss
      (repeat (sslength ss)
        (setq lay (strcase (cdr (assoc 8 (entget (ssname ss i)))))
              i   (1+ i))
        (if (not (member lay out)) (setq out (cons lay out)))
      )
    )
  )
  out
)

(defun fm-lay-row-text (r / xr)
  (setq xr (vl-remove "(drawing)" (nth 2 r)))
  (strcat (nth 0 r) " (" (itoa (nth 1 r)) ")"
          (if xr (strcat " [" (fm-join xr ", ") "]") "")
          (if (and (nth 3 r) (> (length xr) 1)) "  !" "")
          (if (nth 3 r) (strcat "  ->  " (nth 3 r)) ""))
)

(defun fm-join (lst sep / out)
  (foreach s lst (setq out (if out (strcat out sep s) s)))
  (if out out "")
)

;; Indexes of a multiple_select list value ("0 3 4" -> (0 3 4))
(defun fm-sel-indexes (val)
  (if (and val (/= val "")) (read (strcat "(" val ")")) nil)
)

(defun fm-lay-refill ()
  (ct-dlg-fill-list "layers" (mapcar 'fm-lay-row-text *fm-lay-rows*))
  (if *fm-lay-sel* (set_tile "layers" *fm-lay-sel*))
)

(defun fm-lay-on-select (val / idx r)
  (setq *fm-lay-sel* val
        idx         (car (fm-sel-indexes val)))
  ;; the popup goes back to "(choose role)" so any pick fires its action,
  ;; even the role the first selected layer already has
  (set_tile "role" "0")
  (set_tile "info" (strcat (itoa (length (fm-sel-indexes val))) " layer(s) selected"
                           (if (and idx (setq r (nth idx *fm-lay-rows*)))
                             (strcat "; first: " (nth 0 r) " = " (if (nth 3 r) (nth 3 r) "(none)"))
                             "")
                           "."))
)

(defun fm-lay-on-role (val / idxs role i)
  (setq idxs (fm-sel-indexes *fm-lay-sel*)
        role (if (<= (atoi val) 1) nil (nth (- (atoi val) 2) *fm-roles*))
        i    -1)
  (if (and idxs (/= val "0"))
    (progn
      (setq *fm-lay-rows*
        (mapcar '(lambda (r) (setq i (1+ i)) (if (member i idxs) (list (nth 0 r) (nth 1 r) (nth 2 r) role) r))
                *fm-lay-rows*))
      (fm-lay-refill)
      (set_tile "info" (strcat (itoa (length idxs)) " layer(s) set to " (if role role "(none)") "."))
    )
    (set_tile "info" "Select layers in the list first.")
  )
)

;; FMLAYERS body. Returns "saved", "cancelled" or "no_path".
(defun fm-layers-run (/ path map skip rows dclPath dclId rc dup n)
  (setq path (fm-layer-map-path))
  (if (null path)
    (progn (princ "\nSave the drawing first: the layer map is stored next to the DWG.") "no_path")
    (progn
      (setq map  (fm-layer-map-load)
            skip (fm-tool-layers)
            *fm-lay-count* nil)
      (princ "\nCounting objects per layer (drawing and xrefs)...")
      (fm-walk-model 'fm-count-ent skip)
      ;; rows: layers with objects, plus mapped layers with none
      (foreach c *fm-lay-count*
        (setq rows (cons (list (nth 1 c) (nth 2 c) (nth 3 c) (cdr (assoc (nth 0 c) map))) rows)))
      (foreach m map
        (if (not (assoc (car m) *fm-lay-count*))
          (setq rows (cons (list (car m) 0 nil (cdr m)) rows))))
      (setq *fm-lay-rows* (vl-sort rows '(lambda (a b) (< (strcase (car a)) (strcase (car b)))))
            *fm-lay-sel*  nil
            *fm-lay-count* nil)
      (setq dclPath (strcat *fm-root-dir* "src/fm_layers.dcl")
            dclId   (load_dialog dclPath)
            *fm-dlg-id* dclId)
      (if (not (new_dialog "fmlayers_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *fm-dlg-id* nil rc 0)
          (fm-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not open the FloorModel Layer Map dialog.")
        )
        (progn
          (set_tile "path" (strcat "Map file: " path))
          (ct-dlg-fill-list "role" (append '("(choose role)" "(none)") *fm-roles*))
          (set_tile "role" "0")
          (fm-lay-refill)
          (set_tile "info" "\"!\" = a mapped layer that comes from more than one xref.")
          (action_tile "layers" "(fm-lay-on-select $value)")
          (action_tile "role" "(fm-lay-on-role $value)")
          (action_tile "accept" "(done_dialog 1)")
          (action_tile "cancel" "(done_dialog 0)")
          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *fm-dlg-id* nil)
        )
      )
      (setq rows          (mapcar '(lambda (r) (list (nth 0 r) (nth 3 r) (nth 2 r))) *fm-lay-rows*)
            *fm-lay-rows* nil
            *fm-lay-sel*  nil)
      (if (= rc 1)
        (progn
          (setq n   (length (vl-remove-if-not '(lambda (r) (nth 1 r)) rows))
                dup (vl-remove-if-not '(lambda (r) (and (nth 1 r) (> (length (vl-remove "(drawing)" (nth 2 r))) 1))) rows))
          (if (fm-layer-map-save path rows)
            (progn
              (princ (strcat "\nLayer map saved: " (itoa n) " mapped layer(s) -> " path))
              (if dup
                (princ (strcat "\nWarning: these mapped layers come from more than one xref and get one role: "
                               (fm-join (mapcar 'car dup) ", "))))
              (fm-log-event "INFO" "LAYERMAP_SAVED"
                (list (cons "path" path) (cons "mapped" n) (cons "layers_listed" (length rows))
                      (cons "multi_xref" (mapcar 'car dup))))
              "saved"
            )
            (progn
              (princ (strcat "\nError: could not write " path " (open in Excel?)."))
              (fm-log-event "ERROR" "LAYERMAP_SAVE_FAILED" (list (cons "path" path)))
              "save_failed"
            )
          )
        )
        "cancelled"
      )
    )
  )
)

(princ)
