;;; ==========================================================================
;;; ChwNet/src/cn_dialog.lsp - CHWNET settings dialog
;;; ==========================================================================
;;; rc: 1 = Size + Tag, 2 = Terminals..., 3 = Branches..., 4 = Clear terminals..., 5 = Unsize..., 0 = Cancel
;;; (Apply saves the values and keeps the dialog open: no rc)

(defun cn-dlg-fail (field value msg)
  (set_tile "error" msg)
  (cn-log-event "WARN" "DIALOG_VALIDATION_FAIL" (list (cons "field" field) (cons "value" value)))
  nil
)

;; Number as text without rounding it (up to 6 decimals, trailing zeros trimmed)
(defun cn-num-str (x / s)
  (setq s (rtos x 2 6))
  (if (vl-string-search "." s)
    (setq s (vl-string-right-trim "." (vl-string-right-trim "0" s)))
  )
  (cond
    ((= s "") "0")                                  ; DIMZIN leading-zero suppression
    ((= (substr s 1 1) ".") (strcat "0" s))
    (T s)
  )
)

(defun cn-dlg-pipe-unit () (if (= (get_tile "u_inch") "1") "inch" "mm"))

(defun cn-dlg-on-unit (/ idx)
  (setq idx (get_tile "min_pipe"))
  (ct-dlg-fill-list "min_pipe" (ct-pipe-size-labels (cn-dlg-pipe-unit)))
  (set_tile "min_pipe" idx)
)

;; Box size row of the popup's choice, or nil when box_sizes.csv has none
(defun cn-dlg-box-row ()
  (nth (atoi (get_tile "box_size")) *cn-dlg-box-rows*)
)

;; Show the return offset (pipe spacing) of the chosen box size
(defun cn-dlg-on-box (/ r)
  (set_tile "ret_info"
    (if (setq r (cn-dlg-box-row))
      (strcat "Return offset " (cn-num-str (nth 3 r)) " mm (from the box)")
      "No sizes in blocks/box_sizes.csv"))
)

;; Markers popup changed: the box shows the picked layer's on / off state
;; (the saved setting when that layer doesn't exist yet)
(defun cn-dlg-on-mark (/ nm)
  (setq nm (nth (atoi (get_tile "mark_layer")) *cn-dlg-tlayers*))
  (set_tile "mark_vis"
    (cond ((cn-layer-on nm))
          ((= (cn-ldata-get "mark_vis") "0") "0")
          (T "1")))
)

(defun cn-dlg-validate-and-save (/ gStr mStr hStr pStr sIdx rIdx f0Str uStr brow oldLay oldVis newLay newVis)
  (set_tile "error" "")
  (setq gStr (vl-string-trim " \t" (get_tile "gap_tol"))
        mStr (vl-string-trim " \t" (get_tile "match_rad"))
        hStr (vl-string-trim " \t" (get_tile "height"))
        pStr (vl-string-trim " \t" (get_tile "prec"))
        f0Str (vl-string-trim " \t" (get_tile "fit_start"))
        uStr  (vl-string-trim " \t" (get_tile "u_width"))
        brow  (cn-dlg-box-row)
        sIdx (atoi (get_tile "s_layer"))
        rIdx (atoi (get_tile "r_layer")))
  (cond
    ((or (= sIdx 0) (= rIdx 0))
     (cn-dlg-fail "pipe_layer" "<Current>" "Choose the supply and return pipe layers."))
    ((= sIdx rIdx)
     (cn-dlg-fail "pipe_layer" (nth sIdx *cn-dlg-layers*) "Supply and return must be different layers."))
    ((or (not (ct-valid-number-p gStr)) (< (atof gStr) 0.0))
     (cn-dlg-fail "gap_tol" gStr "Gap tolerance must be a number >= 0."))
    ((or (not (ct-valid-number-p mStr)) (<= (atof mStr) 0.0))
     (cn-dlg-fail "match_rad" mStr "Terminal match radius must be a number > 0."))
    ((or (not (ct-valid-number-p hStr)) (<= (atof hStr) 0.0))
     (cn-dlg-fail "height" hStr "Text height must be a number > 0."))
    ((or (not (ct-valid-uint-p pStr)) (> (atoi pStr) 4))
     (cn-dlg-fail "prec" pStr "GPM decimals must be an integer 0..4."))
    ((or (not (ct-valid-number-p f0Str)) (< (atof f0Str) 0.0))
     (cn-dlg-fail "fit_start" f0Str "Box distance from the header must be a number >= 0."))
    ((or (not (ct-valid-number-p uStr)) (<= (atof uStr) 0.0))
     (cn-dlg-fail "u_width" uStr "U width must be a number > 0."))
    ((= (atoi (get_tile "mark_layer")) 0)
     (cn-dlg-fail "mark_layer" "<Current>" "Choose a marker layer (markers on the current layer could land on a pipe layer)."))
    ((member (strcase (nth (atoi (get_tile "mark_layer")) *cn-dlg-tlayers*))
             (list (strcase (nth sIdx *cn-dlg-layers*)) (strcase (nth rIdx *cn-dlg-layers*))))
     (cn-dlg-fail "mark_layer" (nth (atoi (get_tile "mark_layer")) *cn-dlg-tlayers*)
                  "The marker layer must not be a pipe layer."))
    (T
     ;; marker layer + visibility: a layer left behind is turned back on
     ;; only touched when the check box or the popup changed, so a layer the
     ;; user switched with LAYER is left alone by the other buttons
     (setq oldLay (if *cn-mark-layer* *cn-mark-layer* "")   ; not (or ...): it returns T
           oldVis *cn-mark-vis*
           newLay (nth (atoi (get_tile "mark_layer")) *cn-dlg-tlayers*)
           newVis (get_tile "mark_vis"))
     (if (/= (strcase oldLay) (strcase newLay))
       (progn (if (= oldVis "0") (cn-layer-vis oldLay "1"))
              (cn-layer-vis newLay newVis))
       (if (/= oldVis newVis) (cn-layer-vis newLay newVis)))
     (setq *cn-mark-layer* newLay
           *cn-mark-vis*   newVis)
     (cn-ldata-put "mark_vis" *cn-mark-vis*)
     (setq *cn-vtag-layer*   (nth (atoi (get_tile "vtag_layer")) *cn-dlg-tlayers*)
           *cn-guide-layer*  (nth (atoi (get_tile "guide_layer")) *cn-dlg-tlayers*)
           *cn-fit-start*    (atof f0Str)
           *cn-u-width*      (atof uStr))
     ;; the return offset follows the box size (its pipe spacing)
     (if brow (setq *cn-box-size* (car brow) *cn-ret-offset* (nth 3 brow)))
     (setq *cn-s-layer*      (nth sIdx *cn-dlg-layers*)
           *cn-r-layer*      (nth rIdx *cn-dlg-layers*)
           *cn-tag-layer*    (nth (atoi (get_tile "tag_layer")) *cn-dlg-tlayers*)
           *cn-gap-tol*      (atof gStr)
           *cn-match-rad*    (atof mStr)
           *cn-height*       (atof hStr)
           *cn-prec*         (atoi pStr)
           *cn-pipe-unit*    (cn-dlg-pipe-unit)
           *cn-pipe-min-idx* (atoi (get_tile "min_pipe"))
           *cn-tag-svc*      (if (= (get_tile "tag_svc_r") "1") "R" "S")
           *cn-tag-tiein*    (get_tile "tag_tiein"))
     ;; kept in the drawing (cn_state.lsp); a refused write is reported, the
     ;; values still apply to this session
     (if (not (setq *cn-dlg-saved* (cn-dlg-settings-save)))
       (progn
         (princ "\nWarning: the ChwNet settings could not be saved in this drawing (read-only?).")
         (cn-log-event "WARN" "DIALOG_SAVE_FAIL" nil)))
     T)
  )
)

(defun cn-show-dialog (/ dclPath dclId rc)
  (setq dclPath (strcat *cn-root-dir* "src/cn_dialog.dcl"))
  (if (not (findfile dclPath))
    (progn
      (cn-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "dcl_not_found") (cons "path" dclPath)))
      (princ (strcat "\nError: Dialog file not found at: " dclPath))
      0
    )
    (progn
      (setq dclId       (load_dialog dclPath)
            *cn-dlg-id* dclId)
      (if (not (new_dialog "chwnet_dlg" dclId))
        (progn
          (if (> dclId 0) (unload_dialog dclId))
          (setq *cn-dlg-id* nil)
          (cn-log-event "ERROR" "DIALOG_ERROR" (list (cons "reason" "new_dialog_failed") (cons "path" dclPath)))
          (princ "\nError: Could not initialize the ChwNet dialog.")
          0
        )
        (progn
          (setq *cn-dlg-layers*  (ct-get-local-layers)
                *cn-dlg-tlayers* *cn-dlg-layers*)
          ;; tag popups also offer tag layers that don't exist yet (created when the
          ;; command runs); the pipe popups list existing layers only
          (foreach nm (list *cn-tag-layer* *cn-vtag-layer* *cn-guide-layer* *cn-mark-layer*)
            (if (and nm (/= nm "") (not (member (strcase nm) (mapcar 'strcase *cn-dlg-tlayers*))))
              (setq *cn-dlg-tlayers* (append *cn-dlg-tlayers* (list nm))))
          )
          (ct-dlg-fill-list "s_layer"   *cn-dlg-layers*)
          (ct-dlg-fill-list "r_layer"   *cn-dlg-layers*)
          (ct-dlg-fill-list "tag_layer" *cn-dlg-tlayers*)
          (ct-dlg-fill-list "vtag_layer" *cn-dlg-tlayers*)
          (ct-dlg-fill-list "guide_layer" *cn-dlg-tlayers*)
          (ct-dlg-fill-list "mark_layer" *cn-dlg-tlayers*)
          (set_tile "mark_layer" (itoa (ct-dlg-list-index *cn-mark-layer* *cn-dlg-tlayers*)))
          ;; the box shows the marker layer as it is (LAYER may have switched it);
          ;; the saved setting only applies to a layer not created yet
          (cn-mark-vis-load)
          (setq *cn-mark-vis* (cond ((cn-layer-on *cn-mark-layer*)) (T *cn-mark-vis*)))
          (set_tile "mark_vis" *cn-mark-vis*)
          (ct-dlg-fill-list "min_pipe"  (ct-pipe-size-labels *cn-pipe-unit*))
          (set_tile "s_layer"   (itoa (ct-dlg-list-index *cn-s-layer* *cn-dlg-layers*)))
          (set_tile "r_layer"   (itoa (ct-dlg-list-index *cn-r-layer* *cn-dlg-layers*)))
          (set_tile "tag_layer" (itoa (ct-dlg-list-index *cn-tag-layer* *cn-dlg-tlayers*)))
          (set_tile "vtag_layer" (itoa (ct-dlg-list-index *cn-vtag-layer* *cn-dlg-tlayers*)))
          (set_tile "guide_layer" (itoa (ct-dlg-list-index *cn-guide-layer* *cn-dlg-tlayers*)))
          (set_tile "min_pipe"  (itoa *cn-pipe-min-idx*))
          (set_tile "gap_tol"   (cn-num-str *cn-gap-tol*))
          (set_tile "match_rad" (cn-num-str *cn-match-rad*))
          (set_tile "height"    (cn-num-str *cn-height*))
          (set_tile "prec"      (itoa *cn-prec*))
          (setq *cn-dlg-box-rows* (cn-load-box-sizes))
          (ct-dlg-fill-list "box_size" (mapcar 'car *cn-dlg-box-rows*))
          (set_tile "box_size" (itoa (max 0 (ct-dlg-list-index *cn-box-size* (mapcar 'car *cn-dlg-box-rows*)))))
          (cn-dlg-on-box)
          (set_tile "fit_start"  (cn-num-str *cn-fit-start*))
          (set_tile "u_width"    (cn-num-str *cn-u-width*))
          (set_tile (if (= *cn-tag-svc* "R") "tag_svc_r" "tag_svc_s") "1")
          (set_tile "tag_tiein" *cn-tag-tiein*)
          (set_tile (if (= *cn-pipe-unit* "inch") "u_inch" "u_mm") "1")
          (set_tile "term_info"
            (strcat (itoa (length (cn-get-terminals))) " terminal(s) stored in this drawing."))

          (action_tile "box_size"  "(cn-dlg-on-box)")
          (action_tile "u_mm"      "(cn-dlg-on-unit)")
          (action_tile "u_inch"    "(cn-dlg-on-unit)")
          (action_tile "terminals" "(if (cn-dlg-validate-and-save) (done_dialog 2))")
          (action_tile "branches"  "(if (cn-dlg-validate-and-save) (done_dialog 3))")
          (action_tile "clear_terms" "(if (cn-dlg-validate-and-save) (done_dialog 4))")
          (action_tile "unsize"    "(if (cn-dlg-validate-and-save) (done_dialog 5))")
          ;; Apply: save the values (and the marker layer on / off), dialog stays open
          (action_tile "apply"
            "(if (cn-dlg-validate-and-save) (set_tile \"error\" (if *cn-dlg-saved* \"Settings applied and saved in the drawing.\" \"Settings applied, but the drawing refused to save them.\")))")
          (action_tile "mark_layer" "(cn-dlg-on-mark)")
          (action_tile "run"       "(if (cn-dlg-validate-and-save) (done_dialog 1))")
          (action_tile "cancel"    "(done_dialog 0)")

          (setq rc (start_dialog))
          (unload_dialog dclId)
          (setq *cn-dlg-id* nil)
          rc
        )
      )
    )
  )
)

(princ)
