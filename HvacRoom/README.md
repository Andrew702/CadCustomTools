# CadCustomTools — HvacRoom (ZWCAD)

Modal-dialog HVAC room area tagger (Xref-compatible) with area scaling, bias, rounding, optional Chilled Water Flow (GPM) & pipe diameter sizing, layer selection, and Excel-compatible CSV export.

## Structure

- `HvacRoom.lsp` — Entry point, module loader, and `HVACROOM` / `HVACAPPEND` / `HVACEDIT` / `HVACROOMEXPORT` / `RTDEBUG` commands
- `src/rt_state.lsp` — Persistent session defaults and per-room-type numbering
- `src/rt_math.lsp` — Number validation, area scaling/bias/rounding, CHW flow, pipe sizing table, and label formatting
- `src/rt_dialog.dcl` — Modal dialog layout
- `src/rt_dialog.lsp` — Dialog callbacks, live preview, and validation
- `src/rt_walls.lsp` — Exterior wall areas per compass direction (for Carrier HAP) and the drawing North
- `src/rt_cad.lsp` — Local layer listing, boundary area detection, polyline preview, and `MTEXT` + `ROOMTAG_DATA` XDATA creation
- `src/rt_export.lsp` — Natural-sorted Excel-compatible CSV export with `=SUM(...)` totals

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`, so a tool folder copied on its own will not load.
2. Run `APPLOAD` and load `HvacRoom.lsp` (optionally add it to your Startup Suite).
   - If you load `HvacRoom.lsp` without adding the folder to Support File Search Path, it will prompt once to locate `HvacRoom.lsp` so it can load `src/*`.

## Commands

- `HVACROOM` — Opens the modal dialog, lets you choose target layers for both the `MTEXT` and (optionally) a persistent **Area Polyline**, highlights each detected boundary in bright green as a quick preview, and places `MTEXT` tags with attached XDATA. Type `U` to undo the last placed tag if a boundary leaks, or `D` to return to the dialog.
  - **Update existing tags** (`UP` at the pick prompt): instead of placing a new tag, pick inside the room (or `S` to select its polyline), then click the room's existing HVAC tag. The tag is rewritten in place with the newly measured area, CHW, pipe size and (if enabled) wall areas; its position and size stay, and it moves to the dialog's MTEXT layer. Update mode stays on until you type `N` (New). With **Update keeps tag name** ticked in the dialog (default), `Cafe#3` stays `Cafe#3`; unticked, it gets the dialog's Room Type and next number. `HVACAPPEND` tags keep their link to the sprinkler tag (a later `HVACAPPEND` sets their area from the sprinkler tag again). With Wall Areas off, wall data already on the tag is kept. `U` after an update restores the tag exactly as it was. With **Keep Area Polyline** ticked, the boundary traced for an update is kept like any other, so delete the room's old polyline yourself if the room changed (a cancelled update keeps nothing).
- `HVACAPPEND` — Select rooms tagged by FireSprinkler **Pick Rooms**. For each one a separate HVAC tag is placed just **above** the sprinkler tag (same room name and area, same text height), with CHW / pipe size from the current dialog settings. The sprinkler tag isn't changed. Running it again updates the linked HVAC tags in place instead of adding duplicates. Also available as the dialog's **Append to Sprinkler Tags** button. Sprinkler tags made by FireSprinkler's `FFAPPEND` are skipped, since they already sit under an HVAC tag. If you select an **HVAC tag** instead (one made by `HVACAPPEND` or by `HVACROOM`), it is recalculated in place with the last dialog CHW / pipe settings; an `HVACAPPEND` tag re-reads the area from its sprinkler tag if that still exists. Updated tags keep their position and size and move to the dialog's MTEXT layer. Tags that still carry an old in-place sprinkler count are skipped (run `FFUNAPPEND` first).
- `HVACEDIT` — Click an HVAC room tag and edit its values in a small dialog: room name, room type, area (m2), CHW on/off, ton factor, CHW flow (gpm) and pipe size. With **Recompute GPM from area / ton factor** ticked, the GPM follows the area and ton factor like `HVACROOM`; unticked, you type the GPM yourself. The tick is remembered for the next edit. Pipe size is **Auto (from GPM)** (EDRC table, with the main dialog's minimum size), **None**, or a fixed size you pick. The tag's text and its stored data change together, so `HVACROOMEXPORT` and ChwNet use the new values. Position, text height, layer, constant text, the sprinkler-tag link and wall areas are kept; numbers are shown with the main dialog's decimals. Keep clicking tags to edit more; Enter ends. ZWCAD `U` undoes an edit. A later `HVACROOM` Update or `HVACAPPEND` recalculates the tag from its room and replaces manual edits.
- `HVACROOMEXPORT` — Directly exports selected (or all) room tags in the drawing to a naturally sorted `.csv` file ready for Excel.

## Calculation Pipeline

1. **Scaled Area**: `rawArea * scaleFactor` (use presets `mm2->m2`, `cm2->m2`, `m2->m2`, or enter any custom multiplier such as `1e-2` or `0.01`).
2. **Area Bias**: `scaledArea + bias` (positive, zero, or negative).
3. **Rounding**: `Nearest`, `Up` (ceiling), or `Down` (floor) to the configured decimal places.
4. **Chilled Water Flow (optional)**:
   ```
   CHW Flow (gpm) = (Final Area / Area Ton Factor) * 2.4
   ```
5. **Pipe Diameter Sizing (optional, when CHW is enabled)**:
   - Uses the **4 ft / 100 ft** friction-loss table for pipes ≤ 4" (100 mm) and **8 fps** velocity limit for pipes ≥ 5" (125 mm).
   - Enforces the user-selected **Min Dia** lower threshold (`15mm`..`750mm` / `1/2"`..`30"`).
   - Appends `| ϕ <size>` (e.g., `| ϕ 25mm` or `| ϕ 1"`) to the `MTEXT` label and exports a `Pipe Size` column in the CSV.

## Exterior Wall Areas (Carrier HAP)

HAP asks for each room's exterior wall area by exposure. With **Enable Wall Areas** ticked in the dialog, `HVACROOM` works these out from the room boundary:

1. **Set North...** (dialog button): pick the tail, then the head of the drawing's north arrow. North is saved in the drawing, so you set it once per drawing. If it isn't set when you start picking rooms, you're asked for it.
2. Pick (or select) a room as usual. Its edges are drawn in yellow; edges shorter than **Min Edge (m)** (default 0.30) are left out as column notches and small jogs.
3. Click each exterior wall; it turns red. Click again to deselect. `All` selects every edge, `Undo` reverses the last click, **Enter** finishes. Enter with nothing selected means an interior room (all walls 0).
4. Each selected edge is assigned to the compass direction it faces (N, NE, E, SE, S, SW, W, NW, 45° each), and `length × Wall Height (m)` is added to that direction.

Lengths use the square root of the area scale factor (e.g. mm drawings: 0.001 m per unit), and areas are rounded like the room area (no area bias). Arcs are measured as straight chords. Walls need a polyline boundary: selecting a circle, hatch or region tags the room without wall data (in Pick mode keep `HPBOUND` = 1 so `-boundary` makes polylines). Running object snaps are off while you click walls. If no edge is longer than Min Edge (usually a wrong Scale Factor preset), the room is tagged without wall data and a message says so.

The tag text doesn't change. The wall areas are stored on the tag and `HVACROOMEXPORT` adds `Wall Height (m)` and `N … NW Wall (m2)` columns (with totals) when any exported tag has them; older tags get empty cells. `HVACAPPEND` keeps wall areas already stored on a tag it updates; tags it creates have none.
