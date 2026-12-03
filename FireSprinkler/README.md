# FireSprinkler (ZWCAD — NFPA 13)

Modal-dialog room area tagger (Xref-compatible) that calculates required fire-fighting sprinklers per room based on NFPA 13 hazard classes, with boundary polyline preview, layer selection, and Excel-compatible CSV export.

## Structure

- `FireSprinkler.lsp` — Entry point, module loader, and `FFSPRINKLER` / `FFAPPEND` / `FFEXPORT` / `FFDEBUG` commands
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

- `FFSPRINKLER` — Opens the modal dialog, highlights each detected room boundary in bright green as a quick preview, and places an `MTEXT` tag with room name, area, required sprinkler count (`Sprinklers: <N>`) and pipe size (`Pipe: ϕ 1-1/2"`). Type `U` to undo the last tag, or `D` to return to the dialog. The dialog's **Append Sprinkler Tags** button runs the same append as `FFAPPEND`.
- `FFAPPEND` — Select existing `HvacRoom` tags (or any MTEXT with `Area: <num>`). For each one a **separate** sprinkler tag is placed just below it (same room name, area from the HVAC tag, sprinkler count, pipe size, same text height). The HVAC tag is never changed. Running it again on the same HVAC tags updates their linked sprinkler tags in place (position kept) instead of adding duplicates. If you select a **sprinkler tag** instead (one made by `FFAPPEND` or by Pick Rooms), it is recalculated in place with the last dialog settings; an `FFAPPEND` tag re-reads the area from its HVAC tag if that still exists. Updated tags keep their position and size and move to the dialog's MTEXT layer.
- `FFEXPORT` — Exports selected (or all) `FFSPRINKLER` tags to a naturally sorted `.csv` file (`Room Name, Room Type, Area (m2), Hazard, Sprinklers, Pipe Size` + `TOTAL` sums).
- `FFDEBUG` — Debug logger control `[On/Off/Path/Clear/Status]`.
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
