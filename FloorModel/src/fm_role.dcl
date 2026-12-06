// ============================================================================
// FloorModel/src/fm_role.dcl - FMROLE: choose a role
// ============================================================================

fmrole_dlg : dialog {
  label = "FloorModel Role";

  : text { key = "info"; label = ""; width = 50; }
  : list_box { key = "role"; label = "Role:"; width = 34; height = 12; }

  ok_cancel;
}
