# CadCustomTools — Rooms (ZWCAD)

Rooms V2.0: one room object per closed boundary, shown through up to three tags. It replaces HvacRoom, FireSprinkler and RoomTag, which were removed (see Status).

- A **room** is a closed outline (polyline, circle, region or hatch) carrying its data in the XDATA app `ROOM_DATA`: name, room type, floor, area, and optionally an HVAC section (CHW flow, pipe size, exterior wall areas) and an FF section (NFPA 13 sprinkler count, pipe size). Erasing the boundary erases the room.
- A **tag** is a view of the room: an `MTEXT` of type **AREA**, **HVAC** or **FF**. Its text is always rebuilt from the room's data, so a rename or a new area changes every tag. A room has at most one tag of each type, in any mix. Tags are linked to the boundary both ways (`common/ct_bndry.lsp`).
- A room starts with name, type and area. Its HVAC or FF section is created the first time that discipline is switched on (by showing its tag or ticking Enable in `ROOMSEDIT`) and is kept if the tag is deleted.

## Structure

- `Rooms.lsp` — Entry point, module loader, and the `ROOMS` / `ROOMSTAG` / `ROOMSEDIT` / `ROOMSMASS` / `ROOMSREFRESH` / `ROOMSCHECK` / `ROOMSDELETE` / `ROOMSEXPORT` / `ROOMSMIGRATE` / `ROOMSSYNC` / `RMDEBUG` commands
- `src/rm_log.lsp` — Debug logger wrapper
- `src/rm_state.lsp` — Session defaults and the drawing's area settings (`CT_ROOMS`)
- `src/rm_hvac.lsp` — CHW flow, HVAC label, North, exterior wall areas (HAP)
- `src/rm_ff.lsp` — Sprinkler count, NFPA 13 pipe schedule, FF label
- `src/rm_room.lsp` — Room data build / calculate, numbering, room picker, refusal rules, moving a room onto a re-measured outline
- `src/rm_view.lsp` — Tag labels, placing and refreshing tags, `ROOMSTAG`
- `src/rm_dialog.dcl` / `src/rm_dialog.lsp` — `ROOMS` dialog, live preview, validation
- `src/rm_edit.dcl` / `src/rm_edit.lsp` — `ROOMSEDIT` dialog
- `src/rm_mass.dcl` / `src/rm_mass.lsp` — `ROOMSMASS` dialog and per-room apply
- `src/rm_check.lsp` — Refresh, check and delete
- `src/rm_export.lsp` — CSV export
- `src/rm_mtext.lsp` — Old HvacRoom tag reader for `ROOMSMIGRATE` (`ROOMTAG_DATA`, constant text recovery)
- `src/rm_migrate.lsp` — `ROOMSMIGRATE`: room build, in-place conversion with rollback, report
- `src/rm_sync.lsp` — `ROOMSSYNC`: read a master rooms DWG (ObjectDBX or the open document), copy / update / adopt / delete synced copies by room ID
- `common/ct_room.lsp` — Room data format and readers shared with other tools

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`.
2. Run `APPLOAD` and load `Rooms/Rooms.lsp` (optionally add it to your Startup Suite).

## Commands

- `ROOMS` — Opens the dialog, then pick inside each room (or `S` to select a closed outline). The detected boundary is highlighted and a room is made on it: `Cafe#1`, area, and the sections and tags ticked in the dialog. At the pick prompt: `Select` / `Pick` switch between clicking inside a room and selecting a closed outline, `UPdate` re-measures an existing room, `NUmber` sets the start number of the current room type (see Numbering), `Undo` undoes the last room or update of this pick session, `Cmd` runs ZWCAD commands without leaving (draw or fix an outline, then Enter at `Command to run <back>:` comes back to the pick prompt; the highlight is let go first, `Undo` still works; Esc ends only that command; LISP commands such as `CHWNET`, `U` / `UNDO` and commands that open or close drawings are refused), `Dialog` returns to the dialog, Enter finishes.
  - **Room Type** is a list filled from `common/room_types.csv` (edit it in Excel; read every time the dialog opens). A type not on the list can't be used for new rooms.
  - **Floor**: the floor of new rooms (free text, up to 10 letters, digits, spaces, dashes or dots, e.g. `GF`, `B1`, `03`; blank = unassigned).
  - **Start Number**: a manual start number for the selected Floor + Room Type, saved in the drawing (blank = automatic). `Next:` shows the name the next room gets.
  - **Show Tags on New Rooms**: Area tag / HVAC tag / FF tag. Ticked tags are stacked at the click point (Area and HVAC centred, FF below). Ticking HVAC or FF also gives the new room that section, filled from the dialog's **HVAC Defaults** / **FF Defaults**. With nothing ticked the room is made with no tag.
  - **Tag Options (new tags)**: constant text, multi-line, **Floor prefix** (the tag shows `GF-Office#5`; no prefix when the floor is unassigned), and whether the Area tag shows the area. Each tag keeps its own options afterwards.
  - **Layers**: one layer popup per tag type plus the **Boundary Layer** (local layers, default `<Current>`). **Fast Boundary** skips island detection.
  - **UPdate** (`UP`): pick the room's new outline, then click the room (a tag or its boundary). The room is re-measured and the new outline takes over the room data and every tag; an outline the tools made is erased (your own outline picked with Select is kept, without room data). **Update keeps room name** (default on) keeps `Cafe#3`; off, it gets the dialog's Room Type and the next number. `New` returns to new rooms; `Undo` restores the old outline, data and tags.
  - Refusals (nothing is made): the boundary is on a locked layer; the outline is already a room (use `ROOMSTAG` to add tags, `ROOMSEDIT` to change it, or UPdate); the outline carries old HvacRoom / FireSprinkler / RoomTag tags (`ROOMSMIGRATE` converts linked HVAC tags).
  - **Export CSV** button: same as `ROOMSEXPORT`. **Set North...** picks the North arrow (see North below).
- `ROOMSTAG` — Pick a room (a tag or its boundary). It lists the tags the room shows; type `Area`, `Hvac` or `Ff` to toggle that tag. Adding a tag asks `Insertion point <stack under the room's tags>`: click to place it, Enter puts it under the room's lowest tag (the boundary centre when it has none). If the room has no HVAC / FF section yet it is created first from the dialog defaults (HVAC also picks exterior walls when Wall Areas is on). Removing a tag keeps the room's data. Enter goes to the next room, then ends.
- `ROOMSEDIT` — Pick a tag or the boundary and edit the whole room in one dialog: name, type, floor, area (read-only; re-measure with `ROOMS` UPdate), an **HVAC** section (Enable, CHW flow with Area Ton Factor, pipe size and unit, minimum diameter, GPM Recompute) and an **FF** section (Enable, hazard class, area per sprinkler, schedule, pipe unit, sprinkler count Recompute), plus the picked tag's options (constant text, multi-line, floor prefix, show area). OK rewrites the room and every tag. A section can't be switched off while its tag is shown (remove the tag with `ROOMSTAG` first). One ZWCAD `U` undoes an edit.
- `ROOMSMASS` — Change many rooms at once. Select rooms (tags or boundaries; Enter = every room), then one dialog where each field has a **Change** tick; only ticked fields are written, the others stay as each room has them. Fields: **Floor** (with **Only rooms with no floor**, on by default), **Room Type** (each room keeps its number: `Office#5` becomes `Clinic#5`), **Tags** (which of Area / HVAC / FF tags each room shows: removed tags are erased, added tags stack under the room's tags), tag options (floor prefix, multi-line, constant text, Area tag shows area), **HVAC** (HVAC data on/off, CHW flow, ton factor, GPM: Recompute or a typed manual value, pipe diameter / unit / min size) and **FF** (FF data on/off, hazard class and area per sprinkler, pipe unit, Recompute sprinkler count). A section that is switched on, or needed by a ticked tag, is made from the `ROOMS` dialog defaults and then gets the ticked values (no exterior wall areas: those need a pick per room). A room whose HVAC or FF data would be switched off while it keeps that tag is skipped and listed (untick that tag in the same edit to allow it). Rooms with unreadable data, or with the boundary or a tag on a locked layer, are skipped too; rooms the edit doesn't change are not rewritten. Enter changes every room in the drawing (the dialog says so); a selection with no room in it changes nothing. One undo group: one ZWCAD `U` undoes the whole edit.
- `ROOMSREFRESH` — Select rooms (tags or boundaries; Enter = every room in the drawing). Re-reads each boundary's area, recalculates, and rewrites the data and tags when something changed. Use it after stretching a boundary with grips (there are no reactors). One undo group. Hand-typed GPM / sprinkler counts are kept; only the area updates. It also gives a **room ID** to rooms that have none (made before IDs) and a new one to a copied boundary that carries another room's ID.
- `ROOMSCHECK` — Lists problems and leaves those objects selected (it changes nothing): unreadable room data, duplicate room names on the same floor (a COPY of a boundary copies its data), rooms with no room ID yet and copies sharing an older room's ID (`ROOMSREFRESH` fixes both; the ID is what links a master room to its copies in other drawings), boundary with no area, stored area out of date, HVAC / FF results that don't match the inputs, tag text out of date, two tags of one type on a room, old-format tags still linked, and **orphan tags** whose boundary was erased (they keep their last text and are never deleted automatically). Hand-typed GPM / sprinkler counts are listed for information and not counted as issues. `ROOMSREFRESH` fixes the stale ones.
- `ROOMSDELETE` — Select rooms, confirm `[Yes/No]`: each room is deleted with its tags. A boundary the tools made is erased; your own outline is kept, without room data. One ZWCAD `U` undoes it.
- `ROOMSEXPORT` — Exports selected (or, on Enter, all) rooms to a naturally sorted `.csv`, one row per room, with a `TOTAL` row. Also the dialog's **Export CSV** button. Default file `Rooms.csv`.
- `ROOMSMIGRATE` — Converts this space's old HvacRoom tags (`ROOMTAG_DATA`) that are linked to a room boundary into rooms. Old FireSprinkler / RoomTag tags, and HVAC tags that also carry their data (old in-place tags), are not converted and are left alone. Run it on a copy of the drawing until Rooms phase 3 (ChwNet and FloorModel still read the old HVAC tags until then). It needs this drawing's area settings: open the `ROOMS` dialog once and press OK. Asks `[Report/Migrate] <Report>`:
  - **Report** changes nothing. It lists what Migrate would do, room by room.
  - **Migrate** (one undo group, `U` reverts it): each boundary with its HVAC tag becomes a room. The tag is converted **in place** into the room's HVAC view: same handle (so ChwNet terminals find it again once ChwNet reads rooms, Rooms phase 3), position, height and layer; `ROOMTAG_DATA` is removed and the text is rebuilt from the room. Constant text after the values and multi-line are kept.
  - The room's name, type, CHW on/off, ton factor, pipe sizing and wall areas come from the tag; the area is re-measured from the boundary (a difference from the tag's area is listed). A GPM that the tag's area and ton factor don't give was typed by hand: it is kept as manual. The pipe unit comes from the stored size; a size bigger than the table gives for the GPM was picked by hand and becomes the Min Dia. These are listed.
  - **Not migrated** (listed, and the tags left selected): HVAC tags with no boundary link, two HVAC tags on one boundary, a tag whose data can't be read, a tag or boundary on a locked layer, a boundary that is a synced room (`ROOMSSYNC`). A boundary that already is a Rooms room takes the tag only when the name and type match and the room has no HVAC tag yet (its data is kept).
  - Afterwards run `ROOMSCHECK`: only expected manual values should be listed.
- `ROOMSSYNC` — Brings the rooms of a **master rooms drawing** into this drawing (a CHW or FF drawing), so rooms are defined once. Run it in the discipline drawing:
  - The first time it asks for the master DWG (file dialog) and which of its floors to sync (`GF,1F`, `-` = no floor, Enter or `*` = all). Both are saved in this drawing; later runs show them with `[Master/Floors/Sync] <Sync>`. The master path is saved relative to this drawing too, so moving the project folder keeps the link.
  - Each master room becomes a **synced copy** here: its boundary on the master's layer, with the master's data (area, HVAC, FF) and no tags. Add the tags you need here with `ROOMSTAG` (HVAC tags in the CHW drawing, FF tags in the FF drawing); ChwNet uses the copies like any room.
  - Run it again after changing the master: changed rooms are updated **in place** (same boundary, so tags and ChwNet terminals stay linked) and their tags rewritten. Tags left outside a changed room are listed (they aren't moved). Rooms deleted from the master (or on a floor no longer synced) are listed and deleted with their tags only if you answer Yes (default No).
  - First sync: rooms already in this drawing with the same floor + name as a master room (or the same room ID) are listed; Yes turns them into synced copies, keeping their tags. A room here that keeps a master room's ID without being adopted makes sync skip that master room (listed); your own rooms are never changed by sync.
  - Locked layers (e.g. the rooms layer locked so you don't pick it while drawing pipes) are unlocked for the sync and locked again afterwards, also when you press Esc.
  - If some master rooms can't be read, nothing is deleted in that run (their copies would look gone). Two synced copies of one room (a COPY) are listed with the gone rooms: the one with tags stays the copy. Esc at the delete question answers No.
  - The master is only read. If it is open in ZWCAD, its open state is read (unsaved changes included); otherwise the file. Every master room needs a room ID: if some have none (rooms made before IDs) or two share one (a COPY), sync stops; open the master, run `ROOMSREFRESH`, save, and sync again.
  - One undo group: one ZWCAD `U` undoes the sync.
  - **Synced copies are read-only here**: `ROOMSEDIT`, UPdate and `ROOMSDELETE` refuse them ("comes from <master>.dwg: edit it there and run ROOMSSYNC here"); `ROOMSMASS` skips them for data fields but still changes their tags and tag options; `ROOMSTAG` adds and removes their tags, but can't add an HVAC / FF tag when the master room has no such section; `ROOMSREFRESH` only rewrites their tag text (their area and values are the master's, with the master's area settings), and `ROOMSCHECK` doesn't call them stale.
  - **Out of date**: when the master was saved after the last sync, `ROOMSCHECK` (`stale_sync`) and `CHWNET` say so; run `ROOMSSYNC`.
- `RMDEBUG` — Debug logger `[On/Off/Path/Clear/Status]`.

## Settings saved in the drawing

Every `ROOMS` dialog setting is saved in the drawing (under `CT_ROOMS`) when you press Pick Rooms, Set North or **Apply** (Apply saves and keeps the dialog open); Cancel and Export CSV save nothing, but settings already applied stay saved. Each Rooms command loads the active drawing's settings, so switching drawings switches the defaults: room type, floor, font size, which tags to show, tag options, HVAC and FF defaults, wall height and min edge, layers, Fast Boundary and Update keeps room name. A drawing with no saved settings (new, or from before this change) starts with the values you last used in this ZWCAD session, and keeps them once you press Pick Rooms.

## Drawing area settings

Area conversion is one setting per drawing (not per room), saved in the drawing under `CT_ROOMS` when the dialog closes with OK / Pick Rooms: unit preset (`mm2->m2`, `cm2->m2`, `m2->m2`, or a custom scale factor), Area Bias, Rounding (`Nearest`, `Up`, `Down`) and Decimals (0 to 6). Every room stores its raw CAD area and its m² area.

1. **Scaled Area**: `rawArea * scaleFactor`.
2. **Area Bias**: `scaledArea + bias`.
3. **Rounding**: to the configured decimals.

If you change these settings and press Pick Rooms or Set North (also after an Apply), Rooms asks `Area settings changed. Recalculate all N rooms now? [Yes/No] <Yes>`. Yes refreshes every room in the drawing; No leaves existing rooms with their old areas until `ROOMSREFRESH` (`ROOMSCHECK` lists them as stale). Apply followed by Cancel doesn't ask: run `ROOMSREFRESH` yourself.

## Numbering

Numbering is per floor: the next room number is read from the drawing, the highest `Type#N` among the drawing's rooms on the same floor plus 1 (case-insensitive; rooms with no floor count as their own group), so every floor starts at `Office#1`. There are no session counters, so numbering continues correctly after a reload or in another drawing.

A floor + room type can have a manual **start number** N, set in the dialog's **Start Number** box or with `NUmber` at the pick prompt (`Auto` clears it, Enter keeps it). The next room of that type is named `Type#N` even when a room already has that name, and the start number then moves up by one with each new room (Undo moves it back). For example, with `Office#1`-`#7` in the drawing and start 3, the next rooms are `#3`, `#4`, `#5`; ROOMSCHECK lists the repeated names as duplicates. The start number is saved in the drawing per floor + room type and stays until you clear it; UPdate (with Update keeps room name off) uses the same sequence.

## HVAC and FF values

The dialog values are only the defaults for new rooms and new sections; each room keeps the inputs it was calculated with (ton factor, pipe options, hazard class, coverage, schedule, pipe unit).

- **CHW flow**: `GPM = (Area / Area Ton Factor) * 2.4`, with optional pipe diameter from `EDRC-STD-H-PD-001` (`common/ct_pipe.lsp`).
- **Sprinklers**: `max(1, ceil(Area / Area per Sprinkler))` with NFPA 13 hazard presets Light 18.6, Ordinary 12.1, Extra 9.3 m² per sprinkler (or Custom), and the NFPA 13 steel pipe schedule size.
- **Manual GPM / sprinkler count**: type a value in `ROOMSEDIT` with **Recompute** off. The section is marked manual: `ROOMSREFRESH` and a changed area keep the typed value, and `ROOMSCHECK` lists it. Turn Recompute back on to calculate again.
- **Exterior wall areas (Carrier HAP)**: with **Enable Wall Areas** on, `ROOMS` (and `ROOMSTAG` when it creates an HVAC section) asks you to click the exterior edges of the room; wall areas are stored per compass sector N..NW in the HVAC section and exported. They need the North arrow and a polyline boundary.

## North

**Set North...** in the dialog picks the tail and head of the North arrow. The angle is saved in the drawing under `CT_ROOMS`. When a drawing has none but an old HvacRoom North exists under `CT_HVACROOM`, that value is copied once to `CT_ROOMS`.

## Layers

Each tag type has its own layer popup (Area / HVAC / FF) and the boundary has one (`Boundary Layer`). A boundary the tools made is moved to the boundary layer and kept while it carries room data or a tag. `<Current>` means the current layer when the tag is made. Xref layers are not offered.

## CSV columns

One row per room, 20 columns A to T, sorted by floor (unassigned first; floors that are whole numbers sort as numbers), then naturally by name (`Cafe#2` before `Cafe#10`). HVAC and FF cells stay empty for a room without that section.

| Columns | Content |
| --- | --- |
| A-D | Floor, Room Name, Room Type, Area (m2) |
| E-F | CHW Flow (gpm), CHW Pipe (when CHW flow is on; the pipe only when pipe sizing is on) |
| G | Wall Height (m) |
| H-O | N, NE, E, SE, S, SW, W, NW Wall (m2) |
| P-T | Hazard, Area per Sprinkler (m2), Sprinklers, FF Schedule, FF Pipe |

The last row is `TOTAL` with `=SUM(...)` for area, CHW flow, the eight wall columns and sprinklers.

## Status

Phases 1 and 2 of V2.0 (`ROOMSMIGRATE` is phase 2; test it on copies until phase 3). HvacRoom, FireSprinkler and RoomTag were removed with phase 2 (phase 4 brought forward); ChwNet, FloorModel and CreateSimilar switch to rooms in phase 3. Plan: `docs/plans/rooms-v2-plan.md`.

## Debug Logging

Runs are logged to `Rooms/logs/rooms_YYYYMMDD.jsonl` (gitignored; falls back to `TEMPPREFIX` if the folder is read-only). See the `cad-debug-analyzer` skill for the events and their checks.
