---
name: floor-model
description: Technical documentation and debugging reference for the ZWCAD FloorModel AutoLISP tool (FMLAYERS, FMCONFIG, FMROLE, FMCHECK, FMEXPORT, FMDEBUG), the drawing-to-data translator that writes <dwg>_<level>.floor_model.json for the shaft-placement optimizer - layer-to-role map, Floor Config outline, FM-ROLE shapes, space and element extraction, FMCHECK error and warning rules. Use when modifying, troubleshooting, or auditing the FloorModel layer map, Floor Config, FM-ROLE shapes, space/element extraction, FMCHECK rules, floor_model.json, or FloorModel JSONL logs.
---

# FloorModel (ZWCAD AutoLISP Tool)

Phase 1 of the shaft-placement plan (`docs/plans/shaft-placement-plan.md`). Translates one floor plan into `<dwg>_<level>.floor_model.json` (schema v1, all lengths in metres) for the future shaft optimizer. It only reads the old room tags (HvacRoom, RoomTag, FireSprinkler XDATA; those tools were removed with Rooms V2.0) and their linked boundaries; it switches to Rooms rooms in Rooms phase 3. Phase 0 (`common/ct_bndry.lsp`, `common/ct_rtypes.lsp`) is its input.

Namespace `fm-` / `*fm-*`. Settings in `FloorModel/floormodel.ini`. Layers `FM-FLOOR` (color 6, Floor Config outlines and labels) and `FM-ROLE` (color 4, FMROLE shapes and labels).

## Modules (`FloorModel/`)

| File | Responsibility |
| --- | --- |
| `FloorModel.lsp` | Loader (`fm-resolve-root-dir`, `fm-load-common`, `fm-load-modules`), `fm-on-error`, `fm-models-summary`, commands `FMLAYERS`, `FMCONFIG`, `FMROLE`, `FMCHECK`, `FMEXPORT`, `FMDEBUG`. |
| `floormodel.ini` | Settings: `clip_margin_m`, `area_mismatch_pct`, `uncovered_area_pct`, `arc_seg_max_m`, `merge_tol_m`, `ext_wall_dist_m`, `parallel_tol_deg`, `label_height_m`. |
| `src/fm_log.lsp` | Wrapper over `ct-log-*` (tool `"FloorModel"`, stem `floormodel`). |
| `src/fm_state.lsp` | Constants (`*fm-roles*`, `*fm-units*`, `*fm-plants*`, layer names, `*fm-tag-apps*`, `*fm-type-roles*`), `fm-get`, `fm-units-factor`, `fm-cap`, `fm-ensure-layer`, `fm-strip-xref`, `fm-xref-of`, `fm-unload-dialog`. |
| `src/fm_ini.lsp` | `fm-ini-path`, `fm-ini-load`, `fm-ini-num` (logs `INI_DEFAULT`), `fm-ini-settings`, `fm-setting`. |
| `src/fm_geom.lsp` | Polygon/segment math (`fm-poly-area`, `fm-bbox`, `fm-polys-overlap-p`, `fm-poly-vs-outline`, `fm-seg-cross-poly-p`), shape readers (`fm-lwpoly-shape`, `fm-circle-shape`, `fm-arc-shape`, `fm-line-shape`, `fm-hatch-loops`), insert matrices (`fm-insert-mat`, `fm-mat-*`, `*fm-identity*`), model walker (`fm-walk-model`, `fm-walk-insert`). |
| `src/fm_label.lsp` | Shape <-> label MTEXT link: `fm-label-of`, `fm-label-shape`, `fm-label-put`, `fm-label-erase`, `fm-top-left`. |
| `src/fm_model.lsp` | Floor Config XDATA (`fm-config-items`, `fm-config-parse`, `fm-config-read`, `fm-config-check-vals`, `fm-config-ents`, `fm-config-newest`), `fm-issue`, `fm-issue-errors`, tags (`fm-tag-read`), `fm-build-spaces`, `fm-orphan-tag-issues`, `fm-overlap-issues`, `fm-untagged-issues`, element collection (`fm-collect-ent`, `fm-exterior-seg-p`, `fm-collect-elements`, `*fm-col-*` collector state), `fm-build-floor`, `fm-pick-configs`. |
| `src/fm_check.lsp` / `.dcl` | `fm-run-floors` (builds every floor, logs `CHECK_ISSUE` and `FLOOR_BUILT`), `fm-check-rows`, `fm-check-dialog`, `fm-zoom-issue`, `fm-issue-line`. |
| `src/fm_json.lsp` | `fm-json-write`, `fm-json-path`, `fm-json-pt`, `fm-json-num`, `fm-json-str`, `fm-json-handles`. |
| `src/fm_config.lsp` / `.dcl` | `fm-config-run`, `fm-config-dialog`, `fm-config-accept`, `fm-draw-pline`; values `*fm-cfg-result*`, `*fm-cfg-plants*`. |
| `src/fm_role.lsp` / `.dcl` | `fm-role-run`, `fm-role-dialog`, `fm-make-pline`, `fm-nent-owner` / `fm-nent-apply` (nested picks), `fm-role-label-height`; `*fm-role-pick*`, `*fm-last-role*`. |
| `src/fm_layers.lsp` / `.dcl` | `fm-layers-run`, `fm-layer-map-path`, `fm-layer-map-load`, `fm-layer-map-save`, `fm-tool-layers`, `fm-count-ent`, `fm-join`, dialog callbacks `fm-lay-*`; `*fm-lay-rows*`, `*fm-lay-sel*`, `*fm-lay-count*`. |

## Commands

- `FMLAYERS`: map layers (xref layers without the `XREF|` prefix, plus the drawing's own) to roles; writes `<dwg>_layers.csv` (header `Layer,Role`, only mapped rows), reloads it if present. Needs a saved drawing.
- `FMCONFIG`: pick or draw the floor outline, fill the dialog; the outline moves to `FM-FLOOR`, data in `FMCONFIG_DATA`, a linked MTEXT label. Picking an existing Floor Config edits it.
- `FMROLE`: draw or pick a closed polyline (nested xref picks allowed); the copy goes on `FM-ROLE` with `FMROLE_DATA` and a linked label. Picking an FM-ROLE shape re-roles it. Role shapes are added next to the layer-map objects (nothing is removed); the shaft tool (Phase 2) gives FM-ROLE shapes priority.
- `FMCHECK`: pick a Floor Config (Enter = all), build in memory, list errors and warnings in a dialog with Zoom.
- `FMEXPORT`: same check; floors with errors are blocked (list shown), clean floors are written to `<dwg>_<level>.floor_model.json` (duplicate level names get `_<outline handle>`). Needs a saved drawing.
- `FMDEBUG`: `[On/Off/Path/Clear/Status]`.

## Reading the drawing

- Roles: column, shear wall, wall, exterior wall, core, stair, lift, existing shaft, beam, no-shaft zone. Spaces of type Stair / Lift / Shaft also become stair / lift / existing shaft elements.
- Exterior wall: a wall-layer segment inside the outline, parallel (`parallel_tol_deg`) and within `ext_wall_dist_m` of an outline edge.
- Space = a linked room boundary (`common/ct_bndry.lsp`) inside the outline. Name/type priority HvacRoom > RoomTag > FireSprinkler (`*fm-tag-apps*` order). CHW GPM only from HvacRoom (item 4 when item 3 = 1). Area from the polygon.
- Layer map: `<dwg>_layers.csv` next to the DWG, header `Layer,Role`, layer names without the `XREF|` prefix, only mapped rows.
- Shape <-> label link counts only when both sides agree. FloorModel never uses `TAGBNDRY_DATA` for its own shapes.

## Globals

`*fm-root-dir*`, `*fm-loaded*`, `*fm-roles*`, `*fm-units*`, `*fm-plants*`, `*fm-floor-layer*` (`"FM-FLOOR"`), `*fm-role-layer*` (`"FM-ROLE"`), `*fm-tag-apps*`, `*fm-type-roles*`, `*fm-identity*`, `*fm-dlg-id*` (unloaded by `*error*`), `*fm-cfg-result*`, `*fm-cfg-plants*`, `*fm-role-pick*`, `*fm-last-role*`, `*fm-lay-rows*`, `*fm-lay-sel*`, `*fm-lay-count*`, collector state `*fm-col-map*`, `*fm-col-clip*`, `*fm-col-polys*`, `*fm-col-segs*`, `*fm-col-counts*`, `*fm-col-origins*`, `*fm-col-badhatch*`, `*fm-col-skipped*`.

## XDATA

- `FMCONFIG_DATA` on the outline: `(1070 . 1)` version, `(1000 . level)`, `(1000 . units)` mm|cm|m, `(1040 . ftf)` m, `(1040 . ceiling)` m, `(1040 . beam)` m, `(1070 . typical)`, `(1000 . plant)` roof|basement, optional `(1005 . labelHandle)`.
- `FMROLE_DATA` on an FM-ROLE polyline: `(1070 . 1)`, `(1000 . role)`, `(1000 . source)` = `"drawn"` | `"pick:<handle>"` | `"xref:<name>"` | `"block:<name>"`, optional `(1005 . labelHandle)`.
- `FMLABEL_DATA` on a label MTEXT: `(1005 . shapeHandle)`.
- The shape <-> label link counts only when both sides agree.

## Issue codes

Errors (block that floor's export): `config_bad`, `config_overlap`, `level_duplicate`, `tag_no_boundary`, `same_tool_twice`, `tag_name_conflict`, `tag_type_conflict`, `space_overlap`, `space_crosses_outline`, `bndry_unreadable`, `tag_unreadable`.

Warnings (exported, listed in the JSON): `type_not_in_list`, `no_chw_load`, `area_mismatch`, `untagged_space`, `uncovered_area`, `layer_empty`, `layer_in_two_xrefs`, `xref_not_identity` (only xrefs that gave this floor objects), `hatch_unreadable`, `unsupported_objects` (per layer, with count), `no_layer_map`, `layermap_bad_role` (the last two are added per floor in `fm-run-floors` via `fm-layer-map-issues`). Polygon elements may carry `holes` (inner hatch loops, `fm-group-loops loops style tol`: nesting depth + hatch style 75 — Normal: even depth outer / odd depth hole of its direct parent; Outer: depth 0 outer, depth 1 hole; Ignore: no holes). A hatch that fails to read exports nothing, only `hatch_unreadable`. `level_duplicate` compares file-safe level names (`fm-json-safe-level`). `fm-json-write` writes `<path>.tmp` and renames it over the old export only when complete; `fm-on-error` deletes a leftover `*fm-json-tmp*`. Read on mapped layers: LWPOLYLINE, 2D POLYLINE (`fm-oldpoly-shape`), LINE, ARC, CIRCLE, SOLID (`fm-solid-shape`), HATCH; inserts are always walked (skip layers apply to leaf objects only); VERTEX / SEQEND / ATTRIB / ATTDEF are never passed to the callback. Curves inside scaled blocks are split with `arc_seg_max_m` divided by the insert scale (`fm-mat-scale`), at least 8 segments per full turn.

## Log Events (`FloorModel/logs/floormodel_YYYYMMDD.jsonl`)

- `MODULE_LOAD`; `RUN_START` / `RUN_END` / `ERROR`; `DEBUG_TOGGLE`.
- `INI_DEFAULT` (WARN): `key`, `value`, `default`.
- `CONFIG_SAVED`: `mode` new|edit, `config_handle`, `label_handle`, `level_name`, `units`, `ftf`, `ceiling`, `beam`, `typical`, `plant`, `success`. `CONFIG_CANCELLED`: `mode`. `CONFIG_ACCEPT_ERROR` (ERROR): `message`, `plants`, and the raw tile values `level`, `units`, `plant`, `typical`, `ftf`, `ceiling`, `beam`; the dialog stays open and shows the message.
- `ROLE_SET`: `mode` drawn|copy|rerole, `role`, `old_role`, `source`, `shape_handle`, `success`. `ROLE_CANCELLED`: `mode`.
- `LAYERMAP_SAVED`: `path`, `mapped`, `layers_listed`, `multi_xref`. `LAYERMAP_SAVE_FAILED`: `path`. `LAYERMAP_BAD_ROLE`: `layers`, `path`.
- `RTYPES_MISSING`: `path`.
- `CHECK_ISSUE`: `level` ERROR|WARN, `level_name`, `code`, `message`, `handles`.
- `FLOOR_BUILT`: `level_name`, `config_handle`, `errors`, `warnings`, `layer_map`, `spaces`, `polys`, `segs`, `skipped` (total unsupported objects), `bad_normals`, `outline_m2`, `covered_m2`.
- `CHECK_ZOOM`: `code`.
- `EXPORT_WRITTEN`: `level_name`, `path`, `success`, `spaces`, `warnings`.
- `DIALOG_ERROR`: `reason`, `path`.

`RUN_END` outcomes: FMLAYERS `saved` / `cancelled` / `no_path` / `save_failed`; FMCONFIG `saved` / `partial` / `cancelled` / `nothing`; FMROLE `set` / `partial` / `cancelled` / `nothing`; FMCHECK `checked` (`floors`, `errors`, `issues`) / `nothing`; FMEXPORT `exported` / `partial` / `blocked` / `not_saved` / `nothing` (`floors`, `written`, `blocked`).

## Invariants

- For each `FLOOR_BUILT`: `errors` equals the number of `CHECK_ISSUE` events with level ERROR and the same `level_name` emitted just before it in the run, and `warnings` the WARN ones.
- FMEXPORT: `EXPORT_WRITTEN` appears only for floors whose `FLOOR_BUILT` has `errors == 0`; `RUN_END` `written` equals the `EXPORT_WRITTEN` events with `success` true, and `blocked` equals the `FLOOR_BUILT` events with `errors > 0`.
- FMCHECK `RUN_END` `errors` equals the sum of the `FLOOR_BUILT` `errors`.
- `CONFIG_SAVED` with `success` true has a non-null `label_handle`.
- `ROLE_SET` with `mode` rerole has a non-null `old_role`.

More checks: `cad-debug-analyzer` skill, FloorModel section.
