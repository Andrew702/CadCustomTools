// ============================================================================
// SimpleDistribution/src/sd_dialog.dcl - SIMPLEDIST settings dialog
// ============================================================================

sdist_dlg : dialog {
  label = "SimpleDistribution - Distribute a block along lines";

  : boxed_column {
    label = "Block";
    : row {
      : popup_list { key = "block"; label = "Block:"; width = 36; }
      : button     { key = "pick";  label = "Pick <"; fixed_width = true; }
    }
    : row {
      : edit_box { key = "scale"; label = "Scale:"; edit_width = 8; }
      : text     { key = "layer_info"; label = ""; width = 34; }
    }
  }

  : boxed_column {
    label = "Spacing (each selected line is one run)";
    : radio_row {
      : radio_button { key = "m_max";   label = "Max spacing (equal)"; }
      : radio_button { key = "m_count"; label = "Count"; }
      : radio_button { key = "m_fixed"; label = "Fixed spacing"; }
    }
    : row {
      : edit_box { key = "spacing"; label = "Spacing (mm):"; edit_width = 8; }
      : edit_box { key = "count";   label = "Count:"; edit_width = 5; }
      : edit_box { key = "start";   label = "Start offset (mm):"; edit_width = 8; }
    }
    : toggle { key = "ctotal"; label = "Count is the total over all lines (split by length)"; }
    : row {
      : toggle   { key = "ends";   label = "Start at the line ends (no half gaps)"; }
      : edit_box { key = "endoff"; label = "End offset (mm):"; edit_width = 8; }
    }
    : row {
      : edit_box { key = "clear"; label = "Corner clearance (mm):"; edit_width = 8; }
      : text     { key = "clear_info"; label = "0 = off"; }
    }
  }

  : boxed_column {
    label = "Position";
    : radio_row {
      : radio_button { key = "p_center"; label = "Centered"; }
      : radio_button { key = "p_side";   label = "One side (pick point)"; }
      : radio_button { key = "p_both";   label = "Both sides"; }
    }
    : row {
      : edit_box   { key = "offset"; label = "Side offset (mm):"; edit_width = 8; }
      : popup_list { key = "orient2"; label = "2nd side:"; width = 22; }
    }
    : row {
      : popup_list { key = "xrot"; label = "Extra rotation:"; width = 16; }
    }
  }

  : toggle { key = "bylayer"; label = "Also every line on the selected lines' layers"; }

  : errtile { key = "error"; }

  : row {
    : button { key = "accept"; label = "OK"; is_default = true; }
    : button { key = "cancel"; label = "Cancel"; is_cancel = true; }
  }
}
