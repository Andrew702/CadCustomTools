;;; ==========================================================================
;;; common/ct_state.lsp - Per-room-type counters (shared, ct- namespace)
;;; ==========================================================================
;;; Counters are an alist ((UPPER_TYPE . lastNum) ...) owned by each tool
;;; (*rt-counts*, *ff-counts*); these helpers take it and return a new one.

;; Next number for rtype (case-insensitive): last used + 1, or 1 if unseen.
(defun ct-get-count (counts rtype / pair)
  (if (and rtype (/= rtype "") (setq pair (assoc (strcase rtype) counts)))
    (1+ (cdr pair))
    1
  )
)

;; Return counts with rtype's last used number set to num.
(defun ct-set-count (counts rtype num / key pair)
  (setq key (strcase rtype))
  (if (setq pair (assoc key counts))
    (subst (cons key num) pair counts)
    (cons (cons key num) counts)
  )
)

(princ)
