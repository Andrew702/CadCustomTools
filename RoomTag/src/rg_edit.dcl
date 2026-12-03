// ============================================================================
// RoomTag/src/rg_edit.dcl - ROOMTAGEDIT dialog: edit one room tag's values
// ============================================================================

roomtagedit_dlg : dialog {
  label = "Edit Room Tag";

  : boxed_column {
    label = "Room";
    : edit_box { key = "name";  label = "Room name:"; edit_width = 30; }
    : popup_list { key = "rtype"; label = "Room type:"; edit_width = 30; }
    : edit_box { key = "area";  label = "Area (m2):"; edit_width = 12; }
    : toggle   { key = "show_area"; label = "Show Area in Label"; }
  }

  : text { key = "bndry"; label = ""; width = 60; }
  : text { key = "preview"; label = ""; width = 60; }
  : errtile { key = "error"; }

  ok_cancel;
}
