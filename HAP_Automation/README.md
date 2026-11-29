# HAP Automation

Creates Carrier HAP 4.9 spaces from the room schedule exported by ZWCAD (HvacRoom), one sheet per floor (`All.xlsx`).

For each room HAP gets:
- **Name**: `<FloorCode>-<Room Name>`, e.g. `B1-Cafe&Restaurant#29` (at most 24 characters)
- **Floor Area** and **Avg Ceiling Height** (from `Wall Height (m)`)
- one **wall row per exposure with area > 0** (N, NE, E, SE, S, SW, W, NW): Gross Area, plus Window 1 Quantity = Floor(area), which makes the wall all glass when the window unit is 1 m²

Everything else (wall/window/door types, internals, schedules, OA, building weight) is copied from a `TEMPLATE` space.

| File | What it is |
|---|---|
| `hap_config.ini` | Settings, floor codes, abbreviations, HAP control names |
| `hap_prep.py` | Turns `All.xlsx` into `HAP_Input.xlsx` (sheets `HAP_Input` + `Report`) |
| `HAP_Fill.ahk` | AutoHotkey v2 script that types `HAP_Input.xlsx` into HAP |
| `logs/` | `HAP_Fill_log.csv` (one line per space), `HAP_Fill_trace.txt` (every field, step by step) and `probe.txt` |
| `SS1-5.png`, `HAP SPY DATA.txt`, `.docx` | Window Spy notes and screenshots of HAP 4.9, kept as the calibration reference |

Needs: Python 3 with `openpyxl`, AutoHotkey v2, and Excel (the script reads the input through Excel).

## Workflow
1. **Template.** In HAP create a space named `TEMPLATE` with all the defaults you want. Leave every wall row on `not used` and Window 2 / Door quantities at 0. Set Window 1's type to a 1 m² glass window.
2. **Prep.**
   ```powershell
   python hap_prep.py
   ```
   Open `HAP_Input.xlsx` and read the **Report** sheet:
   - `ERROR` rows (duplicate names, missing area, names that can't fit) must be fixed in the source workbook first; the script refuses to run with duplicates.
   - `RENAME` rows show names that were shortened.
   - `WARN`/`OK` rows compare each floor with its `TOTAL` row.
3. **Run.** Double-click `HAP_Fill.ahk`. In HAP open the project and click **Spaces** in the tree. In the HAP Fill window:
   - **Load input**, then choose a floor or a row range.
   - **Dry run (F9)** fills the dialog for the first selected row without pressing OK. Check it, then press Cancel in HAP.
   - **Run** creates the spaces. The HAP Fill window hides while it runs, and the script clicks into HAP's cells with the real mouse, so don't use the mouse or keyboard. **Esc** stops after the current space.
   - If it stops on an error, the HAP dialog is left open so you can see what went wrong. Close it, fix the problem, and run again. Leave **"Skip spaces that already exist"** on: it matches spaces by name, so re-runs are safe.
   - Use **"Resume"** only if `HAP_Input.xlsx` hasn't been rebuilt since the log was written. Adding or removing rooms changes the row numbers.
4. Check `logs/HAP_Fill_log.csv`: every row should say `ok` or `skipped`. When something fails, `logs/HAP_Fill_trace.txt` shows each field's value before and after, the value read back, and the cell colour (`RED` when HAP flagged it).

## How it gets past HAP's checks
HAP only stores a value when the cell loses focus. It checks wall area against windows only when OK is pressed, and that check fails unless each Gross Area cell is entered and left again **after** its Window 1 Qty is set. So the script:
- types each field by clicking into it and pressing Tab (`InputMode=click`)
- clicks into every Gross Area cell once more and Tabs out after all walls are filled (`TouchGrossAfterWindows=1`)
- if the dialog doesn't close after OK: closes any HAP message, re-touches every red cell and presses OK again with the real mouse, up to `OKRetries` times. Every open HAP window gets logged in the trace.

## New project
- Point `SourceWorkbook` / `OutputWorkbook` in `[Settings]` at the new files.
- `[Floors]`: one `SheetName=Code` line per sheet, from the bottom floor up. Sheets that aren't listed are skipped, and the Report says so.
- `[Abbreviations]`: `Long=Short` replacements, used only for names longer than `MaxNameLen`. If a name is still too long, the room-type part is cut and `#n` is kept.
- The source sheets need the headers `Room Name`, `Area (m2)`, `Wall Height (m)`, `N Wall (m2)` ... `NW Wall (m2)`. Column order doesn't matter. If A1 is blank, column A is taken as the name. `TOTAL` rows are used only for the checks.

## Calibration (only when HAP's dialog changes)
The control names in `[HAP]` came from AutoHotkey **Window Spy** (Start → AutoHotkey → Window Spy): hover a field and copy the **ClassNN** under "Control Under Mouse Position".

To check all of them at once, press **F8** in the HAP Fill window:
- **With a Space Properties dialog open**, `logs/probe.txt` lists every control with its position, whether it's visible, whether it's enabled, and its text. Wall rows sort by `y` (100–247 in HAP 4.9). The Exposure combos are in the left column, Gross Area next to them, then Window 1 Quantity. All 8 rows were confirmed this way on 2026-11-29.
- **With no dialog open**, it lists what the script reads from the Spaces list: the item count and every name. Use this when the error is "TEMPLATE not found".

If tab switching fails, adjust `TabGeneralXY` / `TabWallsXY`: these are pixels from the tab bar's top-left corner to the middle of the tab caption.

Technical notes: HAP49.exe is a 32-bit VB6 program. The script reads the Spaces list with its own 32-bit-aware reader, because AutoHotkey's `ListViewGetContent` returns empty names for it. HAP hides each tab's controls with their frame rather than moving them off-screen, so tab visibility is checked with `IsWindowVisible`.
