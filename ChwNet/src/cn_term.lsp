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

;; --------------------------------------------------------------------------
;; Persistent markers: real LINE / TEXT objects on *cn-mark-layer* (created
;; no-plot), tagged with XDATA CHWNET_MARK (1000 kind) (1000 svc), so zoom and
;; regen keep them and ChwNet only ever erases its own markers.
;;   kind "T" terminal (svc ""): X + label, green = room tag, yellow = typed,
;;        red = room tag missing
;;   kind "U" terminal reaching no pipe end (magenta X), "O" open pipe end
;;        without a terminal (red X), "L" loop edge (yellow line): per svc,
;;        replaced by each sizing run of that svc
;; *cn-mark-on* "0" turns markers off (the zwtest suite does, except its
;; markers case).
;; --------------------------------------------------------------------------

;; Marker layer, created no-plot the first time
;; (never the current layer: markers on a pipe layer would be read as pipe)
(defun cn-mark-lay (/ nm o)
  (setq nm (if (or (null *cn-mark-layer*) (= *cn-mark-layer* "") (= *cn-mark-layer* "<Current>"))
             "CHWMarkers"
             *cn-mark-layer*))
  (if (not (tblsearch "LAYER" nm))
    (progn
      (cn-ensure-layer nm)
      (setq o (vl-catch-all-apply 'vla-Item
                (list (vla-get-Layers (vla-get-ActiveDocument (vlax-get-acad-object))) nm)))
      (if (not (vl-catch-all-error-p o))
        (vl-catch-all-apply 'vla-put-Plottable (list o :vlax-false)))
    )
  )
  nm
)

;; Marker size: the pipe tag height (100 when unset)
(defun cn-mark-size () (if (> *cn-height* 0.0) *cn-height* 100.0))

;; entmake one marker entity (ed starts with its (0 . type)); returns ename or nil
(defun cn-mark-make (ed kind svc)
  (regapp "CHWNET_MARK")
  (if (entmake (append ed (list (cons 8 (cn-mark-lay)) '(67 . 0)   ; model space
                                (list -3 (list "CHWNET_MARK" (cons 1000 kind) (cons 1000 svc))))))
    (entlast)
    nil
  )
)

;; Erase ChwNet markers whose kind is in kinds (and svc = svc unless svc is nil).
;; A locked marker layer is unlocked for the erase and locked again, so markers
;; never pile up.
(defun cn-mark-erase (kinds svc / ss i e xd lays lyrs lo relock)
  (setq ss (ssget "_X" '((-3 ("CHWNET_MARK"))))
        i  0)
  (if ss
    (progn
      (repeat (sslength ss)
        (setq e  (ssname ss i)
              i  (1+ i)
              xd (cdr (assoc "CHWNET_MARK" (cdr (assoc -3 (entget e '("CHWNET_MARK")))))))
        (if (and xd (member (cdr (nth 0 xd)) kinds)
                 (or (null svc) (= (cdr (nth 1 xd)) svc)))
          (setq lays (cons e lays)))
      )
      (setq lyrs (vla-get-Layers (vla-get-ActiveDocument (vlax-get-acad-object))))
      (foreach nm (mapcar '(lambda (x) (cdr (assoc 8 (entget x)))) lays)
        (if (and (not (member nm relock))
                 (not (vl-catch-all-error-p (setq lo (vl-catch-all-apply 'vla-Item (list lyrs nm)))))
                 (= (vla-get-Lock lo) :vlax-true))
          (progn
            (vl-catch-all-apply 'vla-put-Lock (list lo :vlax-false))
            (setq relock (cons nm relock))))
      )
      (foreach x lays (vl-catch-all-apply 'entdel (list x)))
      (foreach nm relock
        (vl-catch-all-apply 'vla-put-Lock (list (vla-Item lyrs nm) :vlax-true)))
    )
  )
  (princ)
)

;; X of half-size size at WCS point pt
(defun cn-mark-x (pt size color kind svc / x y)
  (if (= *cn-mark-on* "1")
    (progn
      (setq x (car pt) y (cadr pt))
      (cn-mark-make (list '(0 . "LINE") (cons 62 color)
                          (list 10 (- x size) (- y size) 0.0) (list 11 (+ x size) (+ y size) 0.0))
                    kind svc)
      (cn-mark-make (list '(0 . "LINE") (cons 62 color)
                          (list 10 (- x size) (+ y size) 0.0) (list 11 (+ x size) (- y size) 0.0))
                    kind svc)
    )
  )
)

(defun cn-mark-line (a b color kind svc)
  (if (= *cn-mark-on* "1")
    (cn-mark-make (list '(0 . "LINE") (cons 62 color)
                        (list 10 (car a) (cadr a) 0.0) (list 11 (car b) (cadr b) 0.0))
                  kind svc)
  )
)

(defun cn-mark-text (pt text h color kind svc)
  (if (= *cn-mark-on* "1")
    (cn-mark-make (list '(0 . "TEXT") (cons 62 color)
                        (list 10 (car pt) (cadr pt) 0.0) (cons 40 (float h)) (cons 1 text))
                  kind svc)
  )
)

;; Rebuild the terminal markers: X + "room gpm" label per stored terminal.
;; The label shows the room tag's whole GPM (shared between its connected
;; terminals at sizing) or the typed flow.
(defun cn-mark-terminals (terms / sz e gpm txt col)
  (cn-mark-erase '("T") nil)
  (if (= *cn-mark-on* "1")
    (progn
      (setq sz (cn-mark-size))
      (foreach tm terms
        (setq col 3 gpm nil e nil)
        (cond
          ((>= (cadddr tm) 0.0)
           (setq col 2
                 txt (strcat (rtos (cadddr tm) 2 *cn-prec*) " gpm (typed)")))
          ((and (/= (caddr tm) "") (setq e (handent (caddr tm))) (entget e)
                (setq gpm (cn-roomtag-gpm e)))
           (setq txt (strcat (cn-roomtag-name e) " " (rtos gpm 2 *cn-prec*) " gpm")))
          (T
           (setq col 1 txt "room tag missing"))
        )
        (cn-mark-x (list (car tm) (cadr tm)) (* 0.5 sz) col "T" "")
        (cn-mark-text (list (+ (car tm) (* 0.7 sz)) (+ (cadr tm) (* 0.2 sz)))
                      txt (* 0.5 sz) col "T" "")
      )
    )
  )
  (princ)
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
          (cn-mark-erase '("T" "U") nil)   ; their markers go too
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
(defun cn-pick-terminals (/ terms pt wpt term keepGoing added removed idx dirty)
  (setq terms     (cn-get-terminals)
        added     0
        removed   0
        dirty     T
        keepGoing T)
  (princ (strcat "\n" (itoa (length terms)) " terminal(s) stored in this drawing (green = room tag, yellow = typed flow; markers on the marker layer)."))
  (while keepGoing
    (if dirty (cn-mark-terminals terms))   ; persistent X + label, only after a change
    (setq dirty nil)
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
                     removed (1+ removed)
                     dirty   T)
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
                 added (1+ added)
                 dirty T)
           (cn-set-terminals terms)
         )
       ))
    )
  )
  (redraw)
  (list added removed)
)

(princ)
