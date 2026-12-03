# FireSprinkler (ZWCAD — NFPA 13)

Modal-dialog room area tagger (Xref-compatible) that calculates required fire-fighting sprinklers per room based on NFPA 13 hazard classes, with boundary polyline preview, layer selection, and Excel-compatible CSV export.

## Structure

- `FireSprinkler.lsp` — Entry point, module loader, and `FFSPRINKLER` / `FFAPPEND` / `FFEDIT` / `FFEXPORT` / `FFDEBUG` commands
- `src/ff_state.lsp` — Persistent session defaults and per-room-type numbering
- `src/ff_math.lsp` — NFPA 13 sprinkler count (`ceil`), NFPA 13 steel pipe schedule sizing, and label formatting
- `src/ff_dialog.dcl` — Modal dialog layout
- `src/ff_dialog.lsp` — Dialog callbacks, hazard preset sync, layer dropdowns, live preview, and validation
- `src/ff_cad.lsp` — Local layer listing, boundary detection, polyline preview, and `MTEXT` + `FFSPRINKLER_DATA` XDATA creation
- `src/ff_export.lsp` — Natural-sorted Excel-compatible CSV export with `=SUM(...)` totals
- `FFUnappend.lsp` — Stand-alone cleanup command `FFUNAPPEND` for old drawings (loaded separately, see below)

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`, so a tool folder copied on its own will not load.
2. Run `APPLOAD` and load `FireSprinkler/FireSprinkler.lsp`.
3. Only for drawings with old in-place sprinkler counts: `APPLOAD` `FireSprinkler/FFUnappend.lsp` as well (it needs nothing else).

## Commands

- `FFSPRINKLER` — Opens the modal dialog, highlights each detected room boundary in bright green as a quick preview, and places an `MTEXT` tag with room name, area, required sprinkler count (`Sprinklers: <N>`) and pipe size (`Pipe: ϕ 1-1/2"`). Type `U` to undo the last tag, or `D` to return to the dialog. **Room Type** is a list filled from `common/room_types.csv` (`Type,Category`, edit it in Excel; it is read every time the dialog opens). A type that is not on the list can't be used for new tags (`Pick a Room Type from the list (common/room_types.csv).`); if the file is missing, only the current type is offered, with a message in the dialog. Picking a type sets Start Number from that type's counter. Each tag is linked to its room boundary (the boundary polyline is always kept, but only while a tag links to it; a boundary from a pick that ends with no tag is erased). Picking inside a room that already has a tag boundary reuses that boundary. The layer popup is **Boundary Layer**. One tag per room: a second sprinkler tag in the same room is refused with `Room already tagged (<name>). Select it with FFAPPEND to recalculate it.` The dialog's **Append Sprinkler Tags** button runs the same append as `FFAPPEND`.
- `FFAPPEND` — Select existing `HvacRoom` tags (or any MTEXT with `Area: <num>`). For each one the room's boundary is looked up: if a sprinkler tag already sits on that boundary it is updated in place (position kept); if not, a **separate** sprinkler tag is placed just below the source (same room name, area from the HVAC tag, sprinkler count, pipe size, same text height) and linked to the room's boundary. A source tag with no boundary always gets a new, unlinked sprinkler tag. The HVAC tag is never changed. HVAC tags made by `HVACAPPEND` are sources again. If you select a **sprinkler tag** instead (one made by `FFAPPEND` or by Pick Rooms), it is recalculated in place with the last dialog settings from its own data. Updated tags keep their position and size and move to the dialog's MTEXT layer.
- `FFEXPORT` — Exports selected (or all) `FFSPRINKLER` tags to a naturally sorted `.csv` file (`Room Name, Room Type, Area (m2), Hazard, Sprinklers, Pipe Size` + `TOTAL` sums).
- `FFDEBUG` — Debug logger control `[On/Off/Path/Clear/Status]`.
- `FFEDIT` — Click a sprinkler tag and edit it in a small dialog; Enter ends. The room's linked boundary is highlighted while the dialog is open and a line shows its area (or that the tag has none). Editable: room name, room type (list from `common/room_types.csv`), area (m2), hazard class (Light / Ordinary / Extra fix the coverage at 18.6 / 12.1 / 9.3 m2; Custom unlocks coverage and the pipe schedule), sprinkler count (recomputed from area / coverage while *Recompute count* is on; turn it off to type a fixed count. A tag whose count was typed by hand opens with it off) and pipe size (Auto from the count on the schedule, or a size picked by hand, mm or inch). The tag is rewritten in place (position, layer, extra text and boundary link kept). If you change the name and the room has an HVAC or RoomTag tag, it asks whether to rename that tag too (only its name changes). `U` undoes an edit. `FFSPRINKLER` / `FFAPPEND` recalculate the tag and overwrite these edits.
- `FFUNAPPEND` — Cleans old drawings in one go: removes the old in-place `Sprinklers: N` line that earlier versions appended to `HvacRoom` tags, and drops their `FFSPRINKLER_DATA`, keeping the HVAC data. Tags made by `FFSPRINKLER` itself are never touched. One undo group (`U` reverts). `FFAPPEND` skips such old tags, and HvacRoom's tag Update and `HVACEDIT` refuse them; both tell you to run it. Load `FFUnappend.lsp` separately; it doesn't write debug logs.

## NFPA 13 Coverage Presets

| Hazard Class | Area per Sprinkler |
| --- | --- |
| Light Hazard | `18.6 m²` (200 ft²) |
| Ordinary Hazard | `12.1 m²` (130 ft²) |
| Extra Hazard | `9.3 m²` (100 ft²) |
| Custom | Any user-specified value in `m²` |

```
Sprinklers = ceil(Final Room Area / Area per Sprinkler)   [integer, rounded UP]
```

## Pipe Size (NFPA 13 pipe schedule, steel)

The pipe size is the smallest size allowed to supply the room's sprinkler count. Unit (Inch / mm) is chosen in the dialog. The **Custom** hazard is sized with the schedule picked in **Custom Pipe Schedule**.

| Size | mm | Light (max) | Ordinary (max) | Extra (max) |
| --- | --- | --- | --- | --- |
| 1" | 25mm | 2 | 2 | 1 |
| 1-1/4" | 32mm | 3 | 3 | 2 |
| 1-1/2" | 40mm | 5 | 5 | 5 |
| 2" | 50mm | 10 | 10 | 8 |
| 2-1/2" | 65mm | 30 | 20 | 15 |
| 3" | 80mm | 60 | 40 | 27 |
| 3-1/2" | 90mm | 100 | 65 | 40 |
| 4" | 100mm | — | 100 | 55 |
| 5" | 125mm | — | 160 | 90 |
| 6" | 150mm | — | 275 | 150 |

More sprinklers than the last row shows `>` + the largest size (e.g. `>3-1/2"` for Light). NFPA 13 allows the pipe schedule for Extra Hazard only on existing systems; for new Extra Hazard systems treat the size as preliminary and size by hydraulic calculation.
