;;; ==========================================================================
;;; FloorModel/src/fm_model.lsp - Build one floor's model: Floor Config,
;;; spaces, elements and the FMCHECK issues (plan Phase 1)
;;; ==========================================================================
;;; Everything here works in drawing units; fm_json.lsp turns it into metres.
;;; A model is an alist: "config" "factor" "spaces" "polys" "segs" "issues" "stats".
;;; An issue is an alist: "level" ("ERROR"/"WARN") "code" "msg" "ents" "pt".

;; --------------------------------------------------------------------------
;; Issues
;; --------------------------------------------------------------------------

(defun fm-issue (level code msg ents pt)
  (list (cons "level" level) (cons "code" code) (cons "msg" msg) (cons "ents" ents) (cons "pt" pt))
)

(defun fm-issue-errors (issues)
  (vl-remove-if-not '(lambda (is) (= (fm-get is "level") "ERROR")) issues)
)

;; --------------------------------------------------------------------------
;; Floor Config data: FMCONFIG_DATA = (1070 . 1) (1000 . level) (1000 . units)
;; (1040 . ftf) (1040 . ceiling) (1040 . beam) (1070 . typical) (1000 . plant)
;; [(1005 . labelHandle)]. Heights in metres.
;; --------------------------------------------------------------------------

;; Problem with a set of Floor Config values, or nil when they are valid
(defun fm-config-check-vals (level units ftf ceil beam typ plant)
  (cond
    ((or (/= (type level) 'STR) (= (vl-string-trim " " level) "")) "Level name is empty.")
    ((not (member units *fm-units*)) "Drawing units must be mm, cm or m.")
    ((not (member plant *fm-plants*)) "Plant location must be Roof or Basement.")
    ((not (and (numberp ftf) (> ftf 0.0))) "Floor-to-floor height must be more than 0.")
    ((not (and (numberp ceil) (> ceil 0.0) (< ceil ftf)))
     "False ceiling height must be more than 0 and less than floor-to-floor.")
    ((not (and (numberp beam) (>= beam 0.0) (< beam ftf)))
     "Beam depth must be 0 or more and less than floor-to-floor.")
    ((not (and (= (type typ) 'INT) (>= typ 1))) "Typical floor count must be a whole number, 1 or more.")
    (T nil)
  )
)

(defun fm-config-items (level units ftf ceil beam typ plant)
  (list (cons 1070 1) (cons 1000 level) (cons 1000 units) (cons 1040 (float ftf))
        (cons 1040 (float ceil)) (cons 1040 (float beam)) (cons 1070 typ) (cons 1000 plant))
)

;; (level units ftf ceil beam typ plant) from FMCONFIG_DATA items, or nil
(defun fm-config-parse (items / v)
  (setq v (mapcar 'cdr (vl-remove-if '(lambda (it) (= (car it) 1005)) items)))
  (if (and (= (length v) 8)
           (= (type (nth 1 v)) 'STR) (= (type (nth 2 v)) 'STR)
           (numberp (nth 3 v)) (numberp (nth 4 v)) (numberp (nth 5 v))
           (= (type (nth 6 v)) 'INT) (= (type (nth 7 v)) 'STR))
    (cdr v)
    nil
  )
)

;; Label text of a Floor Config, e.g. "L03 · FTF 3.6 · CH 2.8 · Beam 0.6 · ×8 · Roof"
(defun fm-config-label (vals / dot)
  (setq dot " \\U+00B7 ")
  (strcat (nth 0 vals) dot "FTF " (ct-num-str (nth 2 vals)) dot "CH " (ct-num-str (nth 3 vals))
          dot "Beam " (ct-num-str (nth 4 vals)) dot "\\U+00D7" (itoa (nth 5 vals)) dot (fm-cap (nth 6 vals)))
)

;; Floor Config record of polyline e:
;;   "ent" "handle" "vals" (level units ftf ceil beam typ plant) "factor"
;;   "outline" "bbox" "bad" (nil, or why it can't be used)
(defun fm-config-read (e settings / vals bad f shape pts)
  (setq vals (fm-config-parse (ct-xdata-items e "FMCONFIG_DATA"))
        bad  (cond ((null vals) "The Floor Config data is missing or unreadable.")
                   (T (apply 'fm-config-check-vals vals)))
        f    (if vals (fm-units-factor (nth 1 vals))))
  (if (= (cdr (assoc 0 (entget e))) "LWPOLYLINE")
    (setq shape (fm-lwpoly-shape e (/ (fm-setting settings "arc_seg_max_m") (if f f 0.001)))))
  (if shape
    (setq pts (fm-merge-pts (cdr shape) (/ (fm-setting settings "merge_tol_m") (if f f 0.001)))))
  (if (and (null bad) (not (and shape (car shape) (cddr pts))))
    (setq bad "The floor outline isn't a closed polyline."))
  (list (cons "ent" e) (cons "handle" (ct-bndry-handle e)) (cons "vals" vals) (cons "factor" f)
        (cons "outline" pts) (cons "bbox" (if pts (fm-bbox pts))) (cons "bad" bad))
)

;; Level name of a config record ("?" when unreadable)
(defun fm-config-level (cfg)
  (if (fm-get cfg "vals") (car (fm-get cfg "vals")) "?")
)

;; Every Floor Config polyline in model space (enames)
(defun fm-config-ents (/ ss i out)
  (setq ss (ssget "_X" '((0 . "LWPOLYLINE") (410 . "Model") (-3 ("FMCONFIG_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq out (cons (ssname ss i) out)
            i   (1+ i))
    )
  )
  (reverse out)
)

;; Newest Floor Config (highest handle) that reads cleanly, or nil
(defun fm-config-newest (settings / best bestN n cfg)
  (foreach e (fm-config-ents)
    (setq n (fm-hex->int (ct-bndry-handle e)))
    (if (and (or (null bestN) (> n bestN))
             (setq cfg (fm-config-read e settings))
             (fm-get cfg "vals"))
      (setq best cfg bestN n))
  )
  best
)

;; Hex handle string -> integer (handles only grow, so a higher one is newer)
(defun fm-hex->int (s / n ch)
  (setq n 0)
  (foreach ch (vl-string->list (strcase s))
    (setq n (+ (* n 16) (if (<= ch 57) (- ch 48) (- ch 55))))
  )
  n
)

;; --------------------------------------------------------------------------
;; Spaces and tags
;; --------------------------------------------------------------------------

;; Polygon of a room boundary (closed LWPOLYLINE, CIRCLE, or a HATCH's largest
;; loop), or nil when it can't be read, isn't closed or has no area
(defun fm-ent-polygon (e segMax tol / typ sh pts best a ba)
  (setq typ (cdr (assoc 0 (entget e))))
  (cond
    ((= typ "LWPOLYLINE") (if (and (setq sh (fm-lwpoly-shape e segMax)) (car sh)) (setq pts (cdr sh))))
    ((= typ "CIRCLE") (setq pts (cdr (fm-circle-shape e segMax))))
    ((= typ "HATCH")
     ;; a boundary that stops at an ellipse or spline edge can't be read
     (setq sh (fm-hatch-loops e segMax))
     (if (cdr sh)
       (foreach lp (car sh)
         (setq a (fm-poly-area lp))
         (if (or (null ba) (> a ba)) (setq best lp ba a))))
     (setq pts best))
  )
  (if pts (setq pts (fm-merge-pts pts tol)))
  (if (and (cddr pts) (> (fm-poly-area pts) (* tol tol)))
    pts
    nil
  )
)

;; (tool name type area chwEn gpm) of a room tag, or (tool) when its data is
;; unreadable, or nil when it carries none of the tag apps
(defun fm-tag-read (tag / app items v tool en)
  (foreach a *fm-tag-apps*
    (if (and (null app) (setq items (ct-xdata-items tag (car a))))
      (setq app (car a) tool (cdr a)))
  )
  (cond
    ((null app) nil)
    ((not (and (setq v (mapcar 'cdr items))
               (>= (length v) 3)
               (= (type (nth 0 v)) 'STR) (= (type (nth 1 v)) 'STR) (numberp (nth 2 v))))
     (list tool))
    (T
     ;; legacy HvacRoom tags have only 3 items (ZWCAD's nth past the end is unsafe)
     (setq en (and (= tool "HvacRoom") (>= (length v) 5) (= (nth 3 v) 1) (numberp (nth 4 v))))
     (list tool (nth 0 v) (nth 1 v) (float (nth 2 v)) en (if en (float (nth 4 v)) 0.0)))
  )
)

(defun fm-same-text-p (a b)
  (= (strcase (vl-string-trim " " a)) (strcase (vl-string-trim " " b)))
)

;; Linked room boundaries (enames with at least one tag) in model space
(defun fm-linked-bndrys (/ ss i e out)
  (setq ss (ssget "_X" '((410 . "Model") (-3 ("BNDRYTAGS_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq e (ssname ss i)
            i (1+ i))
      (if (ct-bndry-tags e) (setq out (cons e out)))
    )
  )
  (reverse out)
)

;; Bbox centre of any entity (WCS 2D), or nil
(defun fm-ent-mid (e / ab)
  (if (setq ab (ct-bndry-area-bbox e)) (fm-bbox-mid (cadr ab)))
)

;; Build the spaces of the floor. Returns (spaces . issues).
(defun fm-build-spaces (cfg settings rtypes / outline f segMax tol pos pts tags recs tools prime
                                         names types sp spaces issues areaM2 hvac gpm cat
                                         mid lim id)
  (setq outline (fm-get cfg "outline")
        f       (fm-get cfg "factor")
        segMax  (/ (fm-setting settings "arc_seg_max_m") f)
        tol     (/ (fm-setting settings "merge_tol_m") f)
        lim     (fm-setting settings "area_mismatch_pct"))
  (foreach b (fm-linked-bndrys)
    (setq pts (fm-ent-polygon b segMax tol)
          id  (ct-bndry-handle b))
    (cond
      ((null pts)
       (if (and (setq mid (fm-ent-mid b)) (fm-pt-in-or-on-p mid outline tol))
         (setq issues (cons (fm-issue "ERROR" "bndry_unreadable"
                              "A room boundary isn't closed, has zero area, or can't be read." (list b) nil)
                            issues))))
      ((= (setq pos (fm-poly-vs-outline pts outline tol)) 'out) nil)
      ((= pos 'cross)
       (setq issues (cons (fm-issue "ERROR" "space_crosses_outline"
                            "A room boundary crosses the floor outline." (list b) nil)
                          issues)))
      (T
       ;; one space; read its tags
       (setq tags  (ct-bndry-tags b)
             recs  nil
             tools nil)
       (foreach tg tags
         (setq sp (fm-tag-read tg))
         (cond
           ((null sp) nil)
           ((null (cdr sp))
            (setq issues (cons (fm-issue "ERROR" "tag_unreadable"
                                 (strcat "A " (car sp) " tag's data can't be read.") (list tg) nil)
                               issues)))
           ((member (car sp) tools)
            (setq issues (cons (fm-issue "ERROR" "same_tool_twice"
                                 (strcat "Two " (car sp) " tags on one room boundary.") (list b tg) nil)
                               issues)))
           (T (setq tools (cons (car sp) tools)
                    recs  (cons (cons tg sp) recs))))
       )
       (setq recs (reverse recs))
       ;; name and type by tool priority (plan item 30)
       (setq prime nil)
       (foreach a *fm-tag-apps*
         (foreach r recs
           (if (and (null prime) (= (nth 1 r) (cdr a))) (setq prime r))))
       (if prime
         (progn
           (setq names (vl-remove-if '(lambda (r) (fm-same-text-p (nth 2 r) (nth 2 prime))) recs)
                 types (vl-remove-if '(lambda (r) (fm-same-text-p (nth 3 r) (nth 3 prime))) recs))
           (if names
             (setq issues (cons (fm-issue "ERROR" "tag_name_conflict"
                                  (strcat "Tags of one room give different names (" (nth 2 prime) " / "
                                          (nth 2 (car names)) ").")
                                  (mapcar 'car recs) nil)
                                issues)))
           (if types
             (setq issues (cons (fm-issue "ERROR" "tag_type_conflict"
                                  (strcat "Tags of one room give different types (" (nth 3 prime) " / "
                                          (nth 3 (car types)) ").")
                                  (mapcar 'car recs) nil)
                                issues)))
           (setq areaM2 (* (fm-poly-area pts) f f)
                 hvac   nil)
           (foreach r recs (if (= (nth 1 r) "HvacRoom") (setq hvac r)))
           (setq gpm (if (and hvac (nth 5 hvac)) (nth 6 hvac) 0.0)
                 cat (ct-rtype-category (nth 3 prime) rtypes))
           (if (and rtypes (null cat))
             (setq issues (cons (fm-issue "WARN" "type_not_in_list"
                                  (strcat "Room type \"" (nth 3 prime) "\" (" (nth 2 prime) ") isn't on the room-type list.")
                                  (list (car prime)) nil)
                                issues)))
           (if (not (and hvac (nth 5 hvac)))
             (setq issues (cons (fm-issue "WARN" "no_chw_load"
                                  (strcat (nth 2 prime) " has no CHW load (no HvacRoom tag, or CHW off).")
                                  (list b) nil)
                                issues)))
           (foreach r recs
             (if (> (abs (- (nth 4 r) areaM2)) (* areaM2 (/ lim 100.0)))
               (setq issues (cons (fm-issue "WARN" "area_mismatch"
                                    (strcat (nth 2 prime) ": " (nth 1 r) " tag area " (rtos (nth 4 r) 2 2)
                                            " m2 vs boundary " (rtos areaM2 2 2) " m2.")
                                    (list (car r) b) nil)
                                  issues))))
           (setq spaces
             (cons (list (cons "id" id) (cons "ent" b) (cons "name" (nth 2 prime)) (cons "type" (nth 3 prime))
                         (cons "category" cat) (cons "area" areaM2) (cons "gpm" gpm)
                         (cons "tags" (mapcar '(lambda (r) (list (nth 1 r) (ct-bndry-handle (car r)) (nth 4 r))) recs))
                         (cons "pts" pts) (cons "bbox" (fm-bbox pts)))
                   spaces))
         )
       ))
    )
  )
  (cons (reverse spaces) issues)
)

;; Errors for tags inside the outline that have no linked boundary
(defun fm-orphan-tag-issues (outline tol / ss i tg ins issues)
  (foreach a *fm-tag-apps*
    (setq ss (ssget "_X" (list '(0 . "MTEXT") '(410 . "Model") (list -3 (list (car a)))))
          i  0)
    (if ss
      (repeat (sslength ss)
        (setq tg  (ssname ss i)
              i   (1+ i)
              ins (fm-pt2 (cdr (assoc 10 (entget tg)))))
        (if (and (fm-pt-in-or-on-p ins outline tol) (null (ct-tag-bndry tg)))
          (setq issues (cons (fm-issue "ERROR" "tag_no_boundary"
                               (strcat "A " (cdr a) " tag has no room boundary (link it to one, or re-tag the room).")
                               (list tg) nil)
                             issues)))
      )
    )
  )
  issues
)

;; Errors for spaces that overlap
(defun fm-overlap-issues (spaces tol / rest a issues)
  (setq rest spaces)
  (while rest
    (setq a    (car rest)
          rest (cdr rest))
    (foreach b rest
      (if (fm-polys-overlap-p (fm-get a "pts") (fm-get a "bbox") (fm-get b "pts") (fm-get b "bbox") tol)
        (setq issues (cons (fm-issue "ERROR" "space_overlap"
                             (strcat "Rooms overlap: " (fm-get a "name") " and " (fm-get b "name") ".")
                             (list (fm-get a "ent") (fm-get b "ent")) nil)
                           issues)))
    )
  )
  issues
)

;; Warnings for closed polylines inside the outline on a room-boundary layer
;; that no tag links to (untagged spaces, plan item 32)
(defun fm-untagged-issues (spaces outline segMax tol / layers ss i e pts issues done)
  (foreach s spaces
    (if (not (member (strcase (cdr (assoc 8 (entget (fm-get s "ent"))))) layers))
      (setq layers (cons (strcase (cdr (assoc 8 (entget (fm-get s "ent"))))) layers))))
  (setq done (mapcar '(lambda (s) (fm-get s "ent")) spaces))
  (if layers
    (progn
      (setq ss (ssget "_X" '((0 . "LWPOLYLINE") (410 . "Model") (-4 . "&") (70 . 1)))
            i  0)
      (if ss
        (repeat (sslength ss)
          (setq e (ssname ss i)
                i (1+ i))
          (if (and (not (member e done))
                   (member (strcase (cdr (assoc 8 (entget e)))) layers)
                   (null (ct-bndry-tags e))
                   (setq pts (fm-ent-polygon e segMax tol))
                   (= (fm-poly-vs-outline pts outline tol) 'in))
            (setq issues (cons (fm-issue "WARN" "untagged_space"
                                 "A closed polyline on a room-boundary layer has no tag (not exported)."
                                 (list e) nil)
                               issues)))
        )
      )
    )
  )
  issues
)

;; --------------------------------------------------------------------------
;; Elements (layer map walk, FM-ROLE shapes, space types)
;; Collector state for one walk (reset by fm-collect-elements):
;;   *fm-col-map*     layer map ((LAYER . role) ...), keys upper case, no xref prefix
;;   *fm-col-clip*    (outline outlineBbox marginDU segMax tol)
;;   *fm-col-polys*   ((role source pts) ...)
;;   *fm-col-segs*    ((role layer a b) ...)
;;   *fm-col-counts*  ((LAYER . n) ...) objects kept per mapped layer
;;   *fm-col-origins* ((LAYER origin ...) ...) where kept objects came from
;;   *fm-col-badhatch* ((layer origin pt) ...) hatches whose boundary couldn't be read
;;   *fm-col-skipped* ((LAYER . n) ...) objects of unsupported types on mapped layers
;;   polys may carry a 4th item: holes (inner hatch loops)
;; --------------------------------------------------------------------------

;; T when polygon pts (closed) lies inside or crosses outline + margin
(defun fm-clip-poly-p (pts / c outline marginDU bb hit p)
  (setq c       *fm-col-clip*
        outline (nth 0 c)
        marginDU (nth 2 c)
        bb      (fm-bbox pts))
  (if (fm-bbox-overlap-p bb (nth 1 c) marginDU)
    (progn
      (foreach v pts (if (and (not hit) (fm-pt-in-or-on-p v outline marginDU)) (setq hit T)))
      (if (not hit) (foreach v outline (if (and (not hit) (ct-pt-in-poly-p v pts)) (setq hit T))))
      (if (not hit)
        (progn
          (setq p (last pts))
          (foreach q pts
            (if (and (not hit) (fm-seg-cross-poly-p p q outline 0.0)) (setq hit T))
            (setq p q))))
      hit
    )
    nil
  )
)

;; T when segment a-b lies inside or crosses outline + margin
(defun fm-clip-seg-p (a b / c outline marginDU)
  (setq c        *fm-col-clip*
        outline  (nth 0 c)
        marginDU (nth 2 c))
  (and (fm-bbox-overlap-p (fm-bbox (list a b)) (nth 1 c) marginDU)
       (or (fm-pt-in-or-on-p a outline marginDU)
           (fm-pt-in-or-on-p b outline marginDU)
           (fm-seg-cross-poly-p a b outline 0.0)))
)

(defun fm-col-note (key pair / cur)
  ;; add origin to *fm-col-origins* and bump *fm-col-counts* for layer key
  (setq cur (assoc key *fm-col-counts*))
  (setq *fm-col-counts* (if cur (subst (cons key (1+ (cdr cur))) cur *fm-col-counts*)
                                (cons (cons key 1) *fm-col-counts*)))
  (setq cur (assoc key *fm-col-origins*))
  (cond
    ((null cur) (setq *fm-col-origins* (cons (list key pair) *fm-col-origins*)))
    ((not (member pair (cdr cur)))
     (setq *fm-col-origins* (subst (append cur (list pair)) cur *fm-col-origins*)))
  )
)

;; First seed point of a hatch (the 10 group after 98), else (0 0)
(defun fm-hatch-seed (ed / tl)
  (setq tl (member (assoc 98 ed) ed))
  (if (and tl (assoc 10 tl)) (fm-pt2 (cdr (assoc 10 tl))) '(0.0 0.0))
)

;; Walk callback: keep one entity on a mapped layer
(defun fm-collect-ent (e lay m origin / key role ed typ sh pts p kept res loops seg tol)
  (setq key  (strcase (fm-strip-xref lay))
        role (cdr (assoc key *fm-col-map*)))
  (if role
    (progn
      (setq ed  (entget e)
            typ (cdr (assoc 0 ed))
            tol (nth 4 *fm-col-clip*)
            ;; split curves in the entity's own units: a block inserted at
            ;; scale 400 needs segments 400 times shorter in block space
            seg (/ (nth 3 *fm-col-clip*) (fm-mat-scale m)))
      (cond
        ((= typ "LWPOLYLINE") (setq sh (fm-lwpoly-shape e seg)))
        ((= typ "CIRCLE")     (setq sh (fm-circle-shape e seg)))
        ((= typ "ARC")        (setq sh (fm-arc-shape e seg)))
        ((= typ "LINE")       (setq sh (fm-line-shape e)))
        ((= typ "SOLID")      (setq sh (fm-solid-shape e)))
        ((and (= typ "POLYLINE") (setq sh (fm-oldpoly-shape e seg))) nil)
        ((= typ "HATCH")
         (setq res (fm-hatch-loops e seg))
         (if (not (cdr res))
           (setq *fm-col-badhatch*
             (cons (list (fm-strip-xref lay) origin
                         ;; first boundary vertex read (the hatch's own 10
                         ;; group is only its elevation point)
                         (fm-mat-apply m (if (car (car res)) (car (car (car res))) (fm-hatch-seed ed))))
                   *fm-col-badhatch*)))
         ;; a hatch that couldn't be read whole exports nothing (only the warning)
         (setq loops (if (cdr res) (car res) nil)))
        ((member typ '("MTEXT" "TEXT" "DIMENSION" "ARC_DIMENSION" "POINT" "WIPEOUT" "LEADER"
                       "MULTILEADER" "MLEADER" "IMAGE" "ACAD_TABLE" "RTEXT" "XLINE" "RAY" "OLE2FRAME" "TOLERANCE"))
         nil)
        ;; anything else (ellipse, spline, region, mline, 3D polyline...) is
        ;; counted per layer for the unsupported_objects warning
        (T (setq res (assoc key *fm-col-skipped*)
                 *fm-col-skipped* (if res (subst (cons key (1+ (cdr res))) res *fm-col-skipped*)
                                          (cons (cons key 1) *fm-col-skipped*))))
      )
      ;; an open polyline whose ends meet is treated as closed
      (if (and sh (not (car sh)) (cddr (cdr sh))
               (<= (distance (fm-mat-apply m (car (cdr sh))) (fm-mat-apply m (last (cdr sh)))) tol))
        (setq sh (cons T (cdr sh))))
      (if sh (setq loops (if (car sh) (list (cdr sh)) nil)))
      ;; closed shapes -> polygons; a hatch's inner loops are its holes
      (foreach g (fm-group-loops
                   (vl-remove-if-not 'cddr
                     (mapcar '(lambda (lp) (fm-merge-pts (mapcar '(lambda (q) (fm-mat-apply m q)) lp) tol)) loops))
                   (if (and (= typ "HATCH") (assoc 75 ed)) (cdr (assoc 75 ed)) 0)
                   tol)
        (if (fm-clip-poly-p (car g))
          (setq *fm-col-polys* (cons (list role (strcat "layer:" (fm-strip-xref lay)) (car g) (cadr g)) *fm-col-polys*)
                kept T)))
      ;; open shapes -> segments
      (if (and sh (not (car sh)))
        (progn
          (setq pts (mapcar '(lambda (q) (fm-mat-apply m q)) (cdr sh))
                p   (car pts))
          (foreach q (cdr pts)
            (if (and (> (distance p q) (nth 4 *fm-col-clip*)) (fm-clip-seg-p p q))
              (setq *fm-col-segs* (cons (list role (fm-strip-xref lay) p q) *fm-col-segs*)
                    kept T))
            (setq p q))))
      (if kept (fm-col-note key (if origin origin "(drawing)")))
    )
  )
)

;; T when wall segment a-b is an exterior wall: parallel to an outline edge,
;; within extDU of it, its middle inside (or on) the outline and over that edge
(defun fm-exterior-seg-p (a b outline extDU tolA tol / mid p hit ang da db len tt)
  (setq mid (list (/ (+ (car a) (car b)) 2.0) (/ (+ (cadr a) (cadr b)) 2.0)))
  (if (fm-pt-in-or-on-p mid outline tol)
    (progn
      (setq p (last outline))
      (foreach q outline
        (if (and (not hit) (> (setq len (distance p q)) tol))
          (progn
            (setq ang (abs (- (angle p q) (angle a b))))
            (while (> ang pi) (setq ang (- ang pi)))
            (setq ang (min ang (- pi ang))
                  da  (/ (abs (fm-cross p q a)) len)
                  db  (/ (abs (fm-cross p q b)) len)
                  tt  (/ (+ (* (- (car mid) (car p)) (- (car q) (car p)))
                            (* (- (cadr mid) (cadr p)) (- (cadr q) (cadr p))))
                         (* len len)))
            (if (and (<= ang tolA) (<= da extDU) (<= db extDU) (>= tt 0.0) (<= tt 1.0))
              (setq hit T))))
        (setq p q))
      hit
    )
    nil
  )
)

;; Walk the drawing and xrefs for one floor. Returns an alist:
;;   "polys" ((role source pts) ...)  "segs" ((role layer a b) ...)  "issues"
(defun fm-collect-elements (cfg settings layerMap spaces / f outline tol extDU tolA walk res pts
                                  role issues segs ss i e items sh dup tr)
  (setq f       (fm-get cfg "factor")
        outline (fm-get cfg "outline")
        tol     (/ (fm-setting settings "merge_tol_m") f)
        extDU   (/ (fm-setting settings "ext_wall_dist_m") f)
        tolA    (* pi (/ (fm-setting settings "parallel_tol_deg") 180.0)))
  (setq *fm-col-map*      layerMap
        *fm-col-clip*     (list outline (fm-get cfg "bbox") (/ (fm-setting settings "clip_margin_m") f)
                                (/ (fm-setting settings "arc_seg_max_m") f) tol)
        *fm-col-polys*    nil
        *fm-col-segs*     nil
        *fm-col-counts*   nil
        *fm-col-origins*  nil
        *fm-col-badhatch* nil
        *fm-col-skipped*  nil)
  (if layerMap
    (setq walk (fm-walk-model 'fm-collect-ent (list (strcase *fm-floor-layer*) (strcase *fm-role-layer*)))))
  ;; FM-ROLE shapes
  (setq ss (ssget "_X" '((0 . "LWPOLYLINE") (410 . "Model") (-3 ("FMROLE_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq e     (ssname ss i)
            i     (1+ i)
            items (fm-shape-items e "FMROLE_DATA")
            role  (cdr (nth 1 items)))
      (if (and (member role *fm-roles*)
               (setq sh (fm-lwpoly-shape e (nth 3 *fm-col-clip*)))
               (car sh)
               (cddr (setq pts (fm-merge-pts (cdr sh) tol)))
               (fm-clip-poly-p pts))
        (setq *fm-col-polys* (cons (list role (strcat "fmrole:" (ct-bndry-handle e)) pts nil) *fm-col-polys*)))
    )
  )
  ;; spaces whose type is Stair / Lift / Shaft
  (foreach s spaces
    (if (setq tr (cdr (assoc (strcase (fm-get s "type")) *fm-type-roles*)))
      (setq *fm-col-polys* (cons (list tr (strcat "space:" (fm-get s "id")) (fm-get s "pts") nil) *fm-col-polys*)))
  )
  ;; exterior walls (plan item 38)
  (foreach sg *fm-col-segs*
    (setq segs (cons (if (and (= (car sg) "wall")
                              (fm-exterior-seg-p (nth 2 sg) (nth 3 sg) outline extDU tolA tol))
                       (cons "exterior wall" (cdr sg))
                       sg)
                     segs))
  )
  ;; warnings
  (foreach lm layerMap
    (if (null (assoc (car lm) *fm-col-counts*))
      (setq issues (cons (fm-issue "WARN" "layer_empty"
                           (strcat "Mapped layer " (car lm) " (" (cdr lm) ") has no objects on this floor.") nil nil)
                         issues)))
  )
  (foreach o *fm-col-origins*
    (if (> (length (setq dup (vl-remove "(drawing)" (cdr o)))) 1)
      (setq issues (cons (fm-issue "WARN" "layer_in_two_xrefs"
                           (strcat "Layer " (car o) " comes from more than one xref ("
                                   (car dup) ", " (cadr dup) "); both are read with one role.")
                           nil nil)
                         issues)))
  )
  ;; only xrefs that gave this floor objects
  (foreach x (car walk)
    (if (and (not (fm-mat-identity-p (nth 2 x) 1e-6))
             (vl-some '(lambda (o) (member (nth 1 x) (cdr o))) *fm-col-origins*))
      (setq issues (cons (fm-issue "WARN" "xref_not_identity"
                           (strcat "Xref " (nth 1 x) " is moved, rotated or scaled (its geometry is still placed correctly).")
                           (list (nth 0 x)) nil)
                         issues)))
  )
  (foreach h *fm-col-badhatch*
    (setq issues (cons (fm-issue "WARN" "hatch_unreadable"
                         (strcat "A hatch boundary on layer " (nth 0 h)
                                 (if (nth 1 h) (strcat " (xref " (nth 1 h) ")") "")
                                 " couldn't be read (ellipse or spline edge).")
                         nil (nth 2 h))
                       issues))
  )
  (foreach k (reverse *fm-col-skipped*)
    (setq issues (cons (fm-issue "WARN" "unsupported_objects"
                         (strcat "Layer " (car k) ": " (itoa (cdr k))
                                 " object(s) of a type FloorModel can't read (ellipse, spline, region, mline, 3D polyline...).")
                         nil nil)
                       issues))
  )
  (setq res (list (cons "polys" (reverse *fm-col-polys*))
                  (cons "segs" (reverse segs))
                  (cons "issues" issues)
                  (cons "skipped" (apply '+ (cons 0 (mapcar 'cdr *fm-col-skipped*))))
                  (cons "bad_normals" (if walk (cdr walk) 0))))
  (setq *fm-col-map* nil *fm-col-clip* nil *fm-col-polys* nil *fm-col-segs* nil
        *fm-col-counts* nil *fm-col-origins* nil *fm-col-badhatch* nil *fm-col-skipped* nil)
  res
)

;; --------------------------------------------------------------------------
;; One floor
;; --------------------------------------------------------------------------

;; Build the model of Floor Config record cfg. allCfgs = every config record
;; (for the overlap check), rtypes = room-type rows, layerMap from the CSV.
(defun fm-build-floor (cfg allCfgs settings rtypes layerMap / f tol segMax outline sp spaces issues
                         el covered outArea pct)
  (setq issues nil)
  (if (fm-get cfg "bad")
    (list (cons "config" cfg)
          (cons "issues" (list (fm-issue "ERROR" "config_bad" (fm-get cfg "bad") (list (fm-get cfg "ent")) nil))))
    (progn
      (setq f       (fm-get cfg "factor")
            tol     (/ (fm-setting settings "merge_tol_m") f)
            segMax  (/ (fm-setting settings "arc_seg_max_m") f)
            outline (fm-get cfg "outline"))
      ;; another Floor Config with the same level name would write the same file
      (foreach o allCfgs
        (if (and (not (equal (fm-get o "ent") (fm-get cfg "ent")))
                 (fm-get o "vals")
                 ;; compared as file names: "B1/2" and "B1_2" write the same file
                 (= (strcase (fm-json-safe-level (fm-config-level o)))
                    (strcase (fm-json-safe-level (fm-config-level cfg)))))
          (setq issues (cons (fm-issue "ERROR" "level_duplicate"
                               (strcat "Two Floor Configs have level name " (fm-config-level cfg)
                                       ". Rename one with FMCONFIG.")
                               (list (fm-get cfg "ent") (fm-get o "ent")) nil)
                             issues)))
      )
      ;; Floor Configs overlapping each other
      (foreach o allCfgs
        (if (and (not (equal (fm-get o "ent") (fm-get cfg "ent")))
                 (fm-get o "outline")
                 (fm-polys-overlap-p outline (fm-get cfg "bbox") (fm-get o "outline") (fm-get o "bbox") tol))
          (setq issues (cons (fm-issue "ERROR" "config_overlap"
                               (strcat "Floor Config " (fm-config-level cfg) " overlaps Floor Config "
                                       (fm-config-level o) ".")
                               (list (fm-get cfg "ent") (fm-get o "ent")) nil)
                             issues)))
      )
      (setq sp     (fm-build-spaces cfg settings rtypes)
            spaces (car sp)
            issues (append (cdr sp) issues)
            issues (append (fm-orphan-tag-issues outline tol) issues)
            issues (append (fm-overlap-issues spaces tol) issues)
            issues (append (fm-untagged-issues spaces outline segMax tol) issues))
      ;; uncovered floor area
      (setq outArea (* (fm-poly-area outline) f f)
            covered 0.0)
      (foreach s spaces (setq covered (+ covered (fm-get s "area"))))
      (if (> outArea 0.0)
        (progn
          (setq pct (* 100.0 (/ (- outArea covered) outArea)))
          (if (> pct (fm-setting settings "uncovered_area_pct"))
            (setq issues (cons (fm-issue "WARN" "uncovered_area"
                                 (strcat (rtos pct 2 1) "% of the floor area isn't covered by any room.")
                                 (list (fm-get cfg "ent")) nil)
                               issues)))))
      (setq el     (fm-collect-elements cfg settings layerMap spaces)
            issues (append (fm-get el "issues") issues))
      (list (cons "config" cfg)
            (cons "factor" f)
            (cons "spaces" spaces)
            (cons "polys" (fm-get el "polys"))
            (cons "segs" (fm-get el "segs"))
            (cons "issues" (reverse issues))
            (cons "stats" (list (cons "spaces" (length spaces))
                                (cons "polys" (length (fm-get el "polys")))
                                (cons "segs" (length (fm-get el "segs")))
                                (cons "skipped" (fm-get el "skipped"))
                                (cons "bad_normals" (fm-get el "bad_normals"))
                                (cons "outline_m2" outArea)
                                (cons "covered_m2" covered))))
    )
  )
)

;; Pick a Floor Config (outline or its label), or Enter for all. Returns a
;; list of config records (every one for Enter), or nil when there is none /
;; the user cancelled.
(defun fm-pick-configs (msg settings / sel e s done result all)
  (setq all (fm-config-ents))
  (if (null all)
    (progn (princ "\nNo Floor Config in this drawing. Run FMCONFIG first.") nil)
    (progn
      (while (not done)
        (setvar "ERRNO" 0)
        (setq sel (entsel msg))
        (cond
          ((and (null sel) (= (getvar "ERRNO") 7)) (princ "\nNothing selected. Try again or press Enter for all."))
          ((null sel) (setq result all done T))
          ((ct-xdata-items (setq e (car sel)) "FMCONFIG_DATA") (setq result (list e) done T))
          ((and (setq s (fm-label-shape e)) (ct-xdata-items s "FMCONFIG_DATA")) (setq result (list s) done T))
          (T (princ "\nThat isn't a Floor Config outline or label."))
        )
      )
      (mapcar '(lambda (x) (fm-config-read x settings)) result)
    )
  )
)

(princ)
