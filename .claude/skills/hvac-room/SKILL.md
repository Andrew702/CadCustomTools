---
name: hvac-room
description: Technical documentation and debugging reference for the ZWCAD HvacRoom AutoLISP tool (HVACROOM, HVACAPPEND, HVACEDIT, HVACROOMEXPORT, RTDEBUG). Use when modifying, troubleshooting, or auditing HvacRoom behavior, CHW flow/pipe sizing calculations, ROOMTAG_DATA XDATA, or HvacRoom JSONL debug logs.
---

# HvacRoom (ZWCAD AutoLISP Tool)

Modal-dialog HVAC room area tagger (Xref-compatible) with scaling, bias, rounding, Chilled Water Flow (GPM), pipe diameter sizing (`EDRC-STD-H-PD-001`), layer selection, Excel-compatible CSV export, and structured JSONL debug logging.

## Module Architecture (`HvacRoom/`)

All symbols use the isolated `rt-` / `*rt-*` namespace so `HvacRoom` can be loaded alongside other tools without collisions.

| File | Responsibility |
| --- | --- |
| `HvacRoom/HvacRoom.lsp` | Entry point, root-directory resolver (`rt-resolve-root-dir`), module loader (`rt-load-modules`, which loads `common/` first via `rt-load-common`), tag placement helper (`rt-place-room-tag`), and commands `HVACROOM`, `HVACAPPEND`, `HVACEDIT`, `HVACROOMEXPORT`, `RTDEBUG`. `rt-select-room-tag (msg)` is the tag picker (`ct-select-tag` with `FFSPRINKLER_DATA` refused; `rt-select-update-tag` wraps it). `rt-undo-update` restores via `ct-restore-tag`. |
| `common/ct_*.lsp` (shared) | Loaded before `src/`. Used here: validators/rounding/area (`ct-valid-number-p`, `ct-valid-uint-p`, `ct-round-val`, `ct-calc-area`), layers/boundary/preview (`ct-get-local-layers`, `ct-resolve-layer`, `ct-get-area-at` via `_.-boundary`, `ct-get-area-from-ent` via `vla-get-Area`, `ct-show-preview`, `ct-clear-preview`), dialog helpers (`ct-dlg-*`), CSV/sort (`ct-csv-escape`, `ct-compare-room-rows`: `Cafe#2` < `Cafe#10`). See the `common-runtime` skill. |
| `HvacRoom/src/rt_log.lsp` | Thin wrapper over the shared logger `common/ct_log.lsp`: registers `"HvacRoom"` (`ct-log-register`) and maps `rt-log-begin/event/end/error/bool/handle/debug-cmd` to the `ct-log-*` functions. Writes `HvacRoom/logs/hvacroom_YYYYMMDD.jsonl` (fallback `TEMPPREFIX`). |
| `HvacRoom/src/rt_state.lsp` | Persistent session defaults (`*rt-*`) and per-room-type counters `rt-get-count` / `rt-set-count` (wrappers binding `*rt-counts*` to `ct-get-count` / `ct-set-count`). |
| `HvacRoom/src/rt_math.lsp` | CHW GPM (`rt-calc-chw`) and label formatting (`rt-format-label`). The `EDRC-STD-H-PD-001` pipe table moved to `common/ct_pipe.lsp` (`ct-pipe-size`, `ct-pipe-size-labels`), shared with ChwNet. |
| `HvacRoom/src/rt_cad.lsp` | XDATA builder (`rt-build-xdata-app`), `MTEXT` creation (`ct-create-tag-mtext`), FireSprinkler source reader (`rt-read-sprinkler-room`), self-refresh reader (`rt-read-self-info`), and batch append (`rt-append-to-sprinkler-tags`, using the shared `ct-replace-xdata-app`, `ct-linked-tag-map`, `ct-point-next-to-tag`, `ct-undo-begin/end`). |
| `HvacRoom/src/rt_walls.lsp` | Exterior wall areas per compass sector for Carrier HAP: North (`rt-north-get/set/text`, `rt-pick-north`, `rt-north-ensure`; stored with `vlax-ldata` `"CT_HVACROOM"`/`"north_angle"`, session fallback `*rt-north-ang*`), polyline vertices (`rt-poly-verts`, LWPOLYLINE / 2D POLYLINE, arcs as chords), edges with sector (`rt-poly-edges`), exterior-edge picking (`rt-pick-exterior-edges`, `grdraw` vectors), sums (`rt-walls-sum`) and the per-room flow `rt-calc-room-walls`. |
| `HvacRoom/src/rt_dialog.dcl` | Static modal dialog layout (`roomtag_dlg`). |
| `HvacRoom/src/rt_dialog.lsp` | Dialog initialization, preset/unit sync, live ASCII preview, input validation (`rt-dlg-validate-and-save`), and `rt-show-dialog` (returns `1`=Pick, `2`=Export, `3`=Append to Sprinkler Tags, `0`=Cancel). |
| `HvacRoom/src/rt_edit.lsp` / `rt_edit.dcl` | HVACEDIT (`hvacedit_dlg`): `rt-edit-dialog` (prefill from XDATA; returns `(name rtype area chwEn ton gpm pipeStr)` or nil), `rt-edit-read` / `rt-edit-sync` (live preview, greying), `rt-edit-accept` (validation, remembers `*rt-edit-recompute*`), `rt-edit-old-extra` (keeps the label's constant text), `rt-edit-tag` (rewrites via `ct-update-tag` on the tag's own layer, rollback via `rt-undo-update`, one undo group, `TAG_EDITED`). |
| `HvacRoom/src/rt_export.lsp` | Backward-compatible `ROOMTAG_DATA` XDATA parsing (`rt-parse-xdata`) and Excel CSV export with `=SUM(...)` totals (`rt-do-export`). |

## Commands

- `HVACROOM`: Opens `roomtag_dlg`, then loops in Point-Pick (`getpoint` + `_.-boundary`) or Select (`entsel` + `vla-get-Area`) mode. Supports `[Select/Pick/UPdate/Undo/Dialog] <Done>`. **Update mode** (`UPdate`, sticky until `New`): pick/select the room, then `rt-select-update-tag` (MTEXT with `ROOMTAG_DATA`; tags also carrying `FFSPRINKLER_DATA` are refused), then `rt-update-room-tag` rewrites it via `ct-update-tag` (position/height kept, layer = dialog MTEXT layer). Name kept when `*rt-upd-keep-name* = "1"` (counter unchanged), else `*rt-rtype*#*rt-num*` and the counter advances. The 1005 link is kept; walls nil (Wall Areas off or skipped) keeps the tag's existing walls block. Values come from `rt-calc-tag-values`, shared with `rt-place-room-tag`. One-step undo record `lastAction`: `("new" ent)` or `("update" ent oldText oldXdApp oldLayer numBefore renamed)`, restored by `rt-undo-update`.
- `HVACAPPEND` (also the dialog's **Append to Sprinkler Tags** button): select FireSprinkler tags; for each **Pick Rooms** sprinkler tag (`FFSPRINKLER_DATA` with no live 1005 link and no `ROOMTAG_DATA`; an FFAPPEND tag whose HVAC tag was erased qualifies again) a separate HVAC tag is placed **above** it (Bottom-Center at bbox top-centre plus half a text height; text height copied; dialog MTEXT layer). Room name, rtype and area come from the sprinkler tag as-is; CHW / pipe use the current dialog settings. The new tag's `ROOMTAG_DATA` item 8 is `(1005 . sprinklerTagHandle)`; re-running updates that linked tag in place (position kept). Sprinkler tags are never modified. FFAPPEND-made sprinkler tags are skipped (they already sit under an HVAC tag), and FFAPPEND in turn skips HVAC tags whose linked sprinkler tag still exists. Selecting an **HVAC tag** instead recalculates that tag itself with the last dialog CHW / pipe settings (`rt-read-self-info`): HVACAPPEND tags take name/area from their linked sprinkler tag while it exists (`source = "LINKED_TAG"`), else their own XDATA (`"OWN_XDATA"`, link kept); HVACROOM Pick tags use their own XDATA. Old in-place appended tags (both `ROOMTAG_DATA` and `FFSPRINKLER_DATA`) are skipped; clean them with FFUNAPPEND first. Every updated or refreshed tag goes through `ct-update-tag` (XDATA, then text, then layer = dialog MTEXT layer, `<Current>` = CLAYER); position and height are kept.
- `HVACEDIT` (confirmed with Andrew 2026-12-02): loop `rt-select-room-tag` -> `rt-edit-tag`; Enter ends. Editable: name, rtype, area, CHW flag, ton factor, GPM, pipe size. `*rt-edit-recompute*` ("1" default, remembered): GPM = `rt-calc-chw(area, ton, *rt-prec*)`, else typed. Pipe popup: 0 = Auto (`ct-pipe-size gpm *rt-pipe-min-idx* unit`), 1 = None, 2.. = fixed size; unit preselected from the stored size string. Label = `rt-format-label` with `*rt-prec*`, the old text's separator (`\P` or space) and its constant text. Layer, position, height, 1005 link and walls block kept. Manual edits are overwritten by HVACROOM Update / HVACAPPEND (no override marker, by decision). `*rt-edit-dlg-id*` is unloaded by `*error*`.
- `HVACROOMEXPORT`: Directly runs `rt-do-export` without opening the dialog (prompts to select tags or press Enter for all `ROOMTAG_DATA` MTEXT entities in drawing).
- `RTDEBUG`: Interactive debug logger control `[On/Off/Path/Clear/Status] <Status>`.

## Persistent Session Globals (`*rt-*`)

- Room & text: `*rt-counts*` (alist `(UPPER_TYPE . lastNum)`), `*rt-rtype*` (`"Cafe"`), `*rt-num*` (`1`), `*rt-extra*` (`""`), `*rt-height*` (`TEXTSIZE` or `250.0`), `*rt-upd-keep-name*` (`"1"` = Update keeps tag names).
- Area math: `*rt-preset*` (`"mm"`/`"cm"`/`"m"`/`"custom"`), `*rt-factor*` (`1e-6`), `*rt-factor-str*` (`"1e-6"`), `*rt-bias*` (`0.0`), `*rt-round-mode*` (`"nearest"`/`"up"`/`"down"`), `*rt-prec*` (`2`, range `0..6`).
- CHW & pipe: `*rt-chw-en*` (`"0"`/`"1"`), `*rt-ton-factor*` (`15.0` m²/ton), `*rt-pipe-en*` (`"0"`/`"1"`), `*rt-pipe-unit*` (`"mm"`/`"inch"`), `*rt-pipe-min-idx*` (`0..20`).
- Walls (HAP): `*rt-wall-en*` (`"0"`/`"1"`, default off), `*rt-wall-height*` (`3.0` m), `*rt-wall-min-edge*` (`0.30` m), `*rt-wall-height-str*` / `*rt-wall-min-str*` (typed text, shown on reopen), `*rt-north-ang*` (`(dwgFullName angle)` session fallback for North), `*rt-wall-osm*` (OSMODE saved while picking walls; running osnaps are off during the pick).
- CAD output: `*rt-multiline*`, `*rt-keepbndry*`, `*rt-fast-bndry*` (`"0"`/`"1"`), `*rt-mtext-layer*`, `*rt-bndry-layer*` (`"<Current>"` or local layer name).

## Calculation Pipeline & Formulas

1. **Final Area (m²)** (`ct-calc-area`, shared with FireSprinkler):
   - `scaled = rawArea * factor`
   - `biased = scaled + bias`
   - `areaM2 = round(biased, prec, roundMode)` using epsilon `1e-9` for `"up"` (`ceil`) and `"down"` (`floor`), half-away-from-zero for `"nearest"`.
2. **Chilled Water Flow (GPM)** (`rt-calc-chw`, when `*rt-chw-en* = "1"`):
   - `chwGpm = round((areaM2 / tonFactor) * 2.4, prec, "nearest")`
3. **Pipe Diameter Sizing** (`ct-pipe-size`, when `*rt-chw-en* = "1"` and `*rt-pipe-en* = "1"`):
   - Looks up the smallest entry in `*ct-pipe-table*` (`EDRC-STD-H-PD-001`, 21 entries from `2.0 gpm -> 15mm / 1/2"` up to `16745.0 gpm -> 750mm / 30"`, overflow `">750mm"` / `">30\""`) where `chwGpm <= maxGpm`, clamped below by `pipe_min_idx`.

## XDATA Schema (`ROOMTAG_DATA`)

Attached to each created `MTEXT` under `-3`:
- `0`: `(1000 . roomName)` — e.g. `"Cafe#1"`
- `1`: `(1000 . rtype)` — e.g. `"Cafe"`
- `2`: `(1040 . areaM2)` — final rounded area (float)
- `3`: `(1070 . chwEnInt)` — `1` or `0` (v1.1+)
- `4`: `(1040 . chwGpm)` — CHW GPM (v1.1+)
- `5`: `(1040 . tonFactor)` — Area Ton Factor (v1.1+)
- `6`: `(1070 . pipeEnInt)` — `1` or `0` (v2+)
- `7`: `(1000 . pipeSize)` — e.g. `"20mm"`, `"1\""`, or `""` (v2+)
- `8`: `(1005 . srcHandle)` — HVACAPPEND tags only: handle of the linked FireSprinkler tag (v3+)

- Walls block (v4+, only when wall areas were computed; after item 8 when present, otherwise after item 7): `(1000 . "WALLS")`, `(1040 . heightM)`, then 8 × `(1040 . areaM2)` in `N NE E SE S SW W NW` order. Read with `rt-xdata-walls` (searches for the marker from item 8 on, so a room type `"WALLS"` never matches). `rt-build-xdata-app` takes it as its last argument (`walls` = `(heightM aN … aNW)` or nil); HVACAPPEND update/refresh keeps the existing block (`rt-ent-walls`).

`rt-parse-xdata` gracefully reads legacy v1 (3-item) and v1.1 (6-item) tags and returns walls as row item 7.

## Wall Areas (HAP)

`rt-calc-room-walls` (HVACROOM Pick and Select, when `*rt-wall-en* = "1"`): vertices → made counter-clockwise (shoelace sign) → for edge p→q the outward normal is `(dy, -dx)` → bearing clockwise from North `b = northAng - angle(normal)` normalised to 0..360° → sector `fix((b + 22.5) / 45) mod 8`. Length (m) = edge length × `sqrt(*rt-factor*)`; edges `< *rt-wall-min-edge*` are dropped before picking. Area per sector = Σ selected lengths × `*rt-wall-height*`, rounded with `ct-round-val` (`*rt-prec*`, `*rt-round-mode*`), no bias. Dialog **Set North...** returns rc `4`; HVACROOM calls `rt-pick-north` and reopens the dialog. HVACROOMEXPORT adds `Wall Height (m)` + 8 sector columns with `=SUM` totals when any row has walls.

## Debug Log Events (`HvacRoom/logs/hvacroom_YYYYMMDD.jsonl`)

- `MODULE_LOAD`: `root_dir`, `ok`
- `RUN_START` / `RUN_END` / `ERROR`: lifecycle envelope (`clayer`, `textsize`, `insunits`, `outcome`, `placed_count`, `updated_count`, `undone_count`, `elapsed_ms`)
- `DIALOG_CLOSE`, `DIALOG_VALIDATION_FAIL`, `DIALOG_ERROR`
- `MODE_SWITCH`: `mode` (`"point"` / `"select"`), `update` (Update mode on/off); `BOUNDARY_DETECT` also has `update`
- `TAG_UPDATED`: `tag_handle`, `old_name`, `new_name`, `name_kept`, `num_before`, `num_after`, `old_area_m2`, `raw_area`, `factor`, `bias`, `round_mode`, `prec`, `area_m2`, `chw_en`, `ton_factor`, `chw_gpm`, `pipe_en`, `pipe_size`, `link_handle`, `wall_en` (walls re-measured), `walls_kept`, `layer`, `success`, `label`
- `BOUNDARY_DETECT`: `mode`, `success`, `raw_area`, `ent_handle`, `fast_bndry`
- `TAG_PLACED`: full calculation inputs + outputs (`raw_area`, `factor`, `bias`, `round_mode`, `prec`, `area_m2`, `chw_en`, `ton_factor`, `chw_gpm`, `pipe_en`, `pipe_unit`, `pipe_min_idx`, `pipe_size`, `num_before`, `num_after`, `mtext_handle`, `layer`, `label`)
- `TAG_UNDONE` / `UNDO_EMPTY`: `action` (`"placed"` / `"updated"`), `undone_handle`, `rtype`, `num_before`, `num_after` (`renamed` for updates; WARN with `success: false` when the tag couldn't be restored)
- `APPEND_ITEM`: `src_handle`, `rt_handle`, `room_name`, `area_m2`, `chw_en`, `ton_factor`, `chw_gpm`, `pipe_en`, `pipe_size`, `action` (`"created"` / `"updated"` / `"refreshed"` / `"skipped"`; skipped non-sources log only `src_handle`, `source: "NONE"`, `action`)
- `APPEND_COMPLETE`: `selected_count`, `created`, `updated`, `refreshed`, `skipped`, `chw_en`, `pipe_en`
- `NORTH_SET`: `p1`, `p2` (WCS XY), `angle_deg`
- `WALLS_CALC`: `ent_handle`, `edge_count`, `eligible_count`, `exterior_count`, `exterior_len_m`, `height_m`, `min_edge_m`, `north_deg`, `len_factor`, `areas` (`{"N": …, …, "NW": …}`); WARN with `reason` `not_polyline` / `no_north` / `no_eligible_edges` when skipped
- `TAG_PLACED` also has `wall_en`; `DIALOG_CLOSE` has `wall_en`, `wall_height`, `wall_min_edge`; `EXPORT_COMPLETE` has `has_walls`
- `EXPORT_COMPLETE` / `EXPORT_EMPTY` / `EXPORT_CANCELLED` / `EXPORT_ERROR`

## Invariants to Check When Debugging

- On `TAG_PLACED`: `mtext_handle` is non-null; `area_m2` matches `ct-calc-area`; when `chw_en` is `true`, `chw_gpm` matches `round((area_m2 / ton_factor) * 2.4, prec)` and `ton_factor > 0`; `num_after == num_before + 1`.
- On `TAG_UNDONE` with `action` `placed`: `num_after == num_before - 1` (when `num_before > 0`); with `updated`: `num_after == num_before - 1` if `renamed`, else equal.
- On `TAG_UPDATED` (success): `area_m2` matches `ct-calc-area`; if `name_kept` then `new_name == old_name` and `num_after == num_before`, else `num_after == num_before + 1`.
- On `WALLS_CALC`: `exterior_count <= eligible_count <= edge_count`; Σ `areas` ≈ `exterior_len_m * height_m`.
- On `EXPORT_COMPLETE`: `parsed_rows + skipped_rows == entity_count` and `total_area >= 0`.
- On `APPEND_ITEM` with `action` `created`/`updated`: `rt_handle` non-null and `!= src_handle` (with `refreshed`: `rt_handle == src_handle`); CHW/pipe match the formulas above. On `APPEND_COMPLETE`: `created + updated + refreshed + skipped == selected_count`.
- Every `RUN_START` has a matching `RUN_END` or `ERROR` with the same `run_id`.
