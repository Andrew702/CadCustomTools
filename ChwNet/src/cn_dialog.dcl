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
    : popup_list { key = "vtag_layer"; label = "BTU meter boxes:"; width = 40; }
    : popup_list { key = "guide_layer"; label = "Guides (Draw):"; width = 40; }
    : popup_list { key = "mark_layer"; label = "Markers:";        width = 40; }
    : toggle { key = "mark_vis"; label = "Show markers (turns the marker layer on / off)"; }
  }

  : boxed_column {
    label = "Network";
    : row {
      : edit_box { key = "gap_tol";   label = "Gap tolerance (mm):";      edit_width = 8; }
      : edit_box { key = "match_rad"; label = "Terminal match radius (mm):"; edit_width = 8; }
    }
    : row {
      : text   { key = "term_info"; label = ""; width = 40; }
      : button { key = "clear_terms"; label = "Clear terminals..."; fixed_width = true; }
    }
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
      : radio_row {
        label = "Tag:";
        : radio_button { key = "tag_svc_s"; label = "Supply"; }
        : radio_button { key = "tag_svc_r"; label = "Return"; }
      }
      : toggle { key = "tag_tiein"; label = "Tag tie-ins"; }
    }
  }

  : boxed_column {
    label = "Branches";
    : row {
      : popup_list { key = "box_size"; label = "BTU meter box:"; width = 26; }
      : text       { key = "ret_info"; label = ""; width = 38; }
    }
    : row {
      : edit_box { key = "fit_start"; label = "Box from header, no guide (mm):"; edit_width = 8; }
      : edit_box { key = "u_width";   label = "U width (mm):"; edit_width = 8; }
    }
  }

  : errtile { key = "error"; }

  : row {
    : button { key = "branches";  label = "Branches...";   }
    : button { key = "terminals"; label = "Terminals...";  }
    : button { key = "unsize";    label = "Unsize..."; }
  }

  : row {
    : button { key = "run";       label = "Size + Tag"; is_default = true; }
    : button { key = "apply";     label = "Apply"; }
    : button { key = "cancel";    label = "Cancel"; is_cancel = true; }
  }
}
