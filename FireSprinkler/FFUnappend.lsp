;;; ==========================================================================
;;; FireSprinkler/FFUnappend.lsp - old-drawing cleanup (ZWCAD), loaded separately
;;; Commands: FFUNAPPEND
;;;
;;; Removes the old in-place "Sprinklers: N" append from HvacRoom tags across
;;; the whole drawing: strips the text (and its separator) and drops the
;;; FFSPRINKLER_DATA XDATA, keeping ROOMTAG_DATA. Tags without ROOMTAG_DATA
;;; (made by FFSPRINKLER itself) are never touched. One undo group: U reverts.
;;; Self-contained (no common/, no log run). Kept: FFAPPEND skips such old
;;; tags and HvacRoom's tag Update / HVACEDIT refuse them, pointing here.
;;; ==========================================================================

(vl-load-com)

;; Strip "Sprinklers: <digits>" plus the separator before it ("\P" or spaces).
;; Returns the new string, or nil when txt has no "Sprinklers:".
(defun ffu-strip-sprinklers (txt / up pos prefix after len i)
  (setq up  (strcase txt)
        pos (vl-string-search "SPRINKLERS:" up)
  )
  (if pos
    (progn
      (setq prefix (substr txt 1 pos)
            after  (substr txt (+ pos 12))
            len    (strlen after)
            i      1
      )
      ;; Drop the separator before "Sprinklers:"
      (setq prefix (vl-string-right-trim " \t" prefix))
      (if (and (>= (strlen prefix) 2)
               (member (substr prefix (1- (strlen prefix)) 2) '("\\P" "\\p")))
        (setq prefix (substr prefix 1 (- (strlen prefix) 2)))
      )
      ;; Skip spaces and the count digits after "Sprinklers:"
      (while (and (<= i len) (member (substr after i 1) '(" " "\t")))
        (setq i (1+ i))
      )
      (while (and (<= i len)
                  (>= (ascii (substr after i 1)) 48)
                  (<= (ascii (substr after i 1)) 57))
        (setq i (1+ i))
      )
      (strcat prefix (if (<= i len) (substr after i) ""))
    )
    nil
  )
)

;; Remove FFSPRINKLER_DATA from ent, leaving every other XDATA app in place.
;; An app listed with no data in -3 tells entmod to delete it.
(defun ffu-drop-ff-xdata (ent / edata)
  (setq edata (entget ent '("FFSPRINKLER_DATA")))
  (if (assoc "FFSPRINKLER_DATA" (cdr (assoc -3 edata)))
    (entmod (subst (list -3 (list "FFSPRINKLER_DATA")) (assoc -3 edata) edata))
  )
)

(defun c:FFUNAPPEND (/ *error* doc ss n i ent obj txt newTxt cleaned skipped locked dropped)
  (setq doc (vla-get-ActiveDocument (vlax-get-acad-object)))
  (defun *error* (msg)
    (vla-EndUndoMark doc)
    (if (and msg (not (wcmatch (strcase msg) "*BREAK,*CANCEL*,*EXIT*")))
      (princ (strcat "\nError: " msg))
    )
    (princ)
  )
  (regapp "FFSPRINKLER_DATA")
  (vla-StartUndoMark doc)
  (setq ss      (ssget "_X" '((0 . "MTEXT") (-3 ("ROOMTAG_DATA"))))
        cleaned 0
        skipped 0
        locked  0
        dropped 0
        i       0
  )
  (if (null ss)
    (princ "\nNo HvacRoom (ROOMTAG_DATA) tags found in the drawing.")
    (progn
      (setq n (sslength ss))
      (repeat n
        (setq ent    (ssname ss i)
              obj    (vlax-ename->vla-object ent)
              txt    (vl-catch-all-apply 'vla-get-TextString (list obj))
              newTxt (if (vl-catch-all-error-p txt) nil (ffu-strip-sprinklers txt))
        )
        (cond
          ((null newTxt) (setq skipped (1+ skipped)))
          ((vl-catch-all-error-p
             (vl-catch-all-apply 'vla-put-TextString (list obj newTxt)))
           (setq locked (1+ locked)))
          (T (setq cleaned (1+ cleaned)))
        )
        ;; Drop the old FFSPRINKLER_DATA from every HvacRoom tag, even when its
        ;; text no longer shows "Sprinklers:", so FFEXPORT can't count it twice
        (if (ffu-drop-ff-xdata ent) (setq dropped (1+ dropped)))
        (setq i (1+ i))
      )
      (princ (strcat "\nCleaned text on " (itoa cleaned) " tag(s), "
                     (itoa skipped) " had no Sprinklers text, "
                     (itoa locked) " failed (locked layer?). "
                     "Removed FFSPRINKLER_DATA from " (itoa dropped) " tag(s)."))
    )
  )
  (vla-EndUndoMark doc)
  (princ)
)

(princ "\nFFUnappend loaded (temporary). Command: FFUNAPPEND\n")
(princ)
