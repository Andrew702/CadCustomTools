;;; ==========================================================================
;;; FloorModel/src/fm_json.lsp - Write floor_model.json (schema v1)
;;; ==========================================================================
;;; All lengths in metres (drawing units x the Floor Config factor), 4
;;; decimals; areas in m2. Written piece by piece so large floors don't build
;;; one huge string. One space / element per line.

;; JSON number with 4 decimals (DIMZIN-safe, no "-0")
(defun fm-json-num (v / s)
  (setq s (rtos (float v) 2 4))
  (cond
    ((= (substr s 1 1) ".")  (setq s (strcat "0" s)))
    ((= (substr s 1 2) "-.") (setq s (strcat "-0." (substr s 3))))
  )
  (if (= (substr s (strlen s) 1) ".") (setq s (strcat s "0")))
  (if (member s '("-0" "-0.0" "-0.0000")) "0" s)
)

(defun fm-json-str (s) (ct-log-json-val (if (= (type s) 'STR) s "")))

(defun fm-json-kv (key raw) (strcat "\"" key "\":" raw))

;; [x,y] in metres
(defun fm-json-pt (p f)
  (strcat "[" (fm-json-num (* (car p) f)) "," (fm-json-num (* (cadr p) f)) "]")
)

;; [[x,y],...] in metres, written to fp
(defun fm-json-write-pts (fp pts f / first)
  (princ "[" fp)
  (setq first T)
  (foreach p pts
    (if (not first) (princ "," fp))
    (princ (fm-json-pt p f) fp)
    (setq first nil)
  )
  (princ "]" fp)
)

;; Level name made safe for a file name: \ / : * ? " < > | become _, and
;; trailing dots and spaces (dropped by Windows) are trimmed
(defun fm-json-safe-level (level / safe)
  (setq safe level)
  (foreach ch '("\\" "/" ":" "*" "?" "\"" "<" ">" "|")
    (while (vl-string-search ch safe) (setq safe (vl-string-subst "_" ch safe)))
  )
  (vl-string-right-trim ". " safe)
)

;; File name for a floor: <dwg>_<level>.floor_model.json next to the DWG
(defun fm-json-path (level)
  (strcat (getvar "DWGPREFIX") (vl-filename-base (getvar "DWGNAME")) "_" (fm-json-safe-level level) ".floor_model.json")
)

;; Handles of an issue's entities as a JSON array string
(defun fm-json-handles (ents / out)
  (foreach e ents
    (if (and e (entget e)) (setq out (cons (ct-bndry-handle e) out)))
  )
  (if out (ct-log-json-val (reverse out)) "[]")
)

;; Write model to path (through <path>.tmp, so an error mid-write never leaves
;; a truncated file in place of the last good export). Only WARN issues are
;; written (errors stop the export before this). Returns T on success.
(defun fm-json-write (model path layerMapPath / fp cfg vals f first groups key cur ws)
  (setq cfg  (fm-get model "config")
        vals (fm-get cfg "vals")
        f    (fm-get model "factor"))
  (setq *fm-json-tmp* (strcat path ".tmp"))
  (if (setq fp (open *fm-json-tmp* "w"))
    (progn
      (setq *fm-json-fp* fp)
      (princ "{\n" fp)
      (princ (strcat (fm-json-kv "schema" "\"floor_model\"") "," (fm-json-kv "version" "1") ",\n") fp)
      (princ (strcat (fm-json-kv "source"
                       (strcat "{" (fm-json-kv "dwg" (fm-json-str (getvar "DWGNAME")))
                               "," (fm-json-kv "exported" (fm-json-str (cadr (ct-log-now))))
                               "," (fm-json-kv "units_in" (fm-json-str (nth 1 vals)))
                               "," (fm-json-kv "config_handle" (fm-json-str (fm-get cfg "handle")))
                               "," (fm-json-kv "layer_map" (if layerMapPath (fm-json-str (strcat (vl-filename-base layerMapPath) (vl-filename-extension layerMapPath))) "null"))
                               "}"))
                     ",\n") fp)
      ;; floor
      (princ (strcat "\"floor\":{" (fm-json-kv "level" (fm-json-str (nth 0 vals)))
                     "," (fm-json-kv "typical_count" (itoa (nth 5 vals)))
                     "," (fm-json-kv "plant" (fm-json-str (nth 6 vals)))
                     "," (fm-json-kv "floor_to_floor" (fm-json-num (nth 2 vals)))
                     "," (fm-json-kv "ceiling" (fm-json-num (nth 3 vals)))
                     "," (fm-json-kv "beam_depth" (fm-json-num (nth 4 vals)))
                     ",\"outline\":") fp)
      (fm-json-write-pts fp (fm-get cfg "outline") f)
      (princ "},\n" fp)
      ;; spaces
      (princ "\"spaces\":[\n" fp)
      (setq first T)
      (foreach s (fm-get model "spaces")
        (if (not first) (princ ",\n" fp))
        (setq first nil)
        (princ (strcat "{" (fm-json-kv "id" (fm-json-str (fm-get s "id")))
                       "," (fm-json-kv "name" (fm-json-str (fm-get s "name")))
                       "," (fm-json-kv "type" (fm-json-str (fm-get s "type")))
                       "," (fm-json-kv "category" (if (fm-get s "category") (fm-json-str (fm-get s "category")) "null"))
                       "," (fm-json-kv "area" (fm-json-num (fm-get s "area")))
                       "," (fm-json-kv "chw_gpm" (fm-json-num (fm-get s "gpm")))
                       ",\"tags\":[") fp)
        (setq ws "")
        (foreach tg (fm-get s "tags")
          (setq ws (strcat ws (if (= ws "") "" ",")
                           "{" (fm-json-kv "tool" (fm-json-str (nth 0 tg)))
                           "," (fm-json-kv "handle" (fm-json-str (nth 1 tg)))
                           "," (fm-json-kv "area" (fm-json-num (nth 2 tg))) "}")))
        (princ (strcat ws "],\"polygon\":") fp)
        (fm-json-write-pts fp (fm-get s "pts") f)
        (princ "}" fp)
      )
      (princ "\n],\n\"elements\":[\n" fp)
      ;; polygon elements, one each
      (setq first T)
      (foreach p (fm-get model "polys")
        (if (not first) (princ ",\n" fp))
        (setq first nil)
        (princ (strcat "{" (fm-json-kv "role" (fm-json-str (nth 0 p)))
                       "," (fm-json-kv "source" (fm-json-str (nth 1 p)))
                       ",\"polygon\":") fp)
        (fm-json-write-pts fp (nth 2 p) f)
        (if (nth 3 p)
          (progn
            (princ ",\"holes\":[" fp)
            (setq ws T)
            (foreach h (nth 3 p)
              (if (not ws) (princ "," fp))
              (setq ws nil)
              (fm-json-write-pts fp h f))
            (princ "]" fp)))
        (princ "}" fp)
      )
      ;; segment elements, grouped by role and layer
      (foreach sg (fm-get model "segs")
        (setq key (strcat (nth 0 sg) "|" (nth 1 sg))
              cur (assoc key groups))
        (if cur
          (setq groups (subst (cons key (cons (list (nth 2 sg) (nth 3 sg)) (cdr cur))) cur groups))
          (setq groups (cons (list key (list (nth 2 sg) (nth 3 sg))) groups)))
      )
      (foreach g (reverse groups)
        (if (not first) (princ ",\n" fp))
        (setq first nil)
        (princ (strcat "{" (fm-json-kv "role" (fm-json-str (substr (car g) 1 (vl-string-search "|" (car g)))))
                       "," (fm-json-kv "source" (fm-json-str (strcat "layer:" (substr (car g) (+ 2 (vl-string-search "|" (car g)))))))
                       ",\"segments\":[") fp)
        (setq ws T)
        (foreach ab (reverse (cdr g))
          (if (not ws) (princ "," fp))
          (setq ws nil)
          (princ (strcat "[" (fm-json-pt (car ab) f) "," (fm-json-pt (cadr ab) f) "]") fp)
        )
        (princ "]}" fp)
      )
      ;; warnings
      (princ "\n],\n\"warnings\":[\n" fp)
      (setq first T)
      (foreach is (fm-get model "issues")
        (if (= (fm-get is "level") "WARN")
          (progn
            (if (not first) (princ ",\n" fp))
            (setq first nil)
            (princ (strcat "{" (fm-json-kv "code" (fm-json-str (fm-get is "code")))
                           "," (fm-json-kv "handles" (fm-json-handles (fm-get is "ents")))
                           "," (fm-json-kv "pt" (if (fm-get is "pt") (fm-json-pt (fm-get is "pt") f) "null"))
                           "," (fm-json-kv "message" (fm-json-str (fm-get is "msg"))) "}") fp)
          )
        )
      )
      (princ "\n]\n}\n" fp)
      (close fp)
      (setq *fm-json-fp* nil)
      ;; the old export is replaced only by a complete file
      (if (findfile path) (vl-file-delete path))
      (if (vl-file-rename *fm-json-tmp* path)
        (progn (setq *fm-json-tmp* nil) T)
        (progn (vl-file-delete *fm-json-tmp*) (setq *fm-json-tmp* nil) nil))
    )
    nil
  )
)

(princ)
