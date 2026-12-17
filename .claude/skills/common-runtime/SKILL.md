---
name: common-runtime
description: The shared ct- runtime in common/ that every CadCustomTools ZWCAD tool loads (ct_boot loader, ct_log JSONL logger registry, ct_math area/rounding, ct_cad layers/boundary/preview, ct_dialog DCL helpers, ct_export CSV/sort, ct_pipe EDRC CHW pipe table, ct_rtypes room-type list, ct_bndry tag <-> boundary links, ct_room Rooms V2 room data and tag views). Use when changing anything in common/, when a tool's code looks like it duplicates another tool's, when adding logging to a tool, or when a tool fails to load with a "common/" or "Missing shared module" error.
---

# Shared runtime (`common/`, `ct-` namespace)

Every tool's entry file loads `common/` before its own `src/` modules. One fix in `common/` reaches every tool. Tools therefore can't be installed on their own: the `CadCustomTools` root folder must be on the ZWCAD Support File Search Path.

## Load order

1. `<Tool>/<Tool>.lsp` → `<pfx>-resolve-root-dir` sets `*<pfx>-root-dir*` (the tool folder).
2. `<pfx>-load-common` → `<pfx>-resolve-common-dir` tries `<toolDir>/../common/ct_boot.lsp`, then `(findfile "common/ct_boot.lsp")`. It loads `ct_boot.lsp`, then calls `(ct-load-common dir)`.
3. `ct-load-common` loads `*ct-modules*` in order: `ct_log`, `ct_math`, `ct_cad`, `ct_dialog`, `ct_export`, `ct_pipe`, `ct_rtypes`, `ct_bndry`, `ct_room`. It sets `*ct-root-dir*` and `*ct-loaded*`.
4. The tool's `src/` modules load only if step 3 succeeded (`(foreach m (if ok modules nil) ...)`); `<pfx>_log.lsp` comes first.
5. A `MODULE_LOAD` event records `root_dir`, `common_dir` and `ok`.

Loading a second tool loads `common/` again. That's harmless: it only redefines the same functions, and the state (`*ct-log-reg*`) is kept. After editing `common/`, Andrew must reload every tool he has loaded, or `APPLOAD` one tool, since any entry file reloads all of `common/`.

## Modules

| File | Functions |
| --- | --- |
| `ct_boot.lsp` | `*ct-modules*`, `ct-load-common` |
| `ct_log.lsp` | Registry: `ct-log-register`, `ct-log-get`, `ct-log-put`, `ct-log-enabled-p`. Lifecycle: `ct-log-begin`, `ct-log-event`, `ct-log-end`, `ct-log-error`, `ct-log-reactor-event`, `ct-log-debug-cmd`. Values: `ct-log-bool`, `ct-log-handle`, `ct-log-now`. JSON: `ct-log-json-escape`, `ct-log-real->json` (DIMZIN-safe), `ct-log-json-val`, `ct-log-json-obj`. Files: `ct-log-dir`, `ct-log-file-path`, `ct-log-write-line`, `ct-log-write-envelope`, `ct-log-emit`, `ct-log-elapsed`. |
| `ct_math.lsp` | `ct-valid-number-p` (decimals and exponents), `ct-valid-uint-p`, `ct-floor`, `ct-ceil`, `ct-round-val` (`"nearest"`/`"up"`/`"down"`, epsilon 1e-9), `ct-calc-area` (`round(raw * factor + bias, prec, mode)`), `ct-num-str` (number as text, 8 decimals, trailing zeros trimmed) |
| `ct_cad.lsp` | `ct-get-local-layers` (no Xref `\|` layers, plus `"<Current>"`), `ct-resolve-layer`, `ct-get-area-at` (`_.-boundary`), `ct-get-area-from-ent` (`vla-get-Area`), `ct-show-preview`, `ct-clear-preview`; tag MTEXT: `ct-create-tag-mtext` (entmake MTEXT with an XDATA app, regapps it), `ct-replace-xdata-app` (swap one app's XDATA, keep the rest), `ct-update-tag` (rewrite a tag in place: XDATA, text, layer; `<Current>` = CLAYER), `ct-tag-raw-text` (raw DXF 3/1 MTEXT contents with format codes such as `\U+03D5` kept; `vla-get-TextString` returns them decoded in ZWCAD), `ct-point-next-to-tag` (UCS point `"below"`/`"above"` a tag's bounding box, half a text height away); batch undo: `ct-undo-begin` / `ct-undo-end` (own flag `*ct-undo-open*`; begin closes a stale open group first, so a tool's `*error*` can call `ct-undo-end` safely); nested commands (the `Cmd` keyword of long prompt loops): `ct-cmd-pause (cmdName)` (starts a command and `(command pause)` while CMDACTIVE bit 1, CMDECHO 1 meanwhile; Esc is caught with `vl-catch-all-apply` and cancels only that command; T = ended normally), `ct-lisp-cmd-p (name)` (`C:name` is defined), `ct-run-nested (toolName)` (`Command to run <back>:` loop until Enter/Esc; refuses LISP commands (prefixes `_ . -` stripped), `*ct-nested-refused*` (undo and document switches, outcome `refused`) and names with other than letters, digits, `- _ .`; logs `NESTED_CMD` through `ct-log-event toolName`; returns the count run) |
| `ct_dialog.lsp` | `ct-dlg-list-index`, `ct-dlg-fill-list`, `ct-dlg-get-round-mode`, `ct-dlg-get-preset`, `ct-dcl-escape` (`&` → `&&`), `ct-delete-temp-file` (always returns nil) |
| `ct_export.lsp` | `ct-csv-escape` (RFC-4180), `ct-csv-sep` (`;` when a header line has `;` and no `,`), `ct-csv-split (line sep)` (quoted fields, `""` = literal quote; used by DwgClean and `ct-rtypes-split`), `ct-room-sort-key`, `ct-compare-room-rows` (`Cafe#2` < `Cafe#10`), `ct-col-letter` (0 -> `A`), `ct-str-last-pos` (last match of a substring) |
| `ct_rtypes.lsp` | Room-type list from `common/room_types.csv` (`Type,Category`, 34 rows, edited by Andrew in Excel, read on every dialog open; the header row is the row whose 2nd column is `Category`; blank and `#` lines are skipped): `ct-rtypes-path`, `ct-rtypes-split`, `ct-rtypes-load`, `ct-rtype-row`, `ct-rtype-category`, `ct-rtype-allowed-p`, `ct-dlg-rtype-fill (key current rows)`, `ct-dlg-rtype-get (key vals)` |
| `ct_bndry.lsp` | Tag <-> boundary links. The tag carries XDATA app `TAGBNDRY_DATA` = `(1005 . boundaryHandle)`; the boundary carries `BNDRYTAGS_DATA` = one `(1005 . tagHandle)` per linked tag; a link counts only when both sides agree. XDATA / handles: `ct-xdata-items`, `ct-bndry-handle`, `ct-bndry-live-enames`, `ct-bndry-points-to-p`. Links: `ct-bndry-tags`, `ct-tag-bndry`, `ct-bndry-put-tags`, `ct-bndry-link`, `ct-bndry-unlink`. `ct-bndry-link` writes the tag and the new boundary before dropping the old one, and points the tag back at its old boundary if a write fails. Pick: `ct-pt-in-poly-p`, `ct-pline-pts` (WCS, OCS-safe), `ct-bndry-space` ("Model" unless paper space itself is active), `ct-bndry-area-bbox`, `ct-bndry-same-extents-p` (bbox sides within 0.5%), `ct-bndry-same-outline-p` (area within 2%, extents within 0.5%); `ct-get-area-at` returns nil for a zero-area (self-crossing) -boundary result, `ct-bndry-matching-at` (bbox pre-filter, no point-in-polygon), `ct-bndry-detect-at` (always runs -boundary, so a room inside another room gets its own outline; with reuse, a linked boundary at the click with the same outline replaces the fresh one), `ct-bndry-clear-preview` (a kept -boundary polyline is marked made: `(1070 . 1)` first in `BNDRYTAGS_DATA`, `ct-bndry-mark-made` / `ct-bndry-made-p`). Update / undo: `ct-bndry-replace` (all or nothing; the old boundary is erased only when every tag moved and the tools made it, a user's Select-mode outline is kept), `ct-bndry-drop-if-orphan`. New-tag guards: `ct-bndry-locked-p`, `ct-bndry-link-new` (links and logs `BNDRY_LINK`). Rooms V2 additions: `ct-bndry-room-p` (boundary carries `ROOM_DATA`); a room outline is kept with no tags, so `ct-bndry-matching-at` also searches `ROOM_DATA` boundaries (no linked tag needed), `ct-bndry-clear-preview` keeps a made boundary that has `ROOM_DATA`, and `ct-bndry-drop-if-orphan` never erases one with `ROOM_DATA`. |
| `ct_room.lsp` | Rooms V2 room data and tag views (format documented in the file header and the `rooms` skill). A room is a boundary carrying XDATA `ROOM_DATA`; a view is an MTEXT carrying `ROOMVIEW_DATA`. Room data: `ct-room-parse` (items -> alist, nil when malformed), `ct-room-xdata` (alist -> app list), `ct-room-get` / `ct-room-put`, `ct-room-floor` (`""` when unassigned), `ct-room-full-name` (`GF-Office#5`), `ct-room-p`, `ct-room-data`, `ct-room-write`, `ct-room-strip`, `ct-room-name`, `ct-room-all (allSpaces)`, `ct-room-id` (`""` when none), `ct-room-synced-p`, `ct-room-new-id` (GUID via Scriptlet.TypeLib), ROOMSSYNC state (ldata `CT_ROOMS` `"sync"`): `ct-sync-state`, `ct-sync-master-path` (relative to this DWG first, then absolute), `ct-sync-stale` (master path when the master's file time differs from the one recorded at the last sync, else nil; ChwNet and ROOMSCHECK warn), path helpers `ct-sync-path-parts`, `ct-sync-root-n` (2 for UNC), `ct-sync-rel-path`, `ct-sync-join` (nil above the root), `ct-room-hvac-gpm (ent)` (room boundary or view -> CHW GPM, 0.0 when no HVAC section / CHW off, nil when not a room). `ROOM_DATA` version 3 adds the floor after the type; version 4 adds the room `id` and the `synced` flag after the area (versions 2 and 3 still read). `ct-room-write` keeps the boundary's ID / synced flag when the data has no such key and assigns a new ID for `"id" ""`. Views: `ct-view-parse`, `ct-view-xdata (vtype multiline extra showArea showFloor)`, `ct-view-data`, `ct-view-type`, `ct-room-of` (boundary or view -> room boundary, via `ct-tag-bndry`), `ct-room-views`, `ct-room-view (b type)`, `ct-room-old-tags`. Globals `*ct-room-app*`, `*ct-view-app*`, `*ct-view-types*`. Read by Rooms now; ChwNet and FloorModel switch to it in phase 3. |
| `ct_pipe.lsp` | `*ct-pipe-table*` (EDRC-STD-H-PD-001, `(maxGpm mm inch)` x21), `ct-pipe-size-labels (unit)`, `ct-pipe-index (gpm minIdx)` (nil = over 16745 gpm), `ct-pipe-label (idx unit)` (nil -> `">750mm"`/`">30\""`), `ct-pipe-size (gpm minIdx unit)`. Used by Rooms and ChwNet so both size alike. |

## Logger registry

`(ct-log-register tool prefix stem defaultCmd rootDir)` creates the tool's state once and keeps it across reloads (only the static fields are refreshed):

| Field | Meaning |
| --- | --- |
| `enabled` | on/off (`<PFX>DEBUG On/Off`) |
| `run-id`, `seq`, `run-ms`, `cmd` | current command run |
| `run-counter`, `event-total` | session counters |
| `reactor-seq` | sequence of the background reactor stream |
| `prefix`, `stem`, `default-cmd`, `root-dir` | static |

`run_id` formats: `<prefix>-YYYYMMDD-HHMMSS-<n>` for command runs, `<prefix>-init-YYYYMMDD` for events before the first run (module load), and `<prefix>-reactor-YYYYMMDD` for `ct-log-reactor-event`.

Each tool's `src/<pfx>_log.lsp` is a ~25-line wrapper. It calls `ct-log-register` and defines `<pfx>-log-begin/event/end/error/bool/handle/debug-cmd` (plus `reactor-event` where needed). `<pfx>-log-begin` prepends the tool's own environment fields to `RUN_START` (Rooms: `clayer`, `textsize`, `insunits`; SmartFilter: `pickfirst`, `by_layer`; SelectionHistory: `pickfirst`, `history_len`; XrefLock: `pickfirst`, `active`, `previewfilter`). Call sites in the tools use these wrappers, never `ct-log-*` with a tool name.

## What belongs in `common/`

- **Yes:** a function two or more tools need. Its tool state is passed in as arguments, never read from `*<pfx>-*` globals. If the tool needs to keep the result, the tool wraps it, as in `(defun rm-calc-area (rawArea) (ct-calc-area rawArea *rm-factor* *rm-bias* *rm-prec* *rm-round-mode*))`.
- **No:** anything with tool-specific behavior (XDATA app names like `ROOMTAG_DATA`/`FFSPRINKLER_DATA`, sprinkler math, reactors, dialog callbacks that set tool globals, `<pfx>-dlg-update-preview`).
- New module: add the file to `*ct-modules*` in `ct_boot.lsp` in dependency order, and list it here and in the root README.
- Changing a `ct-` signature: grep every tool for callers (including action strings inside `.dcl` / `action_tile` text) and update them in the same change.
- The edit hook flags a `defun` under `<Tool>/src/` whose body (prefix-normalized) is identical to one in `common/`. Call the `ct-` version instead.
