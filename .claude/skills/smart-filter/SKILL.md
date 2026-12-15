---
name: smart-filter
description: Technical documentation and debugging reference for the ZWCAD SmartFilter AutoLISP tool (SF, SMARTFILTER, SSA, SSASET, SFDEBUG). Use when modifying, troubleshooting, or auditing Revit-style object-type and layer selection filtering, SSA select similar in an area (window / crossing / closed-polyline boundary, SSASET match settings), dynamic DCL generation, or SmartFilter JSONL debug logs.
---

# SmartFilter (ZWCAD AutoLISP Tool)

Revit-style interactive selection filter for ZWCAD. Narrows a pickfirst (`_I`) or prompted selection set by DXF object type — and optionally by layer under each object type — using a dynamically generated multi-column DCL checkbox dialog, preserving grips via `sssetfirst`, and writing structured JSONL debug logs.

## Module Architecture (`SmartFilter/`)

All symbols use the isolated `sf-` / `*sf-*` namespace.

| File | Responsibility |
| --- | --- |
| `SmartFilter/SmartFilter.lsp` | Entry point, root-directory resolver (`sf-resolve-root-dir`), module loader (`sf-load-modules`, which loads `common/` first via `sf-load-common`), core runner (`sf-run`), SSA runners (`sf-ssa-run`, `sf-ssa-settings-run`), and commands `SF`, `SMARTFILTER`, `SSA`, `SSASET`, `SFDEBUG`. |
| `SmartFilter/src/sf_log.lsp` | Thin wrapper over the shared logger `common/ct_log.lsp`: registers `"SmartFilter"` (`ct-log-register`) and maps `sf-log-begin/event/end/error/bool/handle/debug-cmd` to the `ct-log-*` functions. Writes `SmartFilter/logs/smartfilter_YYYYMMDD.jsonl` (fallback `TEMPPREFIX`). |
| `SmartFilter/src/sf_types.lsp` | DXF entity classification (`sf-entity-type-label`), cached Xref vs Block Reference detection (`sf-is-xref-block` checking `tblsearch "BLOCK"` group 70 bit 4), 3D Polyline / Polygon Mesh / Polyface Mesh classification via `POLYLINE` group 70 bits `8`/`16`/`64`, and alphabetical sorting (`sf-sort-groups`). |
| `SmartFilter/src/sf_collect.lsp` | O(N) grouping by object type and per-type layer (`sf-group-selection`), filtered selection set builder (`sf-build-selection`), and command-line summary formatter (`sf-format-summary`). |
| `SmartFilter/src/sf_dialog.lsp` | Dynamic temporary `.dcl` generator (`sf-write-temp-dcl`), DCL string escaping (shared `ct-dcl-escape`, doubling `&` → `&&`), balanced multi-column layout (`maxPerCol` = 14 compact / 17 by-layer), parent/child checkbox synchronization, Check All / Check None / Invert actions, and modal loop (`sf-show-dialog`, return code `2` rebuilds dialog when toggling layer mode). |
| `SmartFilter/src/sf_similar.lsp` | SSA: match settings (`sf-ssa-get-match` / `sf-ssa-set-match`, env `SF_SSA_MATCH` = five `0`/`1` flags in `*sf-ssa-props*` order type, layer, color, ltype, lweight; default `"11000"`; invalid or all-zero falls back to the default), match key (`sf-ssa-key`: type label from `sf-entity-type-label` plus the upper-case effective block name for INSERTs, upper layer, (ACI or 256, 420), upper linetype or BYLAYER, 370 or -1), `sf-ssa-ref-keys`, `sf-ssa-filter`, area prompt (`sf-ssa-get-area`), boundary vertices (`sf-ssa-boundary-pts`: closed LWPOLYLINE via `ct-pline-pts` or 2D POLYLINE, bulges as chords, last = first counts as closed), `sf-ssa-select-in-boundary` (`ssget "_WP"` after `ZOOM _W` to the boundary's DCS box + 5 % (works in a rotated UCS / twisted view), then `vla-ZoomPrevious`; spline frame vertices (VERTEX flag 16) are skipped; `*sf-ssa-zoomed*` lets `*error*` zoom back via `sf-ssa-unzoom`; the boundary itself is removed), and the SSASET dialog `sf-ssa-settings-dialog` (`src/sf_ssa.dcl`, refuses OK with nothing ticked). |

## Commands

- `SF` / `SMARTFILTER`: Checks `(ssget "_I")` first; if empty, prompts `(ssget)`. Opens dynamic checkbox dialog, applies filtered selection via `(sssetfirst nil filteredSS)` on OK, or restores original pickfirst selection on Cancel.
- `SSA`: references from `(ssget "_I")` or a prompt, then pickfirst is cleared; area prompt `Select area or [Boundary/Polygon] <select objects>:` (getpoint + getcorner: window when the second point is right of the first in DCS, else crossing; `Boundary` = closed polyline, fully inside, a missed click (ERRNO 7) asks again; `Polygon` = `sf-ssa-pick-polygon` (clicked corners, `Undo`; at 3+ corners Enter / `Close` / a click within PICKBOX of the first corner closes it; `sf-ssa-draw-polygon` redraws the grdraw edges plus a highlighted closing edge each step, cleared with `redraw`; UCS -> WCS) then the same fully-inside `sf-ssa-select-in-boundary` with `bnd` nil; Enter = `(ssget)`). Enter at the corner or boundary prompt ends as `cancelled`; Esc gives pre-selected references their grips back. Keeps the area objects whose key equals any reference key and grips them with `sssetfirst`.
- `SSASET`: match settings dialog; saved with `setenv`.
- `SFDEBUG`: Interactive debug logger control `[On/Off/Path/Clear/Status] <Status>`.

## Core Data Structures

- **Grouped Selection** (`sf-group-selection` output): `(sortedGroups totalCount)`
  - Each group: `(typeLabel typeCount layerGroups)`
  - Each layer group: `(layerName layerCount entList)` (missing/empty DXF group 8 defaults to `"0"`)
- **Checked Flags** (`*sf-dlg-layer-flags*` and `sf-show-dialog` return value):
  - Parallel list of lists of `"1"` / `"0"` strings aligned 1:1 with `groups` and each group's `layerGroups`.
- **Session State**:
  - `*sf-by-layer*`: `"0"` (Object Types only) or `"1"` (Break down by Layer), remembered across runs.
  - `*sf-temp-dcl*`: Tracks temporary `.dcl` path; always deleted by `sf-cleanup-temp-dcl` (via `ct-delete-temp-file`) on normal close and in `*error*`.

## Debug Log Events (`SmartFilter/logs/smartfilter_YYYYMMDD.jsonl`)

- `MODULE_LOAD`: `root_dir`, `ok`
- `RUN_START` / `RUN_END` / `ERROR`: lifecycle envelope (`pickfirst`, `by_layer`, `outcome`, `total_count`, `selected_count`, `elapsed_ms`)
- `SELECTION_INPUT`: `source` (`"pickfirst"` / `"prompt"`), `total_count`
- `GROUPS_BUILT`: `total_count`, `sum_group_counts`, `sum_layer_counts`, `type_count`, `layer_bucket_count`
- `DIALOG_MODE_TOGGLE`: `by_layer`
- `DIALOG_CLOSE`: `rc` (`1`=ok, `0`=cancel), `outcome`, `by_layer`
- `DIALOG_ERROR`: `reason` (`temp_dcl_write_failed` / `load_dialog_failed` / `new_dialog_failed`), `path`
- `FILTER_APPLIED`: `total_count`, `selected_count`, `by_layer`, `pickfirst_sysvar`, `summary`
- `FILTER_CANCELLED`: `restored_pickfirst`, `original_count`
- SSA runs (`cmd` `SSA`, RUN_START data adds `match`): `SSA_REFS` (`source`, `ref_count`, `key_count`), `SSA_AREA` (`mode` window / crossing / boundary / polygon / select / cancelled, `boundary` handle or "", `area_count`), `SSA_APPLIED` (`match`, `area_count`, `selected_count`); outcomes `applied` / `no_reference` / `empty_area` / `cancelled`
- SSASET runs: `SSA_SETTINGS` (`match_before`, `match_after`); outcomes `saved` / `cancelled`

## Invariants to Check When Debugging

- On `GROUPS_BUILT`: `sum_group_counts == total_count` and `sum_layer_counts == total_count` (a mismatch indicates entities with `nil` `entget` or broken bucketing).
- On `FILTER_APPLIED`: `0 <= selected_count <= total_count`; if `selected_count > 0` and `pickfirst_sysvar == 0`, grips will not stay active (user environment warning).
- No `DIALOG_ERROR` events (indicates temp directory permission failure or malformed DCL escaping).
- On `SSA_APPLIED`: `0 <= selected_count <= area_count`, and `key_count <= ref_count` on `SSA_REFS`.
- Every `RUN_START` has a matching `RUN_END` or `ERROR` with the same `run_id`.
