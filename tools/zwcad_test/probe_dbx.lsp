;;; ==========================================================================
;;; tools/zwcad_test/probe_dbx.lsp - can a ZWCAD LISP read another DWG?
;;; ==========================================================================
;;; Dev tooling for docs/plans/rooms-sync-plan.md step 1, loaded by
;;; probe_dbx.py into a blank drawing. Never loaded by a tool.
;;; (zwt-probe masterPath reportPath progIds) builds a tiny "master" DWG
;;; (one closed polyline with ZWT_PROBE XDATA, written with -WBLOCK), then
;;; tries every way the sync could read it and appends one line per result to
;;; reportPath: ObjectDBX open + XDATA read + CopyObjects, block-insert read,
;;; GUID sources, Documents access.

(vl-load-com)

(defun zwt-pr-line (f key val)
  (write-line (strcat key " = " (if (= (type val) 'STR) val (vl-prin1-to-string val))) f))

(defun zwt-pr-err (r)
  (if (vl-catch-all-error-p r) (strcat "ERROR: " (vl-catch-all-error-message r)) r))

;; XDATA app ZWT_PROBE of a vla-object as a list of values, or nil
(defun zwt-pr-xd (obj / typ val)
  (vla-getxdata obj "ZWT_PROBE" 'typ 'val)
  (if val (mapcar 'vlax-variant-value (vlax-safearray->list val)))
)

;; Make the master DWG: block ZWT_PROBE_M holding one 10x10 polyline + XDATA
(defun zwt-pr-make-master (path / fd)
  (if (null (tblsearch "APPID" "ZWT_PROBE")) (regapp "ZWT_PROBE"))
  (entmake '((0 . "BLOCK") (2 . "ZWT_PROBE_M") (70 . 0) (10 0.0 0.0 0.0)))
  (entmake (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") '(8 . "ZWT_PROBE_LAYER")
                 '(100 . "AcDbPolyline") '(90 . 4) '(70 . 1)
                 '(10 0.0 0.0) '(10 10.0 0.0) '(10 10.0 10.0) '(10 0.0 10.0)
                 '(-3 ("ZWT_PROBE" (1000 . "room-id-123") (1040 . 42.5)))))
  (entmake '((0 . "ENDBLK")))
  (if (findfile path) (vl-file-delete path))
  (setq fd (getvar "FILEDIA"))
  (setvar "FILEDIA" 0)
  (command "_.-WBLOCK" path "ZWT_PROBE_M")
  (setvar "FILEDIA" fd)
  (findfile path)
)

;; Try one ProgID: open path, read modelspace XDATA, copy into this drawing
(defun zwt-pr-dbx (f pid path / dbx r n hits objs copies xd)
  (setq dbx (vl-catch-all-apply 'vla-getinterfaceobject (list (vlax-get-acad-object) pid)))
  (if (vl-catch-all-error-p dbx)
    (zwt-pr-line f (strcat "dbx[" pid "].create") (zwt-pr-err dbx))
    (progn
      (zwt-pr-line f (strcat "dbx[" pid "].create") "OK")
      (setq r (vl-catch-all-apply 'vla-open (list dbx path)))
      (zwt-pr-line f (strcat "dbx[" pid "].open") (if (vl-catch-all-error-p r) (zwt-pr-err r) "OK"))
      (if (not (vl-catch-all-error-p r))
        (progn
          (setq n 0 hits 0)
          (vlax-for o (vla-get-modelspace dbx)
            (setq n (1+ n))
            (if (setq xd (zwt-pr-xd o))
              (setq hits (1+ hits) objs (cons o objs))))
          (zwt-pr-line f (strcat "dbx[" pid "].modelspace_count") n)
          (zwt-pr-line f (strcat "dbx[" pid "].xdata") (if xd xd "none"))
          (if objs
            (progn
              (setq r (vl-catch-all-apply 'vla-copyobjects
                        (list dbx
                              (vlax-make-variant
                                (vlax-safearray-fill
                                  (vlax-make-safearray vlax-vbObject (cons 0 (1- (length objs))))
                                  objs))
                              (vla-get-modelspace (vla-get-activedocument (vlax-get-acad-object))))))
              (if (vl-catch-all-error-p r)
                (zwt-pr-line f (strcat "dbx[" pid "].copyobjects") (zwt-pr-err r))
                (progn
                  (setq copies (vlax-safearray->list (vlax-variant-value r)))
                  (zwt-pr-line f (strcat "dbx[" pid "].copyobjects") (strcat "OK " (itoa (length copies))))
                  (zwt-pr-line f (strcat "dbx[" pid "].copy_xdata") (zwt-pr-xd (car copies)))
                  (zwt-pr-line f (strcat "dbx[" pid "].copy_layer") (vla-get-layer (car copies)))
                  (zwt-pr-line f (strcat "dbx[" pid "].copy_layer_exists")
                               (if (tblsearch "LAYER" (vla-get-layer (car copies))) "yes" "no"))
                  (zwt-pr-line f (strcat "dbx[" pid "].copy_handle") (vla-get-handle (car copies)))
                  (vla-delete (car copies))))))))
      (vl-catch-all-apply 'vlax-release-object (list dbx))))
)

;; Fallback: insert the DWG as a block definition and read its entities
(defun zwt-pr-insert (f path / r bname e ed n xd)
  (setq bname "ZWT_PROBE_INS")
  (setq r (vl-catch-all-apply 'vla-insertblock
            (list (vla-get-modelspace (vla-get-activedocument (vlax-get-acad-object)))
                  (vlax-3d-point '(0.0 0.0 0.0)) path 1.0 1.0 1.0 0.0)))
  (if (vl-catch-all-error-p r)
    (zwt-pr-line f "insert.insertblock" (zwt-pr-err r))
    (progn
      (setq bname (vla-get-name r))
      (zwt-pr-line f "insert.insertblock" (strcat "OK block " bname))
      (vla-delete r)
      (setq n 0 e (tblobjname "BLOCK" bname))
      (while (setq e (entnext e))
        (setq ed (entget e '("ZWT_PROBE")) n (1+ n))
        (if (assoc -3 ed) (setq xd (cdr (assoc -3 ed)))))
      (zwt-pr-line f "insert.entities" n)
      (zwt-pr-line f "insert.xdata" (if xd xd "none"))
      (setq r (vl-catch-all-apply 'vla-delete
                (list (vla-item (vla-get-blocks (vla-get-activedocument (vlax-get-acad-object))) bname))))
      (zwt-pr-line f "insert.purge_block" (if (vl-catch-all-error-p r) (zwt-pr-err r) "OK"))))
)

(defun zwt-probe (masterPath reportPath progIds / f tl g)
  (setq f (open reportPath "w"))
  (zwt-pr-line f "acadver" (getvar "ACADVER"))
  (zwt-pr-line f "product" (vl-catch-all-apply 'vla-get-version (list (vlax-get-acad-object))))
  (zwt-pr-line f "master.made" (if (zwt-pr-make-master masterPath) "OK" "FAILED"))
  (foreach pid progIds (zwt-pr-dbx f pid masterPath))
  (zwt-pr-insert f masterPath)
  ;; GUID sources
  (setq tl (vl-catch-all-apply 'vlax-create-object (list "Scriptlet.TypeLib")))
  (if (or (null tl) (vl-catch-all-error-p tl))
    (zwt-pr-line f "guid.scriptlet" (if tl (zwt-pr-err tl) "nil"))
    (progn
      (setq g (vl-catch-all-apply 'vlax-get-property (list tl "Guid")))
      (zwt-pr-line f "guid.scriptlet" (zwt-pr-err g))
      (vlax-release-object tl)))
  (zwt-pr-line f "guid.fingerprintguid" (zwt-pr-err (vl-catch-all-apply 'getvar (list "FINGERPRINTGUID"))))
  (zwt-pr-line f "guid.versionguid" (zwt-pr-err (vl-catch-all-apply 'getvar (list "VERSIONGUID"))))
  ;; open documents: name + fullname, for reading a master that is open in the editor
  (vlax-for d (vla-get-documents (vlax-get-acad-object))
    (zwt-pr-line f "documents.item" (strcat (vla-get-name d) " | " (vla-get-fullname d))))
  (zwt-pr-line f "vl-file-systime" (vl-file-systime masterPath))
  (close f)
  (princ)
)
