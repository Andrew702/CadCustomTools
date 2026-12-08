// ============================================================================
// Rooms/src/rm_edit.dcl - Edit Room dialog definition for Rooms
// ============================================================================

roomsedit_dlg : dialog {
  label = "Edit Room";

  : row {
    : column {

      : boxed_column {
        label = "Room";
        : edit_box {
          key = "name";
          label = "Room name:";
          edit_width = 30;
        }
        : popup_list {
          key = "rtype";
          label = "Room type:";
          edit_width = 30;
        }
        : edit_box {
          key = "floor";
          label = "Floor:";
          edit_width = 10;
        }
        : text {
          key = "area_txt";
          width = 40;
        }
        : text {
          key = "bndry";
          width = 50;
        }
      }

      : boxed_column {
        label = "Picked Tag";
        : text {
          key = "view_txt";
          width = 40;
        }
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
            key = "show_area";
            label = "Show Area (Area tag)";
          }
          : toggle {
            key = "show_floor";
            label = "Floor prefix";
          }
        }
      }

    }

    : column {

      : boxed_column {
        label = "HVAC";
        : toggle {
          key = "hvac_en";
          label = "HVAC data";
        }
        : row {
          : toggle {
            key = "chw_en";
            label = "CHW Flow (GPM)";
          }
          : edit_box {
            key = "tonfactor";
            label = "Area Ton Factor:";
            edit_width = 10;
          }
        }
        : row {
          : toggle {
            key = "gpm_recompute";
            label = "Recompute GPM";
          }
          : edit_box {
            key = "gpm";
            label = "GPM:";
            edit_width = 10;
          }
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
        : text {
          key = "walls_txt";
          width = 50;
        }
      }

      : boxed_column {
        label = "FF (NFPA 13)";
        : toggle {
          key = "ff_en";
          label = "FF data";
        }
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
        : row {
          : toggle {
            key = "cnt_recompute";
            label = "Recompute count";
          }
          : edit_box {
            key = "spr_count";
            label = "Sprinklers:";
            edit_width = 8;
          }
        }
      }

    }
  }

  : text {
    key = "preview";
    width = 80;
  }

  : errtile {
    key = "error";
  }

  ok_cancel;
}
