;;; ==========================================================================
;;; src/ff_edit.lsp - FFEDIT: edit one sprinkler tag's values in a dialog
;;; ==========================================================================
;;; The tag's FFSPRINKLER_DATA and its text are rewritten together
;;; (ct-update-tag), so FFEXPORT sees the edit. Position, height, layer and the
;;; boundary link are kept. Hazard works as in FFSPRINKLER: Light / Ordinary /
;;; Extra fix the coverage (18.6 / 12.1 / 9.3 m2), Custom unlocks it and the
;;; pipe schedule. The count is recomputed from area / coverage unless the
;;; Recompute toggle is off (then it is typed); the pipe size follows the
;;; count on the schedule (Auto) or is picked by hand. When the name changes,
;;; the HVAC / RoomTag tag of the same room (through the linked boundary) is
;;; offered the new name too (ct-bndry-rename-tag). FFSPRINKLER on the room or
;;; FFAPPEND recalculate the tag and overwrite these edits.

(setq *ff-edit-hazards* '("Light" "Ordinary" "Extra" "Custom"))

;; Default coverage (m2) of a fixed hazard class, nil for Custom
(defun ff-edit-hazard-cov (haz)
  (cdr (assoc haz '(("Light" . 18.6) ("Ordinary" . 12.1) ("Extra" . 9.3))))
)

(defun ff-edit-unit () (if (= (get_tile "u_inch") "1") "inch" "mm"))

(defun ff-edit-hazard () (nth (atoi (get_tile "hazard")) *ff-edit-hazards*))

;; Schedule used for sizing: the hazard, or the Custom schedule popup
(defun ff-edit-sched (/ haz)
  (setq haz (ff-edit-hazard))
  (if (= haz "Custom")
    (nth (atoi (get_tile "sched")) *ff-sched-names*)
    haz)
)

;; Stored sprinkler count (item 5) as an integer, 0 when missing
(defun ff-edit-xd-count (xd / v)
  (setq v (cdr (nth 5 xd)))
  (cond ((= (type v) 'INT) v) ((numberp v) (fix v)) (T 0))
)

;; Pipe sizes of a schedule in a unit, smallest first
(defun ff-edit-sizes (sched unit / col)
  (setq col (if (= unit "mm") 2 1))
  (mapcar '(lambda (r) (nth col r)) (cdr (assoc sched *ff-pipe-tables*)))
)

;; Pipe popup: index 0 = Auto (from count), 1.. = schedule sizes
(defun ff-edit-pipe-items (sched unit)
  (cons "Auto (from count)" (ff-edit-sizes sched unit))
)

;; Refill the pipe popup for the current schedule / unit; a hand-picked size
;; keeps its position when it still exists, else Auto
(defun ff-edit-refill-pipe (/ idx items)
  (setq idx   (atoi (get_tile "pipe"))
        items (ff-edit-pipe-items (ff-edit-sched) (ff-edit-unit)))
  (ct-dlg-fill-list "pipe" items)
  (set_tile "pipe" (itoa (if (< idx (length items)) idx 0)))
)

;; Number of format-group braces (char code 123 or 125) in s; escaped ones
;; (\{ \}, literal braces in MTEXT) are not counted
(defun ff-edit-count-brace (s code / n prev)
  (setq n 0 prev nil)
  (foreach c (vl-string->list s)
    (if (and (= c code) (/= prev 92)) (setq n (1+ n)))
    (setq prev (if (and (= c 92) (= prev 92)) nil c)))
  n
)

;; s without the trailing "}" that closes a format group opened before it
;; (text restyled in the MTEXT editor: "{\fArial|b0;...}"), spaces trimmed.
;; An escaped "\}" is kept.
(defun ff-edit-trim-brace (s)
  (setq s (vl-string-right-trim " " s))
  (while (and (> (strlen s) 0)
              (= (substr s (strlen s)) "}")
              (not (and (> (strlen s) 1) (= (substr s (1- (strlen s)) 1) "\\")))
              (> (ff-edit-count-brace s 125) (ff-edit-count-brace s 123)))
    (setq s (vl-string-right-trim " " (substr s 1 (1- (strlen s))))))
  s
)

;; line without the leading "{" and format codes of a restyle group
;; ("{\fArial|b0;\H0.8x;Area: ..." -> "Area: ..."), to recognise value lines
(defun ff-edit-strip-codes (line / go p)
  (setq go T)
  (while go
    (cond
      ((= (substr line 1 1) "{")
       (setq line (substr line 2)))
      ((and (= (substr line 1 1) "\\")
            (wcmatch (substr line 2 1) "[fFHCTQWAcp]")
            (setq p (vl-string-search ";" line)))
       (setq line (substr line (+ p 2))))
      ((and (= (substr line 1 1) "\\") (wcmatch (substr line 2 1) "[LlOoKk]"))
       (setq line (substr line 3)))
      (T (setq go nil))))
  line
)

;; Constant text that followed the values on the old label, or "".
;; oldText is the raw MTEXT contents (ct-tag-raw-text).
;; Multi-line: lines other than the name, "Area:", "Sprinklers:" and "Pipe:".
;; Single-line: what follows the old values rebuilt at precision 0..6, else
;; (DIMZIN changed, text rewritten by ZWCAD) what follows the last value part:
;; the stored pipe size first found after the first "Pipe: " that follows
;; "Sprinklers: ", or "Sprinklers: <n>" when there is no pipe size.
;; A trailing "}" closing a restyle group is dropped (ff-edit-trim-brace).
(defun ff-edit-old-extra (oldText sep xd / parts pos p line out anchor pipe)
  (if (= sep "\\P")
    (progn
      (setq pos 0)
      (while (setq p (vl-string-search "\\P" oldText pos))
        (setq parts (cons (substr oldText (1+ pos) (- p pos)) parts)
              pos   (+ p 2)))
      (setq parts (reverse (cons (substr oldText (1+ pos)) parts)))
      (foreach line (cdr parts)
        ;; a dropped value line may open a restyle group; its closing "}"
        ;; is then unmatched at the end of out and trimmed below
        (if (not (wcmatch (ff-edit-strip-codes line) "Area:*,Sprinklers:*,Pipe:*"))
          (setq out (if out (strcat out "\\P" line) line))))
      (if out (ff-edit-trim-brace out) "")
    )
    (progn
      (setq p 0)
      (while (and (<= p 6) (null out))
        (setq anchor (ff-format-label
                       (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) "")
                       (if (numberp (cdr (nth 2 xd))) (cdr (nth 2 xd)) 0.0)
                       p
                       (ff-edit-xd-count xd)
                       (if (= (type (cdr (nth 7 xd))) 'STR) (cdr (nth 7 xd)) "")
                       "" " " nil))
        (if (= (substr oldText 1 (strlen anchor)) anchor)
          (setq out (vl-string-left-trim " " (substr oldText (1+ (strlen anchor))))))
        (setq p (1+ p)))
      (setq pipe   (if (and (= (type (cdr (nth 7 xd))) 'STR) (/= (cdr (nth 7 xd)) ""))
                     (cdr (nth 7 xd)))
            anchor (if pipe pipe (strcat "Sprinklers: " (itoa (ff-edit-xd-count xd))))
            ;; value parts come before the extra text: search forward from
            ;; "Sprinklers: " (then "Pipe: ") so a size repeated in the extra
            ;; text isn't taken
            p      (vl-string-search "Sprinklers: " oldText))
      (if (and p pipe) (setq p (vl-string-search "Pipe: " oldText p)))
      (if p (setq p (vl-string-search anchor oldText p)))
      (cond
        (out (ff-edit-trim-brace out))
        (p (ff-edit-trim-brace (vl-string-left-trim " " (substr oldText (+ p (strlen anchor) 1)))))
        (T ""))
    )
  )
)

;; Read the dialog into (name rtype area hazard cov count sched pipe unit)
;; without validating; numbers that don't parse come back as nil.
(defun ff-edit-read (/ aStr cStr nStr area cov cnt sched unit idx pipe)
  (setq aStr  (vl-string-trim " \t" (get_tile "area"))
        cStr  (vl-string-trim " \t" (get_tile "cov_area"))
        nStr  (vl-string-trim " \t" (get_tile "count"))
        area  (if (ct-valid-number-p aStr) (atof aStr))
        cov   (if (ct-valid-number-p cStr) (atof cStr))
        sched (ff-edit-sched)
        unit  (ff-edit-unit))
  (setq cnt (if (= (get_tile "recompute") "1")
              (if (and area cov (> cov 0.0)) (ff-calc-sprinklers area cov))
              (if (ct-valid-uint-p nStr) (atoi nStr))))
  (setq idx  (atoi (get_tile "pipe"))
        pipe (cond
               ((= idx 0) (if cnt (ff-calc-pipe-size cnt sched unit)))
               (T (nth (1- idx) (ff-edit-sizes sched unit)))))
  (list (vl-string-trim " \t" (get_tile "name"))
        (ct-dlg-rtype-get "rtype" *ff-edit-rtypes*)
        area (ff-edit-hazard) cov cnt sched pipe unit)
)

;; Grey out what doesn't apply, show the recomputed count and the new label
(defun ff-edit-sync (/ custom rec)
  (setq custom (= (ff-edit-hazard) "Custom"))
  (mode_tile "cov_area" (if custom 0 1))
  (mode_tile "sched"    (if custom 0 1))
  (mode_tile "count"    (if (= (get_tile "recompute") "1") 1 0))
  (setq rec (ff-edit-read))
  (if (and (= (get_tile "recompute") "1") (nth 5 rec))
    (set_tile "count" (itoa (nth 5 rec))))
  (set_tile "preview"
    (if (and (nth 2 rec) (nth 5 rec))
      (ff-format-label (nth 0 rec) (nth 2 rec) *ff-prec* (nth 5 rec)
                       (if (nth 7 rec) (nth 7 rec) "") *ff-edit-extra* " | " T)
      ""))
)

;; Hazard picked: a fixed class sets its coverage; the pipe list follows the schedule
(defun ff-edit-on-hazard (/ cov)
  (if (setq cov (ff-edit-hazard-cov (ff-edit-hazard)))
    (set_tile "cov_area" (ct-num-str cov)))
  (ff-edit-refill-pipe)
  (ff-edit-sync)
)

(defun ff-edit-on-list-change ()
  (ff-edit-refill-pipe)
  (ff-edit-sync)
)

(defun ff-edit-fail (field value msg)
  (set_tile "error" msg)
  (ff-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Validate; on success store the result in *ff-edit-result* and remember the
;; recompute toggle. Returns T when the dialog may close.
(defun ff-edit-accept (/ rec)
  (set_tile "error" "")
  (setq rec (ff-edit-read))
  (cond
    ((= (nth 0 rec) "")
     (ff-edit-fail "name" "" "Room name can't be empty."))
    ((or (null (nth 2 rec)) (<= (nth 2 rec) 0.0))
     (ff-edit-fail "area" (get_tile "area") "Area must be a number > 0."))
    ((or (null (nth 4 rec)) (<= (nth 4 rec) 0.0))
     (ff-edit-fail "cov_area" (get_tile "cov_area") "Coverage must be a number > 0."))
    ((or (null (nth 5 rec)) (< (nth 5 rec) 1) (> (nth 5 rec) 32767))
     (ff-edit-fail "count" (get_tile "count") "Sprinkler count must be a whole number from 1 to 32767."))
    (T
     ;; the toggle is remembered for the next tag unless it was only opened
     ;; off because this tag's count had been typed by hand
     (setq *ff-edit-used-recompute* (get_tile "recompute")
           *ff-edit-result*         rec)
     (if (not *ff-edit-hand-count*)
       (setq *ff-edit-recompute* *ff-edit-used-recompute*))
     T)
  )
)

;; Open the dialog for a tag's XDATA items xd. Returns the edited values
;; (name rtype area hazard cov count sched pipe unit), or nil on Cancel.
(defun ff-edit-dialog (xd / dclPath dclId haz sched unit pipeOld cnt sizes idx rc)
  (setq dclPath (strcat *ff-root-dir* "src/ff_edit.dcl"))
  (if (not (findfile dclPath))
    (progn
      (ff-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      nil
    )
    (progn
      (setq dclId            (load_dialog dclPath)
            *ff-edit-dlg-id* dclId
            *ff-edit-result* nil)
      (if (not (new_dialog "ffedit_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *ff-edit-dlg-id* nil)
          (ff-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the FFEDIT dialog.")
          nil
        )
        (progn
          (setq haz     (if (member (cdr (nth 3 xd)) *ff-edit-hazards*) (cdr (nth 3 xd)) "Custom")
                sched   (if (member (cdr (nth 6 xd)) *ff-sched-names*) (cdr (nth 6 xd)) "Ordinary")
                unit    (if (member (cdr (nth 8 xd)) '("mm" "inch")) (cdr (nth 8 xd)) *ff-pipe-unit*)
                pipeOld (if (= (type (cdr (nth 7 xd))) 'STR) (cdr (nth 7 xd)) "")
                cnt     (ff-edit-xd-count xd)
                sizes   (ff-edit-sizes sched unit)
                ;; Auto when the stored size is what the count gives, else the
                ;; stored size as a fixed choice when the schedule has it
                idx     (cond
                          ((= pipeOld (ff-calc-pipe-size cnt sched unit)) 0)
                          ((member pipeOld sizes)
                           (1+ (- (length sizes) (length (member pipeOld sizes)))))
                          (T 0)))
          (set_tile "bndry" (if *ff-edit-bndry* (cdr *ff-edit-bndry*) ""))
          (set_tile "name"  (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) ""))
          (setq *ff-edit-rtypes*
                 (ct-dlg-rtype-fill "rtype" (if (= (type (cdr (nth 1 xd))) 'STR) (cdr (nth 1 xd)) "")
                                    (ct-rtypes-load)))
          (set_tile "area" (if (numberp (cdr (nth 2 xd))) (ct-num-str (cdr (nth 2 xd))) "0"))
          (ct-dlg-fill-list "hazard" *ff-edit-hazards*)
          (set_tile "hazard" (itoa (- (length *ff-edit-hazards*) (length (member haz *ff-edit-hazards*)))))
          (set_tile "cov_area"
            (ct-num-str (cond
                          ((ff-edit-hazard-cov haz))
                          ((and (numberp (cdr (nth 4 xd))) (> (cdr (nth 4 xd)) 0.0)) (cdr (nth 4 xd)))
                          (T *ff-cov-area*))))
          (ct-dlg-fill-list "sched" *ff-sched-names*)
          (set_tile "sched" (itoa (- (length *ff-sched-names*) (length (member sched *ff-sched-names*)))))
          ;; a count that isn't ceil(area / coverage) was typed by hand: open
          ;; with Recompute off so an unrelated edit doesn't overwrite it
          (setq *ff-edit-hand-count*
                 (and (numberp (cdr (nth 2 xd))) (numberp (cdr (nth 4 xd)))
                      (> (cdr (nth 4 xd)) 0.0) (> cnt 0)
                      (/= cnt (ff-calc-sprinklers (cdr (nth 2 xd)) (cdr (nth 4 xd))))))
          (set_tile "recompute" (if *ff-edit-hand-count* "0" *ff-edit-recompute*))
          (set_tile "count" (itoa cnt))
          (set_tile (if (= unit "inch") "u_inch" "u_mm") "1")
          (ct-dlg-fill-list "pipe" (ff-edit-pipe-items sched unit))
          (set_tile "pipe" (itoa idx))
          (ff-edit-sync)

          (foreach k '("name" "area" "cov_area" "recompute" "count" "pipe")
            (action_tile k "(ff-edit-sync)"))
          (action_tile "hazard" "(ff-edit-on-hazard)")
          (action_tile "sched"  "(ff-edit-on-list-change)")
          (action_tile "u_mm"   "(ff-edit-on-list-change)")
          (action_tile "u_inch" "(ff-edit-on-list-change)")
          (action_tile "accept" "(if (ff-edit-accept) (done_dialog 1))")
          (action_tile "cancel" "(done_dialog 0)")

          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *ff-edit-dlg-id* nil)
          (if (= rc 1) *ff-edit-result* nil)
        )
      )
    )
  )
)

;; Rename offer: other tools' tags of the same room (through the linked
;; boundary) whose name isn't newName yet. Returns the renamed tags' handles.
(defun ff-edit-offer-rename (ent newName / b sib sibName kw res out)
  (if (setq b (ct-tag-bndry ent))
    (foreach pair '(("ROOMTAG_DATA" . "HVAC tag") ("ROOMAREA_DATA" . "room tag"))
      (if (and (setq sib (ct-bndry-tag-with-app b (car pair)))
               (/= (setq sibName (ct-bndry-tag-name sib (car pair))) "?")
               (/= sibName newName))
        (progn
          ;; Esc here counts as No: the tag is already rewritten and its edit
          ;; must still be logged and counted
          (initget "Yes No")
          (setq kw (vl-catch-all-apply 'getkword
                     (list (strcat "\nRename the " (cdr pair) " of this room too ("
                                   sibName " -> " newName ")? [Yes/No] <Yes>: "))))
          (if (vl-catch-all-error-p kw) (setq kw "No"))
          (if (/= kw "No")
            (progn
              (setq res (ct-bndry-rename-tag sib (car pair) sibName newName))
              (cond
                ((eq res T)
                 (princ (strcat "\nRenamed the " (cdr pair) " " sibName " -> " newName "."))
                 (setq out (cons (ff-log-handle sib) out)))
                ((eq res 'XDATA)
                 (princ (strcat "\nWarning: the " (cdr pair) " text doesn't start with " sibName
                                "; only its data was renamed."))
                 (setq out (cons (ff-log-handle sib) out)))
                (T (princ (strcat "\nCould not rename the " (cdr pair) " (locked layer?).")))
              )
            )
          )
        )
      )
    )
  )
  (reverse out)
)

;; Edit one tag. Returns T when it was rewritten, nil on Cancel or failure.
(defun ff-edit-tag (ent / ed oldXdApp xd oldText oldLayer oldName sep extra vals labelStr ok renamed)
  (setq ed       (entget ent '("FFSPRINKLER_DATA"))
        oldXdApp (assoc "FFSPRINKLER_DATA" (cdr (assoc -3 ed)))
        xd       (cdr oldXdApp)
        ;; raw contents (format codes such as \U+03D5 and \P kept): used for
        ;; the line-break test, the extra text and the rollback
        oldText  (ct-tag-raw-text ent)
        oldLayer (cdr (assoc 8 ed))
        oldName  (if (= (type (cdr (nth 0 xd))) 'STR) (cdr (nth 0 xd)) ""))
  (setq sep             (if (vl-string-search "\\P" oldText) "\\P" " ")
        extra           (ff-edit-old-extra oldText sep xd)
        *ff-edit-extra* extra)
  ;; the linked boundary is highlighted and described while the dialog is open
  (setq *ff-edit-bndry* (ct-bndry-edit-begin ent *ff-factor* *ff-prec*)
        vals            (ff-edit-dialog xd))
  (ct-bndry-edit-end *ff-edit-bndry*)
  (setq *ff-edit-bndry* nil)
  (if vals
    (progn
      (setq labelStr (ff-format-label (nth 0 vals) (nth 2 vals) *ff-prec* (nth 5 vals)
                                      (if (nth 7 vals) (nth 7 vals) "") extra sep nil))
      (ct-undo-begin)
      (setq ok (ct-update-tag ent
                 (ff-build-xdata-app (nth 0 vals) (nth 1 vals) (nth 2 vals) (nth 3 vals)
                                     (nth 4 vals) (nth 5 vals) (nth 6 vals)
                                     (if (nth 7 vals) (nth 7 vals) "") (nth 8 vals))
                 labelStr oldLayer))
      ;; a partial write (e.g. locked layer) is put back as it was
      (if (and (not ok) (entget ent))
        (ct-restore-tag ent oldText oldXdApp oldLayer))
      (if ok
        (progn
          (princ (strcat "\nEdited: " (nth 0 vals) " -> " (rtos (nth 2 vals) 2 *ff-prec*) " m2 | "
                         (nth 3 vals) " | Sprinklers: " (itoa (nth 5 vals))
                         " | Pipe: " (if (nth 7 vals) (nth 7 vals) "")))
          (ff-log-pipe-over (nth 0 vals) (nth 5 vals) (nth 6 vals) (if (nth 7 vals) (nth 7 vals) ""))
          (if (/= (nth 0 vals) oldName)
            (setq renamed (ff-edit-offer-rename ent (nth 0 vals))))
        )
        (princ "\nCould not edit the tag (locked layer?). Nothing changed."))
      (ct-undo-end)
      (ff-log-event (if ok "INFO" "ERROR") "TAG_EDITED"
        (list (cons "tag_handle"      (ff-log-handle ent))
              (cons "old_name"        oldName)
              (cons "new_name"        (nth 0 vals))
              (cons "rtype"           (nth 1 vals))
              (cons "old_area_m2"     (if (numberp (cdr (nth 2 xd))) (float (cdr (nth 2 xd))) nil))
              (cons "area_m2"         (float (nth 2 vals)))
              (cons "hazard"          (nth 3 vals))
              (cons "cov_area"        (float (nth 4 vals)))
              (cons "recompute"       (ff-log-bool (= *ff-edit-used-recompute* "1")))
              (cons "old_sprinklers"  (if (numberp (cdr (nth 5 xd))) (cdr (nth 5 xd)) nil))
              (cons "sprinklers"      (nth 5 vals))
              (cons "pipe_schedule"   (nth 6 vals))
              (cons "pipe_unit"       (nth 8 vals))
              (cons "pipe_size"       (if (nth 7 vals) (nth 7 vals) ""))
              (cons "renamed_sibling" renamed)
              (cons "success"         (ff-log-bool ok))
              (cons "label"           labelStr)))
      ok
    )
    nil
  )
)

(princ)
