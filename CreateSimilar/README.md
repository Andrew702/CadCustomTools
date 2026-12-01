# CadCustomTools — CreateSimilar (ZWCAD)

Revit-style **Create Similar** for ZWCAD (ZWCAD 2024 has no `ADDSELECTED`). Pick an object; its draw command starts with the source's layer, color, linetype, linetype scale, lineweight, transparency and type settings, and every object you place comes out matching the source. Placement repeats until you press **Esc**.

## Structure

- `CreateSimilar.lsp` — Entry point, module loader, and the `CS` / `CREATESIMILAR` / `CSSETTINGS` / `CSDEBUG` commands
- `src/cs_map.lsp` — Object type → draw command, type sysvar presets and type properties
- `src/cs_sysvar.lsp` — Save / preset / restore of the current settings (CLAYER, CECOLOR, CELTYPE, ...)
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
  - `ThirdParty`: all XDATA except HvacRoom (`ROOMTAG_DATA`) and FireSprinkler (`FFSPRINKLER_DATA`) data, so CS never makes a duplicate linked tag.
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
| Coming next | Text, MText, Block reference | uses `COPY` until then |
| Coming later | Dimensions, Leader, Multileader, Hatch, Table, Wipeout | uses `COPY` until then |
| COPY fallback | Xref, 3D solid, region, image, mesh and any other type | `COPY` of the source (XDATA still follows the `CSSETTINGS` mode) |

## Debug Logging

Every run is logged to `CreateSimilar/logs/createsimilar_YYYYMMDD.jsonl` (gitignored). Events: `CS_SOURCE`, `CS_PRESET`, `CS_FALLBACK_COPY`, `CS_CREATE`, `CS_APPLY`, `CS_SETTINGS`.
