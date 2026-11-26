;;; ==========================================================================
;;; common/ct_dialog.lsp - Dialog helpers that touch no tool globals (shared, ct- namespace)
;;; ==========================================================================

;; Helper: find 0-based index of item in string list (case-insensitive), default 0
(defun ct-dlg-list-index (target lst / idx found targetUp)
  (setq idx      0
        found    nil
        targetUp (strcase target)
  )
  (while (and lst (not found))
    (if (= (strcase (car lst)) targetUp)
      (setq found idx)
      (setq idx (1+ idx)
            lst (cdr lst)
      )
    )
  )
  (if found found 0)
)

;; Helper: populate a DCL popup_list tile with a list of strings
(defun ct-dlg-fill-list (key items)
  (start_list key)
  (mapcar 'add_list items)
  (end_list)
)

;; Helper: read currently selected rounding mode from radio buttons
(defun ct-dlg-get-round-mode ()
  (cond
    ((= (get_tile "rnd_up")   "1") "up")
    ((= (get_tile "rnd_down") "1") "down")
    (T "nearest")
  )
)

;; Helper: read currently selected unit preset from radio buttons
(defun ct-dlg-get-preset ()
  (cond
    ((= (get_tile "p_mm") "1") "mm")
    ((= (get_tile "p_cm") "1") "cm")
    ((= (get_tile "p_m")  "1") "m")
    (T "custom")
  )
)

;; Callback: Keep Area Polyline toggle changed
(defun ct-dlg-on-keepbndry-toggle ()
  (mode_tile "bndry_layer" (if (= (get_tile "keepbndry") "1") 0 1))
)

;; Escape backslash, double-quote, and ampersand characters for safe DCL literals.
;; In DCL, a single '&' underlines the next character as a mnemonic, so literal
;; ampersands in labels/layer names must be doubled as '&&'.
(defun ct-dcl-escape (str / i len ch out)
  (setq i   1
        len (strlen str)
        out ""
  )
  (while (<= i len)
    (setq ch (substr str i 1))
    (cond
      ((= ch "\\") (setq out (strcat out "\\\\")))
      ((= ch "\"") (setq out (strcat out "\\\"")))
      ((= ch "&")  (setq out (strcat out "&&")))
      (T           (setq out (strcat out ch)))
    )
    (setq i (1+ i))
  )
  out
)

;; Delete a temporary file (e.g. a generated .dcl) if it exists. Always returns
;; nil so callers can write (setq *pfx-temp-dcl* (ct-delete-temp-file *pfx-temp-dcl*)).
(defun ct-delete-temp-file (path)
  (if (and path (findfile path))
    (vl-file-delete path)
  )
  nil
)

(princ)
