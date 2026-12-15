# CadCustomTools — SmartFilter (ZWCAD)

Revit-style smart selection filter for ZWCAD. Quickly narrow any selection set by object type — and optionally by layer under each object type — using a live checkbox dialog with counts, **Check All**, **Check None**, and **Invert** controls. `SSA` selects objects similar to reference objects, only inside an area you give.

## Structure

- `SmartFilter.lsp` — Entry point, module loader, and `SF` / `SMARTFILTER` commands
- `src/sf_types.lsp` — DXF entity type classification (including Xref vs. Block Reference and 3D Polyline/Mesh detection) and alphabetical sorting
- `src/sf_collect.lsp` — Fast selection grouping (by object type and per-type layer), filtered selection set builder, and command-line summary formatter
- `src/sf_dialog.lsp` — Dynamic Revit-style checkbox DCL generator with an optional **Break down by Layer** tree view, parent/child checkbox sync, multi-column overflow support, and live selection counter
- `src/sf_similar.lsp` + `src/sf_ssa.dcl` — `SSA` (Select Similar in Area) and its `SSASET` match settings dialog

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`, so a tool folder copied on its own will not load.
2. Run `APPLOAD` and load `SmartFilter.lsp` (optionally add it to your Startup Suite).
   - If you load `SmartFilter.lsp` without adding the folder to Support File Search Path, it will prompt once to locate `SmartFilter.lsp` so it can load `src/*`.

## Commands

- `SF` (short alias) / `SMARTFILTER` — Filters the current pickfirst selection (or prompts you to select objects if none are pre-selected).
- `SSA` — Select Similar in Area: selects the objects in an area that are similar to one or more reference objects (see below).
- `SSASET` — Which properties `SSA` matches (dialog).
- `SFDEBUG` — Debug log control: `On` / `Off` / `Path` / `Clear` / `Status` (see Debug Logging).

## Workflow

1. Select objects in your drawing using any method (window, crossing, pick) — or run `SF` first to be prompted.
2. Type `SF` and press **Enter**.
3. In the **Smart Selection Filter** dialog:
   - Check or uncheck any object type (each shows its exact count in the selection).
   - Toggle **Break down by Layer** (`Alt+L`) to expand indented layer checkboxes under each object type. Toggling a parent object type checks/unchecks all of its layers; toggling individual layers syncs the parent checkbox automatically. Your preference is remembered for the session.
   - Use **Check All**, **Check None**, or **Invert** (`Alt+C`, `Alt+N`, `Alt+I`) for rapid filtering.
   - Watch the live `"Selected: X of Y objects"` counter update as you toggle.
4. Click **OK** (or press **Enter**) to keep only the checked objects selected with active grips (`sssetfirst`), ready for `MOVE`, `COPY`, `DELETE`, `PROPERTIES`, etc.
5. Click **Cancel** (or press **Esc**) to abort and preserve your original pre-selection.

## SSA — Select Similar in Area

1. Pre-select the reference object(s), or run `SSA` and pick them. Objects similar to **any** reference are kept.
2. Give the area at `Select area or [Boundary/Polygon] <select objects>:`
   - two clicks: a window (left to right, objects fully inside) or a crossing (right to left, objects inside or touching);
   - `B`: click a closed polyline (LWPOLYLINE or 2D POLYLINE). Only objects **fully inside** it are used. The view zooms to the polyline for the selection and back. Arc segments of the boundary count as straight lines;
   - `P`: click the corners of an area of any shape (no polyline needed); the closing edge back to the first corner shows highlighted; close it with Enter, Space, `C` or a click on the first corner; `Undo` drops the last corner. Only objects **fully inside** it are used;
   - Enter: the normal selection prompt (`WP`, `CP`, `F`, picks…).
3. The similar objects in the area are left selected with grips, ready for the next command.

**Similar** means the properties ticked in `SSASET` equal a reference's: **Type** (blocks and xrefs: same name; dynamic block variants count as one block), **Layer**, **Color**, **Linetype**, **Lineweight**. Type and Layer are ticked by default. The setting is saved per user (`SF_SSA_MATCH`) for every drawing.

## Debug Logging

Every run is written to `SmartFilter/logs/smartfilter_YYYYMMDD.jsonl` (gitignored; falls back to `TEMPPREFIX` if the folder is read-only). Logging is on by default; use `SFDEBUG` to turn it off, show the path, or clear old files.

- `RUN_START` / `RUN_END` / `ERROR`: whether a pickfirst selection was used, **Break down by Layer**, outcome, total and selected counts, elapsed time.
- `SELECTION_INPUT`, `GROUPS_BUILT`: where the selection came from and how it was grouped by type and layer.
- `DIALOG_CLOSE`, `DIALOG_ERROR`, `FILTER_APPLIED`, `FILTER_CANCELLED`: what the dialog returned and what was kept selected.
- `SSA_REFS`, `SSA_AREA`, `SSA_APPLIED`, `SSA_SETTINGS`: SSA references, the area and its count, what was selected, and SSASET changes.

## Supported Object Types

Common CAD entities are grouped under clean, readable labels:
- `Line`, `Polyline`, `3D Polyline`, `Polygon Mesh`, `Polyface Mesh`
- `Circle`, `Arc`, `Ellipse`, `Spline`, `Point`, `Xline`, `Ray`, `Multiline`
- `Block Reference`, `Xref` (automatically separated from regular blocks)
- `Text`, `MText`, `Attribute Definition`, `Table`
- `Hatch`, `Dimension`, `Leader`, `Multileader`, `Wipeout`
- `2D Solid`, `3D Solid`, `3D Face`, `Region`, `Surface`, `Body`, `Helix`
- `Raster Image`, `PDF Underlay`, `DWF Underlay`, `DGN Underlay`, `Viewport`
- Any other/custom entity type is shown under its DXF type name so no selected object is ever omitted.
