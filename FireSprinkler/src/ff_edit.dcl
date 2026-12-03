// ============================================================================
// src/ff_edit.dcl - FFEDIT dialog: edit one sprinkler tag's values
// ============================================================================

ffedit_dlg : dialog {
  label = "Edit Sprinkler Tag";

  : boxed_column {
    label = "Room";
    : edit_box   { key = "name";  label = "Room name:"; edit_width = 30; }
    : popup_list { key = "rtype"; label = "Room type:"; edit_width = 30; }
    : edit_box   { key = "area";  label = "Area (m2):"; edit_width = 12; }
  }

  : boxed_column {
    label = "Hazard (NFPA 13)";
    : popup_list { key = "hazard";   label = "Hazard class:"; edit_width = 14; }
    : edit_box   { key = "cov_area"; label = "Coverage per sprinkler (m2):"; edit_width = 12; }
    : popup_list { key = "sched";    label = "Pipe schedule (Custom):"; edit_width = 14; }
  }

  : boxed_column {
    label = "Sprinklers";
    : toggle   { key = "recompute"; label = "Recompute count from area / coverage"; }
    : edit_box { key = "count";     label = "Sprinkler count:"; edit_width = 12; }
  }

  : boxed_column {
    label = "Pipe size";
    : radio_row {
      : radio_button { key = "u_mm";   label = "mm"; }
      : radio_button { key = "u_inch"; label = "inch"; }
    }
    : popup_list { key = "pipe"; label = "Size:"; width = 30; }
  }

  : text { key = "bndry"; label = ""; width = 60; }
  : text { key = "preview"; label = ""; width = 60; }
  : errtile { key = "error"; }

  ok_cancel;
}
