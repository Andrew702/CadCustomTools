;;; ==========================================================================
;;; src/rt_edit.lsp - HVACEDIT: edit one HVAC room tag's values in a dialog
;;; ==========================================================================
;;; The tag's ROOMTAG_DATA and its text are rewritten together (ct-update-tag),
;;; so HVACROOMEXPORT and ChwNet see the edit. Position, height, layer, the
;;; 1005 sprinkler link and the walls block are kept. HVACROOM Update and
;;; HVACAPPEND recalculate a tag from its room and overwrite these edits.

;; Pipe popup: index 0 = Auto (from GPM), 1 = None, 2.. = table sizes
(defun rt-edit-pipe-items (unit)
  (append (list "Auto (from GPM)" "None") (ct-pipe-size-labels unit))
)

(defun rt-edit-unit () (if (= (get_tile "u_inch") "1") "inch" "mm"))

;; Last occurrence of pat in s (0-based), or nil
(defun rt-edit-last-pos (pat s / pos nxt)
  (setq nxt (vl-string-search pat s))
  (while nxt
    (setq pos nxt
          nxt (vl-string-search pat s (1+ pos))))
  pos
)

;; Constant text that followed the values on the old label, or "".
;; Multi-line: lines other than the name, "Area:" and "CHW:" lines.
;; Single-line: what follows the last value part (pipe size, " gpm" or "m2").
(defun rt-edit-old-extra (oldText sep xd / parts pos line out anchor p)
  (if (= sep "\\P")
    (progn
      (setq parts (list) pos 0)
      (while (setq p (vl-string-search "\\P" oldText pos))
        (setq parts (cons (substr oldText (1+ pos) (- p pos)) parts)
              pos   (+ p 2)))
      (setq parts (reverse (cons (substr oldText (1+ pos)) parts)))
      (foreach line (cdr parts)
        (if (not (or (wcmatch line "Area:*") (wcmatch line "CHW:*")))
          (setq out (if out (strcat out "\\P" line) line))))
      (if out out "")
    )
    (progn
      ;; the old values rebuilt at any precision 0..6: the rest is the extra
      (setq p 0)
      (while (and (<= p 6) (null out))
        (setq anchor (rt-format-label
                       (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) "")
                       (if (numberp (cdr (nth 2 xd))) (cdr (nth 2 xd)) 0.0)
                       p "" " "
                       (and (nth 3 xd) (= (cdr (nth 3 xd)) 1))
                       (if (numberp (cdr (nth 4 xd))) (cdr (nth 4 xd)) 0.0)
                       (if (nth 7 xd) (cdr (nth 7 xd))) nil))
        (if (= (substr oldText 1 (strlen anchor)) anchor)
          (setq out (vl-string-left-trim " " (substr oldText (1+ (strlen anchor))))))
        (setq p (1+ p)))
      (if out (setq anchor nil))
      (setq anchor (cond
                     ((null anchor) nil)
                     ((and (nth 7 xd) (/= (cdr (nth 7 xd)) "")) (cdr (nth 7 xd)))
                     ((and (nth 3 xd) (= (cdr (nth 3 xd)) 1)) " gpm")
                     (T "m2")))
      (cond
        (out out)
        ((setq p (rt-edit-last-pos anchor oldText))
         (vl-string-left-trim " " (substr oldText (+ p (strlen anchor) 1))))
        (T ""))
    )
  )
)

;; Number as text without rounding it (up to 8 decimals, trailing zeros trimmed)
(defun rt-edit-num (x / s)
  (setq s (rtos (float x) 2 8))
  (if (vl-string-search "." s)
    (setq s (vl-string-right-trim "." (vl-string-right-trim "0" s))))
  (cond ((= s "") "0") ((= (substr s 1 1) ".") (strcat "0" s)) (T s))
)

;; Read the dialog into (name rtype area chwEn ton gpm pipeStr) without
;; validating; numbers that don't parse come back as nil.
(defun rt-edit-read (/ chwEn aStr tStr gStr area ton gpm idx pipeStr)
  (setq chwEn (= (get_tile "chw_en") "1")
        aStr  (vl-string-trim " \t" (get_tile "area"))
        tStr  (vl-string-trim " \t" (get_tile "ton_factor"))
        gStr  (vl-string-trim " \t" (get_tile "gpm"))
        area  (if (ct-valid-number-p aStr) (atof aStr))
        ton   (if (ct-valid-number-p tStr) (atof tStr)))
  (setq gpm (cond
              ((not chwEn) 0.0)
              ((= (get_tile "recompute") "1")
               (if (and area ton (> ton 0.0)) (rt-calc-chw area ton *rt-prec*)))
              ((ct-valid-number-p gStr) (atof gStr))))
  (setq idx     (atoi (get_tile "pipe"))
        pipeStr (cond
                  ((not chwEn) nil)
                  ((= idx 1) nil)
                  ((= idx 0) (if gpm (ct-pipe-size gpm *rt-pipe-min-idx* (rt-edit-unit))))
                  (T (nth (- idx 2) (ct-pipe-size-labels (rt-edit-unit))))))
  (list (vl-string-trim " \t" (get_tile "name"))
        (vl-string-trim " \t" (get_tile "rtype"))
        area chwEn ton gpm pipeStr)
)

;; Grey out what doesn't apply, show the recomputed GPM and the new label
(defun rt-edit-sync (/ chwEn rec v)
  (setq chwEn (= (get_tile "chw_en") "1"))
  (mode_tile "ton_factor" (if chwEn 0 1))
  (mode_tile "recompute"  (if chwEn 0 1))
  (mode_tile "gpm"        (if (and chwEn (/= (get_tile "recompute") "1")) 0 1))
  (mode_tile "pipe"       (if chwEn 0 1))
  (mode_tile "u_mm"       (if chwEn 0 1))
  (mode_tile "u_inch"     (if chwEn 0 1))
  (setq rec (rt-edit-read))
  (if (and chwEn (= (get_tile "recompute") "1") (setq v (nth 5 rec)))
    (set_tile "gpm" (rtos v 2 *rt-prec*)))
  (set_tile "preview"
    (if (nth 2 rec)
      (rt-format-label (nth 0 rec) (nth 2 rec) *rt-prec* *rt-edit-extra* " | " chwEn
                       (if (nth 5 rec) (nth 5 rec) 0.0) (nth 6 rec) T)
      ""))
)

(defun rt-edit-on-unit (/ idx)
  (setq idx (get_tile "pipe"))
  (ct-dlg-fill-list "pipe" (rt-edit-pipe-items (rt-edit-unit)))
  (set_tile "pipe" idx)
  (rt-edit-sync)
)

(defun rt-edit-fail (field value msg)
  (set_tile "error" msg)
  (rt-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Validate; on success store the result in *rt-edit-result* and remember the
;; recompute toggle. Returns T when the dialog may close.
(defun rt-edit-accept (/ rec)
  (set_tile "error" "")
  (setq rec (rt-edit-read))
  (cond
    ((= (nth 0 rec) "")
     (rt-edit-fail "name" "" "Room name can't be empty."))
    ((or (null (nth 2 rec)) (< (nth 2 rec) 0.0))
     (rt-edit-fail "area" (get_tile "area") "Area must be a number >= 0."))
    ((and (nth 3 rec) (or (null (nth 4 rec)) (<= (nth 4 rec) 0.0)))
     (rt-edit-fail "ton_factor" (get_tile "ton_factor") "Ton factor must be a number > 0."))
    ((and (nth 3 rec) (or (null (nth 5 rec)) (< (nth 5 rec) 0.0)))
     (rt-edit-fail "gpm" (get_tile "gpm") "CHW flow must be a number >= 0."))
    (T
     (setq *rt-edit-recompute* (get_tile "recompute")
           *rt-edit-result*    rec)
     T)
  )
)

;; Open the dialog for a tag's XDATA items xd. Returns the edited values
;; (name rtype area chwEn ton gpm pipeStr), or nil on Cancel.
(defun rt-edit-dialog (xd / dclPath dclId chwEn gpm pipeOld unit items idx rc)
  (setq dclPath (strcat *rt-root-dir* "src/rt_edit.dcl"))
  (if (not (findfile dclPath))
    (progn
      (rt-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      nil
    )
    (progn
      (setq dclId            (load_dialog dclPath)
            *rt-edit-dlg-id* dclId
            *rt-edit-result* nil)
      (if (not (new_dialog "hvacedit_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *rt-edit-dlg-id* nil)
          (rt-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the HVACEDIT dialog.")
          nil
        )
        (progn
          (setq chwEn   (and (nth 3 xd) (= (cdr (nth 3 xd)) 1))
                gpm     (if (and chwEn (numberp (cdr (nth 4 xd)))) (cdr (nth 4 xd)) 0.0)
                pipeOld (if (and (nth 7 xd) (= (type (cdr (nth 7 xd))) 'STR)) (cdr (nth 7 xd)) "")
                unit    (cond ((wcmatch pipeOld "*mm") "mm")
                              ((/= pipeOld "") "inch")
                              (T *rt-pipe-unit*))
                items   (rt-edit-pipe-items unit)
                ;; Auto when the stored size is what the GPM gives (or there
                ;; is none on a CHW tag), None when the tag had no size,
                ;; else the stored size as a fixed choice
                idx     (cond
                          ((and chwEn (= pipeOld "")
                                (or (null (nth 6 xd)) (= (cdr (nth 6 xd)) 0))) 1)
                          ((= pipeOld "") 0)
                          ((= pipeOld (ct-pipe-size gpm *rt-pipe-min-idx* unit)) 0)
                          ((member pipeOld (cddr items))
                           (+ 2 (- (length (cddr items)) (length (member pipeOld (cddr items))))))
                          (T 0)))
          (set_tile "name"  (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) ""))
          (set_tile "rtype" (if (= (type (cdr (nth 1 xd))) 'STR) (cdr (nth 1 xd)) ""))
          (set_tile "area"  (if (numberp (cdr (nth 2 xd))) (rt-edit-num (cdr (nth 2 xd))) "0"))
          (set_tile "chw_en" (if chwEn "1" "0"))
          (set_tile "ton_factor"
            (rtos (if (and (nth 5 xd) (numberp (cdr (nth 5 xd))) (> (cdr (nth 5 xd)) 0.0))
                    (cdr (nth 5 xd)) *rt-ton-factor*) 2 4))
          (set_tile "recompute" *rt-edit-recompute*)
          (set_tile "gpm" (rt-edit-num gpm))
          (set_tile (if (= unit "inch") "u_inch" "u_mm") "1")
          (ct-dlg-fill-list "pipe" items)
          (set_tile "pipe" (itoa idx))
          (rt-edit-sync)

          (foreach k '("name" "area" "chw_en" "ton_factor" "recompute" "gpm" "pipe")
            (action_tile k "(rt-edit-sync)"))
          (action_tile "u_mm"   "(rt-edit-on-unit)")
          (action_tile "u_inch" "(rt-edit-on-unit)")
          (action_tile "accept" "(if (rt-edit-accept) (done_dialog 1))")
          (action_tile "cancel" "(done_dialog 0)")

          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *rt-edit-dlg-id* nil)
          (if (= rc 1) *rt-edit-result* nil)
        )
      )
    )
  )
)

;; Edit one tag. Returns T when it was rewritten, nil on Cancel or failure.
(defun rt-edit-tag (ent / ed oldXdApp xd oldText oldLayer sep extra vals linkH walls
                          labelStr ok chwEn)
  (setq ed       (entget ent '("ROOMTAG_DATA"))
        oldXdApp (assoc "ROOMTAG_DATA" (cdr (assoc -3 ed)))
        xd       (cdr oldXdApp)
        oldText  (vla-get-TextString (vlax-ename->vla-object ent))
        oldLayer (cdr (assoc 8 ed)))
  (setq sep            (if (vl-string-search "\\P" oldText) "\\P" " ")
        extra          (rt-edit-old-extra oldText sep xd)
        *rt-edit-extra* extra)
  (if (setq vals (rt-edit-dialog xd))
    (progn
      (setq chwEn    (nth 3 vals)
            linkH    (cdr (assoc 1005 xd))
            walls    (rt-xdata-walls xd)
            labelStr (rt-format-label (nth 0 vals) (nth 2 vals) *rt-prec* extra sep
                                      chwEn (nth 5 vals) (nth 6 vals) nil))
      (ct-undo-begin)
      (setq ok (ct-update-tag ent
                 (rt-build-xdata-app (nth 0 vals) (nth 1 vals) (nth 2 vals) chwEn
                                     (nth 5 vals) (if chwEn (nth 4 vals) 0.0)
                                     (nth 6 vals) linkH walls)
                 labelStr oldLayer))
      ;; a partial write (e.g. locked layer) is put back as it was
      (if (and (not ok) (entget ent))
        (rt-undo-update (list "update" ent oldText oldXdApp oldLayer nil nil)))
      (ct-undo-end)
      (if ok
        (princ (strcat "\nEdited: " (rt-tag-status (nth 0 vals) (nth 2 vals) chwEn
                                                    (nth 5 vals) (nth 6 vals) nil)))
        (princ "\nCould not edit the tag (locked layer?). Nothing changed."))
      (rt-log-event (if ok "INFO" "ERROR") "TAG_EDITED"
        (list (cons "tag_handle"  (rt-log-handle ent))
              (cons "old_name"    (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) ""))
              (cons "new_name"    (nth 0 vals))
              (cons "rtype"       (nth 1 vals))
              (cons "old_area_m2" (if (numberp (cdr (nth 2 xd))) (float (cdr (nth 2 xd))) nil))
              (cons "area_m2"     (float (nth 2 vals)))
              (cons "chw_en"      (rt-log-bool chwEn))
              (cons "ton_factor"  (float (if chwEn (nth 4 vals) 0.0)))
              (cons "recompute"   (rt-log-bool (= *rt-edit-recompute* "1")))
              (cons "old_chw_gpm" (if (numberp (cdr (nth 4 xd))) (float (cdr (nth 4 xd))) nil))
              (cons "chw_gpm"     (float (nth 5 vals)))
              (cons "pipe_size"   (if (nth 6 vals) (nth 6 vals) ""))
              (cons "link_handle" linkH)
              (cons "walls_kept"  (rt-log-bool walls))
              (cons "success"     (rt-log-bool ok))
              (cons "label"       labelStr)))
      ok
    )
    nil
  )
)

(princ)
