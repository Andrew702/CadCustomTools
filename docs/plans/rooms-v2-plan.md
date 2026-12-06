# Rooms V2.0: one room object, three tag views

Status: **approved 2026-12-06. Phase 1 committed 2026-12-06 (rooms suite 11/11 in ZWCAD, two autolisp-reviewer passes). Dialogs and pick loops still to be hand-tested. Next: Phase 2 (ROOMSMIGRATE).** Source of truth for the Rooms V2.0 decisions.

Phase 1 notes: while the old tools are still loaded, they refuse Rooms rooms. `ct-bndry-refuse-same` gives reason `rooms_room`; `ct-bndry-update` and `ct-bndry-replace` protect ROOM_DATA outlines. HVACROOM/ROOMTAG UPdate refuse a room outline, FFAPPEND skips Rooms tags, and TAGMIGRATE ignores room outlines. The ROOMS dialog shows the next number read-only (A7: no start-number override).

## Context
Today one room is three separate tags: HvacRoom (`ROOMTAG_DATA`), FireSprinkler (`FFSPRINKLER_DATA`) and RoomTag (`ROOMAREA_DATA`). Each tag stores its own copy of name, type and area. Each tool has its own area settings and its own session counters, and the place / update / undo loops are written three times. They meet only through the boundary hub in `common/ct_bndry.lsp`. Andrew split them so he could show an HVAC, an FF or a plain area tag when needed.

V2.0 replaces them with one **Rooms** tool (`rm-`), modelled on Revit:
- The **room** is the closed boundary. It carries all the data: identity, area, HVAC and FF.
- A **tag** is a view of the room (AREA, HVAC or FF). Its text is always rebuilt from the room's data.
- The old tools are removed at the end, and ChwNet and FloorModel switch to reading rooms.

## Assumptions
| # | Decision | Status |
|---|---|---|
| A1 | Room data lives on the boundary (the closed outline). Erasing the boundary loses the room | confirmed |
| A2 | Any mix of views per room, at most one of each type (AREA / HVAC / FF) | confirmed |
| A3 | A room starts with name / type / area. Its HVAC or FF section is created the first time that discipline is enabled (by showing its view or ticking Enable in ROOMSEDIT) and is kept if the view is deleted | confirmed |
| A4 | New tool `Rooms/`, prefix `rm-`, plus a migration command. HvacRoom, FireSprinkler, RoomTag, TAGMIGRATE and FFUNAPPEND are removed in V2.0 (phase 4) | confirmed |
| A5 | Design inputs are stored per room (ton factor, CHW / pipe options, hazard, coverage, schedule, pipe unit). The dialog sets the defaults for new rooms and new sections | confirmed |
| A6 | Area conversion (factor, bias, rounding, precision) is one setting per drawing, stored with `vlax-ldata` under `"CT_ROOMS"` (same pattern as `CT_CHWNET` / `CT_HVACROOM`). Each room stores its raw CAD area and its m² area | confirmed |
| A7 | Numbering is read from the drawing: next = highest `Type#N` among the drawing's rooms + 1. No session counters | confirmed |
| A8 | Storage: an XDATA app `ROOM_DATA` on the boundary, so `ssget "_X"` can find every room in one call | confirmed |
| A9 | ROOMS dialog: "Show: Area / HVAC / FF" checkboxes. Ticked views are placed stacked at the click point (Area / HVAC centred, FF below) | confirmed |
| A10 | No reactors. Every Rooms command that changes a room redraws its views; ROOMSREFRESH re-reads boundaries; ROOMSCHECK reports stale rooms and orphan views | confirmed |
| A11 | Migration stops a room only when its tags disagree on name or type. Area differences are listed but don't block (the area is re-measured from the boundary). Tags with no linked boundary are linked first (TAGMIGRATE's step). Old in-place tags (both apps on one MTEXT) are split into an HVAC view (sprinkler text stripped) plus a new FF view placed below | confirmed |
| A12 | ChwNet, FloorModel and CreateSimilar read rooms only (phase 3). Old drawings must run ROOMSMIGRATE first; CHWNET / FMCHECK say so when they find old tags | confirmed |
| A13 | View options (extra text, multi-line, Show Area) are stored on each view. Label formats stay as today (from `rt-` / `ff-` / `rg-format-label`) | confirmed |
| A14 | ROOMSEXPORT writes one CSV: one row per room, with HVAC and FF columns blank when that discipline isn't enabled | confirmed |
| A15 | HAP wall areas are kept in the HVAC section, using the `rt_walls` pick flow (moved into Rooms) | confirmed |
| A16 | ROOMSEDIT edits the whole room in one dialog (pick any view or the boundary): identity, area, HVAC and FF sections each with an Enable box, plus the picked view's options | confirmed |
| A17 | Orphan views keep their last text and are reported, never deleted automatically. ROOMSDELETE removes a room together with its views | confirmed |
| A18 | The dialog has a layer popup per view type, plus the boundary layer popup (local layers, default `<Current>`) | confirmed |
| A19 | Delivered in 4 phases. Andrew tests each one in ZWCAD and commits it before the next starts | confirmed |
| A20 | Follows existing patterns: inline loader bootstrap, `rm_log.lsp` wrapper over `ct-log-*`, `*error*` restoring sysvars, four-place command docs, JSONL envelope with invariants in `cad-debug-analyzer`, code used by 2+ tools goes in `common/` | confirmed (AGENTS.md) |
| A21 | `ROOM_DATA` / `ROOMVIEW_DATA` layouts, command list and module split below | confirmed (plan approved) |
| A22 | Hand-typed GPM / sprinkler count kept: each section has a `manual` flag; ROOMSEDIT has a Recompute toggle; ROOMSREFRESH keeps manual values (area still updates); ROOMSCHECK lists them | confirmed |
| A23 | Changing the drawing area settings in the ROOMS dialog asks "Recalculate all N rooms now? [Yes/No]" | confirmed |
| A24 | ROOMSTAG: "Insertion point <stack>": click to place, Enter = under the room's lowest view (boundary centre when it has none) | confirmed |
| A25 | North saved under `CT_ROOMS`; when missing, the `CT_HVACROOM` value is used and copied to `CT_ROOMS` | confirmed |

## Data model (proposed, A21)
**Room boundary** (closed LWPOLYLINE / circle / region / hatch):
- `BNDRYTAGS_DATA`: unchanged (`common/ct_bndry.lsp`). Holds the list of linked view handles and the "made by the tools" mark.
- `ROOM_DATA` holds four groups:
  - Header: `(1070 . 2)` schema version, `(1000 . name)`, `(1000 . type)`, `(1040 . rawArea)`, `(1040 . areaM2)`.
  - Optional HVAC section: `(1000 . "HVAC")` `(1070 . chwEn)` `(1040 . tonFactor)` `(1040 . gpm)` `(1070 . gpmManual)` `(1070 . pipeEn)` `(1000 . pipeUnit)` `(1070 . pipeMinIdx)` `(1000 . pipeSize)`.
  - Optional walls block, inside the HVAC section: `(1000 . "WALLS")` `(1040 . heightM)` then 8 × `(1040 . m2)` in N..NW order.
  - Optional FF section: `(1000 . "FF")` `(1000 . hazard)` `(1040 . covArea)` `(1070 . sprCount)` `(1070 . countManual)` `(1000 . schedule)` `(1000 . pipeSize)` `(1000 . pipeUnit)`.

  A section that is present means that discipline is enabled. Section markers are only searched after the five header items, so a room named "HVAC" never matches (the same trick `rt-xdata-walls` uses).

**View** (MTEXT):
- `TAGBNDRY_DATA`: unchanged; the two-way link to its room.
- `ROOMVIEW_DATA`: `(1000 . "AREA"|"HVAC"|"FF")` `(1070 . multiline)` `(1000 . extra)` `(1070 . showArea)` (showArea is used by AREA only).

  Position, height and layer are taken from the MTEXT itself.

## Commands (proposed, A21)
`ROOMS` (Pick / Select / UPdate / Undo / Dialog loop, as HVACROOM), `ROOMSTAG` (add or remove views on a room), `ROOMSEDIT`, `ROOMSREFRESH`, `ROOMSCHECK`, `ROOMSDELETE`, `ROOMSEXPORT`, `ROOMSMIGRATE`, `RMDEBUG`.

## Code layout (proposed, A21)
- `common/ct_room.lsp` (new; read side, used by Rooms, ChwNet and FloorModel):
  - `ct-room-p`, `ct-room-data` (parse into an alist), `ct-room-of` (boundary or view → room boundary, via `ct-tag-bndry`).
  - `ct-room-name`, `ct-room-hvac-gpm`, `ct-room-view-type`, `ct-room-view` (room + type → view), `ct-room-all` (`ssget "_X"` on `ROOM_DATA` in the current space).
- `common/ct_bndry.lsp`: keep the link functions as they are.
  - Add view-type versions of `ct-bndry-tag-with-app` / `ct-bndry-refuse-same`.
  - A boundary is kept when it has `ROOM_DATA`, not only while a tag links to it (`ct-bndry-clear-preview`, `ct-bndry-drop-if-orphan`).
  - Phase 4 removes functions that only the old tools used (`ct-bndry-rename-tag`, ...).
- `Rooms/Rooms.lsp`: entry file with the bootstrap and commands.
- `Rooms/src/`:
  - `rm_log`, `rm_state` (session defaults + the `CT_ROOMS` drawing settings)
  - `rm_room` (write `ROOM_DATA`, numbering, create / update a room, move data on re-measure before `ct-bndry-replace`)
  - `rm_hvac` (from `rt_math` `rt-calc-chw`, `ct-pipe-size`, `rt_walls` `rt-calc-room-walls`)
  - `rm_ff` (from `ff_math` `ff-calc-sprinklers`, `ff-pipe-schedule`, `ff-calc-pipe-size`)
  - `rm_view` (three label formats, create / refresh views, stacking via `ct-point-next-to-tag`, `ct-create-tag-mtext`, `ct-update-tag`)
  - `rm_dialog.lsp/.dcl`, `rm_edit.lsp/.dcl`, `rm_check` (refresh / check / delete), `rm_export` (`ct_export`), `rm_migrate` (phase 2)
- Reused unchanged: `ct-calc-area`, `ct-bndry-detect-at` (reuse + re-measure), `ct-bndry-link-new`, `ct-bndry-update-log` / `ct-bndry-undo-update`, `ct-restore-tag`, `ct_rtypes` (room-type list), `ct_dialog`.

## Phases
1. **Room model + Rooms tool.** Add `ct_room.lsp` and the `ct_bndry` additions, then the Rooms tool with every command except ROOMSMIGRATE, then the docs in four places (Rooms README, `.claude/skills/rooms/SKILL.md`, root README, header) and the `cad-debug-analyzer` events and invariants. Add `tools/zwcad_test/cases/rooms.py`.
2. **ROOMSMIGRATE.**
   - Link unlinked tags, using `tgm-` logic from `HvacRoom/TagMigrate.lsp` (moved, not loaded from there).
   - Split in-place tags (`ffu-strip-sprinklers` logic).
   - Per boundary: check for conflicts (stop the room on a name or type mismatch), write `ROOM_DATA`, then convert each old tag in place into a view. Its handle, position, height and layer are kept, and the old app is removed.
   - Report and log the result; one undo group.
   - Keeping handles means existing ChwNet terminals (which store a tag handle) still resolve.
3. **Consumers.**
   - ChwNet `cn_term.lsp`: a terminal resolves its handle through `ct-room-of` and reads `ct-room-hvac-gpm`. Picking a terminal room accepts a view or the boundary.
   - FloorModel `fm_state` / `fm_model` / `fm_layers`: a space is a boundary with `ROOM_DATA`; the name comes from the room.
   - CreateSimilar `*cs-own-xdata-apps*`: add `ROOM_DATA` / `ROOMVIEW_DATA`.
   - Update `chwnet.py`, `createsimilar.py` and `floormodel.py`, the related skills, and `docs/plans/shaft-placement-plan.md` (space definition).
4. **Removal.** Delete `HvacRoom/`, `FireSprinkler/`, `RoomTag/` (including TagMigrate and FFUnappend) and their skills. Update the root README, AGENTS.md (tool list, prefixes, debug commands), the `cad-debug-analyzer` globs, `project-setup` and `common-runtime`. Remove `ct_bndry` functions nothing uses any more.

## Delegation
| Task | Owner | Check | Why safe |
|---|---|---|---|
| Data model, `ct_room.lsp`, `ct_bndry` changes | orchestrator | hook + autolisp-reviewer | `common/` |
| `Rooms.lsp` commands, pick loop, undo, `*error*`, `rm_room`, `rm_view` | orchestrator | hook + autolisp-reviewer | wiring + room / view logic |
| `rm_log.lsp` + loader bootstrap from SmartFilter, prefix `rm-` | lisp-worker | hook | mechanical copy + rename |
| `rm_hvac` / `rm_ff`: move calc functions from `rt_math`, `rt_walls`, `ff_math` with the `rm-` rename, no logic change | lisp-worker | hook + autolisp-reviewer | move with written spec |
| `rm_dialog.dcl` / `rm_edit.dcl` static layouts from a sketch | lisp-worker | hook + autolisp-reviewer | static layout |
| `rm_export` (column list given) | lisp-worker | hook + autolisp-reviewer | spec'd function |
| `rm_migrate` (conflict rules, in-place split, handle keeping) | orchestrator | hook + autolisp-reviewer | migration decisions |
| ChwNet / FloorModel / CreateSimilar switch | orchestrator | hook + autolisp-reviewer | cross-tool wiring |
| Four-place docs, skill, `cad-debug-analyzer` rows and invariants (list given) | lisp-worker | hook | no logic |
| `rooms.py` case boilerplate; updating the other suites | lisp-worker | hook | test boilerplate |
| Phase 4 deletions and doc references | orchestrator | hook + `check_lsp.py .` + autolisp-reviewer | removal touches many files |

All rows are covered by the existing `lisp-worker` / `autolisp-reviewer`, so no agent-kit changes are needed.

## Verification (each phase)
- `python tools/hooks/check_lsp.py .` reports 0 problems. `autolisp-reviewer` reviews the whole phase diff before commit.
- Phase 1, by Andrew in ZWCAD:
  - Create rooms with every Show combination and check each view's text.
  - ROOMSEDIT a rename: every view changes. Change hazard on one room: only that room changes.
  - Stretch a boundary, then ROOMSCHECK (reports stale) and ROOMSREFRESH (fixes it).
  - UPdate re-measure (data moves to the new outline), then Undo.
  - Erase a boundary: ROOMSCHECK reports the orphan views.
  - ROOMSEXPORT CSV. Numbering after a reload continues from the drawing.
- `zwcad_test` suite `rooms.py` (ask Andrew before each run). Read the newest `Rooms/logs/*.jsonl` with `cad-debug-analyzer`.
- Phase 2: migrate a copy of a real old drawing that has linked, unlinked, in-place and conflicting tags. Check the report, check that converted views keep their handles, and check that ChwNet terminals still find their flows.
- Phase 3: the CHWNET and FloorModel suites pass on a migrated drawing, and both warn on an unmigrated one.
- Phase 4: the hook passes repo-wide, and no references to the removed apps or commands are left (grep `ROOMTAG_DATA|FFSPRINKLER_DATA|ROOMAREA_DATA|HVACROOM|FFSPRINKLER|ROOMTAG\b`) outside `rm_migrate`.
