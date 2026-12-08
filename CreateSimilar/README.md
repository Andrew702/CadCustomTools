# CadCustomTools — CreateSimilar (ZWCAD)

Revit-style **Create Similar** for ZWCAD (ZWCAD 2024 has no `ADDSELECTED`). Pick an object; its draw command starts with the source's layer, color, linetype, linetype scale, lineweight, transparency and type settings, and every object you place comes out matching the source. Placement repeats until you press **Esc**.

## Structure

- `CreateSimilar.lsp` — Entry point, module loader, and the `CS` / `CREATESIMILAR` / `CSSETTINGS` / `CSDEBUG` commands
- `src/cs_map.lsp` — Object type → draw command, type sysvar presets and type properties
- `src/cs_sysvar.lsp` — Save / preset / restore of the current settings (CLAYER, CECOLOR, CELTYPE, ...)
- `src/cs_types.lsp` — Text / block runners (justification, scale, rotation) and extras: MText background mask, dynamic block properties, attribute look
- `src/cs_apply.lsp` — Makes new objects match the source (properties, XDATA)
- `src/cs_settings.lsp` — The XDATA setting (`CSSETTINGS`)
- `src/cs_log.lsp` — JSONL debug logging

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`.
2. Run `APPLOAD` and load `CreateSimilar/CreateSimilar.lsp` (optionally add it to your Startup Suite).

## Commands

- `CS` (short, same as Revit) / `CREATESIMILAR` — Uses the single pre-selected object, or asks you to pick one. Then the matching command starts; draw as usual. When the command ends it starts again with the same settings. **Esc**, or ending a command without drawing anything, finishes. Each placement is its own undo step.
- `CSSETTINGS` — `Copy XDATA to new objects [None/ThirdParty/All] <None>:`. Remembered across ZWCAD sessions.
  - `None` (default): no XDATA is copied.
  - `ThirdParty`: all XDATA except Rooms data (`ROOM_DATA`, `ROOMVIEW_DATA`), the room-boundary links (`TAGBNDRY_DATA`, `BNDRYTAGS_DATA`) and the old HvacRoom / FireSprinkler / RoomTag apps (`ROOMTAG_DATA`, `FFSPRINKLER_DATA`, `ROOMAREA_DATA`), so CS never makes a copy that claims a room or a duplicate tag.
  - `All`: everything.
- `CSDEBUG` — Debug log control `[On/Off/Path/Clear/Status]`.

Your current layer, color, linetype and other settings are restored when CS ends. If the source is on a locked layer, that layer is unlocked during CS and locked again afterwards.

## Supported object types

| Status | Types | Command |
| --- | --- | --- |
| Supported | Line, Arc, Circle, Point | `LINE`, `ARC`, `CIRCLE`, `POINT` (+ thickness) |
| Supported | Ellipse, Spline, Xline, Ray | `ELLIPSE`, `SPLINE`, `XLINE`, `RAY` |
| Supported | Polyline, old-style 2D polyline | `PLINE` (+ constant width, elevation, thickness, linetype generation) |
| Supported | 3D polyline | `3DPOLY` |
| Supported | Text | `TEXT`: same style, height, width factor, oblique, rotation and justification; you pick the point (two points for Aligned/Fit) and type the text |
| Supported | MText | `MTEXT`: you draw the box and type; style, height, rotation, attachment, line spacing and background mask come from the source |
| Supported | Block reference | `-INSERT` of the same block (dynamic blocks by their real name) with the source's X/Y/Z scale and rotation; you pick the point and answer the attribute prompts. Dynamic properties are copied, and each attribute takes the source attribute's layer, color, style, height, width factor and visibility (matched by tag) |
| Supported | Dimensions (linear, aligned, angular, radius, diameter, ordinate, arc length, jogged) | The matching `DIM…` command; you pick the points as usual (a rotated linear dimension gets a normal `DIMLINEAR`). The new dimension gets the source's dimension style **and its overrides**; overridden text (e.g. `EQ`) is not copied, so it shows its own measurement. Your current dimension style is not changed, so the preview while placing uses it |
| Supported | Leader | `LEADER`; dimension style and overrides copied; you choose the annotation |
| Supported | Multileader | `MLEADER` with the source's multileader style current; arrowhead, leader line, landing, dogleg and text settings copied; you type the content |
| Supported | Hatch (pattern, user-defined, solid) | `-HATCH` with the source's pattern, scale (or spacing/double), angle and associativity current; you pick internal points (or type `S` to select objects). Origin and background color are copied afterwards |
| Not supported | Gradient hatch | CS prints "not supported" and creates nothing |
| Supported | Table | You pick the insertion point; a table with the same style, row and column counts, every column width and row height and the same merged cells is created, with empty cells. Per-cell formatting is not copied |
| Supported | Wipeout | `WIPEOUT`; you pick the frame points |
| COPY fallback | Xref, MINSERT array, anonymous block (`*U…`), xref-dependent block (`A|B`), 3D solid, region, image, mesh and any other type | `COPY` of the source (XDATA still follows the `CSSETTINGS` mode) |

## Debug Logging

Every run is logged to `CreateSimilar/logs/createsimilar_YYYYMMDD.jsonl` (gitignored). Events: `CS_SOURCE`, `CS_PRESET`, `CS_FALLBACK_COPY`, `CS_SKIPPED`, `CS_CREATE`, `CS_APPLY`, `CS_SETTINGS`.
