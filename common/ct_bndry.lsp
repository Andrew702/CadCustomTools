;;; ==========================================================================
;;; common/ct_bndry.lsp - Room boundary <-> tag links (shared, ct- namespace)
;;; ==========================================================================
;;; A room tag (the MTEXT of HvacRoom, RoomTag or FireSprinkler) and its room
;;; boundary (a closed polyline, circle, region or hatch) are linked both ways:
;;;   tag:      TAGBNDRY_DATA  (1005 . boundaryHandle)
;;;   boundary: BNDRYTAGS_DATA [(1070 . 1)] (1005 . tagHandle) ...  one 1005 per
;;;             linked tag; the leading (1070 . 1) marks a boundary the tools
;;;             made with -boundary (Update erases only those)
;;; A link counts only when both sides agree, so a copied tag or boundary
;;; (COPY, CreateSimilar) never takes over a room. Tags never link to other
;;; tags: tools find "the other tag of this room" through the boundary, by the
;;; tool XDATA app passed in as appName.

;; Items of appName's XDATA on ent, or nil
(defun ct-xdata-items (ent appName)
  (cdr (assoc appName (cdr (assoc -3 (entget ent (list appName))))))
)

(defun ct-bndry-handle (ent / ed) (if (setq ed (entget ent)) (cdr (assoc 5 ed))))

;; Live entities named by the (1005 . handle) items, in order (erased ones skipped)
(defun ct-bndry-live-enames (items / e out)
  (foreach it items
    (if (and (= (car it) 1005) (setq e (handent (cdr it))) (entget e))
      (setq out (cons e out))
    )
  )
  (reverse out)
)

;; T when tag's TAGBNDRY_DATA names boundary b
(defun ct-bndry-points-to-p (tag b / it)
  (and (setq it (assoc 1005 (ct-xdata-items tag "TAGBNDRY_DATA")))
       (= (strcase (cdr it)) (strcase (ct-bndry-handle b))))
)

;; Tags linked to boundary b (both sides agree), in link order
(defun ct-bndry-tags (b / out)
  (if (and b (entget b))
    (foreach tg (ct-bndry-live-enames (ct-xdata-items b "BNDRYTAGS_DATA"))
      (if (ct-bndry-points-to-p tg b) (setq out (cons tg out)))
    )
  )
  (reverse out)
)

;; Boundary that tag is linked to (both sides agree), or nil
(defun ct-tag-bndry (tag / b)
  (if (and tag (entget tag)
           (setq b (car (ct-bndry-live-enames (ct-xdata-items tag "TAGBNDRY_DATA"))))
           (member tag (ct-bndry-tags b)))
    b
    nil
  )
)

;; T when boundary b carries the "made by the tools" mark
(defun ct-bndry-made-p (b)
  (and b (entget b) (assoc 1070 (ct-xdata-items b "BNDRYTAGS_DATA")) T)
)

;; Write boundary b's tag list, keeping its "made" mark (made non-nil also
;; sets it). An empty list without the mark leaves the app with no items.
(defun ct-bndry-put-tags (b tags / made)
  (setq made (ct-bndry-made-p b))
  (ct-replace-xdata-app b
    (cons "BNDRYTAGS_DATA"
          (append (if made (list (cons 1070 1)))
                  (mapcar '(lambda (e) (cons 1005 (ct-bndry-handle e))) tags))))
)

;; Mark boundary b as made by the tools (kept from a -boundary pick)
(defun ct-bndry-mark-made (b)
  (regapp "BNDRYTAGS_DATA")
  (ct-replace-xdata-app b
    (cons "BNDRYTAGS_DATA"
          (cons (cons 1070 1) (mapcar '(lambda (e) (cons 1005 (ct-bndry-handle e))) (ct-bndry-tags b)))))
)

;; Link tag to boundary b on both sides. The tag and b are written first; only
;; then is the tag dropped from the boundary it was on. If a write fails (e.g. a
;; locked layer) the tag points back at its old boundary, so it is never left
;; linked to nothing. Returns T when both sides were written.
(defun ct-bndry-link (tag b / oldB ok)
  (regapp "TAGBNDRY_DATA")
  (regapp "BNDRYTAGS_DATA")
  (if (and tag b (entget tag) (entget b))
    (progn
      (setq oldB (ct-tag-bndry tag)
            ok   (and (ct-replace-xdata-app tag (list "TAGBNDRY_DATA" (cons 1005 (ct-bndry-handle b))))
                      (ct-bndry-put-tags b (append (vl-remove tag (ct-bndry-tags b)) (list tag)))
                      T))
      (cond
        ((and ok oldB (not (equal oldB b)))
         ;; the tag no longer agrees with oldB, so this only prunes it
         (ct-bndry-put-tags oldB (ct-bndry-tags oldB)))
        ((not ok)
         (ct-replace-xdata-app tag
           (if oldB (list "TAGBNDRY_DATA" (cons 1005 (ct-bndry-handle oldB))) (list "TAGBNDRY_DATA"))))
      )
      ok
    )
    nil
  )
)

;; Drop tag's link on both sides. Returns the boundary it was on, or nil.
(defun ct-bndry-unlink (tag / b)
  (if (setq b (ct-tag-bndry tag))
    (ct-bndry-put-tags b (vl-remove tag (ct-bndry-tags b)))
  )
  (if (and tag (entget tag) (ct-xdata-items tag "TAGBNDRY_DATA"))
    (ct-replace-xdata-app tag (list "TAGBNDRY_DATA"))
  )
  b
)

;; Tag on boundary b that carries appName XDATA (one tag per tool per room), or nil
(defun ct-bndry-tag-with-app (b appName / found)
  (foreach tg (ct-bndry-tags b)
    (if (and (null found) (ct-xdata-items tg appName)) (setq found tg))
  )
  found
)

;; For a tag edit dialog: highlight the tag's linked boundary and return
;; (boundary . statusText); boundary is nil when the tag has none. factor
;; turns the drawing area into m2 (the tool's area factor), prec = decimals.
;; Unhighlight afterwards with ct-bndry-edit-end.
(defun ct-bndry-edit-begin (tag factor prec / b a)
  (if (setq b (ct-tag-bndry tag))
    (progn
      (redraw b 3)
      (setq a (vl-catch-all-apply 'vla-get-Area (list (vlax-ename->vla-object b))))
      (cons b (strcat "Boundary: linked (highlighted"
                      (if (numberp a) (strcat ", area " (rtos (* a factor) 2 prec) " m2") "")
                      ")")))
    (cons nil "Boundary: none - run TAGMIGRATE or re-tag the room")
  )
)

;; Undo ct-bndry-edit-begin's highlight (rec = its result, may be nil)
(defun ct-bndry-edit-end (rec)
  (if (and (car rec) (entget (car rec))) (redraw (car rec) 4))
)

;; Room name (first string item of appName's XDATA) on a tag, or "?"
(defun ct-bndry-tag-name (tag appName / it)
  (setq it (car (ct-xdata-items tag appName)))
  (if (and it (= (type (cdr it)) 'STR)) (cdr it) "?")
)

;; T when WCS point pt lies inside the polygon pts ((x y) ...), ray casting
(defun ct-pt-in-poly-p (pt pts / x y in a)
  (setq x  (car pt)
        y  (cadr pt)
        a  (last pts))
  (foreach b pts
    (if (and (not (eq (> (cadr a) y) (> (cadr b) y)))
             (< x (+ (car a) (/ (* (- (car b) (car a)) (- y (cadr a))) (- (cadr b) (cadr a))))))
      (setq in (not in))
    )
    (setq a b)
  )
  in
)

;; Vertices of a LWPOLYLINE in WCS (bulges ignored; OCS -> WCS, so mirrored
;; polylines with extrusion 0,0,-1 are tested where they are drawn)
(defun ct-pline-pts (e / ed z out)
  (setq ed (entget e)
        z  (if (assoc 38 ed) (cdr (assoc 38 ed)) 0.0))
  (foreach it ed
    (if (= (car it) 10)
      (setq out (cons (trans (list (cadr it) (caddr it) z) e 0) out))
    )
  )
  (reverse out)
)

;; Layout tab of the space tags are drawn in: "Model" unless paper space
;; itself is active (working through a layout viewport draws in model space)
(defun ct-bndry-space ()
  (if (and (= (getvar "TILEMODE") 0) (= (getvar "CVPORT") 1)) (getvar "CTAB") "Model")
)

;; Area and WCS bounding box ((minX minY) (maxX maxY)) of ent: (area bbox) or nil
(defun ct-bndry-area-bbox (ent / obj a res minPt maxPt)
  (setq obj (vlax-ename->vla-object ent)
        a   (vl-catch-all-apply 'vla-get-Area (list obj))
        res (vl-catch-all-apply 'vla-GetBoundingBox (list obj 'minPt 'maxPt)))
  (if (and (numberp a) (not (vl-catch-all-error-p res)))
    (list a (list (vlax-safearray->list minPt) (vlax-safearray->list maxPt)))
    nil
  )
)

;; T when two WCS bboxes ((minX minY) (maxX maxY)) have the same extents:
;; every side within 0.5% of the larger dimension of b1
(defun ct-bndry-same-extents-p (b1 b2 / tol)
  (and b1 b2
       (setq tol (* 0.005 (max (- (car (cadr b1)) (car (car b1))) (- (cadr (cadr b1)) (cadr (car b1))))))
       (<= (abs (- (car (car b1))  (car (car b2))))  tol)
       (<= (abs (- (cadr (car b1)) (cadr (car b2)))) tol)
       (<= (abs (- (car (cadr b1))  (car (cadr b2))))  tol)
       (<= (abs (- (cadr (cadr b1)) (cadr (cadr b2)))) tol))
)

;; T when two (area bbox) pairs describe the same room outline: areas within
;; 2% (-boundary may trace extra vertices round wall details) and the same
;; extents (ct-bndry-same-extents-p, 0.5%)
(defun ct-bndry-same-outline-p (ab1 ab2)
  (and ab1 ab2
       (> (car ab1) 0.0)
       (<= (abs (- (car ab1) (car ab2))) (* 0.02 (car ab1)))
       (ct-bndry-same-extents-p (cadr ab1) (cadr ab2)))
)

;; Linked boundary (closed LWPOLYLINE with at least one linked tag, or a
;; Rooms V2 room boundary carrying ROOM_DATA, which may have no tags) in the
;; current space whose outline matches the freshly measured (area bbox) ab
;; (the fresh outline contains the click, so a match does too), or nil.
;; pt (WCS) only pre-filters by bounding box, so curved walls don't matter.
(defun ct-bndry-matching-at (pt ab / app ss i e found bb)
  (foreach app '("ROOM_DATA" "BNDRYTAGS_DATA")
    (if (null found)
      (progn
        (setq ss (ssget "_X" (list '(0 . "LWPOLYLINE") '(-4 . "&") '(70 . 1)
                                   (cons 410 (ct-bndry-space)) (list -3 (list app))))
              i  0)
        (if ss
          (repeat (sslength ss)
            (setq e (ssname ss i)
                  i (1+ i))
            (if (and (null found)
                     (setq bb (ct-bndry-area-bbox e))
                     (<= (car (car (cadr bb))) (car pt) (car (cadr (cadr bb))))
                     (<= (cadr (car (cadr bb))) (cadr pt) (cadr (cadr (cadr bb))))
                     (or (= app "ROOM_DATA") (ct-bndry-tags e))
                     (ct-bndry-same-outline-p ab bb))
              (setq found e)
            )
          )
        )
      )
    )
  )
  found
)

;; T when b carries Rooms V2 room data (a room outline is kept even with no tags)
(defun ct-bndry-room-p (b)
  (and b (entget b) (ct-xdata-items b "ROOM_DATA") T)
)

;; Room boundary at UCS point pt, always measured with -boundary
;; (ct-get-area-at), so a room inside another room gets its own outline.
;; reuse non-nil: when a linked boundary there has the same outline (area
;; within 2%, extents within 0.5%), the fresh polyline is erased and that one
;; is used. A zero-area result counts as no boundary (ct-get-area-at).
;; Returns (rawArea boundaryEnt owned reused) or nil; owned = made by this pick.
(defun ct-bndry-detect-at (pt skipIslands reuse / res ab b)
  (if (setq res (ct-get-area-at pt skipIslands))
    (if (and reuse
             (setq ab (ct-bndry-area-bbox (cadr res)))
             (setq b (ct-bndry-matching-at (trans pt 1 0) ab)))
      (progn
        (entdel (cadr res))
        (list (car (ct-bndry-area-bbox b)) b nil T))
      (list (car res) (cadr res) T nil))
    nil
  )
)

;; Clear a boundary preview: one this pick created is kept (moved to
;; bndryLayer and marked as made by the tools) only while a tag links to it
;; or it carries room data (ROOM_DATA), else erased; a reused or selected one
;; is only unhighlighted.
(defun ct-bndry-clear-preview (ent bndryLayer owned)
  (if (and ent (entget ent))
    (if (and owned (or (ct-bndry-tags ent) (ct-bndry-room-p ent)))
      (progn
        ;; mark first: the move onto a locked boundary layer can succeed
        ;; where a later XDATA write would not
        (ct-bndry-mark-made ent)
        (ct-clear-preview ent T bndryLayer owned))
      (ct-clear-preview ent nil bndryLayer owned)
    )
  )
)

;; Move every tag of oldB to newB, then erase oldB if the tools made it (a
;; user's own outline picked in Select mode is kept, just unlinked). An oldB
;; still carrying Rooms room data (ROOM_DATA) is never erased: Rooms strips
;; it first when it moves a room. All or nothing: if any tag can't be moved
;; (locked layer), the moved ones go back and nil is returned. Returns the
;; moved tags.
(defun ct-bndry-replace (oldB newB / tags moved)
  (setq tags (ct-bndry-tags oldB))
  (foreach tg tags
    (if (ct-bndry-link tg newB) (setq moved (cons tg moved)))
  )
  (if (= (length moved) (length tags))
    (progn (if (and (ct-bndry-made-p oldB) (not (ct-bndry-room-p oldB))) (entdel oldB)) (reverse moved))
    (progn
      (foreach tg moved (ct-bndry-link tg oldB))
      nil
    )
  )
)

;; Erase boundary b when this tool made it (owned), no tag links to it any
;; more (after an Undo) and it carries no room data, so no orphan outline is
;; left behind (Rooms strips ROOM_DATA first when it undoes a new room)
(defun ct-bndry-drop-if-orphan (b owned)
  (if (and owned b (entget b) (null (ct-bndry-tags b)) (not (ct-bndry-room-p b)))
    (entdel b)
  )
)

;; After an Update rewrote tag from a re-measured boundary newB, newB takes
;; over the room (all tags of the old boundary move, the old one is erased).
;; Returns an undo record (tag oldB newB movedTags) for ct-bndry-undo-update.
;; Rooms V2 rooms (ROOM_DATA) are protected: an old tag never moves onto a
;; room (nil), and an old tag leaving a room moves alone, so the room's own
;; tags stay with it.
(defun ct-bndry-update (tag newB / oldB)
  (setq oldB (ct-tag-bndry tag))
  (cond
    ((null newB) nil)
    ((equal oldB newB) (list tag oldB newB nil))
    ((ct-bndry-room-p newB) nil)
    ((ct-bndry-room-p oldB)
     (if (ct-bndry-link tag newB) (list tag oldB newB (list tag)) nil))
    (oldB (list tag oldB newB (ct-bndry-replace oldB newB)))
    (T (ct-bndry-link tag newB) (list tag nil newB nil))
  )
)

;; --------------------------------------------------------------------------
;; Logged steps for the tag tools (tool = logger name, e.g. "HvacRoom").
;; Event BNDRY_LINK: action "linked" / "replaced" / "kept", tag_handle,
;; bndry_handle, old_bndry_handle, moved_count, success.
;; --------------------------------------------------------------------------

;; T when ent sits on a locked layer (its XDATA can't be written)
(defun ct-bndry-locked-p (ent / lay)
  (and ent (entget ent)
       (setq lay (tblsearch "LAYER" (cdr (assoc 8 (entget ent)))))
       (= 4 (logand 4 (cdr (assoc 70 lay)))))
)

;; Refuse a new tag on boundary b, telling the user and logging TAG_REFUSED:
;;   - b is a Rooms V2 room (ROOM_DATA): old-format tags never join a room,
;;     its tags are added with ROOMSTAG: returns T;
;;   - b is on a locked layer (the link couldn't be written): returns T;
;;   - one tag per tool per room: b already has a tag carrying appName
;;     (hint = what to do instead): returns that tag.
;; Returns nil when the room may be tagged.
(defun ct-bndry-refuse-same (tool b appName hint / other)
  (cond
    ((ct-bndry-room-p b)
     (princ "\nThis room is a Rooms room (V2.0). Add its tags with ROOMSTAG instead.")
     (ct-log-event tool "WARN" "TAG_REFUSED"
       (list (cons "reason"          "rooms_room")
             (cons "bndry_handle"    (ct-log-handle b))
             (cons "existing_handle" nil)
             (cons "existing_name"   nil)))
     T)
    ((ct-bndry-locked-p b)
     (princ (strcat "\nThe room's boundary is on locked layer " (cdr (assoc 8 (entget b)))
                    ". Unlock it to tag this room."))
     (ct-log-event tool "WARN" "TAG_REFUSED"
       (list (cons "reason"          "bndry_layer_locked")
             (cons "bndry_handle"    (ct-log-handle b))
             (cons "existing_handle" nil)
             (cons "existing_name"   nil)))
     T)
    ((setq other (ct-bndry-tag-with-app b appName))
     (progn
      (princ (strcat "\nRoom already tagged (" (ct-bndry-tag-name other appName) "). " hint))
      (ct-log-event tool "WARN" "TAG_REFUSED"
        (list (cons "reason"          "room_already_tagged")
              (cons "bndry_handle"    (ct-log-handle b))
              (cons "existing_handle" (ct-log-handle other))
              (cons "existing_name"   (ct-bndry-tag-name other appName))))
     )
     other)
    (T nil)
  )
)

;; Link a newly placed tag to boundary b and log it. Returns T on success.
(defun ct-bndry-link-new (tool tag b / ok)
  (setq ok (ct-bndry-link tag b))
  (ct-log-event tool (if ok "INFO" "WARN") "BNDRY_LINK"
    (list (cons "action"           "linked")
          (cons "tag_handle"       (ct-log-handle tag))
          (cons "bndry_handle"     (ct-log-handle b))
          (cons "old_bndry_handle" nil)
          (cons "moved_count"      0)
          (cons "success"          (ct-log-bool ok))))
  (if (not ok)
    (princ "\nWarning: the tag could not be linked to its room boundary (locked layer?).")
  )
  ok
)

;; ct-bndry-update with a BNDRY_LINK event. Returns its undo record.
(defun ct-bndry-update-log (tool tag newB / oldB oldH rec ok)
  (setq oldB (ct-tag-bndry tag)
        oldH (if oldB (ct-bndry-handle oldB))
        rec  (ct-bndry-update tag newB)
        ok   (equal (ct-tag-bndry tag) newB))
  (ct-log-event tool (if ok "INFO" "WARN") "BNDRY_LINK"
    (list (cons "action"           (cond ((null oldB) "linked") ((equal oldB newB) "kept") (T "replaced")))
          (cons "tag_handle"       (ct-log-handle tag))
          (cons "bndry_handle"     (ct-log-handle newB))
          (cons "old_bndry_handle" oldH)
          (cons "moved_count"      (length (nth 3 rec)))
          (cons "success"          (ct-log-bool ok))))
  (if (not ok)
    (princ "\nWarning: the tag could not be linked to its new room boundary (locked layer?).")
  )
  rec
)

;; Undo ct-bndry-update: bring the old boundary back (entdel restores an
;; entity erased in this session) and relink its tags, or unlink the tag.
(defun ct-bndry-undo-update (rec / oldB)
  (setq oldB (nth 1 rec))
  (cond
    ((null rec) nil)
    ((equal oldB (nth 2 rec)) nil)
    (oldB
     (if (not (entget oldB)) (entdel oldB))
     (foreach tg (nth 3 rec)
       (if (entget tg) (ct-bndry-link tg oldB))
     )
    )
    (T (ct-bndry-unlink (nth 0 rec)))
  )
)

;; Rename another tool's tag of the same room (FFEDIT's rename offer): the
;; first 1000 item of appName (the room name in ROOMTAG_DATA, ROOMAREA_DATA and
;; FFSPRINKLER_DATA) becomes newName, and a leading oldName in the MTEXT text
;; is replaced. Nothing else of that tag changes (values, its tool's counter).
;; Returns T when data and text were renamed, 'XDATA when the text didn't start
;; with oldName (only the data renamed), nil when nothing changed (a failed
;; text write is rolled back).
(defun ct-bndry-rename-tag (tag appName oldName newName / items out oldXdApp obj txt res)
  (if (and tag (entget tag) (setq items (ct-xdata-items tag appName)))
    (progn
      (setq oldXdApp (cons appName items)
            obj      (vlax-ename->vla-object tag)
            ;; raw contents: written back as they are, so format codes such
            ;; as \U+03D5 aren't turned into literal characters
            txt      (ct-tag-raw-text tag))
      (setq out (cons (cons 1000 newName) (cdr items)))
      (cond
        ;; the name must be the first item; anything else is left alone
        ((/= (car (car items)) 1000) nil)
        ((not (ct-replace-xdata-app tag (cons appName out))) nil)
        ;; text renamed only when it starts with the whole old name (followed
        ;; by the end, a space or a \P line break)
        ((not (and (> (strlen oldName) 0)
                   (= (substr txt 1 (strlen oldName)) oldName)
                   (or (= (strlen txt) (strlen oldName))
                       (member (substr txt (1+ (strlen oldName)) 1) '(" " "\\")))))
         'XDATA)
        ((vl-catch-all-error-p
           (setq res (vl-catch-all-apply 'vla-put-TextString
                       (list obj (strcat newName (substr txt (1+ (strlen oldName))))))))
         (ct-replace-xdata-app tag oldXdApp)
         nil)
        (T T)
      )
    )
    nil
  )
)

(princ)
