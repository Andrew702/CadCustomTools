;;; ==========================================================================
;;; FloorModel/src/fm_ini.lsp - FloorModel settings file reader (floormodel.ini)
;;; Functions: fm-ini-path, fm-ini-load, fm-ini-num, fm-ini-settings, fm-setting
;;; Settings file: FloorModel/floormodel.ini (read on every command run)
;;; ==========================================================================

(defun fm-ini-path ()
  (if *fm-root-dir* (strcat *fm-root-dir* "floormodel.ini") nil))

;; Returns (("key" . "value") ...) in file order, first value wins; nil if no file.
(defun fm-ini-load (/ path fp line pos key val out)
  (setq path (fm-ini-path))
  (if (and path (findfile path) (setq fp (open path "r")))
    (progn
      (while (setq line (read-line fp))
        (setq line (vl-string-trim " \t\r\n" line))
        (if (and (/= line "")
                 (/= (substr line 1 1) ";")
                 (/= (substr line 1 1) "#")
                 (setq pos (vl-string-position (ascii "=") line)))
          (progn
            (setq key (strcase (vl-string-trim " \t\r\n" (substr line 1 pos)) T))
            (setq val (substr line (+ pos 2)))
            (if (setq pos (vl-string-search " ;" val))
              (setq val (substr val 1 pos)))
            (setq val (vl-string-trim " \t\r\n" val))
            (if (not (assoc key out))
              (setq out (cons (cons key val) out))))))
      (close fp)))
  (reverse out))

(defun fm-ini-num (ini key default / pair s v)
  (setq pair (assoc key ini))
  (setq s (if pair (cdr pair) nil))
  (if (and s (= (type s) 'STR) (ct-valid-number-p s))
    (setq v (atof s))
    (progn
      (setq v (float default))
      (if fm-log-event
        (fm-log-event "WARN" "INI_DEFAULT"
          (list (cons "key" key)
                (cons "value" (if pair (cdr pair) nil))
                (cons "default" (float default)))))))
  v)

(defun fm-ini-settings (/ ini)
  (setq ini (fm-ini-load))
  (list
    (cons "clip_margin_m"      (fm-ini-num ini "clip_margin_m" 1.0))
    (cons "area_mismatch_pct"  (fm-ini-num ini "area_mismatch_pct" 2.0))
    (cons "uncovered_area_pct" (fm-ini-num ini "uncovered_area_pct" 15.0))
    (cons "arc_seg_max_m"      (fm-ini-num ini "arc_seg_max_m" 0.1))
    (cons "merge_tol_m"        (fm-ini-num ini "merge_tol_m" 0.001))
    (cons "ext_wall_dist_m"    (fm-ini-num ini "ext_wall_dist_m" 0.5))
    (cons "parallel_tol_deg"   (fm-ini-num ini "parallel_tol_deg" 1.0))
    (cons "label_height_m"     (fm-ini-num ini "label_height_m" 0.3))))

(defun fm-setting (settings key)
  (cdr (assoc key settings)))

(princ)
