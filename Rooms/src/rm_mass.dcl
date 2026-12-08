// ============================================================================
// Rooms/src/rm_mass.dcl - Mass edit dialog (ROOMSMASS)
// ============================================================================

roomsmass_dlg : dialog {
  label = "Rooms - Mass Edit";

  : text {
    key = "count_txt";
    width = 60;
  }

  : row {
    : column {

      : boxed_column {
        label = "Room";
        : row {
          : toggle { key = "c_floor"; label = "Change"; }
          : edit_box {
            key = "floor";
            label = "Floor:";
            edit_width = 10;
          }
          : toggle {
            key = "floor_unassigned";
            label = "Only rooms with no floor";
          }
        }
        : row {
          : toggle { key = "c_rtype"; label = "Change"; }
          : popup_list {
            key = "rtype";
            label = "Room Type:";
            edit_width = 30;
          }
        }
        : text {
          label = "Room type keeps each room's number.";
        }
      }

      : boxed_column {
        label = "Tags";
        : row {
          : toggle { key = "c_tags"; label = "Change"; }
          : toggle { key = "show_area_v"; label = "Area tag"; }
          : toggle { key = "show_hvac_v"; label = "HVAC tag"; }
          : toggle { key = "show_ff_v"; label = "FF tag"; }
        }
        : row {
          : toggle { key = "c_prefix"; label = "Change"; }
          : toggle { key = "show_floor"; label = "Floor prefix (GF-Office#5)"; }
        }
        : row {
          : toggle { key = "c_multiline"; label = "Change"; }
          : toggle { key = "multiline"; label = "Multi-line"; }
        }
        : row {
          : toggle { key = "c_extra"; label = "Change"; }
          : edit_box {
            key = "extra";
            label = "Constant Text:";
            edit_width = 30;
          }
        }
        : row {
          : toggle { key = "c_show_area"; label = "Change"; }
          : toggle { key = "show_area"; label = "Area tag shows area"; }
        }
      }

    }

    : column {

      : boxed_column {
        label = "HVAC";
        : row {
          : toggle { key = "c_hvac_en"; label = "Change"; }
          : toggle { key = "hvac_en"; label = "HVAC data"; }
        }
        : row {
          : toggle { key = "c_chw"; label = "Change"; }
          : toggle { key = "chw_en"; label = "CHW Flow (GPM)"; }
        }
        : row {
          : toggle { key = "c_tonfactor"; label = "Change"; }
          : edit_box {
            key = "tonfactor";
            label = "Area Ton Factor:";
            edit_width = 10;
          }
        }
        : row {
          : toggle { key = "c_gpm"; label = "Change"; }
          : toggle { key = "gpm_recompute"; label = "Recompute GPM"; }
          : edit_box {
            key = "gpm";
            label = "GPM (manual):";
            edit_width = 10;
          }
        }
        : row {
          : toggle { key = "c_pipe"; label = "Change"; }
          : toggle { key = "pipe_en"; label = "Show Pipe Diameter"; }
          : radio_row {
            label = "Unit:";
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
        label = "FF (NFPA 13)";
        : row {
          : toggle { key = "c_ff_en"; label = "Change"; }
          : toggle { key = "ff_en"; label = "FF data"; }
        }
        : row {
          : toggle { key = "c_hazard"; label = "Change"; }
          : radio_row {
            label = "Hazard:";
            : radio_button { key = "h_light";  label = "Light (18.6)"; }
            : radio_button { key = "h_ord";    label = "Ordinary (12.1)"; }
            : radio_button { key = "h_extra";  label = "Extra (9.3)"; }
            : radio_button { key = "h_custom"; label = "Custom"; }
          }
        }
        : row {
          : text { label = ""; width = 8; }
          : edit_box {
            key = "cov_area";
            label = "Area per Sprinkler (m2):";
            edit_width = 8;
          }
          : popup_list {
            key = "custom_sched";
            label = "Custom schedule:";
            edit_width = 12;
          }
        }
        : row {
          : toggle { key = "c_ff_pipe"; label = "Change"; }
          : radio_row {
            label = "FF Pipe Unit:";
            : radio_button { key = "ff_pu_inch"; label = "inch"; }
            : radio_button { key = "ff_pu_mm";   label = "mm"; }
          }
        }
        : row {
          : toggle { key = "c_spr"; label = "Change"; }
          : toggle { key = "spr_recompute"; label = "Recompute sprinkler count"; }
        }
      }

    }
  }

  : text {
    label = "Only ticked fields change. Removed tags are erased; added tags stack under the room's tags.";
  }

  : errtile {
    key = "error";
  }

  ok_cancel;
}
