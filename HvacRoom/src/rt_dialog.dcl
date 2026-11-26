// ============================================================================
// src/rt_dialog.dcl - Modal Dialog Definition for RoomTag v2
// ============================================================================

roomtag_dlg : dialog {
  label = "HVAC Room Area & CHW Tagger";

  : boxed_column {
    label = "Room Info";
    : edit_box {
      key = "rtype";
      label = "Room Type:";
      edit_width = 30;
    }
    : row {
      : edit_box {
        key = "startnum";
        label = "Start Number:";
        edit_width = 10;
      }
      : edit_box {
        key = "height";
        label = "Font Size:";
        edit_width = 10;
      }
    }
    : edit_box {
      key = "extra";
      label = "Constant Text:";
      edit_width = 30;
    }
  }

  : boxed_column {
    label = "Area Calculation";
    : radio_row {
      label = "Unit Presets:";
      : radio_button { key = "p_mm";     label = "mm2->m2"; }
      : radio_button { key = "p_cm";     label = "cm2->m2"; }
      : radio_button { key = "p_m";      label = "m2->m2"; }
      : radio_button { key = "p_custom"; label = "Custom"; }
    }
    : row {
      : edit_box {
        key = "factor";
        label = "Scale Factor:";
        edit_width = 12;
      }
      : edit_box {
        key = "bias";
        label = "Area Bias (+/-):";
        edit_width = 10;
      }
    }
    : row {
      : radio_row {
        label = "Rounding:";
        : radio_button { key = "rnd_near"; label = "Nearest"; }
        : radio_button { key = "rnd_up";   label = "Up"; }
        : radio_button { key = "rnd_down"; label = "Down"; }
      }
      : edit_box {
        key = "prec";
        label = "Decimals:";
        edit_width = 5;
      }
    }
  }

  : boxed_column {
    label = "Chilled Water Flow (AC) & Pipe Sizing";
    : row {
      : toggle {
        key = "chw_en";
        label = "Enable CHW Flow (GPM)";
      }
      : edit_box {
        key = "tonfactor";
        label = "Area Ton Factor:";
        edit_width = 10;
      }
    }
    : text {
      key = "chw_hint";
      label = "GPM = (Area / Area Ton Factor) * 2.4 | Pipe: 4 ft/100 ft (<=4\"), 8 fps (>=5\")";
    }
    : toggle {
      key = "pipe_en";
      label = "Show Pipe Diameter";
    }
    : row {
      : radio_row {
        label = "Pipe Unit:";
        : radio_button { key = "pipe_u_mm"; label = "mm"; }
        : radio_button { key = "pipe_u_in"; label = "inch"; }
      }
      : popup_list {
        key = "min_pipe";
        label = "Min Dia:";
        edit_width = 10;
      }
    }
  }

  : boxed_column {
    label = "Exterior Wall Areas (Carrier HAP)";
    : row {
      : toggle {
        key = "wall_en";
        label = "Enable Wall Areas";
      }
      : edit_box {
        key = "wall_h";
        label = "Wall Height (m):";
        edit_width = 8;
      }
      : edit_box {
        key = "wall_min";
        label = "Min Edge (m):";
        edit_width = 8;
      }
    }
    : row {
      : button {
        key = "set_north";
        label = "Set North...";
        width = 14;
        fixed_width = true;
      }
      : text {
        key = "north_txt";
        width = 40;
      }
    }
  }

  : boxed_column {
    label = "Output & Layers";
    : row {
      : popup_list {
        key = "mtext_layer";
        label = "MTEXT Layer:";
        edit_width = 22;
      }
      : toggle {
        key = "multiline";
        label = "Multi-line MTEXT";
      }
    }
    : row {
      : toggle {
        key = "keepbndry";
        label = "Keep Area Polyline";
      }
      : popup_list {
        key = "bndry_layer";
        label = "Polyline Layer:";
        edit_width = 22;
      }
    }
    : toggle {
      key = "fastbndry";
      label = "Fast Boundary (Skip Islands - click near wall)";
    }
    : toggle {
      key = "upd_keepname";
      label = "Update keeps tag name (off = next number)";
    }
  }

  : boxed_column {
    label = "Label Preview (sample raw area = 24.53 m2)";
    : text {
      key = "preview";
      width = 56;
    }
  }

  errtile;

  : row {
    fixed_width = true;
    alignment = centered;
    : button {
      key = "pick";
      label = "Pick Rooms";
      is_default = true;
      width = 14;
    }
    : button {
      key = "append";
      label = "Append to Sprinkler Tags";
      width = 24;
    }
    : button {
      key = "export";
      label = "Export Excel (CSV)";
      width = 18;
    }
    : button {
      key = "cancel";
      label = "Cancel";
      is_cancel = true;
      width = 12;
    }
  }
}
