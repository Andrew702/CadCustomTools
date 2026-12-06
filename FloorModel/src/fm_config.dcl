// ============================================================================
// FloorModel/src/fm_config.dcl - floor config dialog: level, units, heights
// ============================================================================

fmconfig_dlg : dialog {
  label = "Floor Config";

  : boxed_column {
    label = "Floor";
    : edit_box   { key = "level";   label = "Level name:";          edit_width = 14; }
    : popup_list { key = "units";   label = "Drawing units:";       width = 14; }
    : popup_list { key = "plant";   label = "Plant location:";      width = 14; }
    : edit_box   { key = "typical"; label = "Typical floor count:"; edit_width = 8; }
  }

  : boxed_column {
    label = "Heights (m)";
    : edit_box { key = "ftf";     label = "Floor-to-floor height:"; edit_width = 8; }
    : edit_box { key = "ceiling"; label = "False ceiling height:";  edit_width = 8; }
    : edit_box { key = "beam";    label = "Deepest beam depth:";    edit_width = 8; }
  }

  : text { key = "info"; label = ""; width = 44; }
  : errtile { key = "error"; }

  ok_cancel;
}
