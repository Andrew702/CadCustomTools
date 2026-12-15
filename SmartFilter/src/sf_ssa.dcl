// ============================================================================
// SmartFilter/src/sf_ssa.dcl - SSASET: properties SSA matches
// ============================================================================

sf_ssa : dialog {
  label = "SSA - Select Similar in Area: match settings";

  : boxed_column {
    label = "An object is similar when these equal a reference's";
    : toggle { key = "m_type";    label = "Type (blocks and xrefs: same name)"; }
    : toggle { key = "m_layer";   label = "Layer"; }
    : toggle { key = "m_color";   label = "Color"; }
    : toggle { key = "m_ltype";   label = "Linetype"; }
    : toggle { key = "m_lweight"; label = "Lineweight"; }
  }

  ok_cancel;
  : errtile { width = 40; }
}
