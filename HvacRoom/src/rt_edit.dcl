// ============================================================================
// src/rt_edit.dcl - HVACEDIT dialog: edit one HVAC room tag's values
// ============================================================================

hvacedit_dlg : dialog {
  label = "Edit HVAC Room Tag";

  : boxed_column {
    label = "Room";
    : edit_box { key = "name";  label = "Room name:"; edit_width = 30; }
    : popup_list { key = "rtype"; label = "Room type:"; edit_width = 30; }
    : edit_box { key = "area";  label = "Area (m2):"; edit_width = 12; }
  }

  : boxed_column {
    label = "Chilled water";
    : toggle   { key = "chw_en";    label = "CHW on"; }
    : edit_box { key = "ton_factor"; label = "Area ton factor (m2/ton):"; edit_width = 12; }
    : toggle   { key = "recompute"; label = "Recompute GPM from area / ton factor"; }
    : edit_box { key = "gpm";       label = "CHW flow (gpm):"; edit_width = 12; }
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
