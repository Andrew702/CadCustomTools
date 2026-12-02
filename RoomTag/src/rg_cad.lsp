;;; ==========================================================================
;;; RoomTag/src/rg_cad.lsp - ROOMAREA_DATA XDATA, Label Formatting & Tag Undo
;;; ==========================================================================

;; Shared helpers used here live in common/ct_cad.lsp (ct-create-tag-mtext,
;; ct-select-tag, ct-restore-tag, ct-update-tag) and common/ct_math.lsp.

;; Build the ROOMAREA_DATA XDATA app list:
;;   0: (1000 . roomName)  - e.g. "Cafe#1"
;;   1: (1000 . rtype)     - e.g. "Cafe"
;;   2: (1040 . areaM2)    - final adjusted & rounded area (m2), always stored
;;   3: (1070 . showArea)  - 1 = label shows "Area: x m2", 0 = it doesn't
;;   4: (1070 . multiline) - 1 = label parts on separate lines ("\\P"), 0 = one line
(defun rg-build-xdata-app (roomName rtype areaM2 showArea multiline)
  (list "ROOMAREA_DATA"
    (cons 1000 roomName)
    (cons 1000 rtype)
    (cons 1040 (float areaM2))
    (cons 1070 (if showArea 1 0))
    (cons 1070 (if multiline 1 0))
  )
)

;; Parse ROOMAREA_DATA items into (roomName rtype areaM2 showArea multiline),
;; or nil. multiline is "1" / "0", or nil when the item is missing.
(defun rg-parse-xdata (xd)
  (if (and xd (>= (length xd) 3)
           (= (type (cdr (nth 0 xd))) 'STR)
           (numberp (cdr (nth 2 xd))))
    (list (cdr (nth 0 xd))
          (if (= (type (cdr (nth 1 xd))) 'STR) (cdr (nth 1 xd)) "")
          (cdr (nth 2 xd))
          (not (and (nth 3 xd) (= (cdr (nth 3 xd)) 0)))
          (if (and (nth 4 xd) (= (car (nth 4 xd)) 1070))
            (if (= (cdr (nth 4 xd)) 1) "1" "0")))
    nil
  )
)

;; Label text (MTEXT and dialog preview):
;;   roomName [sep "Area: x m2"] [sep extra]
;;   sep: "\\P" multi-line MTEXT, " " single-line, " | " dialog preview
(defun rg-format-label (roomName areaM2 prec extra sep showArea / out)
  (setq out roomName)
  (if showArea
    (setq out (strcat out sep "Area: " (rtos areaM2 2 prec) "m2"))
  )
  (if (and extra (/= extra ""))
    (setq out (strcat out sep extra))
  )
  out
)

;; Status line text shared by new, updated and edited tags
(defun rg-tag-status (roomName areaM2)
  (strcat roomName " -> " (rtos areaM2 2 *rg-prec*) " m2")
)

;; Prompt with msg for a RoomTag tag (MTEXT with ROOMAREA_DATA). ename or nil.
(defun rg-select-room-tag (msg)
  (ct-select-tag msg "ROOMAREA_DATA" nil "\nThat is not a RoomTag room tag." nil)
)

;; Restore a tag from an undo record
;;   ("update" ent oldText oldXdApp oldLayer numBefore renamed)
;; Returns T on success. The counter goes back as soon as the XDATA is
;; restored; the caller keeps the record on failure so Undo can be retried.
(defun rg-undo-update (rec / res)
  (setq res (ct-restore-tag (nth 1 rec) (nth 2 rec) (nth 3 rec) (nth 4 rec)))
  (if (and res (nth 6 rec))
    (progn
      (setq *rg-num* (nth 5 rec))
      (rg-set-count *rg-rtype* (max 0 (1- *rg-num*)))
    )
  )
  (eq res T)
)

(princ)
