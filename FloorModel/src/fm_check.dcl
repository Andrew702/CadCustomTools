// ============================================================================
// FloorModel/src/fm_check.dcl - FMCHECK / FMEXPORT problem list
// ============================================================================

fmcheck_dlg : dialog {
  label = "FloorModel Check";

  : text { key = "summary"; label = ""; width = 100; }
  : list_box {
    key = "issues";
    width = 110;
    height = 20;
    fixed_width_font = true;
  }
  : text { label = "Zoom shows the selected problem in the drawing (Enter brings you back here)."; }
  : row {
    fixed_width = true;
    alignment = centered;
    : button { key = "zoom";   label = "&Zoom";  width = 12; }
    : button { key = "accept"; label = "Close"; width = 12; is_default = true; is_cancel = true; }
  }
}
