# Rooms V2.0: one room object, three tag views

Status: **approved 2026-12-06. Phase 1 committed 2026-12-06. Phase 2 (ROOMSMIGRATE, cut to linked HVAC tags) and the phase 4 removal of HvacRoom / FireSprinkler / RoomTag committed 2026-12-06 (1ef5b3d). Phase 3 started 2026-12-08 for ChwNet and CreateSimilar only; FloorModel deferred by Andrew. chwnet suite 29/29 in ZWCAD with the first BTU meter box change; the box-as-master change (2026-12-08) 30/30 in ZWCAD; not committed.** Source of truth for the Rooms V2.0 decisions.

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
   **Phase 3 decisions (Andrew, 2026-12-08):**
   - ChwNet reads Rooms data only (A12); old ROOMTAG_DATA tags are not read.
   - Terminals share a room's GPM by room: the stored handle (a tag or the boundary) is resolved to the room boundary at run time, and that handle is the share key.
   - A terminal on an old HvacRoom tag counts as missing (0 gpm, red "room missing" marker, the run's missing warning), the same as an erased room; no separate ROOMSMIGRATE warning at run time. Picking an old tag in Terminals... / Branches... says to run ROOMSMIGRATE.
   - A picked boundary is stored as one of the room's tags (HVAC, else AREA, else FF), the boundary only when the room has no tags: a tag survives ROOMS UPdate (Andrew, after review).
   - FloorModel is left out of phase 3 for now ("ignore the floor model tool for now"); it still reads the old tag XDATA.
   - CreateSimilar: ROOM_DATA / ROOMVIEW_DATA added to `*cs-own-xdata-apps*`; the old apps stay in the list for old drawings.
4. **Removal** (done with Phase 2, 2026-12-06, see "Scope change" below). Delete `HvacRoom/`, `FireSprinkler/`, `RoomTag/` (including TagMigrate and FFUnappend) and their skills. Update the root README, AGENTS.md (tool list, prefixes, debug commands), the `cad-debug-analyzer` globs, `project-setup` and `common-runtime`. Remove `ct_bndry` functions nothing uses any more.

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

---

# Phase 2 plan: ROOMSMIGRATE (approved 2026-12-06)

## Scope change (Andrew, 2026-12-06, after the first draft was written)
Andrew has only HVAC tags to migrate: "consider only the migration for HVAC linked boundaries, don't put in mind that I have any ff tags or room tags". He also chose to delete the old tools now.
- **ROOMSMIGRATE converts only old HvacRoom tags (`ROOMTAG_DATA`) already linked to a boundary.** FireSprinkler / RoomTag tags and in-place appended tags are not considered. HVAC tags with no boundary link are listed and selected, and not linked (no `-boundary` step).
- What this changes below: B2, B3 and B12 are dropped. B1 becomes "one HVAC tag per boundary; two stop the room (`duplicate_hvac`)". B10 is HVAC only. B13's link step, kinds, stacked-outline merge, in-place split and `MIGRATE_LINK` event are gone. `rm_mlink.lsp` is not written; `rm_mtext.lsp` keeps only the ROOMTAG_DATA reader and the HVAC Constant Text recovery.
- An existing Rooms room with no HVAC section gets it from the tag (A3: showing a view enables its discipline). Its other data is kept.
- **Phase 4 removal is brought forward into this change**: `HvacRoom/`, `FireSprinkler/`, `RoomTag/` (with TagMigrate and FFUnappend), their skills, `common/ct_state.lsp` (counters) and the `common/` functions only they used (`ct-bndry-tag-with-app`, `-tag-name`, `-edit-begin` / `-end`, `-update`, `-update-log`, `-undo-update`, `-refuse-same`, `-rename-tag`, `ct-select-tag`, `ct-restore-tag`) are deleted. The `logs/` folders of the old tools (gitignored) stay on disk. `ct-room-hvac-gpm` is kept for Phase 3.
- Phase 3 is unchanged: ChwNet, FloorModel and CreateSimilar still read the old XDATA apps directly (no code dependency on the deleted folders) until they switch to rooms.


Converts an old drawing's HvacRoom / FireSprinkler / RoomTag tags into Rooms rooms and views in one command.

## Assumptions (Phase 2)
| # | Decision | Status |
|---|---|---|
| B1 | A room is stopped only on a name or type mismatch between its tags; area differences are listed but don't block; the area is re-measured from the boundary (A11) | confirmed |
| B2 | Tags with no linked boundary are linked first with TAGMIGRATE's method (-boundary at the tag, reuse a matching outline, merge stacked outlines) (A11) | confirmed |
| B3 | Old in-place tags (ROOMTAG_DATA + FFSPRINKLER_DATA on one MTEXT) become one room with HVAC and FF data: the MTEXT becomes the HVAC view and a new FF view is placed below it (A11) | confirmed |
| B4 | Tags are converted in place: handle, position, height and layer are kept, the old app is removed, and the text is rebuilt from the room data. Existing ChwNet terminals keep their tag handle (A11) | confirmed |
| B5 | When the drawing has no Rooms area settings yet, ROOMSMIGRATE stops: "Set this drawing's area settings in ROOMS first" | confirmed |
| B6 | Hand-typed values are detected and kept as manual. A GPM is manual when no precision 0..6 rebuilds it from stored area / ton factor x 2.4 (the old tag doesn't store the precision; changed from a fixed 0.01 gpm on 2026-12-06); a sprinkler count is manual when it differs from ceil(stored area / coverage). Otherwise the value is recalculated from the re-measured area. Manual values are listed in the report | confirmed |
| B7 | `ROOMSMIGRATE [Report/Migrate] <Report>`: Report changes nothing, lists what Migrate would do and selects the problem tags. Migrate runs in one undo group (U reverts it) | confirmed |
| B8 | Phase 3 lands before real use: Phase 2 is tested on copies only. Until Phase 3 is committed, ROOMSMIGRATE warns that ChwNet / FloorModel still read the old tags | confirmed |
| B9 | One run covers the current space, as TAGMIGRATE does | confirmed |
| B10 | Constant text is recovered from the old label the way HVACEDIT / FFEDIT / ROOMTAGEDIT do and stored as the view's Constant Text | confirmed |
| B11 | HVAC pipe unit is read from the stored size label ("mm" or inch mark). Min Dia = smallest, or the stored size when it is bigger than the table gives for the GPM (picked by hand), so the tag keeps it. Listed in the report | confirmed |
| B12 | Pre-v3 FF tags (items 0-5 only): schedule = hazard (Custom -> the dialog's Custom Pipe Schedule), unit = dialog default, pipe size calculated. Listed in the report | confirmed |
| B13 | Details below (report mode limits, per-room all-or-nothing, an existing Rooms room with old tags, multi-line detection, exact name match, log events) | confirmed 2026-12-06 |

## How ROOMSMIGRATE works (B13)
1. **Start.** `rm-start`; stop when `CT_ROOMS` has no saved factor (B5). Print the Phase 3 warning (B8). Ask `[Report/Migrate] <Report>`.
2. **Collect** every MTEXT in the current space with `ROOMTAG_DATA`, `ROOMAREA_DATA` or `FFSPRINKLER_DATA` and no `ROOMVIEW_DATA`. Kinds: HVAC, AREA, FF, BOTH (in-place).
3. **Link** unlinked tags (Migrate only). TAGMIGRATE's `tgm-detect` / link / `tgm-merge-stacked` logic, moved into Rooms. One tag per kind per outline: a BOTH tag counts as HVAC and FF. Tags with no closed boundary, a second tag of the same kind, or a locked layer are listed and left. Report mode can't run `-boundary` without changing the drawing, so it only counts the unlinked tags ("linked during Migrate; their rooms are checked then").
4. **Group** the linked tags by boundary.
5. **Per boundary:**
   - **Stop** when the tags' names or types differ (exact text match), when two tags have the same kind, or when an old tag's data is unreadable. The tags are selected and the reason is listed.
   - **Build the room:** name and type from the tags. Raw area from the boundary, m² area from the drawing settings. HVAC section from `ROOMTAG_DATA`: CHW flag, ton factor (dialog default when the tag had CHW off), GPM, manual flag (B6), pipe flag, unit and Min Dia (B11), walls block. FF section from `FFSPRINKLER_DATA`: hazard, coverage, count with manual flag (B6), schedule, unit (B12). Then `rm-room-calc`.
   - **Write and convert, all or nothing per room:**
     1. Write `ROOM_DATA` on the boundary.
     2. Each old tag gets `ROOMVIEW_DATA` and loses its old app. View options: type by kind; multi-line from `ROOMAREA_DATA` item 4, else from a `\P` in the old text; Constant Text recovered (B10); Show Area from `ROOMAREA_DATA` item 3. Then `rm-view-write` rebuilds the text.
     3. A BOTH tag also gets a new FF view below it, with the same options and no Constant Text.

     If any step fails (locked layer), the tags get their old XDATA and text back, the room data is removed, and the room is listed as failed.
   - **Existing Rooms room** (the boundary already has `ROOM_DATA`, from a drawing tagged with both tool generations): an old tag is converted only when its name and type match the room and the room has no view of that kind yet. Otherwise the room is stopped. The room's data is kept; old values are not merged in.
   - **List** area differences (stored vs re-measured beyond rounding), manual values, derived pipe settings, pre-v3 FF tags and dropped old tag-to-tag links.
6. **Report:** totals per outcome (migrated, stopped, failed, unlinked left), then one line per room with a note. Problem tags stay selected. The view is zoomed back as TAGMIGRATE does.

## Code layout (B13)
- `Rooms/src/rm_mlink.lsp`: TAGMIGRATE's detect / link / merge-stacked, moved and renamed `tgm-` -> `rm-ml-`. Works on kinds instead of apps; skips Rooms rooms as TAGMIGRATE does now.
- `Rooms/src/rm_mtext.lsp`: Constant Text recovery, moved from `rt-edit-old-extra`, `ff-edit-old-extra` (with its strip-codes / brace helpers) and `rg-edit-old-extra`, built on `rm-hvac-label` / `rm-ff-label` / `rm-area-label` (same signatures as the old label functions). Also old-XDATA readers: `rt-parse-xdata` + `rt-xdata-walls`, `ff-parse-xdata`, `rg-parse-xdata`.
- `Rooms/src/rm_migrate.lsp`: collect, group, conflict check, room build (B6 / B11 / B12), convert with rollback, report, logging.
- `Rooms/Rooms.lsp`: `c:ROOMSMIGRATE` with `*error*` (undo group, zoom back, a fresh boundary dropped, log run closed), plus the header and loader list.
- Log events: `MIGRATE_LINK` (per tag: linked / no_boundary / duplicate / locked), `MIGRATE_ROOM` (per boundary: result migrated / stopped / failed, reason, notes, room fields, converted handles), `MIGRATE_COMPLETE` (counts). Invariants: migrated + stopped + failed == boundaries; every converted handle still exists and carries `ROOMVIEW_DATA` and no old app; `area_m2` follows the drawing settings.
- Docs: the four places (ROOMSMIGRATE in the header, Rooms README, root README, rooms skill) and `cad-debug-analyzer` events and invariants.

## Delegation (Phase 2)
Changed 2026-12-06 (Andrew): the orchestrator writes all of Phase 2 (low-token mode keeps docs and test suites with the orchestrator, and `rm_mlink` changes TAGMIGRATE's logic). `autolisp-reviewer` reviews the whole diff.

| Task | Owner | Check | Why safe |
|---|---|---|---|
| `rm_mtext.lsp`, `rm_mlink.lsp`, `rm_migrate.lsp` | orchestrator | hook + autolisp-reviewer | migration decisions |
| `c:ROOMSMIGRATE`, `*error*`, wiring | orchestrator | hook + autolisp-reviewer | wiring, error handler |
| Docs in four places + debug-analyzer events / invariants | orchestrator | hook | low-token mode |
| `rooms.py` migration cases | orchestrator | hook | low-token mode |

## Verification (Phase 2)
- Hook 0 problems repo-wide; `autolisp-reviewer` on the whole phase diff (migration + removal).
- `rooms.py` migrate / report cases (ask before the run). Fixtures are old HVAC tags built with entmake + XDATA:
  - linked HVAC tag: one room, the tag is its HVAC view with the same handle, ROOMTAG_DATA gone, GPM calculated;
  - two HVAC tags on one boundary: stopped, nothing changed;
  - hand-typed GPM: kept as manual;
  - pipe size picked by hand: Min Dia set, size kept;
  - Constant Text kept (single-line and multi-line);
  - unlinked tag: listed and left;
  - existing Rooms room without HVAC: the tag joins it and the room gets an HVAC section;
  - Report mode: the drawing is unchanged;
  - locked tag layer: room failed, nothing changed.
- Andrew: Report, then Migrate, on a copy of a real old drawing. Then ROOMSCHECK (only expected manual notes) and ROOMSEXPORT.
