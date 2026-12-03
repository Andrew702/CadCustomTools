---
name: room-tag
description: Technical documentation and debugging reference for the ZWCAD RoomTag AutoLISP tool (ROOMTAG, ROOMTAGEDIT, ROOMTAGEXPORT, RGDEBUG), HvacRoom without the HVAC calculations - room naming, name + optional area MTEXT tags, boundary polylines linked to their tags, in-place Update, CSV export, ROOMAREA_DATA XDATA. Use when modifying, troubleshooting, or auditing RoomTag behavior, its Show Area option, ROOMAREA_DATA, or RoomTag JSONL debug logs.
---

# RoomTag (ZWCAD AutoLISP Tool)

Room name + area tagger, made from HvacRoom with CHW flow, pipe sizing, wall areas (HAP), North and HVACAPPEND removed (decided with Andrew 2026-12-02). HvacRoom itself is unchanged in behaviour; the helpers both tools need live in `common/` (`ct-create-tag-mtext`, `ct-select-tag`, `ct-restore-tag`, `ct-num-str`, `ct-str-last-pos`).

Namespace `rg-` / `*rg-*`. XDATA app `ROOMAREA_DATA` (own app on purpose: HvacRoom, FireSprinkler and ChwNet never read these tags, and RoomTag never reads `ROOMTAG_DATA`).

## Modules (`RoomTag/`)

| File | Responsibility |
| --- | --- |
| `RoomTag.lsp` | Loader (`rg-resolve-root-dir`, `rg-load-common`, `rg-load-modules`), `rg-update-room-tag`, `rg-place-room-tag`, `rg-clear-preview`, commands `ROOMTAG`, `ROOMTAGEDIT`, `ROOMTAGEXPORT`, `RGDEBUG`. |
| `src/rg_log.lsp` | Wrapper over `ct-log-*` (tool `"RoomTag"`, stem `roomtag`). |
| `src/rg_state.lsp` | Session globals and counters `rg-get-count` / `rg-set-count` (own `*rg-counts*`, separate from HvacRoom's). |
| `src/rg_cad.lsp` | `rg-build-xdata-app`, `rg-parse-xdata` -> `(name rtype area showArea)`, `rg-format-label`, `rg-tag-status`, `rg-select-room-tag` (`ct-select-tag`), `rg-undo-update` (`ct-restore-tag` + counter). |
| `src/rg_dialog.dcl` / `.lsp` | `roomtag_rg_dlg`; `rg-show-dialog` returns 1 = Pick, 2 = Export, 0 = Cancel. Room Type is a popup filled from `common/room_types.csv` (`*rg-dlg-rtype-rows*`, `*rg-dlg-rtypes*`); picking a type sets Start Number from that type's counter; a type not on the list is refused with `Pick a Room Type from the list (common/room_types.csv).`; with the CSV missing only the current type is offered and allowed, with a message in the dialog error line. |
| `src/rg_edit.dcl` / `.lsp` | `roomtagedit_dlg`; `rg-edit-tag`, `rg-edit-dialog`, `rg-edit-old-extra` (keeps constant text). Room type is a popup list (`*rg-edit-rtypes*`); a tag's off-list type appears as `<type> (not on list)` and is kept unless another is picked. |
| `src/rg_export.lsp` | `rg-do-export`: `Room Name,Room Type,Area (m2)` + `TOTAL,,=SUM(C2:Cn)`; default file `RoomTags.csv`. |

## Behaviour

- `ROOMTAG`: same loop as HVACROOM: `[Select/Pick/UPdate/Undo/Dialog] <Done>`; Update mode `[.../New/...]`, sticky. Area = `ct-calc-area(raw, *rg-factor*, *rg-bias*, *rg-prec*, *rg-round-mode*)`. Tag attach 5 (Middle-Center) at the pick point (Select mode: the entsel pick point). Pick: `-boundary` at the click; a linked boundary there with the same outline (area within 2%, extents within 0.5%) is reused instead of the fresh polyline (), otherwise `-boundary`; Select: the selected closed object becomes the boundary.
- **Show Area** (`*rg-show-area*`, default `"1"`): label `name [sep "Area: " x "m2"] [sep extra]`; sep `\P` multi-line, `" "` single-line, `" | "` preview. Off: no area text, area still computed and stored (XDATA item 2) and exported. Update and new tags follow the dialog; ROOMTAGEDIT has its own toggle prefilled from the tag's item 3.
- Boundary: there is no Keep Area Polyline toggle and no `*rg-keepbndry*`; the dialog popup is labelled **Boundary Layer:** (key `bndry_layer`, `*rg-bndry-layer*`). Boundaries are always kept, but only while a tag links to them: a boundary created by a pick that ends with no linked tag (refused, cancelled, undone, failed) is erased. Link (`common/ct_bndry.lsp`): the tag's XDATA app `TAGBNDRY_DATA` = `(1005 . boundaryHandle)`, the boundary's `BNDRYTAGS_DATA` = one `(1005 . tagHandle)` per linked tag; a link counts only when both sides agree, so COPY / CreateSimilar copies never claim a room. Tags never store another tag's handle.
- One tag per tool per room: if the boundary already has a RoomTag tag the new tag is refused with `Room already tagged (<name>). Use UPdate to rewrite it.` (`TAG_REFUSED`). Undo of a new tag unlinks it before erasing it.
- Update: name kept when `*rg-upd-keep-name* = "1"` (counter unchanged), else `*rg-rtype*#*rg-num*` and the counter advances. Update always re-measures; the new boundary replaces the tag's old one (`ct-bndry-update`): every tag on the old boundary moves to the new one and the old polyline is erased if the tools made it (your own outline picked with Select is kept, just unlinked). Undo records `("new" ent bndry owned)` and `("update" ent oldText oldXdApp oldLayer numBefore renamed bndryRec owned)`; index 7 is the boundary undo record `(tag oldB newB movedTags)` and index 8 (`owned`) is T when this pick made the boundary. Undo restores the old boundary and its links and erases a boundary this pick made once no tag links to it (`ct-bndry-drop-if-orphan`).
- ROOMTAGEDIT: loop `rg-select-room-tag` -> `rg-edit-tag`. Label uses `*rg-prec*`, the tag's stored Multi-line flag (item 4) as separator, and the old constant text. Layer, position, height kept; one undo group; partial writes rolled back. While the dialog is open the tag's linked room boundary is highlighted and a line shows `Boundary: linked (highlighted, area x m2)` or `Boundary: none - run TAGMIGRATE or re-tag the room`.

## Globals

`*rg-counts*`, `*rg-rtype*` ("Cafe"), `*rg-num*`, `*rg-extra*`, `*rg-height*`, `*rg-show-area*`, `*rg-preset*`, `*rg-factor*`, `*rg-factor-str*`, `*rg-bias*`, `*rg-round-mode*`, `*rg-prec*`, `*rg-upd-keep-name*`, `*rg-multiline*`, `*rg-fast-bndry*`, `*rg-mtext-layer*`, `*rg-bndry-layer*`, `*rg-dlg-layers*`, `*rg-dlg-rtype-rows*`, `*rg-dlg-rtypes*`, `*rg-edit-rtypes*`, `*rg-edit-dlg-id*` (unloaded by `*error*`), `*rg-edit-result*`, `*rg-edit-extra*`.

## XDATA `ROOMAREA_DATA`

0 `(1000 . roomName)`, 1 `(1000 . rtype)`, 2 `(1040 . areaM2)`, 3 `(1070 . showArea)` 1/0 (missing = shown), 4 `(1070 . multiline)` 1/0 (Multi-line MTEXT when the tag was written; ROOMTAGEDIT uses it for the separator because a name-only label has no `\P` to detect; missing = guessed from the text). `rg-parse-xdata` returns item 4 as `"1"`/`"0"`/nil.

## Log Events (`RoomTag/logs/roomtag_YYYYMMDD.jsonl`)

`MODULE_LOAD`, `RUN_START` / `RUN_END` / `ERROR`, `DIALOG_CLOSE` (with `show_area`; no `keepbndry` field), `DIALOG_VALIDATION_FAIL`, `DIALOG_ERROR`, `MODE_SWITCH`, `BOUNDARY_DETECT` (mode `"point"` has `reused`: true when a linked boundary was reused, else false), `BNDRY_LINK` (`action` `"linked"` / `"replaced"` / `"kept"`, `tag_handle`, `bndry_handle`, `old_bndry_handle` null for `linked`, `moved_count` 0 for `linked`, `success`; written after every new tag and after every Update), `TAG_REFUSED` (WARN: `reason` `"room_already_tagged"`, `bndry_handle`, `existing_handle`, `existing_name`), `TAG_PLACED`, `TAG_UPDATED`, `TAG_UNDONE`, `UNDO_EMPTY`, `TAG_EDITED`, `EXPORT_COMPLETE` / `EXPORT_EMPTY` / `EXPORT_CANCELLED` / `EXPORT_ERROR`. Invariants: `cad-debug-analyzer` skill, RoomTag section.
