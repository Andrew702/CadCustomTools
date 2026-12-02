;;; ==========================================================================
;;; ChwNet/src/cn_term.lsp - Terminals (branch ends) and their CHW flow
;;; ==========================================================================
;;; A terminal is a picked point (the supply connection of a unit) plus either
;;; a HvacRoom room tag (ROOMTAG_DATA, flow read live at run time) or a typed
;;; flow. Several terminals linked to one room tag share its GPM equally, but
;;; only those that reach a pipe end in the network being sized (a terminal
;;; left behind by an erased branch gets nothing): cn-size-network divides.
;;; Each terminal loads the nearest open pipe end within *cn-match-rad* in the
;;; supply network and, separately, in the return network.

;; Room tag CHW flow: GPM, 0.0 when CHW is off on the tag, nil if not a room tag
(defun cn-roomtag-gpm (ent / xd)
  (setq xd (cdr (assoc "ROOMTAG_DATA" (cdr (assoc -3 (entget ent '("ROOMTAG_DATA")))))))
  (cond
    ((null xd) nil)
    ((< (length xd) 5) 0.0)
    ((/= (cdr (nth 3 xd)) 1) 0.0)
    (T (float (cdr (nth 4 xd))))
  )
)

(defun cn-roomtag-name (ent / xd)
  (setq xd (cdr (assoc "ROOMTAG_DATA" (cdr (assoc -3 (entget ent '("ROOMTAG_DATA")))))))
  (if xd (cdr (nth 0 xd)) "")
)

;; Terminal flows for a run: list of ((x y) gpm returnPt tagKey) and a warning
;; count. gpm is the whole room tag GPM (cn-size-network shares it between the
;; connected terminals of that tag); tagKey is the tag handle, "" for a typed
;; flow (never shared). Returns (flows missingTags)
(defun cn-terminal-flows (terms / out missing h e gpm key)
  (setq missing 0)
  (foreach tm terms
    (setq h (caddr tm) key "")
    (cond
      ((>= (cadddr tm) 0.0)
       (setq gpm (cadddr tm)))
      ((and (/= h "") (setq e (handent h)) (entget e) (setq gpm (cn-roomtag-gpm e)))
       (setq key (strcase h)))
      (T
       (setq gpm 0.0 missing (1+ missing)))
    )
    ;; returnPt set by Branches... (record items 5-6), else nil
    (setq out (cons (list (list (car tm) (cadr tm)) gpm
                          (if (nth 5 tm) (list (nth 4 tm) (nth 5 tm)) nil)
                          key)
                    out))
  )
  (list (reverse out) missing)
)

;; Draw an X marker (WCS point) with grdraw
(defun cn-draw-x (pt size color / p a b c d)
  (setq p (trans (list (car pt) (cadr pt) 0.0) 0 1)
        a (polar p (* 0.25 pi) size)
        b (polar p (* 1.25 pi) size)
        c (polar p (* 0.75 pi) size)
        d (polar p (* 1.75 pi) size))
  (grdraw a b color)
  (grdraw c d color)
)

(defun cn-show-terminals (terms / sz)
  (setq sz (* 0.5 *cn-height*))
  (if (<= sz 0.0) (setq sz 100.0))
  (redraw)
  (foreach tm terms
    (cn-draw-x (list (car tm) (cadr tm)) sz (if (= (caddr tm) "") 2 3))
  )
)

;; Index of the stored terminal nearest pt within radius, or nil
(defun cn-find-terminal (terms pt radius / i best d)
  (setq i 0)
  (foreach tm terms
    (setq d (distance (list (car tm) (cadr tm)) (cn-pt2 pt)))
    (if (and (<= d radius) (or (null best) (< d (cdr best))))
      (setq best (cons i d))
    )
    (setq i (1+ i))
  )
  (if best (car best) nil)
)

;; Ask for the flow of a terminal at WCS point wpt: a room tag, or a typed
;; value with Value. Logs TERM_ADDED. Returns the terminal record
;; (x y tagHandle gpmOverride), or nil when no flow was given.
(defun cn-pick-flow (wpt / sel ent gpm kw)
  (while (and (null ent) (null kw))
    (setvar "ERRNO" 0)
    (initget "Value")
    (setq sel (entsel "\nSelect the room tag for this terminal [Value] <Value>: "))
    (cond
      ((and (null sel) (= (getvar "ERRNO") 7))
       (princ "\nNothing selected."))
      ((or (null sel) (= sel "Value")) (setq kw "Value"))
      ((null (cn-roomtag-gpm (car sel)))
       (princ "\nThat is not a HvacRoom tag (no ROOMTAG_DATA)."))
      (T (setq ent (car sel)))
    )
  )
  (if (null ent)
    (progn
      (initget 4)
      (setq gpm (getreal "\nFlow at this terminal (gpm): "))
    )
  )
  (if (or ent gpm)
    (progn
      (cn-log-event "INFO" "TERM_ADDED"
        (list (cons "x" (car wpt)) (cons "y" (cadr wpt))
              (cons "tag_handle" (if ent (cdr (assoc 5 (entget ent))) ""))
              (cons "room" (if ent (cn-roomtag-name ent) ""))
              (cons "tag_gpm" (if ent (cn-roomtag-gpm ent) 0.0))
              (cons "typed_gpm" (if gpm (float gpm) -1.0))))
      (list (float (car wpt)) (float (cadr wpt))
            (if ent (cdr (assoc 5 (entget ent))) "")
            (if ent -1.0 (float gpm)))
    )
    nil
  )
)

;; Clear terminals (dialog button): asks Yes/No, default No. Riser points are
;; kept. Returns the number of terminals deleted.
(defun cn-clear-terminals (/ n kw)
  (setq n (length (cn-get-terminals)))
  (if (= n 0)
    (progn (princ "\nNo terminals stored in this drawing.") 0)
    (progn
      (initget "Yes No")
      (setq kw (getkword (strcat "\nDelete all " (itoa n) " terminal(s)? [Yes/No] <No>: ")))
      (if (= kw "Yes")
        (progn
          (cn-set-terminals nil)
          (cn-log-event "INFO" "TERMS_CLEARED" (list (cons "count" n)))
          (princ (strcat "\n" (itoa n) " terminal(s) deleted. Riser points are kept."))
          n
        )
        (progn (princ "\nNothing deleted.") 0)
      )
    )
  )
)

;; Interactive terminal editing. Returns (added removed).
(defun cn-pick-terminals (/ terms pt wpt term keepGoing added removed idx)
  (setq terms     (cn-get-terminals)
        added     0
        removed   0
        keepGoing T)
  (princ (strcat "\n" (itoa (length terms)) " terminal(s) stored in this drawing (green = room tag, yellow = typed flow)."))
  (while keepGoing
    (cn-show-terminals terms)
    (initget "Remove Done")
    (setq pt (getpoint "\nTerminal point (supply connection) [Remove/Done] <Done>: "))
    (cond
      ((or (null pt) (= pt "Done"))
       (setq keepGoing nil))
      ((= pt "Remove")
       (setq pt (getpoint "\nPick near the terminal to remove: "))
       (if pt
         (progn
           (setq idx (cn-find-terminal terms (trans pt 1 0) *cn-match-rad*))
           (if idx
             (progn
               (cn-log-event "INFO" "TERM_REMOVED"
                 (list (cons "x" (car (nth idx terms))) (cons "y" (cadr (nth idx terms)))
                       (cons "tag_handle" (caddr (nth idx terms)))))
               (setq terms   (vl-remove (nth idx terms) terms)
                     removed (1+ removed))
               (cn-set-terminals terms)
             )
             (princ "\nNo terminal there.")
           )
         )
       ))
      (T
       (setq wpt  (trans pt 1 0)
             term (cn-pick-flow wpt))
       (if term
         (progn
           (setq terms (append terms (list term))
                 added (1+ added))
           (cn-set-terminals terms)
         )
       ))
    )
  )
  (redraw)
  (list added removed)
)

(princ)
