---
name: rooms
description: Technical documentation and debugging reference for the ZWCAD Rooms AutoLISP tool (ROOMS, ROOMSTAG, ROOMSEDIT, ROOMSMASS, ROOMSREFRESH, ROOMSCHECK, ROOMSDELETE, ROOMSEXPORT, ROOMSMIGRATE, ROOMSSYNC, RMDEBUG), Rooms V2.0 - one room object per boundary (ROOM_DATA XDATA) with AREA / HVAC / FF tag views (ROOMVIEW_DATA), CHW flow, pipe sizing, HAP wall areas, NFPA 13 sprinkler counts, drawing-wide area settings, floors (name prefix, per-floor numbering), ROOMSMASS many-room edit, numbering read from the drawing, CSV export, ROOMSMIGRATE conversion of old HvacRoom tags linked to a boundary, ROOMSSYNC copies of a master rooms DWG matched by room ID. Use when modifying, troubleshooting, or auditing Rooms behavior, ROOM_DATA / ROOMVIEW_DATA, common/ct_room.lsp, or Rooms JSONL debug logs.
---

# Rooms (ZWCAD AutoLISP Tool)

Rooms V2.0 replaced HvacRoom, FireSprinkler and RoomTag (removed with phase 2; phase 4 brought forward). The **room** is the closed boundary and carries all the data; a **tag** is a view (AREA, HVAC or FF) whose text is rebuilt from the room. Decisions and phases: `docs/plans/rooms-v2-plan.md`. Phases 1 and 2 are built (phase 2 = `ROOMSMIGRATE`); ChwNet / FloorModel / CreateSimilar don't read rooms yet (phase 3).

Namespace `rm-` / `*rm-*`. XDATA apps `ROOM_DATA` (boundary), `ROOMVIEW_DATA` (tag), plus the unchanged `TAGBNDRY_DATA` / `BNDRYTAGS_DATA` link of `common/ct_bndry.lsp`. Format and readers live in `common/ct_room.lsp` (`ct-room-*`, `ct-view-*`) so other tools can read rooms.

## Modules

| File | Responsibility |
| --- | --- |
| `Rooms.lsp` | Loader (`rm-resolve-root-dir`, `rm-load-common`, `rm-load-modules`), `rm-start` (modules, `regapp`, `rm-area-load` at the start of every command), `rm-new-room`, `rm-undo-new`, `rm-update-room`, `rm-undo-update`, `rm-offer-recalc`, `rm-pick-loop` (the ROOMS pick loop, called by `c:ROOMS` on the dialog's Pick; works on c:ROOMS' locals pickMode / updMode / previewEnt / previewOwned / lastAction / createdCnt / updatedCnt / undoneCnt / keepLoop by dynamic scope; `Cmd` keyword: preview let go, `lastAction` kept, `ct-run-nested "Rooms"`; the zwcad_test command `ZWTRMPICK` calls it), commands `ROOMS`, `ROOMSTAG`, `ROOMSEDIT`, `ROOMSMASS`, `ROOMSREFRESH`, `ROOMSCHECK`, `ROOMSDELETE`, `ROOMSEXPORT`, `ROOMSMIGRATE`, `ROOMSSYNC`, `RMDEBUG`. |
| `src/rm_log.lsp` | Wrapper over `ct-log-*` (tool `"Rooms"`, stem `rooms`). |
| `src/rm_state.lsp` | Session defaults (`*rm-rtype*`, show-view flags, HVAC / FF defaults, layers) and the drawing's area settings: `rm-area-load` / `rm-area-save` (`vlax-ldata` `"CT_ROOMS"`: preset, factor, factor_str, bias, round_mode, prec), `rm-area-sig`, `rm-calc-area`; dialog defaults per drawing `*rm-dlg-settings*` / `*rm-dlg-pairs*` / `rm-dlg-setting-ok` / `rm-dlg-settings-load` (count in `*rm-dlg-loaded*`, logged as `dlg_loaded` in the ROOMS run begin) / `rm-dlg-settings-save` (`CT_ROOMS` `dlg_<name>`); manual start numbers per floor + type `rm-start-key` / `rm-start-nums` / `rm-start-num-get (floor rtype)` / `rm-start-num-set (floor rtype n)` / `rm-start-num-save (floor rtype n source)` (`CT_ROOMS` `start_nums`, alist `(key . N)`, key `"<TYPE>"` or `"<FLOOR>|<TYPE>"` uppercase, event `START_NUM_SET`), `rm-floor-label`, defaults `*rm-floor*` / `*rm-show-floor*`. |
| `src/rm_hvac.lsp` | `rm-calc-chw`, `rm-hvac-label`, North (`rm-north-get` / `-set` / `-pick-north`, `CT_ROOMS` `north_angle`, copied once from `CT_HVACROOM`), HAP exterior walls (`rm-calc-room-walls`, `rm-pick-exterior-edges`, `rm-walls-text`), `*rm-sector-names*`. |
| `src/rm_ff.lsp` | `rm-calc-sprinklers`, `rm-ff-schedule`, `rm-ff-pipe-size`, `rm-ff-pipe-over-p`, `rm-ff-label`. |
| `src/rm_room.lsp` | `rm-next-num` / `rm-next-num-from` (numbering), `rm-prompt-start-num` (`NUmber` at the pick prompt), `rm-hvac-calc` / `rm-hvac-new`, `rm-ff-calc` / `rm-ff-new`, `rm-room-calc`, `rm-room-set-area`, `rm-room-new-data`, `rm-bndry-raw-area`, `rm-room-status`, `rm-room-log-fields`, `rm-select-room-ent` / `rm-select-room` / `rm-ss-rooms`, `rm-refuse-bndry` (`ROOM_REFUSED`), `rm-room-move` / `rm-room-move-undo` (UPdate onto a new outline). |
| `src/rm_view.lsp` | `rm-area-label`, `rm-view-label`, `rm-view-new-data`, `rm-view-layer`, `rm-view-create`, `rm-views-place` (stacking), `rm-view-write`, `rm-views-refresh`, `rm-room-save`, `ROOMSTAG` helpers (`rm-view-stack-point`, `rm-tag-add`, `rm-tag-remove`, `rm-tag-room`). |
| `src/rm_dialog.dcl` / `.lsp` | `rooms_dlg`; `rm-show-dialog` returns 1 = Pick Rooms, 2 = Export CSV, 4 = Set North, 0 = Cancel. `rm-dlg-validate-and-save` stores the session defaults and calls `rm-area-save` and `rm-dlg-settings-save`. Tile readers `rm-dlg-hazard`, `rm-dlg-custom-sched`, `rm-dlg-pipe-unit`, `rm-dlg-ff-pipe-unit`, `rm-dlg-set-hazard` are shared with the edit dialog. |
| `src/rm_edit.dcl` / `.lsp` | `roomsedit_dlg`; `rm-edit-room` (ent = a view or the boundary), `rm-edit-dialog`, `rm-edit-read` (validates, recalculates, returns `(newData viewData)`), `*rm-edit-ctx*` = `(boundary oldData pickedViewType)`. A section can't be switched off while its view exists. |
| `src/rm_mass.dcl` / `.lsp` | `roomsmass_dlg` (every field row has a `c_*` Change tick; `*rm-mass-groups*` maps ticks to tiles). `rm-mass-dialog` -> change spec alist (keys in the file header) or nil; `rm-mass-read` validates; `rm-mass-apply (b spec)` -> `(result reason added removed newData)` (`rm-mass-data` builds the new data and refuses a section off while its tag stays, `rm-mass-vd` applies tag options); `rm-mass-run` = one undo group, `MASS_ROOM` per room, `MASS_COMPLETE`. Plan: `docs/plans/rooms-floor-mass-plan.md`. |
| `src/rm_check.lsp` | `rm-refresh-room` / `rm-refresh-rooms`, `rm-check-all` (`rm-check-issue`), `rm-delete-room`. |
| `src/rm_export.lsp` | `rm-do-export`, `rm-export-row`, `rm-export-header`: 19 fixed columns A..S, `Rooms.csv`. |
| `src/rm_mtext.lsp` | Old HvacRoom tag reader: `rm-mt-hvac-parse` (+ `rm-mt-walls`; type-checked, nil = unreadable), Constant Text recovery `rm-mt-hvac-extra` (old values rebuilt at precision 0..6 with `rm-hvac-label`, else the last value part; multi-line drops the `Area:` / `CHW:` lines), helpers `rm-mt-split`, `rm-mt-strip-codes`, `rm-mt-trim-brace`, `rm-mt-count-brace`. |
| `src/rm_migrate.lsp` | `rm-mig-collect`, `rm-mig-tag-info`, `rm-mig-plan`, `rm-mig-hvac-section`, `rm-mig-gpm-manual-p`, `rm-mig-area-same-p`, `rm-mig-apply` (+ `rm-mig-convert-tag`, `rm-mig-tag-restore`), `rm-mig-run`, `rm-mig-report`. |
| `common/ct_room.lsp` | `ct-room-parse` / `ct-room-xdata` (format), `ct-room-get` / `-put`, `ct-room-p`, `ct-room-data`, `ct-room-write`, `ct-room-strip`, `ct-room-name`, `ct-room-all`, `ct-room-id`, `ct-room-synced-p`, `ct-room-new-id`, `ct-view-parse` / `ct-view-xdata` / `ct-view-data` / `ct-view-type`, `ct-room-of`, `ct-room-views`, `ct-room-view`, `ct-room-old-tags`, `ct-room-hvac-gpm`. |

## `ROOM_DATA` (on the boundary; a section that is present = discipline enabled)

```
header: (1070 . 4) (1000 . name) (1000 . type) (1000 . floor) (1040 . rawArea) (1040 . areaM2)
        (1000 . id) (1070 . synced)
        version 3 (no id / synced) and 2 (no floor either) are still read with id "",
        synced nil, floor ""; every write is version 4
HVAC:   (1000 . "HVAC") (1070 . chwEn) (1040 . tonFactor) (1040 . gpm)
        (1070 . gpmManual) (1070 . pipeEn) (1000 . pipeUnit)
        (1070 . pipeMinIdx) (1000 . pipeSize)
        [(1000 . "WALLS") (1040 . heightM) 8 x (1040 . m2) N NE E SE S SW W NW]
FF:     (1000 . "FF") (1000 . hazard) (1040 . covArea) (1070 . sprCount)
        (1070 . countManual) (1000 . schedule) (1000 . pipeSize) (1000 . pipeUnit)
```

Sections are read in sequence with fixed lengths, so a room named "HVAC" or "FF" is never taken for a marker. `ct-room-parse` returns nil when the header or a present section is malformed (unknown version, wrong types, too short): ROOMSCHECK reports `bad_data`.

## `ROOMVIEW_DATA` (on the tag MTEXT)

`(1000 . "AREA"|"HVAC"|"FF") (1070 . multiline) (1000 . extra) (1070 . showArea) (1070 . showFloor)`; showArea is used by AREA views only; showFloor puts the floor in front of the name (`ct-room-full-name`: `GF-Office#5`), and a view without the 5th item reads as off. Position, height and layer are the MTEXT's own.

## Data alists (`ct-room-data` / `ct-view-data`)

- Room: `"name"`, `"type"`, `"floor"` (`""` = unassigned; read with `ct-room-floor`), `"raw_area"`, `"area"`, `"hvac"` (alist or nil), `"ff"` (alist or nil).
- `hvac`: `"chw_en"`, `"ton_factor"`, `"gpm"`, `"gpm_manual"`, `"pipe_en"`, `"pipe_unit"`, `"pipe_min_idx"`, `"pipe_size"`, `"walls"` (`(heightM a0..a7)` or nil).
- `ff`: `"hazard"`, `"cov_area"`, `"spr_count"`, `"count_manual"`, `"schedule"`, `"pipe_size"`, `"pipe_unit"`.
- View: `"type"`, `"multiline"`, `"extra"`, `"show_area"`, `"show_floor"`.

## Behaviour

- **Dialog defaults per drawing**: `*rm-dlg-settings*` (rm_state.lsp) lists `(name global check)` for every dialog default; `rm-dlg-settings-save` writes each as `CT_ROOMS` `"dlg_<name>"` (called by `rm-dlg-validate-and-save` with `rm-area-save`, so on Pick Rooms / Set North only); `rm-dlg-settings-load` runs in `rm-start` after `rm-area-load` and sets each global whose stored value passes its check (`rm-dlg-setting-ok`); missing or bad values keep the session value (last used, else the built-in default); a number text and its number (`*rm-dlg-pairs*`) load together or not at all. Adding a dialog default means adding a row there.
- **Area**: one setting per drawing (`CT_ROOMS`), loaded by `rm-start` at the start of each command. `area = ct-calc-area(raw, factor, bias, prec, round_mode)`. Changing it in the dialog asks `Recalculate all N rooms now? [Yes/No]` (`rm-offer-recalc`, event `AREA_SETTINGS_CHANGED`).
- **Calculation**: a room keeps the inputs it was calculated with; `rm-room-calc` recomputes every section from the room's own inputs and stored area. GPM = `round(area / ton_factor * 2.4, prec, nearest)`; sprinklers = `max(1, ceil(area / cov_area))`; `gpm_manual` / `count_manual` keep the typed value (the area still updates). Dialog globals are only defaults for new rooms and sections.
- **Room ID** (`docs/plans/rooms-sync-plan.md`): every room carries a GUID `id` (`ct-room-new-id`, Scriptlet.TypeLib; fallback `R<date>-<ms>-<n>`), the key ROOMSSYNC matches master rooms and their copies by. `ct-room-write` resolves it: data without an `"id"` key keeps the boundary's current ID (new one when it has none), `"id" ""` gets a new one, a given ID is written as is; `"synced"` likewise keeps the boundary's flag when the key is missing. So every edit path that starts from parsed data, or from `rm-room-new-data`, keeps or assigns the ID by itself. A COPY of a boundary copies the ID: `rm-id-dups` lists the copies: the room with linked tags keeps the ID (a COPY's tags still link to the original), else the oldest handle (`rm-handle-num`; UPdate moves a room onto a newer outline, so age alone would pick the copy); ROOMSCHECK reports them as `duplicate_id` and v3 rooms as `missing_id`; `rm-refresh-room (b dups)` gives both a new ID, and a re-issued copy of a synced room becomes local (`synced` nil).
- **Floor**: `*rm-floor*` (ROOMS dialog Floor box) goes into new rooms (`rm-room-new-data`); `rm-floor-valid` checks floor text (10 chars, letters / digits / space / dash / dot). ROOMSCHECK `duplicate_name` keys on floor + name; CSV column A is Floor, rows sorted by `rm-export-compare` (floor, numbers numerically, then `ct-compare-room-rows`).
- **Numbering**: `rm-next-num (floor rtype)` = highest `Type#N` among the rooms of that floor (`rm-on-floor-p`, case-insensitive; unassigned is its own group) + 1; no counters. Start-number keys are `rm-start-key`: `"<TYPE>"` for the unassigned floor (the format before floors), `"<FLOOR>|<TYPE>"` otherwise. With a start number for the type (`CT_ROOMS` `start_nums`, set in the dialog's Start Number box or `NUmber` at the pick prompt, `Auto` clears it) it is the start number itself, even when a room already has that name (`rm-next-num-from`). `rm-start-num-step (data step)` moves the start up by one after a new room (or an UPdate rename) takes it, and back by one in `rm-undo-new` / `rm-undo-update`; those steps are not logged. The dialog keeps Start Number edits per (floor type) in `*rm-dlg-starts*` and saves the changed ones on OK (`rm-dlg-start-save`); Cancel drops them.
- **ROOMS**: Select / Pick / UPdate / New / Undo / Dialog loop. A new room is `ct-room-write` of the data, then the ticked views stacked at the click (`rm-views-place`: first view centred attach 5, the next below attach 2). Refused (`rm-refuse-bndry`) on a locked boundary layer, an existing room, or old HvacRoom / FireSprinkler / RoomTag tags on the outline.
- **Undo records** (one step, `lastAction`):
  - `("new" boundary owned views)`: `rm-undo-new` unlinks and erases the views, strips `ROOM_DATA`, then `ct-bndry-drop-if-orphan` erases a boundary this pick made.
  - `("update" oldB newB oldData movedTags oldErased owned)`: same outline (`oldB = newB`) -> `rm-room-save` back with `oldData`; new outline -> `rm-room-move-undo` (entdel restores an erased old outline, data and links back, newB stripped), views refreshed, then `ct-bndry-drop-if-orphan newB owned`.
- **UPdate**: `rm-update-room` re-measures; the user picks the new outline, then the room. `rm-room-move` writes the data on the new outline, `ct-bndry-replace` moves every tag, a tool-made old outline is erased and a user's own outline is kept with its `ROOM_DATA` stripped. All or nothing.
- **Section creation**: first time a discipline is enabled (ROOMS with its tag ticked, `ROOMSTAG`, or Enable in `ROOMSEDIT`) the section is made from the dialog defaults and then kept (`SECTION_ADDED` for ROOMSTAG).
- **No reactors**: every command that changes a room rewrites its views; `ROOMSREFRESH` re-reads areas; `ROOMSCHECK` reports stale rooms and orphan views. Orphan views keep their text and are never deleted automatically. `ROOMSDELETE` removes the room with its views (tool-made boundary erased, user's own outline kept with data stripped).
- **North**: `rm-north-get` reads `CT_ROOMS` `north_angle`; when missing it copies `CT_HVACROOM` `north_angle` once (`NORTH_COPIED`).
- **CSV**: 20 columns `Floor, Room Name, Room Type, Area (m2), CHW Flow (gpm), CHW Pipe, Wall Height (m), N..NW Wall (m2), Hazard, Area per Sprinkler (m2), Sprinklers, FF Schedule, FF Pipe`, natural sort, `TOTAL` row with `=SUM`. HVAC / FF cells empty when the section is absent.

## ROOMSSYNC (`src/rm_sync.lsp`; plan `docs/plans/rooms-sync-plan.md`)

- **Master read**: `rm-sync-open` returns `(doc "open")` when the master is in ZWCAD's Documents (read live), else an ObjectDBX copy `(dbx "file")` (`ZwCAD.AxDbDocument.<vla-get-version>`, fallback `ObjectDBX.AxDbDocument.24` / `.25`), or a string reason. `rm-sync-read` returns `((id data obj) ...)` from the master's model space (`rm-sync-obj-items`: `vla-getxdata` -> dotted items) plus the unreadable count. The master is never written.
- **Apply** `rm-sync-apply (src rd floors first adoptMode delMode)` (`rd` = `rm-sync-read` result) (modes `"ask"` / `"yes"` / `"no"`; the test suite calls it directly): stops with `"master_no_id"` / `"master_dup_id"` before touching anything; synced copies keyed by ID (`ct-room-synced-p`); first sync offers adoption of local non-synced rooms with the same ID, else the same floor + name (`ct-room-full-name`, case-insensitive). The wanted master rooms are copied in one `vla-CopyObjects` (fresh copies = `*rm-sync-tmps*`, erased by `rm-sync-cleanup` if unused or on Esc):
  - no copy yet: the fresh copy becomes the room (`rm-sync-clean-copy`: master tag links dropped, made mark set), data with `"synced"` T;
  - copy exists: `rm-sync-update` compares `rm-sync-geo` (entget without identity / owner / reactor groups, fuzz 1e-6) and the data; LWPOLYLINE / CIRCLE / ELLIPSE of the same type get the master geometry + properties by `entmod` (handle and XDATA kept); another shape moves the room and its tags onto the fresh copy (`ct-bndry-replace`); `rm-room-save` then rewrites data + tags; tags whose insertion point is outside the new outline are listed;
  - synced copies not among the wanted master rooms, and extra synced copies of one ID (`rm-id-dup-order` picks the copy: tags first, then oldest handle): listed, `rm-delete-room` on Yes; with unreadable master rooms (`rd` count > 0) nothing is deleted. Esc at that prompt = No (`rm-sync-yes-p` catches it).
  - a local non-synced room with a wanted master room's ID (not adopted): that master room is skipped (`skipped`, `SYNC_ROOM` action `skipped` detail `local_has_id`).
  - locked layers of the synced copies, their tags, adopted rooms and the master layers of the wanted rooms are unlocked first (`rm-sync-unlock`, `*rm-sync-locked*`) and locked again by `rm-sync-relock` (end of `rm-sync-apply`, and `rm-sync-cleanup` on Esc, after unused copies are erased).
  - `rm-sync-geo` moves the default-able property groups (`*rm-sync-prop-defaults*`: 62 / 6 / 370 / 48 / 60 / 67) to the end with their default when entget omits them, so a local colour override is compared and reset.
- **State**: ldata `CT_ROOMS` `"sync"` (`rm-sync-save-state`): `rel` (`ct-sync-rel-path`, "" when this DWG is unsaved or on another drive), `abs`, `floors`, `source`, `master_time` (`vl-file-systime`), `synced_at`. `ct-sync-master-path` tries `rel` (`ct-sync-join` with DWGPREFIX) then `abs`.
- **Guards** (synced copies are read-only): `rm-synced-refuse (b data cmd)` prints "comes from <master>" (`rm-sync-master-name`) and logs `SYNCED_REFUSED`; called by `rm-update-room` (UPdate), `rm-edit-room`, `c:ROOMSDELETE` (synced rooms dropped from the selection). `rm-mass-apply` skips a synced room with reason `synced` only when its data would change (tag / tag-option changes go through). `rm-tag-add` refuses an HVAC / FF tag whose section the synced room lacks. `rm-refresh-room` only rewrites a synced room's views (`unchanged` / `failed`), unless it is an extra copy being re-issued. `rm-check-all` skips stale_area / stale_hvac / stale_ff for synced rooms and reports `stale_sync` (no entity) when `ct-sync-stale`. `rm-mig-plan` stops on a synced room (reason `synced`).
- Path and state helpers live in common (`ct-sync-path-parts`, `ct-sync-root-n`, `ct-sync-rel-path`, `ct-sync-join`, `ct-sync-state`, `ct-sync-master-path`, `ct-sync-stale`), since ChwNet reads the stale state too.

## ROOMSMIGRATE (phase 2; plan section "Phase 2", scope cut 2026-12-06)

- **Scope**: only old HvacRoom tags (MTEXT with `ROOMTAG_DATA` and no `ROOMVIEW_DATA`, current space) that are linked to a boundary (`ct-tag-bndry`). FireSprinkler / RoomTag tags and in-place appended tags (ROOMTAG_DATA plus FFSPRINKLER_DATA or ROOMAREA_DATA) are not collected; unlinked HVAC tags are listed and selected; there is no `-boundary` link step.
- **Start**: stops when `CT_ROOMS` has no saved `factor` (`RUN_END` outcome `no_area_settings`), prints the phase-3 warning, asks `[Report/Migrate] <Report>`. Migrate runs in one undo group. `rm-mig-run mode` does the work with no prompts (tests call it directly); `rm-mig-report` prints, selects and logs `MIGRATE_COMPLETE`.
- **Plan per boundary** (`rm-mig-plan`, read-only): stop reasons `duplicate_hvac` (two HVAC tags), `unreadable`, `locked` (tag or boundary on a locked layer, so Report lists it too), `synced` (the boundary is a ROOMSSYNC copy), `room_unreadable`, `room_conflict` (existing room with another name/type, or it already shows an HVAC view), `no_area`. New room: name/type from the tag, raw area from the boundary, HVAC section from `rm-mig-hvac-section`, then `rm-room-calc`. Existing room: data kept; a room with no HVAC section gets it from the tag.
  - B6 `rm-mig-gpm-manual-p`: CHW on and no precision 0..6 gives `rm-calc-chw(stored area, ton, p) == stored gpm` (no ton factor on the tag -> manual).
  - B11: unit from the stored size (`mm` / inch mark, else `*rm-pipe-unit*`); `pipe_min_idx` = the stored size's table index when it is above `ct-pipe-index(stored gpm, 0)`.
  - Notes (report + log): area difference (`rm-mig-area-same-p`: no precision 0..6 turns the measured raw area into the stored area), manual GPM, Min Dia, pipe size change, old 1005 link dropped, joins existing room.
- **Convert** (`rm-mig-apply`): checks the locks again (refused as `locked`, nothing written). Else `ct-room-write` (skipped for an existing room that keeps its sections), then `rm-mig-convert-tag` (`rm-view-write` = ROOMVIEW_DATA + rebuilt text with the tag's own layer, then `ROOMTAG_DATA` removed with an empty app list). On failure the tag gets its `ROOMTAG_DATA` and raw text back and the room data is stripped / put back -> `write_failed` (`restore_failed` when that restore itself fails).
- **View options** (`rm-mig-tag-info`): multi-line when the old text has a `\P`; Constant Text from `rm-mt-hvac-extra`.

## `ct_bndry.lsp` extension (rooms with no tags)

A room outline is kept while it carries `ROOM_DATA`, not only while a tag links to it:

- `ct-bndry-room-p (b)`: T when b carries `ROOM_DATA`.
- `ct-bndry-matching-at` searches `ROOM_DATA` boundaries first, then `BNDRYTAGS_DATA` ones; a `ROOM_DATA` boundary needs no linked tag to be reused (so a new pick on an existing room is reused and then refused as `room_exists`).
- `ct-bndry-clear-preview` keeps a boundary this pick made when a tag links to it or it carries `ROOM_DATA`.
- `ct-bndry-drop-if-orphan` erases an owned boundary only when no tag links to it and it has no `ROOM_DATA` (Rooms strips `ROOM_DATA` first when it undoes a new room).
- View links are written with `ct-bndry-link-new` (tool name `"Rooms"`), which logs `BNDRY_LINK`.

## Log events (`Rooms/logs/rooms_YYYYMMDD.jsonl`)

`MODULE_LOAD`, `RUN_START` / `RUN_END` / `ERROR`, `DIALOG_CLOSE`, `START_NUM_SET`, `MASS_ROOM`, `MASS_COMPLETE`, `DIALOG_ERROR`, `DIALOG_VALIDATION_FAIL`, `MODE_SWITCH`, `NESTED_CMD` (common, `Cmd` at the pick prompt), `BOUNDARY_DETECT`, `ROOM_CREATED`, `ROOM_REFUSED` (`reason` `bndry_layer_locked` / `room_exists` / `old_tags`), `ROOM_UPDATED`, `ROOM_UNDONE` (`action` `created` / `updated`), `UNDO_EMPTY`, `VIEW_CREATED`, `VIEW_REMOVED`, `SECTION_ADDED`, `BNDRY_LINK`, `ROOM_EDITED`, `ROOM_REFRESHED` (`result` `updated` / `unchanged` / `bad_data` / `no_area` / `failed`, `new_id`), `REFRESH_COMPLETE`, `AREA_SETTINGS_CHANGED`, `CHECK_ISSUE` (`kind` `bad_data` / `duplicate_name` / `missing_id` / `duplicate_id` / `no_area` / `stale_area` / `stale_hvac` / `stale_ff` / `manual_gpm` / `manual_count` / `duplicate_view` / `view_text` / `old_tags` / `orphan_view`), `CHECK_COMPLETE`, `ROOM_DELETED`, `EXPORT_EMPTY` / `EXPORT_CANCELLED` / `EXPORT_ERROR` / `EXPORT_COMPLETE`, `NORTH_SET`, `NORTH_COPIED`, `WALLS_CALC`, `MIGRATE_ROOM`, `MIGRATE_COMPLETE`, `SYNC_START`, `SYNC_ROOM`, `SYNC_COMPLETE`. `ROOM_CREATED` / `ROOM_UPDATED` / `ROOM_REFRESHED` / `ROOM_EDITED` carry `rm-room-log-fields` (`raw_area`, `area_m2`, `factor`, `bias`, `round_mode`, `prec`, `chw_en`, `ton_factor`, `chw_gpm`, `gpm_manual`, `hazard`, `cov_area`, `sprinklers`, `count_manual`, ...). Invariants: `cad-debug-analyzer` skill, Rooms section.

## Debugging tips

- Read the newest `Rooms/logs/rooms_*.jsonl` with the `cad-debug-analyzer` skill; `RMDEBUG` toggles / locates it.
- Views not updating after a rename: the room has `ROOM_DATA` but the view's link doesn't agree (both sides must point at each other). `ROOMSCHECK` shows `view_text`, `orphan_view` or `old_tags`.
- "Room already exists" on a fresh pick: `ct-bndry-matching-at` reused an existing room outline (area within 2%, extents within 0.5%). Use `ROOMSTAG` / `ROOMSEDIT` or UPdate.
- `ROOM_CREATED` `view_count` below the number of `view_types`: a tag failed to create or link (locked layer, `VIEW_CREATED` WARN).
- Wall areas missing: `WALLS_CALC` WARN with `reason` `not_polyline`, `no_north` or `no_eligible_edges` (wrong Scale Factor preset for the drawing units).
- ROOMSMIGRATE stopped a room: `MIGRATE_ROOM` `reason` + `room_name`; the report line says why. A room listed as failed was put back (`write_failed` / `locked`).
- `ct-room-parse` is strict: hand-edited or copied-from-old XDATA with a wrong item count gives `bad_data` for that room, never a partial read.
