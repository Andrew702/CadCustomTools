// ============================================================================
// ChwNet/src/cn_dialog.dcl - CHWNET settings dialog
// ============================================================================

chwnet_dlg : dialog {
  label = "ChwNet - CHW Network Sizing";

  : boxed_column {
    label = "Layers";
    : popup_list { key = "s_layer";   label = "Supply pipes:";  width = 40; }
    : popup_list { key = "r_layer";   label = "Return pipes:";  width = 40; }
    : popup_list { key = "tag_layer";  label = "Pipe size tags:"; width = 40; }
    : popup_list { key = "vtag_layer"; label = "Valve labels:";   width = 40; }
  }

  : boxed_column {
    label = "Network";
    : row {
      : edit_box { key = "gap_tol";   label = "Gap tolerance (mm):";      edit_width = 8; }
      : edit_box { key = "match_rad"; label = "Terminal match radius (mm):"; edit_width = 8; }
    }
    : text { key = "term_info"; label = ""; }
  }

  : boxed_column {
    label = "Sizing (EDRC-STD-H-PD-001) and tags";
    : row {
      : radio_row {
        label = "Size unit:";
        : radio_button { key = "u_mm";   label = "mm"; }
        : radio_button { key = "u_inch"; label = "inch"; }
      }
      : popup_list { key = "min_pipe"; label = "Min size:"; width = 18; }
    }
    : row {
      : edit_box { key = "height"; label = "Pipe tag height:";  edit_width = 8; }
      : edit_box { key = "prec";   label = "GPM decimals:"; edit_width = 4; }
    }
    : row {
      : toggle { key = "tag_s"; label = "Tag supply"; }
      : toggle { key = "tag_r"; label = "Tag return"; }
    }
  }

  : boxed_column {
    label = "Branches (CHWBRANCH)";
    : row {
      : edit_box { key = "ret_offset"; label = "Return offset (mm):"; edit_width = 8; }
      : edit_box { key = "fit_scale";  label = "Fitting scale:";      edit_width = 8; }
    }
    : row {
      : edit_box { key = "fit_start"; label = "First fitting from header (mm):"; edit_width = 8; }
      : edit_box { key = "fit_gap";   label = "Gap between fittings (mm):";      edit_width = 8; }
    }
    : edit_box { key = "vtag_height"; label = "Valve label height:"; edit_width = 8; }
  }

  : errtile { key = "error"; }

  : row {
    : button { key = "terminals"; label = "Terminals...";  }
    : button { key = "run";       label = "Size + Tag"; is_default = true; }
    : button { key = "cancel";    label = "Cancel"; is_cancel = true; }
  }
}
