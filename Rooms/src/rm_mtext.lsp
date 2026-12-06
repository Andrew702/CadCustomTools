;;; ==========================================================================
;;; Rooms/src/rm_mtext.lsp - Old HvacRoom tag reader for ROOMSMIGRATE
;;; ==========================================================================
;;; Reads the tags of the removed HvacRoom tool (MTEXT with ROOMTAG_DATA) so
;;; ROOMSMIGRATE can turn them into Rooms HVAC views:
;;;   - the ROOMTAG_DATA reader (from rt-parse-xdata + rt-xdata-walls), with
;;;     type checks: nil = unreadable;
;;;   - Constant Text recovery (from rt-edit-old-extra, plus FFEDIT's
;;;     format-code / restyle-brace helpers), built on rm-hvac-label, which
;;;     has the same signature and format as HvacRoom's label function.
;;;
;;; ROOMTAG_DATA layout (v1 = items 0-2, v1.1 = 0-5, v2 = 0-7):
;;;   0 (1000 . name) 1 (1000 . rtype) 2 (1040 . areaM2) 3 (1070 . chwFlag)
;;;   4 (1040 . gpm) 5 (1040 . tonFactor) 6 (1070 . pipeFlag) 7 (1000 . pipeSize)
;;;   then an optional old (1005 . sprinklerTag) and an optional walls block
;;;   (1000 . "WALLS") (1040 . heightM) 8 x (1040 . m2) in N..NW order.

;; T when item is a string / a number value
(defun rm-mt-str-p (item) (and item (= (type (cdr item)) 'STR)))
(defun rm-mt-num-p (item) (and item (numberp (cdr item))))

;; Walls value (heightM a0..a7) from ROOMTAG_DATA items, or nil. The marker is
;; searched after item 7 so a room type named "WALLS" never matches.
(defun rm-mt-walls (xd / tail vals)
  (setq tail xd)
  (repeat 8 (setq tail (cdr tail)))
  (if (setq tail (member (cons 1000 "WALLS") tail))
    (progn
      (foreach item (cdr tail)
        (if (and (= (car item) 1040) (< (length vals) 9))
          (setq vals (cons (float (cdr item)) vals))
        )
      )
      (if (= (length vals) 9) (reverse vals) nil)
    )
    nil
  )
)

;; ROOMTAG_DATA items -> (name rtype areaM2 chwEn gpm tonFactor pipeEn pipeSize walls),
;; or nil when unreadable. v1 / v1.1 tags have pipe sizing off (v1 also CHW
;; off); tonFactor is nil when the tag has none (item 5 missing or <= 0).
(defun rm-mt-hvac-parse (xd / chwEn gpm ton pipeEn pipeSize)
  (if (and xd (>= (length xd) 3)
           (rm-mt-str-p (nth 0 xd)) (rm-mt-str-p (nth 1 xd)) (rm-mt-num-p (nth 2 xd))
           (or (< (length xd) 5)
               (and (= (type (cdr (nth 3 xd))) 'INT) (rm-mt-num-p (nth 4 xd))))
           (or (< (length xd) 8)
               (and (= (type (cdr (nth 6 xd))) 'INT) (rm-mt-str-p (nth 7 xd)))))
    (progn
      (if (>= (length xd) 5)
        (setq chwEn (= (cdr (nth 3 xd)) 1)
              gpm   (float (cdr (nth 4 xd))))
        (setq chwEn nil
              gpm   0.0)
      )
      (setq ton (if (and (rm-mt-num-p (nth 5 xd)) (> (cdr (nth 5 xd)) 0.0)) (float (cdr (nth 5 xd)))))
      (if (>= (length xd) 8)
        (setq pipeEn   (and chwEn (= (cdr (nth 6 xd)) 1) (/= (cdr (nth 7 xd)) ""))
              pipeSize (if pipeEn (cdr (nth 7 xd)) ""))
        (setq pipeEn   nil
              pipeSize "")
      )
      (list (cdr (nth 0 xd)) (cdr (nth 1 xd)) (float (cdr (nth 2 xd)))
            chwEn (if chwEn gpm 0.0) ton pipeEn pipeSize (rm-mt-walls xd))
    )
    nil
  )
)

;; --------------------------------------------------------------------------
;; Text helpers
;; --------------------------------------------------------------------------

;; Parts of an MTEXT string split at "\P"
(defun rm-mt-split (txt / parts pos p)
  (setq pos 0)
  (while (setq p (vl-string-search "\\P" txt pos))
    (setq parts (cons (substr txt (1+ pos) (- p pos)) parts)
          pos   (+ p 2)))
  (reverse (cons (substr txt (1+ pos)) parts))
)

;; Number of format-group braces (char code 123 or 125) in s; escaped ones
;; (\{ \}, literal braces in MTEXT) are not counted
(defun rm-mt-count-brace (s code / n prev)
  (setq n 0 prev nil)
  (foreach c (vl-string->list s)
    (if (and (= c code) (/= prev 92)) (setq n (1+ n)))
    (setq prev (if (and (= c 92) (= prev 92)) nil c)))
  n
)

;; s without the trailing "}" that closes a format group opened before it
;; (text restyled in the MTEXT editor: "{\fArial|b0;...}"), spaces trimmed.
;; An escaped "\}" is kept.
(defun rm-mt-trim-brace (s)
  (setq s (vl-string-right-trim " " s))
  (while (and (> (strlen s) 0)
              (= (substr s (strlen s)) "}")
              (not (and (> (strlen s) 1) (= (substr s (1- (strlen s)) 1) "\\")))
              (> (rm-mt-count-brace s 125) (rm-mt-count-brace s 123)))
    (setq s (vl-string-right-trim " " (substr s 1 (1- (strlen s))))))
  s
)

;; line without the leading "{" and format codes of a restyle group
;; ("{\fArial|b0;\H0.8x;Area: ..." -> "Area: ..."), to recognise value lines
(defun rm-mt-strip-codes (line / go p)
  (setq go T)
  (while go
    (cond
      ((= (substr line 1 1) "{")
       (setq line (substr line 2)))
      ((and (= (substr line 1 1) "\\")
            (wcmatch (substr line 2 1) "[fFHCTQWAcp]")
            (setq p (vl-string-search ";" line)))
       (setq line (substr line (+ p 2))))
      ((and (= (substr line 1 1) "\\") (wcmatch (substr line 2 1) "[LlOoKk]"))
       (setq line (substr line 3)))
      (T (setq go nil))))
  line
)

;; --------------------------------------------------------------------------
;; Constant Text recovery (oldText = raw MTEXT contents, ct-tag-raw-text)
;; --------------------------------------------------------------------------

;; Constant text after the values of an old HVAC label (hv =
;; rm-mt-hvac-parse), or "". Multi-line: lines other than the name, "Area:"
;; and "CHW:". Single-line: what follows the old values rebuilt at precision
;; 0..6, else what follows the last value part (pipe size, " gpm" or "m2").
;; A trailing "}" closing a restyle group is dropped.
(defun rm-mt-hvac-extra (oldText sep hv / out anchor p)
  (if (= sep "\\P")
    (progn
      (foreach line (cdr (rm-mt-split oldText))
        (if (not (wcmatch (rm-mt-strip-codes line) "Area:*,CHW:*"))
          (setq out (if out (strcat out "\\P" line) line))))
      (if out (rm-mt-trim-brace out) "")
    )
    (progn
      (setq p 0)
      (while (and (<= p 6) (null out))
        (setq anchor (rm-hvac-label (nth 0 hv) (nth 2 hv) p "" " " (nth 3 hv) (nth 4 hv)
                                    (if (nth 6 hv) (nth 7 hv)) nil))
        (if (= (substr oldText 1 (strlen anchor)) anchor)
          (setq out (vl-string-left-trim " " (substr oldText (1+ (strlen anchor))))))
        (setq p (1+ p)))
      (setq anchor (cond
                     ((/= (nth 7 hv) "") (nth 7 hv))
                     ((nth 3 hv) " gpm")
                     (T "m2")))
      (cond
        (out (rm-mt-trim-brace out))
        ((setq p (ct-str-last-pos anchor oldText))
         (rm-mt-trim-brace (vl-string-left-trim " " (substr oldText (+ p (strlen anchor) 1)))))
        (T ""))
    )
  )
)

(princ)
