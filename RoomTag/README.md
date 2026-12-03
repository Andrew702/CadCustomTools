# CadCustomTools — RoomTag (ZWCAD)

Room name and area tagger (Xref-compatible): HvacRoom without the HVAC calculations. It names rooms (`Cafe#1`, `Cafe#2`, ...), places an `MTEXT` tag with the name and (optionally) the area, links each tag to its room boundary polyline, and exports to an Excel-compatible CSV. No CHW flow, pipe size or wall areas.

RoomTag tags carry their own XDATA (`ROOMAREA_DATA`), so HvacRoom, FireSprinkler and ChwNet ignore them, and RoomTag ignores theirs.

## Structure

- `RoomTag.lsp` — Entry point, module loader, and `ROOMTAG` / `ROOMTAGEDIT` / `ROOMTAGEXPORT` / `RGDEBUG` commands
- `src/rg_log.lsp` — Debug logger wrapper
- `src/rg_state.lsp` — Persistent session defaults and per-room-type numbering
- `src/rg_cad.lsp` — `ROOMAREA_DATA` XDATA, label formatting, tag picker and update undo
- `src/rg_dialog.dcl` / `src/rg_dialog.lsp` — Main dialog, live preview, validation
- `src/rg_edit.dcl` / `src/rg_edit.lsp` — `ROOMTAGEDIT` dialog
- `src/rg_export.lsp` — Natural-sorted CSV export with an `=SUM(...)` total

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`.
2. Run `APPLOAD` and load `RoomTag/RoomTag.lsp` (optionally add it to your Startup Suite).

## Commands

- `ROOMTAG` — Opens the dialog, then pick inside each room (or `S` to select a closed polyline, circle, region or hatch). The detected boundary is highlighted in green and a tag `Cafe#1 Area: 24.53m2` is placed at the pick point. `U` undoes the last tag, `D` returns to the dialog, Enter finishes. **Room Type** is a list filled from `common/room_types.csv` (`Type,Category`, edit it in Excel; it is read every time the dialog opens). A type that is not on the list can't be used for new tags (`Pick a Room Type from the list (common/room_types.csv).`); if the file is missing, only the current type is offered, with a message in the dialog. Picking a type sets Start Number from that type's counter.
  - **Show Area in Label** (Area Calculation box, default on): off, the tag shows only the name (and constant text). The area is still measured and stored on the tag, so `ROOMTAGEXPORT` still lists it.
  - **Boundary Layer**: the room boundary is always kept on this layer, but only while a tag links to it (a boundary from a pick that ends with no tag is erased). Picking a room that already has a linked boundary with the same outline (area within 2%, extents within 0.5%) reuses it. One tag per room: a second `ROOMTAG` tag in the same room is refused with `Room already tagged (<name>). Use UPdate to rewrite it.`
  - **Update existing tags** (`UP` at the pick prompt): pick the room, then click its existing tag. The room is always re-measured and the new boundary replaces the tag's old one (every tag on the old boundary moves to the new one, the old polyline is erased if the tools made it (your own outline picked with Select is kept, just unlinked)). The tag is rewritten in place with the new area and the dialog's Show Area / constant text / multi-line settings; position and size stay, layer = dialog MTEXT layer. **Update keeps tag name** (default on) keeps `Cafe#3`; off, it gets the dialog's Room Type and next number. `N` returns to new tags; `U` restores the updated tag and the old boundary.
- `ROOMTAGEDIT` — Click a room tag and edit its name, type (a list from `common/room_types.csv`; an off-list type shows as `<type> (not on list)` and is kept unless you pick another), area and **Show Area in Label** in a small dialog. Position, text height, layer, constant text and the tag's own multi-line / single-line layout are kept. Keep clicking tags to edit more; Enter ends. ZWCAD `U` undoes an edit. A later `ROOMTAG` Update replaces manual edits. While the dialog is open the tag's linked room boundary is highlighted and a line shows `Boundary: linked (highlighted, area x m2)` or `Boundary: none - run TAGMIGRATE or re-tag the room`.
- `ROOMTAGEXPORT` — Exports selected (or, on Enter, all) room tags to a naturally sorted `.csv`: `Room Name, Room Type, Area (m2)` and a `TOTAL` row. Also the dialog's **Export Excel (CSV)** button.
- `RGDEBUG` — Debug logger `[On/Off/Path/Clear/Status]`.

## Area Pipeline

1. **Scaled Area**: `rawArea * scaleFactor` (presets `mm2->m2`, `cm2->m2`, `m2->m2`, or a custom multiplier).
2. **Area Bias**: `scaledArea + bias`.
3. **Rounding**: `Nearest`, `Up` or `Down` to the configured decimals.

## Debug Logging

Runs are logged to `RoomTag/logs/roomtag_YYYYMMDD.jsonl` (gitignored; falls back to `TEMPPREFIX` if the folder is read-only). See the `cad-debug-analyzer` skill for the events and their checks.
