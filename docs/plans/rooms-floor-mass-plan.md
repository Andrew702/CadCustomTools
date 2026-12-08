# Rooms: floor number and ROOMSMASS (plan, 2026-12-08)

Orchestration mode (CLAUDE.md "Minimal workflow" off). Two phases, built together (Andrew 2026-12-08).

## Assumptions

| # | Item | Status |
| --- | --- | --- |
| A1 | Each room (boundary, `ROOM_DATA`) carries a floor: free text, blank = unassigned. | confirmed |
| A2 | Floor text: trimmed, at most 10 characters, letters / digits / space / dash / dot; `#` refused. | confirmed |
| A3 | Tags can show the floor as a name prefix: `GF-Office#5` (floor, dash, name). Unassigned = no prefix. | confirmed |
| A4 | "Show floor prefix" is a per-tag option (stored on the tag like "Area tag shows area"); the ROOMS dialog sets it for new tags, ROOMSEDIT and ROOMSMASS change it on existing tags. | confirmed |
| A5 | ROOMS dialog gets a **Floor** box next to Room Type; new rooms take it (blank = unassigned). ROOMSEDIT can edit a room's floor. | confirmed |
| A6 | Automatic numbering is per floor + type: next = highest `Type#N` among rooms of the same floor + 1. Unassigned rooms are their own group. Manual start numbers are also per floor + type. | confirmed |
| A7 | ROOMSCHECK `duplicate_name` compares floor + name (`GF-Office#1` and `01-Office#1` are not duplicates). | confirmed |
| A8 | ROOMSEXPORT: new first column `Floor` (20 columns); rows sort by floor, then type and number. | confirmed |
| A9 | New command **ROOMSMASS**: select rooms (tags or boundaries; Enter = every room), one dialog where each field has a **Change** tick; only ticked fields are written. ROOMSEDIT stays single-room. | confirmed |
| A10 | ROOMSMASS fields: floor (with "only rooms with no floor"), room type (each room keeps its number); HVAC: CHW on/off, ton factor, GPM (typed = manual, or Recompute), pipe unit / min size; FF: hazard, area per sprinkler, schedule, pipe unit, sprinkler count Recompute; tags: which tags each room shows (AREA / HVAC / FF) and the tag options (floor prefix, multi-line, constant text, show area). | confirmed |
| A11 | Tags removed by ROOMSMASS are erased; tags added always stack under the room's remaining tags (the ROOMSTAG Enter rule, `rm-view-stack-point`). | confirmed |
| A12 | ROOMSMASS is one ZWCAD undo group, prints a summary, and logs one event per room. | confirmed |
| A13 | Storage follows the existing pattern: `ROOM_DATA` header version goes 2 -> 3 with `(1000 . floor)` after the type; version 2 is still read (floor = ""). `ROOMVIEW_DATA` gets a 5th item `(1070 . showFloor)`; a 4-item view reads as 0. Format code stays in `common/ct_room.lsp`. | from code |
| A14 | Start-number keys (`CT_ROOMS` `start_nums`) become `"<FLOOR>|<TYPE>"` uppercase; the existing `"<TYPE>"` keys keep working as the unassigned floor. | from code (follows A6) |
| A15 | Enabling HVAC / FF on a room with no section creates the section from the ROOMSMASS values, like ROOMSTAG uses the dialog defaults. Switching a section off while its tag is shown is not allowed in ROOMSEDIT; in ROOMSMASS, a ticked "remove tag" for that type in the same edit makes it allowed, otherwise the room is skipped and listed. | confirmed |
| A16 | Room type change in ROOMSMASS: name becomes `<NewType>#<same N>`; a resulting duplicate on the same floor is allowed and reported by ROOMSCHECK. | confirmed |

Plan approved 2026-12-08: build phases A and B in one go, then test.

## Delegation

| Task | Owner | Check | Why safe |
| --- | --- | --- | --- |
| `common/ct_room.lsp`: v3 header with floor, view `showFloor`, readers for v2 | orchestrator | hook + autolisp-reviewer | `common/` and data format |
| Floor in `rm_room.lsp` (new-room data, numbering per floor, start-number keys) and `rm_view.lsp` (prefix in labels) | orchestrator | hook + autolisp-reviewer | numbering rules, wiring |
| ROOMS dialog Floor box + "Show floor prefix" toggle (`rm_dialog.dcl` / `.lsp`) | orchestrator | hook + autolisp-reviewer | touches validation / start-number code just built |
| ROOMSEDIT floor field + prefix toggle (`rm_edit.dcl` / `.lsp`) | orchestrator | hook + autolisp-reviewer | edit validation logic |
| ROOMSCHECK duplicate by floor, CSV Floor column + sort (`rm_check.lsp`, `rm_export.lsp`, `common/ct_export.lsp` sort key) | orchestrator | hook + autolisp-reviewer | `common/` touched |
| `rm_mass.dcl` static layout from the field list in A10 | lisp-worker | hook + autolisp-reviewer | static DCL from a written tile list |
| `rm_mass.lsp` read / validate / apply, `c:ROOMSMASS`, `*error*`, undo group | orchestrator | hook + autolisp-reviewer | wiring, `*error*` handler, section rules |
| README, rooms skill, root README row, `cad-debug-analyzer` events | orchestrator | hook | low-token mode: docs stay with the orchestrator |
| `tools/zwcad_test/cases/rooms.py` cases (floor round trip, v2 read, per-floor numbering, prefix label, duplicate by floor, ROOMSMASS apply via its function) | orchestrator | ZWCAD run (asked first) | low-token mode: test suites stay with the orchestrator |

No agent kit changes: every row is AutoLISP / DCL / Python test cases, covered by `lisp-worker` / `autolisp-reviewer`.

## Phase A: floor
1. `ct_room.lsp` v3 + view showFloor; v2 still read.
2. Floor in room data, numbering and start numbers per floor + type.
3. Prefix in `rm-view-label` when the tag's showFloor is on and the floor is set.
4. ROOMS dialog Floor box and prefix toggle; ROOMSEDIT floor + prefix.
5. ROOMSCHECK duplicates by floor; CSV Floor column and sort.
6. Docs, log fields (`floor` in `rm-room-log-fields`), test cases; Andrew tests.

## Phase B: ROOMSMASS
1. `rm_mass.dcl` (worker) from the A10 tile list.
2. `rm_mass.lsp`: selection, dialog read and validation, per-room apply (data, sections, tags add / remove, refresh views), summary, `MASS_ROOM` / `MASS_COMPLETE` log events.
3. `c:ROOMSMASS` in `Rooms.lsp` (header `Commands:` line, README, skill, root README).
4. Test cases; Andrew tests.
