---
name: room-tag
description: Technical documentation and debugging reference for the ZWCAD RoomTag AutoLISP tool (ROOMTAG, ROOMTAGEDIT, ROOMTAGEXPORT, RGDEBUG), HvacRoom without the HVAC calculations - room naming, name + optional area MTEXT tags, kept boundary polylines, in-place Update, CSV export, ROOMAREA_DATA XDATA. Use when modifying, troubleshooting, or auditing RoomTag behavior, its Show Area option, ROOMAREA_DATA, or RoomTag JSONL debug logs.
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
| `src/rg_dialog.dcl` / `.lsp` | `roomtag_rg_dlg`; `rg-show-dialog` returns 1 = Pick, 2 = Export, 0 = Cancel. |
| `src/rg_edit.dcl` / `.lsp` | `roomtagedit_dlg`; `rg-edit-tag`, `rg-edit-dialog`, `rg-edit-old-extra` (keeps constant text). |
| `src/rg_export.lsp` | `rg-do-export`: `Room Name,Room Type,Area (m2)` + `TOTAL,,=SUM(C2:Cn)`; default file `RoomTags.csv`. |

## Behaviour

- `ROOMTAG`: same loop as HVACROOM: `[Select/Pick/UPdate/Undo/Dialog] <Done>`; Update mode `[.../New/...]`, sticky. Area = `ct-calc-area(raw, *rg-factor*, *rg-bias*, *rg-prec*, *rg-round-mode*)`. Tag attach 5 (Middle-Center) at the pick point (Select mode: the entsel pick point).
- **Show Area** (`*rg-show-area*`, default `"1"`): label `name [sep "Area: " x "m2"] [sep extra]`; sep `\P` multi-line, `" "` single-line, `" | "` preview. Off: no area text, area still computed and stored (XDATA item 2) and exported. Update and new tags follow the dialog; ROOMTAGEDIT has its own toggle prefilled from the tag's item 3.
- **Keep Area Polyline** (`*rg-keepbndry*`) is independent of Show Area. Boundary handled by `ct-clear-preview` (kept on `*rg-bndry-layer*` when owned and kept; Undo / cancelled update always drops it).
- Update: name kept when `*rg-upd-keep-name* = "1"` (counter unchanged), else `*rg-rtype*#*rg-num*` and the counter advances. Undo record `("update" ent oldText oldXdApp oldLayer numBefore renamed)`.
- ROOMTAGEDIT: loop `rg-select-room-tag` -> `rg-edit-tag`. Label uses `*rg-prec*`, the tag's stored Multi-line flag (item 4) as separator, and the old constant text. Layer, position, height kept; one undo group; partial writes rolled back.

## Globals

`*rg-counts*`, `*rg-rtype*` ("Cafe"), `*rg-num*`, `*rg-extra*`, `*rg-height*`, `*rg-show-area*`, `*rg-preset*`, `*rg-factor*`, `*rg-factor-str*`, `*rg-bias*`, `*rg-round-mode*`, `*rg-prec*`, `*rg-upd-keep-name*`, `*rg-multiline*`, `*rg-keepbndry*`, `*rg-fast-bndry*`, `*rg-mtext-layer*`, `*rg-bndry-layer*`, `*rg-dlg-layers*`, `*rg-edit-dlg-id*` (unloaded by `*error*`), `*rg-edit-result*`, `*rg-edit-extra*`.

## XDATA `ROOMAREA_DATA`

0 `(1000 . roomName)`, 1 `(1000 . rtype)`, 2 `(1040 . areaM2)`, 3 `(1070 . showArea)` 1/0 (missing = shown), 4 `(1070 . multiline)` 1/0 (Multi-line MTEXT when the tag was written; ROOMTAGEDIT uses it for the separator because a name-only label has no `\P` to detect; missing = guessed from the text). `rg-parse-xdata` returns item 4 as `"1"`/`"0"`/nil.

## Log Events (`RoomTag/logs/roomtag_YYYYMMDD.jsonl`)

`MODULE_LOAD`, `RUN_START` / `RUN_END` / `ERROR`, `DIALOG_CLOSE` (with `show_area`), `DIALOG_VALIDATION_FAIL`, `DIALOG_ERROR`, `MODE_SWITCH`, `BOUNDARY_DETECT`, `TAG_PLACED`, `TAG_UPDATED`, `TAG_UNDONE`, `UNDO_EMPTY`, `TAG_EDITED`, `EXPORT_COMPLETE` / `EXPORT_EMPTY` / `EXPORT_CANCELLED` / `EXPORT_ERROR`. Invariants: `cad-debug-analyzer` skill, RoomTag section.
