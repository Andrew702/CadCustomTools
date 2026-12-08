;;; ==========================================================================
;;; CreateSimilar/src/cs_settings.lsp - persistent CreateSimilar settings
;;; XDATA mode: "None" (default) / "ThirdParty" / "All", stored with setenv
;;; under CS_XDATA_MODE so it survives ZWCAD sessions.
;;; ==========================================================================

;; XDATA apps owned by CadCustomTools tag tools and their room-boundary links
;; (common/ct_bndry.lsp). "ThirdParty" skips them so CS never makes a
;; copy that claims a room (Rooms ROOM_DATA / ROOMVIEW_DATA) or a duplicate old
;; HvacRoom / FireSprinkler / RoomTag tag.
(setq *cs-own-xdata-apps* '("ROOM_DATA" "ROOMVIEW_DATA" "TAGBNDRY_DATA" "BNDRYTAGS_DATA"
                             "ROOMTAG_DATA" "FFSPRINKLER_DATA" "ROOMAREA_DATA"))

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
  (princ "\nXDATA modes: None = copy no XDATA; ThirdParty = all except Rooms data (ROOM_DATA / ROOMVIEW_DATA), room-boundary links and old room-tag apps; All = everything.")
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
