;;; ==========================================================================
;;; common/ct_rtypes.lsp - Fixed room-type list (common/room_types.csv) (shared, ct- namespace)
;;; ==========================================================================
;;; room_types.csv: one "Type,Category" row per room type, a header row, blank
;;; lines and lines starting with # are skipped. It is read on every dialog
;;; open, so edits made in Excel apply without reloading the tools.
;;; rows below = list of (type . category) in file order.

;; Path of the list next to the shared runtime, or nil before common/ loaded
(defun ct-rtypes-path ()
  (if *ct-root-dir* (strcat *ct-root-dir* "room_types.csv"))
)

;; Split a CSV line on commas (types and categories never contain commas);
;; a line with no comma is split on ";" (Excel on a ";" list-separator locale)
(defun ct-rtypes-split (line / sep pos out)
  (setq sep (if (vl-string-search "," line) "," ";"))
  (while (setq pos (vl-string-search sep line))
    (setq out  (cons (vl-string-trim " \t\"" (substr line 1 pos)) out)
          line (substr line (+ pos 2))))
  (reverse (cons (vl-string-trim " \t\"" line) out))
)

;; Read the list. Returns rows, or nil when the file is missing or empty.
;; The header is the row whose category column is "Category" (so an Excel
;; byte-order mark in front of "Type" doesn't matter); a repeated type
;; (case-insensitive) keeps its first row.
(defun ct-rtypes-load (/ path fp line cols rows seen)
  (setq path (ct-rtypes-path))
  (if (and path (findfile path) (setq fp (open path "r")))
    (progn
      (while (setq line (read-line fp))
        (setq line (vl-string-trim " \t\r\n" line))
        (if (and (/= line "") (/= (substr line 1 1) "#"))
          (progn
            (setq cols (ct-rtypes-split line))
            (if (and (/= (car cols) "")
                     (not (and (cadr cols) (= (strcase (cadr cols)) "CATEGORY")))
                     (not (member (strcase (car cols)) seen)))
              (setq seen (cons (strcase (car cols)) seen)
                    rows (cons (cons (car cols) (if (cadr cols) (cadr cols) "")) rows))
            )
          )
        )
      )
      (close fp)
      (reverse rows)
    )
    nil
  )
)

;; Row (type . category) for rtype (case-insensitive), or nil
(defun ct-rtype-row (rtype rows / up found)
  (if (= (type rtype) 'STR)
    (progn
      (setq up (strcase rtype))
      (foreach r rows
        (if (and (null found) (= (strcase (car r)) up)) (setq found r))
      )
    )
  )
  found
)

;; Category of rtype, or nil when it isn't on the list
(defun ct-rtype-category (rtype rows / r)
  (if (setq r (ct-rtype-row rtype rows)) (cdr r))
)

;; T when rtype may be used for a new tag: it is on the list, or the list
;; file is missing (rows nil), so tagging never stops on a lost file
(defun ct-rtype-allowed-p (rtype rows)
  (and (= (type rtype) 'STR) (/= rtype "") (or (null rows) (ct-rtype-row rtype rows)) T)
)

;; Fill a Room Type popup_list tile from rows and select current.
;; current is shown first as "<type> (not on list)" when it isn't on the list,
;; or as "(none)" when it is empty or not text (so an edit never changes a
;; type the user didn't pick).
;; Returns the type value of each popup line (read back with ct-dlg-rtype-get).
(defun ct-dlg-rtype-fill (key current rows / vals labels)
  (setq vals   (mapcar 'car rows)
        labels vals)
  (cond
    ((or (/= (type current) 'STR) (= current ""))
     (setq current ""
           vals    (cons "" vals)
           labels  (cons "(none)" labels)))
    ((not (ct-rtype-row current rows))
     (setq vals   (cons current vals)
           labels (cons (strcat current " (not on list)") labels)))
  )
  (ct-dlg-fill-list key labels)
  (set_tile key (itoa (ct-dlg-list-index current vals)))
  vals
)

;; Type selected in a popup filled by ct-dlg-rtype-fill, or "" when it is empty
(defun ct-dlg-rtype-get (key vals / idx)
  (setq idx (atoi (get_tile key)))
  (if (and vals (< idx (length vals))) (nth idx vals) "")
)

(princ)
