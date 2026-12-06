;;; ==========================================================================
;;; HvacRoom/TagMigrate.lsp - old-drawing migration (ZWCAD), loaded separately
;;; Commands: TAGMIGRATE
;;;
;;; Links every HvacRoom (ROOMTAG_DATA), RoomTag (ROOMAREA_DATA) and
;;; FireSprinkler (FFSPRINKLER_DATA) tag in the current space that has no room
;;; boundary link to the boundary of its room (common/ct_bndry.lsp):
;;;   - -boundary at the tag's insertion point; tags of one room share it
;;;     (a linked boundary with the same outline is reused);
;;;   - a new boundary goes on the current layer and is marked as made by
;;;     the tools;
;;;   - the old tag-to-tag item (1005) is dropped from a tag once it is linked,
;;;     and kept on tags that couldn't be linked.
;;;   - then stacked boundaries (same extents, tags of different tools) are
;;;     merged onto one (tgm-merge-stacked) when the moving tags sit inside
;;;     the kept outline; it also repairs drawings from an earlier run. A pair
;;;     not merged (a tag outside the kept outline, locked layer) is counted
;;;     and its boundaries are left selected.
;;; Skipped and listed: no closed boundary at the tag, a second tag of the same
;;; tool in one room, old in-place tags (ROOMTAG_DATA + FFSPRINKLER_DATA: run
;;; FFUNAPPEND first), locked layers. Skipped tags are left selected.
;;; Loads common/ itself (the CadCustomTools root must be on the Support File
;;; Search Path). One undo group: U reverts. No log run (one-time command, like
;;; FFUNAPPEND).
;;; ==========================================================================

(vl-load-com)

(setq *tgm-apps* '("ROOMTAG_DATA" "ROOMAREA_DATA" "FFSPRINKLER_DATA"))

;; Load common/ unless a tool already did. Returns T when ct_bndry is there.
(defun tgm-load-common (/ p)
  ;; reload when missing or older than this file (ct-bndry-same-extents-p is newest)
  (if (and (not ct-bndry-same-extents-p) (setq p (findfile "common/ct_boot.lsp")))
    (progn
      (load p)
      (ct-load-common (strcat (vl-filename-directory p) "/"))
    )
  )
  (and ct-bndry-same-extents-p ct-bndry-mark-made ct-bndry-space ct-get-area-at T)
)

;; Tag tool app on an MTEXT: the one of *tgm-apps* it carries, "BOTH" for an
;; old in-place tag (ROOMTAG_DATA + FFSPRINKLER_DATA), or nil
(defun tgm-tag-app (ent / xd apps)
  (setq xd (cdr (assoc -3 (entget ent *tgm-apps*))))
  (foreach a *tgm-apps*
    (if (assoc a xd) (setq apps (cons a apps)))
  )
  (cond
    ((and (member "ROOMTAG_DATA" apps) (member "FFSPRINKLER_DATA" apps)) "BOTH")
    (apps (car apps))
    (T nil)
  )
)

;; Drop old (1005 . tag) items from the tag's own app (ROOMTAG_DATA item 8,
;; FFSPRINKLER_DATA item 9; ROOMAREA_DATA has none). Returns T when one was dropped.
(defun tgm-drop-old-link (ent app / items)
  (setq items (ct-xdata-items ent app))
  (if (assoc 1005 items)
    (progn
      (ct-replace-xdata-app ent (cons app (vl-remove-if '(lambda (it) (= (car it) 1005)) items)))
      T
    )
    nil
  )
)

;; Room boundary at a tag (UCS point pt): -boundary in a view zoomed close to
;; the tag (fast: it only searches what is on screen), then, if that finds no
;; closed room (room bigger than the view), once more at ZOOM Extents.
(defun tgm-detect (pt height / res)
  (command "_.ZOOM" "_C" "_non" pt (* 150.0 height))
  (if (null (setq res (ct-bndry-detect-at pt T T)))
    (progn
      (command "_.ZOOM" "_E")
      (setq res (ct-bndry-detect-at pt T T))
    )
  )
  ;; old-format tags never join a Rooms V2 room (ROOM_DATA): treated as no
  ;; boundary, so the tag is listed and left for ROOMSMIGRATE
  (if (and res (ct-bndry-room-p (cadr res)))
    (setq res nil)
  )
  res
)

;; Tool apps of the tags linked to boundary b (tgm-tag-app of each)
(defun tgm-bndry-apps (b)
  (mapcar 'tgm-tag-app (ct-bndry-tags b))
)

;; T when the insertion point of every tag linked to boundary b lies inside
;; the outline of boundary keep
(defun tgm-tags-inside-p (b keep / pts ok)
  (setq pts (ct-pline-pts keep)
        ok  T)
  (foreach tg (ct-bndry-tags b)
    (if (not (ct-pt-in-poly-p (cdr (assoc 10 (entget tg))) pts)) (setq ok nil))
  )
  ok
)

;; Merge stacked room boundaries: linked closed LWPOLYLINEs in the current
;; space with the same extents (ct-bndry-same-extents-p) whose tags all come
;; from different tools (e.g. an HVAC tag on one, a sprinkler tag on the
;; other, from a -boundary that traced a bad outline at one of them) and whose
;; moving tags sit inside the kept outline (tgm-tags-inside-p). The
;; tags move onto one boundary (positive area first, then fewer vertices) and
;; the other is erased if the tools made it (ct-bndry-replace, all or nothing).
;; Returns (merged failed outside skipSs): failed = locked layer, outside = a
;; moving tag outside the kept outline; both pairs' boundaries are added to
;; selection set skipSs.
(defun tgm-merge-stacked (skipSs / ss i e ab lst cur o keep dup apps1 apps2 nMerged nFail nOut)
  (setq nMerged 0 nFail 0 nOut 0
        ss (ssget "_X" (list '(0 . "LWPOLYLINE") '(-4 . "&") '(70 . 1)
                             (cons 410 (ct-bndry-space)) (list -3 (list "BNDRYTAGS_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq e (ssname ss i)
            i (1+ i))
      ;; (ename area bbox vertexCount)
      ;; Rooms V2 room outlines (ROOM_DATA) are never merged
      (if (and (ct-bndry-tags e) (not (ct-bndry-room-p e)) (setq ab (ct-bndry-area-bbox e)))
        (setq lst (cons (list e (car ab) (cadr ab)
                              (length (vl-remove-if-not '(lambda (x) (= (car x) 10)) (entget e))))
                        lst))
      )
    )
  )
  (while lst
    (setq cur (car lst)
          lst (cdr lst))
    (foreach o lst
      (if (and (entget (car cur)) (entget (car o))
               (ct-bndry-same-extents-p (caddr cur) (caddr o))
               (setq apps1 (tgm-bndry-apps (car cur)))
               (setq apps2 (tgm-bndry-apps (car o)))
               (not (member "BOTH" apps1))
               (not (member "BOTH" apps2))
               (not (vl-some '(lambda (a) (member a apps2)) apps1)))
        (progn
          (if (and (> (cadr o) 1e-9)
                   (or (<= (cadr cur) 1e-9) (< (cadddr o) (cadddr cur))))
            (setq keep o   dup cur)
            (setq keep cur dup o)
          )
          ;; two different rooms can share extents (a split by a diagonal
          ;; wall): merge only when the moving tags sit inside the kept outline
          (cond
            ((not (tgm-tags-inside-p (car dup) (car keep)))
             (setq nOut   (1+ nOut)
                   skipSs (ssadd (car keep) (ssadd (car dup) skipSs))))
            ((ct-bndry-replace (car dup) (car keep))
             (setq nMerged (1+ nMerged)
                   cur     keep))
            (T
             (setq nFail  (1+ nFail)
                   skipSs (ssadd (car keep) (ssadd (car dup) skipSs))))
          )
        )
      )
    )
  )
  (list nMerged nFail nOut skipSs)
)

;; Every MTEXT in the current space carrying one of the tag apps
(defun tgm-collect (/ out ss i e)
  (foreach a *tgm-apps*
    (if (setq ss (ssget "_X" (list '(0 . "MTEXT") (cons 410 (ct-bndry-space)) (list -3 (list a)))))
      (progn
        (setq i 0)
        (repeat (sslength ss)
          (setq e (ssname ss i)
                i (1+ i))
          (if (not (member e out)) (setq out (cons e out)))
        )
      )
    )
  )
  (reverse out)
)

(defun c:TAGMIGRATE (/ *error* oldEcho tags tag app res b ok skipSs fresh zoomed
                       viewCtr viewSize nDone nTotal ht merged i grip
                       nLinked nNew nReused nAlready nNoBndry nDup nOld nFail nDropped)
  (defun *error* (msg)
    ;; the boundary of the tag being processed goes if nothing links to it yet
    (if (and fresh (entget fresh) (null (ct-bndry-tags fresh))) (entdel fresh))
    (if zoomed (vl-catch-all-apply 'vl-cmdf (list "_.ZOOM" "_C" "_non" viewCtr viewSize)))
    (if ct-undo-end (ct-undo-end))
    (if oldEcho (setvar "CMDECHO" oldEcho))
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (if (not (tgm-load-common))
    (princ "\nTAGMIGRATE: could not load CadCustomTools common/ (add the CadCustomTools root to the Support File Search Path).")
    (progn
      (setq oldEcho  (getvar "CMDECHO")
            nLinked  0 nNew 0 nReused 0 nAlready 0 nNoBndry 0 nDup 0 nOld 0 nFail 0 nDropped 0
            skipSs   (ssadd)
            tags     (tgm-collect))
      (setvar "CMDECHO" 0)
      (princ (strcat "\nTAGMIGRATE: " (itoa (length tags)) " room tag(s) found. New boundaries go on layer "
                     (getvar "CLAYER") "."))
      (ct-undo-begin)
      ;; the view is zoomed to each tag (-boundary only sees what is on
      ;; screen) and put back at the end
      (setq viewCtr  (getvar "VIEWCTR")
            viewSize (getvar "VIEWSIZE")
            zoomed   T
            nDone    0
            nTotal   (length tags))
      (foreach tag tags
        (setq app   (tgm-tag-app tag)
              fresh nil
              nDone (1+ nDone))
        (if (or (= (rem nDone 10) 0) (= nDone nTotal))
          (progn
            (princ (strcat "\rTAGMIGRATE: tag " (itoa nDone) "/" (itoa nTotal)
                           ", " (itoa nLinked) " linked so far...   "))
            (princ)
          )
        )
        (cond
          ((ct-tag-bndry tag)
           (setq nAlready (1+ nAlready)))
          ((= app "BOTH")
           (setq nOld (1+ nOld) skipSs (ssadd tag skipSs)))
          ;; islands off: the click is inside the tag's own text, which island
          ;; detection would treat as an island (the largest outline is kept anyway)
          ((null (setq ht  (cdr (assoc 40 (entget tag)))
                       res (tgm-detect (trans (cdr (assoc 10 (entget tag))) 0 1)
                                       (if (and ht (> ht 0.0)) ht (/ viewSize 150.0)))))
           (setq nNoBndry (1+ nNoBndry) skipSs (ssadd tag skipSs)))
          (T
           (setq b     (cadr res)
                 fresh (if (caddr res) b))
           (cond
             ;; one tag per tool per room
             ((ct-bndry-tag-with-app b app)
              (setq nDup (1+ nDup) skipSs (ssadd tag skipSs)))
             ((not (setq ok (and (not (ct-bndry-locked-p b)) (ct-bndry-link tag b))))
              (setq nFail (1+ nFail) skipSs (ssadd tag skipSs)))
             (T
              (setq nLinked (1+ nLinked))
              (if (caddr res)
                (progn (ct-bndry-mark-made b) (setq nNew (1+ nNew)))
                (setq nReused (1+ nReused)))
              (if (tgm-drop-old-link tag app) (setq nDropped (1+ nDropped)))
             )
           )
           ;; a fresh boundary nobody linked to is not kept
           (if (and (caddr res) (entget b) (null (ct-bndry-tags b))) (entdel b))
          )
        )
      )
      (setq fresh  nil
            merged (tgm-merge-stacked skipSs)
            skipSs (cadddr merged))
      (command "_.ZOOM" "_C" "_non" viewCtr viewSize)
      (setq zoomed nil)
      (ct-undo-end)
      (setvar "CMDECHO" oldEcho)
      (princ (strcat "\nTAGMIGRATE: " (itoa nLinked) " tag(s) linked (" (itoa nNew) " new boundaries, "
                     (itoa nReused) " shared), " (itoa nAlready) " already linked, "
                     (itoa nDropped) " old tag-to-tag link(s) dropped."))
      (princ (strcat "\nStacked boundaries (same extents, tags of different tools): "
                     (itoa (car merged)) " merged"
                     (if (> (cadr merged) 0)
                       (strcat ", " (itoa (cadr merged)) " not merged (locked layer)")
                       "")
                     (if (> (caddr merged) 0)
                       (strcat ", " (itoa (caddr merged)) " not merged (a tag outside the kept outline)")
                       "")
                     (if (> (+ (cadr merged) (caddr merged)) 0)
                       "; their boundaries are left selected."
                       ".")))
      ;; a boundary of a pair not merged may have been erased by a later merge
      (setq i 0 grip (ssadd))
      (repeat (sslength skipSs)
        (if (entget (ssname skipSs i)) (ssadd (ssname skipSs i) grip))
        (setq i (1+ i)))
      (if (> (sslength grip) 0) (sssetfirst nil grip))
      (if (> (+ nNoBndry nDup nOld nFail) 0)
        (progn
          (princ (strcat "\nSkipped and left selected: " (itoa nNoBndry) " with no closed boundary at the tag, "
                         (itoa nDup) " second tag of the same tool in one room, "
                         (itoa nOld) " old in-place tag(s) (run FFUNAPPEND first), "
                         (itoa nFail) " on a locked layer."))
        )
      )
      (princ "\nU undoes the whole migration.")
    )
  )
  (princ)
)

(princ "\nTagMigrate loaded. Command: TAGMIGRATE")
(princ)
