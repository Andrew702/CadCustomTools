// ============================================================================
// DwgClean/src/dcl_dialog.dcl - DwgClean preview dialog (static; filled by dcl_dialog.lsp)
// ============================================================================

dwgclean : dialog {
  label = "DwgClean - preview";

  : text { key = "std"; width = 110; }
  : text { key = "summary"; width = 110; }

  : list_box {
    key = "changes";
    label = "Changes (nothing is applied until Apply)";
    height = 22;
    width = 110;
    tabs = "16 48 80";
    fixed_width_font = true;
  }

  : row {
    : list_box {
      key = "mixed";
      label = "Mixed layers - select the ones whose LAYER row may apply";
      multiple_select = true;
      height = 8;
      width = 60;
    }
    : column {
      : toggle { key = "bylayer"; label = "Reset colour / linetype / lineweight to ByLayer on standard layers"; }
      : text { key = "note"; width = 48; }
    }
  }

  : row {
    alignment = centered;
    fixed_width = true;
    : button { key = "accept"; label = "Apply"; is_default = true; width = 14; }
    : button { key = "export"; label = "Export list"; width = 14; }
    : button { key = "cancel"; label = "Cancel"; is_cancel = true; width = 14; }
  }
}
