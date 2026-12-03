---
name: fire-sprinkler
description: Technical documentation and debugging reference for the ZWCAD FireSprinkler AutoLISP tool (FFSPRINKLER, FFAPPEND, FFEXPORT, FFDEBUG, and the stand-alone FFUNAPPEND cleanup). Use when modifying, troubleshooting, or auditing NFPA 13 sprinkler calculations, FFSPRINKLER_DATA XDATA, ROOMTAG_DATA cross-compatibility, or FireSprinkler JSONL debug logs.
---

# FireSprinkler (ZWCAD AutoLISP Tool — NFPA 13)

Modal-dialog room area tagger (Xref-compatible) that calculates required fire-fighting sprinklers per room using NFPA 13 hazard coverage presets, sizes the feed pipe from the NFPA 13 steel pipe schedule, places separate linked sprinkler tags under existing `HvacRoom`/`MTEXT` area tags (FFAPPEND), exports Excel-compatible CSV schedules, and writes structured JSONL debug logs.

## Module Architecture (`FireSprinkler/`)

All symbols use the isolated `ff-` / `*ff-*` namespace so `FireSprinkler` coexists cleanly with `HvacRoom` and other tools.

| File | Responsibility |
| --- | --- |
| `FireSprinkler/FireSprinkler.lsp` | Entry point, root-directory resolver (`ff-resolve-root-dir`), module loader (`ff-load-modules`, which loads `common/` first via `ff-load-common`), tag placement helper (`ff-place-room-tag`), and commands `FFSPRINKLER`, `FFAPPEND`, `FFEXPORT`, `FFDEBUG`. |
| `common/ct_*.lsp` (shared) | Loaded before `src/`. Used here: validators/rounding/area (`ct-valid-number-p`, `ct-valid-uint-p`, `ct-round-val`, `ct-calc-area`), layers/boundary/preview (`ct-get-local-layers`, `ct-resolve-layer`, `ct-get-area-at`, `ct-get-area-from-ent`, `ct-show-preview`, `ct-clear-preview`), dialog helpers (`ct-dlg-*`), CSV/sort (`ct-csv-escape`, `ct-compare-room-rows`). See the `common-runtime` skill. |
| `FireSprinkler/src/ff_log.lsp` | Thin wrapper over the shared logger `common/ct_log.lsp`: registers `"FireSprinkler"` (`ct-log-register`) and maps `ff-log-begin/event/end/error/bool/handle/debug-cmd` to the `ct-log-*` functions. Writes `FireSprinkler/logs/firesprinkler_YYYYMMDD.jsonl` (fallback `TEMPPREFIX`). |
| `FireSprinkler/src/ff_state.lsp` | Persistent session defaults (`*ff-*`) and per-room-type counters `ff-get-count` / `ff-set-count` (wrappers binding `*ff-counts*` to `ct-get-count` / `ct-set-count`). |
| `FireSprinkler/src/ff_math.lsp` | NFPA 13 ceiling sprinkler count (`ff-calc-sprinklers`), steel pipe schedule (`*ff-pipe-tables*`, `ff-pipe-schedule`, `ff-calc-pipe-size`, `ff-pipe-over-p`), label formatter (`ff-format-label`, adds `Pipe: ϕ <size>` when non-empty; MTEXT uses `\U+03D5`, the DCL preview `phi `), and text-fallback area parser (`ff-extract-area-from-text`). |
| `FireSprinkler/src/ff_cad.lsp` | XDATA builder (`ff-build-xdata-app`), `MTEXT` creation (`ff-create-room-mtext`), source-tag reader (`ff-read-tag-area-info`), self-refresh reader (`ff-read-self-info`), `PIPE_OVER_SCHEDULE` logging (`ff-log-pipe-over`), and batch append (`ff-append-sprinklers-to-selection`, which uses the shared `ct-replace-xdata-app`, `ct-linked-tag-map`, `ct-point-next-to-tag`, `ct-undo-begin/end`). |
| `FireSprinkler/src/ff_dialog.dcl` | Static modal dialog layout (`ffsprinkler_dlg`). |
| `FireSprinkler/src/ff_dialog.lsp` | Dialog initialization, hazard preset sync, live preview, validation (`ff-dlg-validate-and-save`), and `ff-show-dialog` (returns `1`=Pick, `2`=Export, `3`=Append, `0`=Cancel). |
| `FireSprinkler/src/ff_export.lsp` | `FFSPRINKLER_DATA` XDATA parsing (`ff-parse-xdata`) and Excel CSV export with `=SUM(...)` totals (`ff-do-export`). |

## Commands

- `FFSPRINKLER`: Opens `ffsprinkler_dlg`, then loops in Point-Pick or Select mode (`[Select/Pick/Undo/Dialog] <Done>`), or branches to Export / Append.
- `FFAPPEND`: Selects existing `HvacRoom` / area `MTEXT` tags and, for each, creates a **separate** sprinkler MTEXT just below it (Top-Center at bbox centre, half a text height below; text height copied from the source tag; dialog MTEXT layer). The source tag is never modified. The new tag's `FFSPRINKLER_DATA` stores the source handle (1005); re-running updates that linked tag's text and XDATA in place (position kept) instead of creating a duplicate. Selecting a **sprinkler tag** instead recalculates that tag itself with the last dialog settings (`ff-read-self-info`): FFAPPEND tags take name/area from their linked HVAC tag while it exists (`source = "LINKED_TAG"`), else from their own XDATA (`"OWN_XDATA"`, link kept); FFSPRINKLER Pick Rooms tags use their own XDATA. Every updated or refreshed tag goes through `ct-update-tag` (XDATA, then text, then layer = dialog MTEXT layer, `<Current>` = CLAYER); position and height are kept.
- `FFEXPORT`: Directly exports selected (or all) `FFSPRINKLER_DATA` tags to `FireSprinklers.csv`.
- `FFDEBUG`: Interactive debug logger control `[On/Off/Path/Clear/Status] <Status>`.
- `FFUNAPPEND` (`FireSprinkler/FFUnappend.lsp`, loaded separately, not by the entry file): whole-drawing cleanup of old in-place appended tags. For every MTEXT with `ROOMTAG_DATA`, strips `Sprinklers: <N>` and its separator (`\P` or spaces) and drops `FFSPRINKLER_DATA`, keeping `ROOMTAG_DATA`; tags without `ROOMTAG_DATA` are never touched. One undo mark. Kept on purpose because the FFAPPEND batch (`ff_cad.lsp`) skips such tags and HvacRoom's `rt-select-room-tag` (tag Update, `HVACEDIT`) refuses them, both telling the user to run it. Deliberate exceptions to the tool conventions: self-contained (no `common/`; its helpers use their own `ffu-` prefix), and no log run, so its `*error*` only ends the undo mark.

## NFPA 13 Coverage Presets & Formula

| Hazard Class | `*ff-hazard*` | Coverage Area (`*ff-cov-area*`) |
| --- | --- | --- |
| Light Hazard | `"Light"` | `18.6 m²` (200 ft²) |
| Ordinary Hazard | `"Ordinary"` | `12.1 m²` (130 ft²) |
| Extra Hazard | `"Extra"` | `9.3 m²` (100 ft²) |
| Custom | `"Custom"` | Any user-specified float `> 0` |

1. **Final Area (m²)** (`ct-calc-area`, shared with HvacRoom): `round(rawArea * factor + bias, prec, roundMode)`.
2. **Sprinkler Count** (`ff-calc-sprinklers`):
   - If `areaM2 <= 0` or `covArea <= 0` → returns `0`.
   - Otherwise → `max(1, ceil((areaM2 / covArea) - 1e-9))` (always integer ≥ 1, rounded UP).

## NFPA 13 Pipe Schedule (steel) — `*ff-pipe-tables*`

Max sprinklers per size; first row with `count <= max` wins, above the last row → `">" + largest size` plus a `PIPE_OVER_SCHEDULE` WARN. Inch labels `1"`, `1-1/4"`, `1-1/2"`, `2"`, `2-1/2"`, `3"`, `3-1/2"`, `4"`, `5"`, `6"`; mm labels `25mm`, `32mm`, `40mm`, `50mm`, `65mm`, `80mm`, `90mm`, `100mm`, `125mm`, `150mm`.

| Schedule | 1" | 1-1/4" | 1-1/2" | 2" | 2-1/2" | 3" | 3-1/2" | 4" | 5" | 6" |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Light | 2 | 3 | 5 | 10 | 30 | 60 | 100 | — | — | — |
| Ordinary | 2 | 3 | 5 | 10 | 20 | 40 | 65 | 100 | 160 | 275 |
| Extra | 1 | 2 | 5 | 8 | 15 | 27 | 40 | 55 | 90 | 150 |

`Custom` hazard is sized with `*ff-custom-sched*` (dialog popup `custom_sched`, enabled only for Custom). Unit: `*ff-pipe-unit*` (`"inch"`/`"mm"`, radios `pu_inch`/`pu_mm`). Extra Hazard sizes are preliminary (NFPA 13 permits the pipe schedule for EH only on existing systems).

## XDATA Schema (`FFSPRINKLER_DATA`) & Cross-Tool Compatibility

Attached under `-3`:
- `0`: `(1000 . roomName)` — e.g. `"Office#1"`
- `1`: `(1000 . rtype)` — e.g. `"Office"`
- `2`: `(1040 . areaM2)` — final area in m² (float)
- `3`: `(1000 . hazardLabel)` — `"Light"`, `"Ordinary"`, `"Extra"`, or `"Custom"`
- `4`: `(1040 . covArea)` — coverage area per sprinkler in m² (float)
- `5`: `(1070 . sprCount)` — integer sprinkler count
- `6`: `(1000 . pipeSched)` — `"Light"`, `"Ordinary"` or `"Extra"` (v3+)
- `7`: `(1000 . pipeSize)` — e.g. `"1-1/2\""`, `"40mm"`, `">3-1/2\""` (v3+)
- `8`: `(1000 . pipeUnit)` — `"inch"` or `"mm"` (v3+)
- `9`: `(1005 . srcHandle)` — FFAPPEND tags only: handle of the linked source room tag (v3+)

Pre-v3 tags carry items 0-5; `ff-parse-xdata` returns `""` for their pipe size.

In `FFAPPEND`, `ff-read-tag-area-info` resolves the source room in priority order:
1. `ROOMTAG_DATA` XDATA from `HvacRoom` (`source = "ROOMTAG_DATA"`); old in-place tags carrying both `ROOMTAG_DATA` and `FFSPRINKLER_DATA` are skipped (run FFUNAPPEND first)
2. MTEXT with `FFSPRINKLER_DATA` but no `ROOMTAG_DATA` is a sprinkler tag → not a source; it is refreshed itself via `ff-read-self-info`
3. Text fallback parsing `"Area: <num>"` (`source = "TEXT_FALLBACK"`)

HVAC tags placed by `HVACAPPEND` (`ROOMTAG_DATA` with a 1005 link to a sprinkler tag that still exists) are also skipped, so FFAPPEND and HVACAPPEND never chain. Pick Rooms tags (no 1005) are the sources for `HVACAPPEND`.

`ct-replace-xdata-app` preserves all non-`FFSPRINKLER_DATA` XDATA apps on the entity.

## Debug Log Events (`FireSprinkler/logs/firesprinkler_YYYYMMDD.jsonl`)

- `MODULE_LOAD`, `RUN_START`, `RUN_END`, `ERROR`
- `DIALOG_CLOSE`, `DIALOG_VALIDATION_FAIL`, `DIALOG_ERROR`
- `MODE_SWITCH`, `BOUNDARY_DETECT`
- `TAG_PLACED`: `room_name`, `rtype`, `num_before`, `num_after`, `raw_area`, `factor`, `bias`, `round_mode`, `prec`, `area_m2`, `hazard`, `cov_area`, `sprinklers`, `pipe_schedule`, `pipe_unit`, `pipe_size`, `layer`, `mtext_handle`, `label`
- `TAG_UNDONE`, `UNDO_EMPTY`
- `APPEND_ITEM`: `src_handle`, `ff_handle`, `room_name`, `source`, `area_m2`, `cov_area`, `sprinklers`, `schedule`, `pipe_size`, `action` (`"created"` / `"updated"` / `"refreshed"` / `"skipped"`)
- `APPEND_COMPLETE`: `selected_count`, `created`, `updated`, `refreshed`, `skipped`, `hazard`, `cov_area`, `pipe_schedule`, `pipe_unit`
- `PIPE_OVER_SCHEDULE` (WARN): `room_name`, `sprinklers`, `schedule`, `pipe_size`
- `EXPORT_COMPLETE` / `EXPORT_EMPTY` / `EXPORT_CANCELLED` / `EXPORT_ERROR`

## Invariants to Check When Debugging

- On `TAG_PLACED`: `mtext_handle` is non-null; `area_m2` matches `ct-calc-area`; `sprinklers == max(1, ceil(area_m2 / cov_area - 1e-9))` for `area_m2 > 0`; `num_after == num_before + 1`.
- On `TAG_PLACED` / `APPEND_ITEM`: `pipe_size` matches the schedule table for `sprinklers`.
- On `APPEND_ITEM` with `action` `created`/`updated`: `ff_handle` non-null and `!= src_handle`. With `refreshed`: `ff_handle == src_handle` (the selected tag itself). In all three: `sprinklers` matches `ff-calc-sprinklers(area_m2, cov_area)`.
- On `APPEND_COMPLETE`: `created + updated + refreshed + skipped == selected_count`.
- On `EXPORT_COMPLETE`: `parsed_rows + skipped_rows == entity_count` and `total_sprinklers >= parsed_rows` (if all areas > 0).
- Every `RUN_START` has a matching `RUN_END` or `ERROR` with the same `run_id`.
