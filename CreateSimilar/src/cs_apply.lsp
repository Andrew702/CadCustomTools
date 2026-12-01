;;; ==========================================================================
;;; CreateSimilar/src/cs_apply.lsp - make new objects match the source
;;; General props + the spec's type props via VLA, then XDATA by mode.
;;; ==========================================================================

;; General properties, copied in this order. Layer goes last so a locked
;; target layer can't block the others (the source layer is unlocked during
;; the run anyway, see cs-run).
(setq *cs-general-props*
  '("TrueColor" "Linetype" "LinetypeScale" "Lineweight" "EntityTransparency" "Layer")
)

;; Entities created after marker (entlast before the command), top-level only:
;; entnext also walks VERTEX / SEQEND / ATTRIB sub-entities, which are skipped.
(defun cs-new-ents (marker / e out)
  (setq e (if marker (entnext marker) (entnext)))
  (while e
    (if (not (member (cdr (assoc 0 (entget e))) '("VERTEX" "SEQEND" "ATTRIB")))
      (setq out (cons e out))
    )
    (setq e (entnext e))
  )
  (reverse out)
)

;; Copies each named property srcObj -> newObj.
;; Returns (applied skipped failed): skipped = not available / not readable
;; on this source (e.g. ConstantWidth of a variable-width polyline).
(defun cs-copy-props (srcObj newObj props / applied skipped failed val)
  (foreach p props
    (cond
      ((not (and (vlax-property-available-p srcObj p)
                 (vlax-property-available-p newObj p T)))
       (setq skipped (cons p skipped)))
      ((vl-catch-all-error-p
         (setq val (vl-catch-all-apply 'vlax-get-property (list srcObj p))))
       (setq skipped (cons p skipped)))
      ((vl-catch-all-error-p
         (vl-catch-all-apply 'vlax-put-property (list newObj p val)))
       (setq failed (cons p failed)))
      (T (setq applied (cons p applied)))
    )
  )
  (list (reverse applied) (reverse skipped) (reverse failed))
)

;; Transparency fallback when EntityTransparency isn't exposed: DXF 440 via entmod.
;; Returns "applied", "failed", or nil (source is ByLayer: nothing to write).
(defun cs-copy-transparency-dxf (srcEd newEnt / tr ed)
  (setq tr (assoc 440 srcEd)
        ed (entget newEnt)
  )
  (if tr
    (if (if (assoc 440 ed)
          (entmod (subst tr (assoc 440 ed) ed))
          (entmod (append ed (list tr)))
        )
      "applied"
      "failed"
    )
  )
)

;; Elevation is an OCS value: only meaningful when both objects share a normal.
(defun cs-same-normal-p (srcEd newEnt / n1 n2)
  (setq n1 (cdr (assoc 210 srcEd))
        n2 (cdr (assoc 210 (entget newEnt)))
  )
  (if (null n1) (setq n1 '(0.0 0.0 1.0)))
  (if (null n2) (setq n2 '(0.0 0.0 1.0)))
  (equal n1 n2 1e-9)
)

;; XDATA apps of srcEnt to copy under mode. Returns the -3 sub-list (may be nil).
(defun cs-xdata-to-copy (srcEnt mode / xd)
  (if (/= mode "None")
    (progn
      (setq xd (cdr (assoc -3 (entget srcEnt '("*")))))
      (if (= mode "ThirdParty")
        (setq xd (vl-remove-if
                   '(lambda (a) (member (strcase (car a)) *cs-own-xdata-apps*))
                   xd))
      )
      xd
    )
  )
)

;; Copies XDATA per mode. Returns the list of app names written.
(defun cs-copy-xdata (srcEnt newEnt mode / xd)
  (setq xd (cs-xdata-to-copy srcEnt mode))
  (if (and xd (entmod (append (entget newEnt) (list (cons -3 xd)))))
    (mapcar 'car xd)
  )
)

;; COPY fallback: the copy already carries all XDATA. Removes the apps the
;; mode doesn't allow (None: every app except ACAD; ThirdParty: our apps).
;; Returns the list of app names removed.
(defun cs-strip-xdata (newEnt mode / xd apps)
  (if (/= mode "All")
    (progn
      (setq xd (cdr (assoc -3 (entget newEnt '("*")))))
      (foreach a xd
        (if (if (= mode "None")
              (/= (strcase (car a)) "ACAD")
              (member (strcase (car a)) *cs-own-xdata-apps*))
          (setq apps (cons (car a) apps))
        )
      )
      (if (and apps
               (entmod (append (entget newEnt)
                               (list (cons -3 (mapcar 'list apps))))))
        (reverse apps)
      )
    )
  )
)

;; Post-apply for one pass. ents = new entities. Returns a log alist.
(defun cs-apply-pass (srcEnt spec ents mode / srcObj srcEd res applied skipped failed
                                             xapps e newObj p props tr fn sameType)
  (setq srcObj (vlax-ename->vla-object srcEnt)
        srcEd  (entget srcEnt)
  )
  (foreach e ents
    (if (= (cs-spec-get spec "kind") "copy")
      (foreach p (cs-strip-xdata e mode)
        (if (not (member p xapps)) (setq xapps (cons p xapps)))
      )
      (progn
        (setq newObj   (vlax-ename->vla-object e)
              sameType (member (cdr (assoc 0 (entget e)))
                               (if (cs-spec-get spec "types")
                                 (cs-spec-get spec "types")
                                 (list (cdr (assoc 0 srcEd))))))
        ;; type props first (Elevation etc.), general last (Layer last of all).
        ;; A by-product (type not in the spec's "types", default the source's
        ;; type; e.g. a LEADER's MTEXT annotation) gets
        ;; the general props only: no type props, post fns or XDATA.
        (setq props (if sameType (cs-spec-get spec "props")))
        (if (and (member "Elevation" props) (not (cs-same-normal-p srcEd e)))
          (setq props   (vl-remove "Elevation" props)
                skipped (if (member "Elevation" skipped) skipped (cons "Elevation" skipped)))
        )
        (setq res (cs-copy-props srcObj newObj (append props *cs-general-props*)))
        (foreach p (car res)   (if (not (member p applied)) (setq applied (cons p applied))))
        (foreach p (cadr res)  (if (not (member p skipped)) (setq skipped (cons p skipped))))
        (foreach p (caddr res) (if (not (member p failed))  (setq failed  (cons p failed))))
        (if (member "EntityTransparency" (cadr res))
          (progn
            (setq tr (cs-copy-transparency-dxf srcEd e))
            (cond
              ((and (= tr "applied") (not (member "EntityTransparency(dxf)" applied)))
               (setq applied (cons "EntityTransparency(dxf)" applied)))
              ((and (= tr "failed") (not (member "EntityTransparency(dxf)" failed)))
               (setq failed (cons "EntityTransparency(dxf)" failed)))
            )
          )
        )
        ;; type-specific extras (cs_types.lsp): each returns (appliedNames failedNames)
        (foreach fn (if sameType (cs-spec-get spec "post"))
          (setq res (vl-catch-all-apply fn (list srcObj newObj)))
          (if (vl-catch-all-error-p res)
            (setq res (list nil (list (strcat (strcase (vl-princ-to-string fn) T) ": "
                                              (vl-catch-all-error-message res))))))
          (foreach p (car res)  (if (not (member p applied)) (setq applied (cons p applied))))
          (foreach p (cadr res) (if (not (member p failed))  (setq failed  (cons p failed))))
        )
        (foreach p (if sameType (cs-copy-xdata srcEnt e mode))
          (if (not (member p xapps)) (setq xapps (cons p xapps)))
        )
      )
    )
  )
  (list
    (cons "count"      (length ents))
    (cons "applied"    (reverse applied))
    (cons "skipped"    (reverse skipped))
    (cons "failed"     (reverse failed))
    (cons "xdata_apps" (reverse xapps))
  )
)

(princ)
