// ============================================================================
// FloorModel/src/fm_layers.dcl - FMLAYERS: layer -> role map
// ============================================================================

fmlayers_dlg : dialog {
  label = "FloorModel Layer Map";

  : text { key = "path"; label = ""; width = 96; }
  : text { label = "Layer (objects) [xrefs]  ->  role.  Select one or more layers, then pick their role."; }
  : list_box {
    key = "layers";
    width = 96;
    height = 22;
    multiple_select = true;
    fixed_width_font = true;
  }
  : popup_list { key = "role"; label = "Role of selected layers:"; edit_width = 24; }
  : text { key = "info"; label = ""; width = 96; }

  ok_cancel;
}
