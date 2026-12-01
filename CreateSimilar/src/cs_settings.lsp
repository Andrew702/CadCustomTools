;;; ==========================================================================
;;; CreateSimilar/src/cs_settings.lsp - persistent CreateSimilar settings
;;; XDATA mode: "None" (default) / "ThirdParty" / "All", stored with setenv
;;; under CS_XDATA_MODE so it survives ZWCAD sessions.
;;; ==========================================================================

;; XDATA apps owned by CadCustomTools linked-tag tools. "ThirdParty" skips them
;; so CS never makes a duplicate HvacRoom / FireSprinkler linked tag.
(setq *cs-own-xdata-apps* '("ROOMTAG_DATA" "FFSPRINKLER_DATA"))

(setq *cs-xdata-modes* '("None" "ThirdParty" "All"))

(defun cs-get-xdata-mode (/ v)
  (setq v (getenv "CS_XDATA_MODE"))
  (if (member v *cs-xdata-modes*) v "None")
)

(defun cs-set-xdata-mode (mode)
  (if (member mode *cs-xdata-modes*)
    (setenv "CS_XDATA_MODE" mode)
  )
)

;; CSSETTINGS: command-line keyword prompt. Returns the mode now in effect.
(defun cs-settings-prompt (/ cur kw)
  (setq cur (cs-get-xdata-mode))
  (princ "\nXDATA modes: None = copy no XDATA; ThirdParty = all except ROOMTAG_DATA / FFSPRINKLER_DATA; All = everything.")
  (initget "None ThirdParty All")
  (setq kw (getkword (strcat "\nCopy XDATA to new objects [None/ThirdParty/All] <" cur ">: ")))
  (if (null kw) (setq kw cur))
  (cs-set-xdata-mode kw)
  (cs-log-event "INFO" "CS_SETTINGS"
    (list
      (cons "xdata_mode_before" cur)
      (cons "xdata_mode_after"  kw)
    )
  )
  (princ (strcat "\nCreateSimilar: XDATA mode = " kw))
  kw
)

(princ)
