// ============================================================================
// Rooms/src/rm_dialog.dcl - Modal Dialog Definition for Rooms
// ============================================================================

rooms_dlg : dialog {
  label = "Rooms - Room Data & Tags";

  : row {
    : column {

      : boxed_column {
        label = "Room";
        : popup_list {
          key = "rtype";
          label = "Room Type:";
          edit_width = 30;
        }
        : row {
          : text {
            key = "next_txt";
            width = 24;
          }
          : edit_box {
            key = "height";
            label = "Font Size:";
            edit_width = 10;
          }
        }
        : row {
          : edit_box {
            key = "floor";
            label = "Floor:";
            edit_width = 8;
          }
          : edit_box {
            key = "start_num";
            label = "Start Number:";
            edit_width = 8;
          }
        }
        : text {
          value = "Floor blank = unassigned; Start Number blank = automatic (highest + 1)";
        }
      }

      : boxed_column {
        label = "Show Tags on New Rooms";
        : row {
          : toggle {
            key = "show_area_v";
            label = "Area tag";
          }
          : toggle {
            key = "show_hvac_v";
            label = "HVAC tag";
          }
          : toggle {
            key = "show_ff_v";
            label = "FF tag";
          }
        }
      }

      : boxed_column {
        label = "Tag Options (new tags)";
        : edit_box {
          key = "extra";
          label = "Constant Text:";
          edit_width = 30;
        }
        : row {
          : toggle {
            key = "multiline";
            label = "Multi-line";
          }
          : toggle {
            key = "show_floor";
            label = "Floor prefix";
          }
          : toggle {
            key = "show_area";
            label = "Area tag shows area";
          }
        }
      }

      : boxed_column {
        label = "Area (this drawing)";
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
        label = "Layers";
        : popup_list {
          key = "layer_area";
          label = "Area Tag Layer:";
          edit_width = 22;
        }
        : popup_list {
          key = "layer_hvac";
          label = "HVAC Tag Layer:";
          edit_width = 22;
        }
        : popup_list {
          key = "layer_ff";
          label = "FF Tag Layer:";
          edit_width = 22;
        }
        : popup_list {
          key = "bndry_layer";
          label = "Boundary Layer:";
          edit_width = 22;
        }
        : toggle {
          key = "fastbndry";
          label = "Fast Boundary (Skip Islands - click near wall)";
        }
        : toggle {
          key = "upd_keepname";
          label = "Update keeps room name (off = next number)";
        }
      }

    }

    : column {

      : boxed_column {
        label = "HVAC Defaults (new HVAC data)";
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
        label = "FF Defaults (new FF data, NFPA 13)";
        : radio_row {
          label = "Hazard Class:";
          : radio_button { key = "h_light";  label = "Light (18.6)"; }
          : radio_button { key = "h_ord";    label = "Ordinary (12.1)"; }
          : radio_button { key = "h_extra";  label = "Extra (9.3)"; }
          : radio_button { key = "h_custom"; label = "Custom"; }
        }
        : row {
          : edit_box {
            key = "cov_area";
            label = "Area / Sprinkler (m2):";
            edit_width = 12;
          }
          : popup_list {
            key = "custom_sched";
            label = "Custom Pipe Schedule:";
            edit_width = 12;
          }
        }
        : radio_row {
          label = "Pipe Size Unit:";
          : radio_button { key = "ff_pu_inch"; label = "Inch"; }
          : radio_button { key = "ff_pu_mm";   label = "mm"; }
        }
        : text {
          key = "ff_hint";
          label = "Sprinklers = ceil(Room Area / Area per Sprinkler) | Pipe = NFPA 13 schedule (steel)";
        }
      }

    }
  }

  : boxed_column {
    label = "Label Preview (sample raw area = 24.53 m2)";
    : text {
      key = "preview_area";
      width = 70;
    }
    : text {
      key = "preview_hvac";
      width = 70;
    }
    : text {
      key = "preview_ff";
      width = 70;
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
      key = "export";
      label = "Export CSV";
      width = 14;
    }
    : button {
      key = "apply";
      label = "Apply";
      width = 12;
    }
    : button {
      key = "cancel";
      label = "Cancel";
      is_cancel = true;
      width = 12;
    }
  }
}
