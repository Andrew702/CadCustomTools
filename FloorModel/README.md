# CadCustomTools — FloorModel (ZWCAD)

Drawing-to-data translator for the shaft-placement optimizer (planned, see `docs/plans/shaft-placement-plan.md`). FloorModel reads one floor plan (the floor outline, the tagged rooms, and the architectural / structural geometry in xrefs or in the drawing) and writes `<dwg>_<level>.floor_model.json` next to the DWG. The file lists the spaces (room name, type, category, area, CHW GPM), the elements (columns, walls, exterior walls, core, stairs, lifts, existing shafts, beams, no-shaft zones), the floor data and the warnings. All lengths in the JSON are metres.

FloorModel only reads room tags (HvacRoom, RoomTag, FireSprinkler) and their linked boundaries. It never changes them, and it never reads or writes `TAGBNDRY_DATA` for its own shapes.

## Structure

- `FloorModel.lsp` — Entry point, module loader, and `FMLAYERS` / `FMCONFIG` / `FMROLE` / `FMCHECK` / `FMEXPORT` / `FMDEBUG` commands
- `floormodel.ini` — Settings (tolerances, margins, label height)
- `src/fm_log.lsp` — Debug logger wrapper
- `src/fm_state.lsp` — Roles, units, plants, layer names, tag apps, shared helpers
- `src/fm_ini.lsp` — Reads `floormodel.ini`
- `src/fm_geom.lsp` — Polygon / segment geometry, arc splitting, hatch loops, xref and block transforms, model walker
- `src/fm_label.lsp` — Shape <-> label MTEXT links
- `src/fm_model.lsp` — Floor Config XDATA, spaces, elements, exterior walls, issue list, floor builder
- `src/fm_check.lsp` / `src/fm_check.dcl` — Runs the floors, `FMCHECK` problem dialog with Zoom
- `src/fm_json.lsp` — JSON writer
- `src/fm_config.lsp` / `src/fm_config.dcl` — `FMCONFIG` dialog and command logic
- `src/fm_role.lsp` / `src/fm_role.dcl` — `FMROLE` dialog and command logic
- `src/fm_layers.lsp` / `src/fm_layers.dcl` — `FMLAYERS` layer-to-role dialog and `<dwg>_layers.csv`

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`.
2. Run `APPLOAD` and load `FloorModel/FloorModel.lsp` (optionally add it to your Startup Suite).
3. Save the drawing. `FMLAYERS` and `FMEXPORT` write their files next to the DWG, so an unsaved drawing can't be used for them.

## Workflow

1. FloorModel still reads the old HvacRoom / RoomTag / FireSprinkler tags (those tools were removed with Rooms V2.0; FloorModel switches to Rooms rooms in Rooms phase 3). Every tag must be linked to its room boundary.
2. `FMLAYERS`: map the layers (xref or drawing) to roles.
3. `FMCONFIG`: make a Floor Config (outline and floor data) for each floor.
4. `FMROLE` (only where needed): add shapes for things the layers don't give you (core, no-shaft zones, a column that isn't on a mapped layer).
5. `FMCHECK`: read the errors and warnings; fix the errors.
6. `FMEXPORT`: write the JSON files.

## Commands

- `FMLAYERS` — Opens a dialog listing the xref layers (without the `XREF|` prefix) and the drawing's own layers, each with its object count. Pick one or more layers and assign a role (or none). **Save** writes `<dwg>_layers.csv` next to the DWG (header `Layer,Role`, only mapped rows). If the file already exists it is loaded first. Needs a saved drawing.
- `FMCONFIG` — Pick or draw the floor outline (a closed polyline, the outer face of the facade), then fill in the dialog: level name, drawing units (`mm`, `cm`, `m`), floor-to-floor height, ceiling height, beam depth (all in metres), typical floor count, and plant location (`roof` or `basement`; the first Floor Config starts on "(choose)" and OK is refused until one is picked). Fields start from the newest Floor Config in the drawing; the first one starts blank except units = mm. The outline moves to layer `FM-FLOOR` and the data is stored on it; a linked MTEXT label is written. Picking an existing Floor Config edits it.
- `FMROLE` — Draw a shape or pick a closed polyline (nested xref and block picks allowed). A copy goes on layer `FM-ROLE` with its role and a linked MTEXT label. Picking an `FM-ROLE` shape changes its role. Role shapes are added next to the layer-map objects (nothing is removed); the shaft tool (Phase 2) gives FM-ROLE shapes priority.
- `FMCHECK` — Pick a Floor Config (Enter = all floors). Builds each floor in memory and lists its errors and warnings in a dialog, with **Zoom** to the objects of an issue. Nothing is written to the drawing or to disk.
- `FMEXPORT` — Pick a Floor Config (Enter = all floors). Runs the same check; a floor with errors isn't exported and its list is shown. Each clean floor is written to `<dwg>_<level>.floor_model.json` next to the DWG (two floors with the same level name get the outline handle added to the file name). Needs a saved drawing.
- `FMDEBUG` — Debug logger `[On/Off/Path/Clear/Status]`.

### Roles

`column`, `shear wall`, `wall`, `exterior wall`, `core`, `stair`, `lift`, `existing shaft`, `beam`, `no-shaft zone`.

- A space whose type is `Stair`, `Lift` or `Shaft` also becomes a `stair`, `lift` or `existing shaft` element.
- A wall-layer segment inside the outline that is parallel to an outline edge (within `parallel_tol_deg`) and within `ext_wall_dist_m` of it becomes an `exterior wall`.

### Spaces

A space is a linked room boundary (see `common/ct_bndry.lsp`) inside the Floor Config outline.

- Name and type: HvacRoom tag first, then RoomTag, then FireSprinkler. Category comes from `common/room_types.csv`.
- CHW GPM: only from an HvacRoom tag (item 4, when item 3 = 1); otherwise 0.
- Area: from the boundary polygon. A tag's own area is only compared with it (warning `area_mismatch`).

## Settings (`floormodel.ini`)

Edit the file and run the command again; no reload needed. Lengths in metres, percentages in %. A missing or invalid value uses the built-in default (the tool logs `INI_DEFAULT`).

| Key | Meaning |
| --- | --- |
| `clip_margin_m` | Geometry farther than this outside the Floor Config outline is not exported |
| `area_mismatch_pct` | Warning when a space's polygon area and a tag's area differ by more than this |
| `uncovered_area_pct` | Warning when the floor area not covered by any space is more than this |
| `arc_seg_max_m` | Arcs and curved hatch edges are split into segments no longer than this |
| `merge_tol_m` | Vertices closer than this are merged |
| `ext_wall_dist_m` | Wall lines parallel to the outline and within this distance inside it are exterior walls |
| `parallel_tol_deg` | Angle tolerance for "parallel" (degrees) |
| `label_height_m` | Text height of Floor Config and `FMROLE` labels |

## Layers

| Layer | Color | Holds |
| --- | --- | --- |
| `FM-FLOOR` | 6 (magenta) | Floor Config outlines and their labels |
| `FM-ROLE` | 4 (cyan) | `FMROLE` shapes and their labels |

## Layer map (`<dwg>_layers.csv`)

Written by `FMLAYERS` next to the DWG. Header `Layer,Role`. Layer names have no `XREF|` prefix, and only mapped layers are listed. `FMEXPORT` copies the file name into the JSON (`source.layer_map`). A layer name used in two xrefs is mapped once for both (the map is keyed by name only; `FMCHECK` warns).

## FMCHECK errors and warnings

**Errors** block that floor's export:

| Code | Meaning |
| --- | --- |
| `config_bad` | A Floor Config field is missing or unreadable (possible after a hand edit) |
| `config_overlap` | Two Floor Config outlines overlap |
| `tag_no_boundary` | A tag inside the outline has no linked boundary (link it to one, or re-tag the room) |
| `same_tool_twice` | Two tags of the same tool on one boundary |
| `tag_name_conflict` | Tags on one space give different names |
| `tag_type_conflict` | Tags on one space give different types |
| `space_overlap` | Two spaces overlap, nested or crossing |
| `space_crosses_outline` | A space crosses the floor outline |
| `bndry_unreadable` | A boundary that isn't closed, or has zero area |
| `tag_unreadable` | Unreadable tag XDATA |

**Warnings** are exported and listed in the JSON `warnings`:

| Code | Meaning |
| --- | --- |
| `type_not_in_list` | Room type not on `common/room_types.csv` |
| `no_chw_load` | Space with no CHW load (no HvacRoom tag, or CHW off) |
| `area_mismatch` | Polygon area differs from a tag's area by more than `area_mismatch_pct` |
| `untagged_space` | A closed polyline inside the outline, on the same layer as a space boundary, that no tag links to (not exported) |
| `uncovered_area` | Floor area not covered by any space is more than `uncovered_area_pct` |
| `layer_empty` | A mapped layer has no objects inside the clip area |
| `layer_in_two_xrefs` | The same layer name in two xrefs |
| `xref_not_identity` | An xref that is moved, rotated or scaled |
| `level_duplicate` *(error)* | Two Floor Configs in the drawing have the same level name (they would write the same file) |
| `hatch_unreadable` | A hatch boundary that couldn't be read (ellipse or spline edge) |
| `unsupported_objects` | A mapped layer has objects of a type FloorModel can't read (ellipse, spline, region, mline, 3D polyline); one warning per layer with the count |
| `no_layer_map` | No `<dwg>_layers.csv`: no walls, columns or other elements are read (run FMLAYERS) |
| `layermap_bad_role` | Layer map rows whose role isn't a FloorModel role (ignored) |

## `floor_model.json` (schema v1, all lengths in metres, origin = drawing origin)

```json
{
  "schema": "floor_model", "version": 1,
  "source": { "dwg": "Tower_L03.dwg", "exported": "2026-12-06T10:00:00", "units_in": "mm",
              "config_handle": "2A01", "layer_map": "Tower_L03_layers.csv" },
  "floor": { "level": "L03", "typical_count": 8, "plant": "roof",
             "floor_to_floor": 3.6, "ceiling": 2.8, "beam_depth": 0.6,
             "outline": [[0,0],[42,0],[42,25],[0,25]] },
  "spaces": [ { "id": "1A30", "name": "Office#3", "type": "Office", "category": "office",
                "area": 32.5, "chw_gpm": 9.6,
                "tags": [ { "tool": "HvacRoom", "handle": "1A2F", "area": 32.4 },
                          { "tool": "RoomTag",  "handle": "1A41", "area": 32.5 } ],
                "polygon": [[2,2],[8,2],[8,7.4],[2,7.4]] } ],
  "elements": [ { "role": "column", "source": "layer:S-COLS", "polygon": [[0,0],[0.4,0],[0.4,0.4],[0,0.4]] },
                { "role": "wall", "source": "layer:A-WALL", "segments": [[[5,3],[5,9]]] },
                { "role": "exterior wall", "source": "layer:A-WALL", "segments": [[[0,0.2],[42,0.2]]] },
                { "role": "core", "source": "fmrole:2B11", "polygon": [[18,9],[24,9],[24,16],[18,16]] },
                { "role": "stair", "source": "space:1B07", "polygon": [[18,9],[21,9],[21,13],[18,13]] } ],
  "warnings": [ { "code": "type_not_in_list", "handles": ["1A2F"], "pt": null, "message": "..." } ]
}
```

A space's `id` is its boundary handle. Every space and element keeps its source handle or layer, so any result can be traced back to the drawing.

## Debug Logging

Runs are logged to `FloorModel/logs/floormodel_YYYYMMDD.jsonl` (gitignored; falls back to `TEMPPREFIX` if the folder is read-only). Toggle with `FMDEBUG`. See the `cad-debug-analyzer` skill for the events and their checks.

## What FloorModel reads on mapped layers

LWPOLYLINE (bulge arcs split), old-style 2D POLYLINE, LINE, ARC, CIRCLE, SOLID fills and HATCH boundaries (polyline, line and arc edges), in the drawing and at any depth inside blocks and xrefs. Closed shapes become `polygon` elements; a hatch's inner loops are written as that element's `holes`. Open shapes become `segments`, grouped per role and layer. A polyline whose ends meet counts as closed. Text, dimensions and points are ignored; anything else is counted in an `unsupported_objects` warning.

## Text encoding

ZWCAD writes the JSON in the Windows code page. Keep room names, types and level names in English (ASCII) so the Python shaft tool reads them correctly (decided 2026-12-06).
