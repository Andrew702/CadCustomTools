;;; ==========================================================================
;;; RoomTag/src/rg_edit.lsp - ROOMTAGEDIT: edit one room tag's values in a dialog
;;; ==========================================================================
;;; The tag's ROOMAREA_DATA and its text are rewritten together (ct-update-tag),
;;; so ROOMTAGEXPORT sees the edit. Position, height, layer and the boundary
;;; link are kept. Room type is picked from common/room_types.csv; a type not on
;;; the list is offered as "<type> (not on list)" and kept unless another is picked.
;;; ROOMTAG Update recalculates a tag from its room and overwrites these edits.

;; Constant text that followed the values on the old label, or "".
;; Multi-line: lines other than the name and the "Area:" line.
;; Single-line: what follows the rebuilt name/area part, else what follows
;; the last "m2" (area shown) or the name (area hidden).
(defun rg-edit-old-extra (oldText sep rec / parts pos line out anchor p)
  (if (= sep "\\P")
    (progn
      (setq parts (list) pos 0)
      (while (setq p (vl-string-search "\\P" oldText pos))
        (setq parts (cons (substr oldText (1+ pos) (- p pos)) parts)
              pos   (+ p 2)))
      (setq parts (reverse (cons (substr oldText (1+ pos)) parts)))
      (foreach line (cdr parts)
        (if (not (wcmatch line "Area:*"))
          (setq out (if out (strcat out "\\P" line) line))))
      (if out out "")
    )
    (progn
      ;; the old values rebuilt at any precision 0..6: the rest is the extra
      (setq p 0)
      (while (and rec (<= p 6) (null out))
        (setq anchor (rg-format-label (nth 0 rec) (nth 2 rec) p "" " " (nth 3 rec)))
        (if (= (substr oldText 1 (strlen anchor)) anchor)
          (setq out (vl-string-left-trim " " (substr oldText (1+ (strlen anchor))))))
        (setq p (1+ p)))
      (cond
        (out out)
        ((and rec (nth 3 rec) (setq p (ct-str-last-pos "m2" oldText)))
         (vl-string-left-trim " " (substr oldText (+ p 3))))
        ((and rec (not (nth 3 rec))
              (= (substr oldText 1 (strlen (nth 0 rec))) (nth 0 rec)))
         (vl-string-left-trim " " (substr oldText (1+ (strlen (nth 0 rec))))))
        (T ""))
    )
  )
)

;; Read the dialog into (name rtype area showArea) without validating;
;; an area that doesn't parse comes back as nil.
(defun rg-edit-read (/ aStr)
  (setq aStr (vl-string-trim " \t" (get_tile "area")))
  (list (vl-string-trim " \t" (get_tile "name"))
        (ct-dlg-rtype-get "rtype" *rg-edit-rtypes*)
        (if (ct-valid-number-p aStr) (atof aStr))
        (= (get_tile "show_area") "1"))
)

;; Show the new label
(defun rg-edit-sync (/ rec)
  (setq rec (rg-edit-read))
  (set_tile "preview"
    (if (nth 2 rec)
      (rg-format-label (nth 0 rec) (nth 2 rec) *rg-prec* *rg-edit-extra* " | " (nth 3 rec))
      ""))
)

(defun rg-edit-fail (field value msg)
  (set_tile "error" msg)
  (rg-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Validate; on success store the result in *rg-edit-result*.
;; Returns T when the dialog may close.
(defun rg-edit-accept (/ rec)
  (set_tile "error" "")
  (setq rec (rg-edit-read))
  (cond
    ((= (nth 0 rec) "")
     (rg-edit-fail "name" "" "Room name can't be empty."))
    ((or (null (nth 2 rec)) (< (nth 2 rec) 0.0))
     (rg-edit-fail "area" (get_tile "area") "Area must be a number >= 0."))
    (T
     (setq *rg-edit-result* rec)
     T)
  )
)

;; Open the dialog for a parsed tag rec (name rtype area showArea).
;; Returns the edited (name rtype area showArea), or nil on Cancel.
(defun rg-edit-dialog (rec / dclPath dclId rc)
  (setq dclPath (strcat *rg-root-dir* "src/rg_edit.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rg-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      nil
    )
    (progn
      (setq dclId            (load_dialog dclPath)
            *rg-edit-dlg-id* dclId
            *rg-edit-result* nil)
      (if (not (new_dialog "roomtagedit_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *rg-edit-dlg-id* nil)
          (rg-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the ROOMTAGEDIT dialog.")
          nil
        )
        (progn
          (set_tile "bndry"     (if *rg-edit-bndry* (cdr *rg-edit-bndry*) ""))
          (set_tile "name"      (nth 0 rec))
          (setq *rg-edit-rtypes* (ct-dlg-rtype-fill "rtype" (nth 1 rec) (ct-rtypes-load)))
          (set_tile "area"      (ct-num-str (nth 2 rec)))
          (set_tile "show_area" (if (nth 3 rec) "1" "0"))
          (rg-edit-sync)
          (foreach k '("name" "area" "show_area")
            (action_tile k "(rg-edit-sync)"))
          (action_tile "accept" "(if (rg-edit-accept) (done_dialog 1))")
          (action_tile "cancel" "(done_dialog 0)")
          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *rg-edit-dlg-id* nil)
          (if (= rc 1) *rg-edit-result* nil)
        )
      )
    )
  )
)

;; Edit one tag. Returns T when it was rewritten, nil on Cancel or failure.
(defun rg-edit-tag (ent / ed oldXdApp rec oldText oldLayer sep extra vals labelStr ok)
  (setq ed       (entget ent '("ROOMAREA_DATA"))
        oldXdApp (assoc "ROOMAREA_DATA" (cdr (assoc -3 ed)))
        rec      (rg-parse-xdata (cdr oldXdApp))
        oldText  (vla-get-TextString (vlax-ename->vla-object ent))
        oldLayer (cdr (assoc 8 ed)))
  (if (null rec)
    (progn
      (princ "\nThis tag's ROOMAREA_DATA is unreadable. Nothing changed.")
      (rg-log-event "WARN" "TAG_EDITED"
        (list (cons "tag_handle" (rg-log-handle ent)) (cons "success" (rg-log-bool nil))
              (cons "reason" "bad_xdata")))
      nil
    )
    (progn
      ;; separator from the stored Multi-line flag (a name-only label has no
      ;; \P to guess from); tags without the flag: guessed from the text
      (setq sep            (cond
                             ((= (nth 4 rec) "1") "\\P")
                             ((= (nth 4 rec) "0") " ")
                             ((vl-string-search "\\P" oldText) "\\P")
                             (T " "))
            extra          (rg-edit-old-extra oldText sep rec)
            *rg-edit-extra* extra)
      ;; the linked boundary is highlighted and described while the dialog is open
      (setq *rg-edit-bndry* (ct-bndry-edit-begin ent *rg-factor* *rg-prec*)
            vals            (rg-edit-dialog rec))
      (ct-bndry-edit-end *rg-edit-bndry*)
      (setq *rg-edit-bndry* nil)
      (if vals
        (progn
          (setq labelStr (rg-format-label (nth 0 vals) (nth 2 vals) *rg-prec* extra sep (nth 3 vals)))
          (ct-undo-begin)
          (setq ok (ct-update-tag ent
                     (rg-build-xdata-app (nth 0 vals) (nth 1 vals) (nth 2 vals) (nth 3 vals) (= sep "\\P"))
                     labelStr oldLayer))
          ;; a partial write (e.g. locked layer) is put back as it was
          (if (and (not ok) (entget ent))
            (rg-undo-update (list "update" ent oldText oldXdApp oldLayer nil nil)))
          (ct-undo-end)
          (if ok
            (princ (strcat "\nEdited: " (rg-tag-status (nth 0 vals) (nth 2 vals))))
            (princ "\nCould not edit the tag (locked layer?). Nothing changed."))
          (rg-log-event (if ok "INFO" "ERROR") "TAG_EDITED"
            (list (cons "tag_handle"    (rg-log-handle ent))
                  (cons "old_name"      (nth 0 rec))
                  (cons "new_name"      (nth 0 vals))
                  (cons "rtype"         (nth 1 vals))
                  (cons "old_area_m2"   (float (nth 2 rec)))
                  (cons "area_m2"       (float (nth 2 vals)))
                  (cons "old_show_area" (rg-log-bool (nth 3 rec)))
                  (cons "show_area"     (rg-log-bool (nth 3 vals)))
                  (cons "success"       (rg-log-bool ok))
                  (cons "label"         labelStr)))
          ok
        )
        nil
      )
    )
  )
)

(princ)
