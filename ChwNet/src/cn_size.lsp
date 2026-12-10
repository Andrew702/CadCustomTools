;;; ==========================================================================
;;; ChwNet/src/cn_size.lsp - Flow summation, EDRC sizing and size tags
;;; ==========================================================================
;;; For one service (supply "S" or return "R"):
;;;   graph from the pipe layer -> tree from the picked root -> terminal flows
;;;   on the open ends they match -> flows summed leaf to root -> each run
;;;   (edges between tees / loaded ends) sized with ct-pipe-index (common/
;;;   ct_pipe.lsp, EDRC-STD-H-PD-001) -> one MTEXT tag per run.
;;; Tags carry XDATA CHWNET_DATA:
;;;   (1000 svc) (1040 gpm) (1000 size) (1070 edgeCount) (1005 pipeHandle)
;;;   (1010 anchor) - anchor = midpoint of the tagged edge.
;;; Re-running updates the tag on the same pipe in place (position kept) and
;;; erases tags of this network that no longer match a run.

(defun cn-tag-text (gpm sizeStr)
  (strcat "\\U+03D5" sizeStr " - " (rtos gpm 2 *cn-prec*) " gpm")
)

(defun cn-build-xdata (svc gpm sizeStr edgeCount handle anchor)
  (list "CHWNET_DATA"
        (cons 1000 svc)
        (cons 1040 (float gpm))
        (cons 1000 sizeStr)
        (cons 1070 edgeCount)
        (cons 1005 handle)
        (list 1010 (car anchor) (cadr anchor) 0.0))
)

;; Existing ChwNet tags of a service: list of (ent HANDLE anchor)
(defun cn-old-tags (svc / ss i e xd out)
  (setq ss (ssget "_X" '((0 . "MTEXT") (-3 ("CHWNET_DATA"))))
        i  0)
  (if ss
    (repeat (sslength ss)
      (setq e  (ssname ss i)
            xd (cdr (assoc "CHWNET_DATA" (cdr (assoc -3 (entget e '("CHWNET_DATA"))))))
            i  (1+ i))
      (if (and xd (= (cdr (nth 0 xd)) svc) (assoc 1005 xd) (assoc 1010 xd))
        (setq out (cons (list e (strcase (cdr (assoc 1005 xd))) (cn-pt2 (cdr (assoc 1010 xd)))) out))
      )
    )
  )
  out
)

;; Erase every ChwNet size tag of service svc (only one service is tagged).
;; Returns (erased failed); failed = tags that couldn't be erased (locked layer).
(defun cn-erase-tags (svc / erased failed)
  (setq erased 0 failed 0)
  (foreach ot (cn-old-tags svc)
    (vl-catch-all-apply 'entdel (list (car ot)))
    (if (entget (car ot)) (setq failed (1+ failed)) (setq erased (1+ erased)))
  )
  (list erased failed)
)

;; Unsize... (CHWNET dialog): erase the size tags of service svc after a Yes/No
;; with the count. Pipes are never changed (sizing only writes tags). One undo step.
(defun cn-unsize (svc / n kw res name)
  (setq name (if (= svc "S") "supply" "return")
        n    (length (cn-old-tags svc)))
  (if (= n 0)
    (princ (strcat "\nNo " name " size tags to remove."))
    (progn
      (initget "Yes No")
      ;; Esc counts as No (back to the dialog), not as a CHWNET abort
      (setq kw (vl-catch-all-apply 'getkword
                 (list (strcat "\nErase " (itoa n) " " name " size tag(s)? [Yes/No] <No>: "))))
      (if (vl-catch-all-error-p kw) (setq kw nil))
      (if (= kw "Yes")
        (progn
          (ct-undo-begin)
          (setq res (cn-erase-tags svc))
          (ct-undo-end)
          (princ (strcat "\n" (itoa (car res)) " " name " size tag(s) erased"
                         (if (> (cadr res) 0)
                           (strcat "; " (itoa (cadr res)) " could not be erased (locked layer?).")
                           ".")))
          (cn-log-event (if (> (cadr res) 0) "WARN" "INFO") "UNSIZE"
            (list (cons "svc" svc) (cons "erased" (car res)) (cons "failed" (cadr res))))
        )
        (princ "\nUnsize cancelled.")
      )
    )
  )
  (princ)
)

;; Readable text angle and insertion point (attach 8, just above the pipe)
(defun cn-tag-pose (pA pB / ang mid)
  (setq ang (angle pA pB))
  (if (and (> ang (+ (* 0.5 pi) 1e-6)) (<= ang (+ (* 1.5 pi) 1e-6)))
    (setq ang (- ang pi))
  )
  (if (< ang 0.0) (setq ang (+ ang (* 2.0 pi))))
  (setq mid (list (* 0.5 (+ (car pA) (car pB))) (* 0.5 (+ (cadr pA) (cadr pB)))))
  (list (polar mid (+ ang (* 0.5 pi)) (* 0.5 *cn-height*)) ang mid)
)

(defun cn-make-tag (insPt ang text xdApp / lay)
  (regapp "CHWNET_DATA")
  (setq lay (if (or (= *cn-tag-layer* "") (= *cn-tag-layer* "<Current>")) (getvar "CLAYER") *cn-tag-layer*))
  (if (entmake
        (list '(0 . "MTEXT") '(100 . "AcDbEntity") (cons 8 lay) '(100 . "AcDbMText")
              (list 10 (car insPt) (cadr insPt) 0.0)
              (cons 40 (float *cn-height*))
              '(71 . 8)
              (cons 1 text)
              (cons 50 ang)
              (list -3 xdApp)))
    (entlast)
    nil
  )
)

;; Add v to the value of key k in alist al
(defun cn-al-add (al k v / old)
  (setq old (assoc k al))
  (if old
    (subst (cons k (+ (cdr old) v)) old al)
    (cons (cons k v) al)
  )
)

;; Size and tag one service. flows = list of ((x y) gpm returnPt tagKey); the return
;; network matches returnPt when the terminal has one. Returns a stats alist.
(defun cn-size-network (svc layer rootPt flows doTag / segs g nodes edges adj hit root tr order
                          parents loops leaves loads unmatched d acc edgeFlow f u pr
                          tdeg brk runs cur e chain ch run flow idx sizeStr
                          bestE el eA eB pose oldTags used match tagEnt xdApp text
                          handles placed updated erased failed unloadedRuns totalLen sz lp
                          realLen runInfo inTree netSegs unsizedLen
                          kids cands usedT i tieIns ri tieIn doTagRun tieinRuns)
  ;; this service's markers from the previous sizing run are replaced
  (cn-mark-erase '("U" "O" "L") svc)
  (setq segs (cn-collect-segs layer))
  (if (null segs)
    (progn
      (cn-log-event "WARN" "NET_READ" (list (cons "svc" svc) (cons "layer" layer) (cons "segments" 0)))
      (list (cons "svc" svc) (cons "error" "no_pipes"))
    )
    (progn
      (setq g     (cn-build-graph segs *cn-snap-tol* *cn-gap-tol*)
            nodes (car g)
            edges (cadr g))
      (cn-log-event "INFO" "NET_READ"
        (append (list (cons "svc" svc) (cons "layer" layer)
                      (cons "snap_tol" *cn-snap-tol*) (cons "gap_tol" *cn-gap-tol*))
                (caddr g)))
      (setq adj     (cn-adjacency (length nodes) edges)
            hit     (cn-nearest-node nodes rootPt)
            root    (car hit)
            tr      (cn-tree adj root)
            order   (car tr)
            parents (cadr tr)
            loops   (caddr tr))

      ;; open ends of the reached network
      (foreach u (cdr order)
        (if (= (length (nth u adj)) 1) (setq leaves (cons u leaves)))
      )
      ;; terminal flows -> open ends, one terminal per open end, nearest
      ;; pairs first, within the match radius
      (setq i 0)
      (foreach fl flows
        (foreach u leaves
          (if (<= (setq d (distance (if (and (= svc "R") (caddr fl)) (caddr fl) (car fl))
                                    (nth u nodes)))
                  *cn-match-rad*)
            (setq cands (cons (list d i u) cands))
          )
        )
        (setq i (1+ i))
      )
      (setq cands (mapcar '(lambda (x) (nth x cands))
                          (vl-sort-i cands '(lambda (x y) (< (car x) (car y))))))
      (foreach c cands
        (if (and (not (member (cadr c) usedT)) (not (assoc (caddr c) loads)))
          (setq usedT (cons (cadr c) usedT)
                loads (cons (cons (caddr c) (cadr c)) loads))   ; (leaf . flow index)
        )
      )
      ;; a room's GPM is shared by its terminals connected here only;
      ;; typed flows (key "") are not shared
      (setq loads
        (mapcar '(lambda (ld / fl key)
                   (setq fl  (nth (cdr ld) flows)
                         key (cadddr fl))
                   (cons (car ld)
                         (if (= key "")
                           (cadr fl)
                           (/ (cadr fl)
                              (length (vl-remove-if-not
                                        '(lambda (j) (= (cadddr (nth j flows)) key))
                                        usedT))))))
                loads))
      (setq unmatched (- (length flows) (length usedT)))
      ;; terminals reaching no pipe end here (e.g. left by an erased branch):
      ;; persistent magenta X
      (setq i 0 sz (cn-mark-size))
      (foreach fl flows
        (if (not (member i usedT))
          (cn-mark-x (if (and (= svc "R") (caddr fl)) (caddr fl) (car fl)) sz 6 "U" svc))
        (setq i (1+ i))
      )

      ;; sum flows leaf -> root
      (foreach u (reverse order)
        (setq f (+ (if (assoc u loads) (cdr (assoc u loads)) 0.0)
                   (if (assoc u acc) (cdr (assoc u acc)) 0.0))
              pr (assoc u parents))
        (if pr
          (setq edgeFlow (cons (cons (caddr pr) f) edgeFlow)
                acc      (cn-al-add acc (cadr pr) f))
          (setq acc (cn-al-add acc u 0.0))
        )
      )

      ;; runs: chains of tree edges between break nodes
      ;; kids: alist (parent (child edge) ...), built once
      (foreach pr parents
        (setq lp (assoc (cadr pr) kids))
        (if lp
          (setq kids (subst (append lp (list (list (car pr) (caddr pr)))) lp kids))
          (setq kids (cons (list (cadr pr) (list (car pr) (caddr pr))) kids))
        )
      )
      (foreach u order
        (setq tdeg (+ (length (cdr (assoc u kids)))
                      (if (assoc u parents) 1 0)))
        (if (or (= u root) (/= tdeg 2) (assoc u loads))
          (setq brk (cons u brk))
        )
      )
      (foreach u order
        (if (member u brk)
          (foreach ch (cdr (assoc u kids))
            (setq chain (list (cadr ch))
                  cur   (car ch))
            (while (not (member cur brk))
              (setq lp    (cadr (assoc cur kids))   ; the single child
                    chain (cons (cadr lp) chain)
                    cur   (car lp))
            )
            (setq runs (cons (reverse chain) runs)
                  ;; tie-in: the run ends at a unit (a loaded open end)
                  tieIns (cons (and (assoc cur loads) (null (assoc cur kids))) tieIns))
          )
        )
      )
      (setq runs   (reverse runs)
            tieIns (reverse tieIns))

      ;; pipes in this network (tags linked to them belong to this run)
      (foreach run runs
        (foreach e run
          (if (nth 3 (nth e edges))
            (setq handles (cons (strcase (nth 3 (nth e edges))) handles)))
        )
      )

      (if doTag (cn-ensure-layer *cn-tag-layer*))   ; updated tags must not fall back to CLAYER
      (setq oldTags      (if doTag (cn-old-tags svc) nil)
            placed       0
            updated      0
            erased       0
            failed       0
            unloadedRuns 0
            tieinRuns    0
            ri           0)
      (foreach run runs
        ;; tie-in runs (unit -> first tee) get a tag only with *cn-tag-tiein* "1"
        (setq tieIn    (nth ri tieIns)
              ri       (1+ ri)
              doTagRun (and doTag (or (= *cn-tag-tiein* "1") (not tieIn))))
        (if tieIn (setq tieinRuns (1+ tieinRuns)))
        (setq flow     (cdr (assoc (car run) edgeFlow))
              idx      (ct-pipe-index flow *cn-pipe-min-idx*)
              sizeStr  (ct-pipe-label idx *cn-pipe-unit*)
              bestE    nil
              totalLen 0.0
              realLen  0.0
              tagEnt   nil
              match    nil)
        (foreach e run
          (setq el (nth e edges) totalLen (+ totalLen (caddr el)))
          (if (not (nth 4 el)) (setq realLen (+ realLen (caddr el))))   ; drawn pipe only
          (if (and (nth 3 el) (not (nth 4 el))
                   (or (null bestE) (> (caddr el) (caddr (nth bestE edges)))))
            (setq bestE e))
        )
        (cond
          ((<= flow 0.0)
           (setq unloadedRuns (1+ unloadedRuns)))
          ((and doTagRun bestE)
           (setq el    (nth bestE edges)
                 eA    (nth (car el) nodes)
                 eB    (nth (cadr el) nodes)
                 pose  (cn-tag-pose eA eB)
                 text  (cn-tag-text flow sizeStr)
                 xdApp (cn-build-xdata svc flow sizeStr (length run) (nth 3 el) (caddr pose)))
           ;; reuse the old tag on the same pipe nearest this edge's midpoint
           (foreach ot oldTags
             (if (and (not (member (car ot) used))
                      (= (cadr ot) (strcase (nth 3 el)))
                      (<= (setq d (distance (caddr ot) (caddr pose)))
                          (+ (* 0.5 (caddr el)) *cn-gap-tol*))
                      (or (null match) (< d (cdr match))))
               (setq match (cons (car ot) d)))
           )
           (if match
             (progn
               (setq used (cons (car match) used))
               (if (ct-update-tag (car match) xdApp text *cn-tag-layer*)
                 (setq tagEnt (car match) updated (1+ updated))
                 (setq failed (1+ failed)))
             )
             (if (setq tagEnt (cn-make-tag (car pose) (cadr pose) text xdApp))
               (setq placed (1+ placed))
               (setq failed (1+ failed)))
           ))
        )
        ;; for the BOQ: (size gpm drawnLength), size "" when the run carries no flow
        (setq runInfo (cons (list (if (> flow 0.0) sizeStr "") flow realLen) runInfo))
        (cn-log-event "INFO" "RUN_SIZED"
          (list (cons "svc" svc) (cons "gpm" flow) (cons "size" sizeStr)
                (cons "edges" (length run)) (cons "length" totalLen)
                (cons "pipe_handle" (if bestE (nth 3 (nth bestE edges)) ""))
                (cons "tag_handle" (if tagEnt (cn-log-handle tagEnt) ""))
                (cons "action" (cond ((<= flow 0.0) "unloaded")
                                     ((not doTag) "no_tag")
                                     ((not doTagRun) "tiein_no_tag")
                                     ((null bestE) "virtual_only")
                                     ((and match tagEnt) "updated")
                                     (match "update_failed")
                                     (tagEnt "placed")
                                     (T "failed")))))
      )
      ;; old tags on this network's pipes that matched no run
      (foreach ot oldTags
        (if (and (not (member (car ot) used)) (member (cadr ot) handles))
          (if (entdel (car ot)) (setq erased (1+ erased)))
        )
      )

      ;; persistent markers: loop edges yellow, open ends without load red X
      (foreach e loops
        (setq el (nth e edges))
        (cn-mark-line (nth (car el) nodes) (nth (cadr el) nodes) 2 "L" svc)
      )
      (setq sz (cn-mark-size))
      (foreach u leaves
        (if (not (assoc u loads)) (cn-mark-x (nth u nodes) sz 1 "O" svc))
      )

      (setq f (cdr (assoc root acc)))
      (cn-log-event (if (or loops (> unmatched 0) (> failed 0)) "WARN" "INFO") "NET_TREE"
        (list (cons "svc" svc)
              (cons "root_node" root)
              (cons "root_dist" (cdr hit))
              (cons "reached_nodes" (length order))
              (cons "reached_edges" (length parents))
              (cons "loop_edges" (length loops))
              (cons "unreached_edges" (- (length edges) (length parents) (length loops)))
              (cons "leaves" (length leaves))
              (cons "leaves_loaded" (length loads))
              (cons "terminals" (length flows))
              (cons "terminals_unmatched" unmatched)
              (cons "loaded_gpm" (apply '+ (cons 0.0 (mapcar 'cdr loads))))
              (cons "root_gpm" (if f f 0.0))
              (cons "runs" (length runs))
              (cons "unloaded_runs" unloadedRuns)
              (cons "tiein_runs" tieinRuns)
              (cons "tags_placed" placed)
              (cons "tags_updated" updated)
              (cons "tags_erased" erased)
              (cons "tags_failed" failed)))
      ;; BOQ data: drawn segments of the sized tree (for fittings on the network)
      ;; and drawn length that isn't in it (unreached or loop edges)
      (foreach run runs (foreach e run (setq inTree (cons e inTree))))
      (setq inTree (vl-sort inTree '<)   ; ascending, walked in step with i
            i 0 unsizedLen 0.0)
      (foreach el edges
        (while (and inTree (< (car inTree) i)) (setq inTree (cdr inTree)))
        (if (not (nth 4 el))
          (if (and inTree (= (car inTree) i))
            (setq netSegs (cons (list (nth (car el) nodes) (nth (cadr el) nodes)) netSegs))
            (setq unsizedLen (+ unsizedLen (caddr el))))
        )
        (setq i (1+ i))
      )
      (list (cons "svc" svc)
            (cons "run_info" (reverse runInfo))
            (cons "net_segs" netSegs)
            (cons "unsized_len" unsizedLen)
            (cons "root_gpm" (if f f 0.0))
            (cons "root_dist" (cdr hit))
            (cons "runs" (length runs))
            (cons "loops" (length loops))
            (cons "open_unloaded" (- (length leaves) (length loads)))
            (cons "unmatched" unmatched)
            (cons "placed" placed)
            (cons "updated" updated)
            (cons "erased" erased)
            (cons "failed" failed))
    )
  )
)

(princ)
