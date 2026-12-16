---
name: simple-distribution
description: Technical documentation and debugging reference for the ZWCAD SimpleDistribution AutoLISP tool (SDIST, SDEXPORT, SDDEBUG), which places a block along selected single lines at a spacing, rotated to each line (grilles on ducts, hangers, arrows, sprinklers, luminaires). Use when modifying, troubleshooting, or auditing its spacing modes, corner clearance, side/rotation rules, SDIST_DATA XDATA and re-run replace, the SDEXPORT CSV, or SimpleDistribution JSONL debug logs.
---

# SimpleDistribution (ZWCAD AutoLISP Tool)

## Decisions (confirmed by Andrew 2026-12-08/09)

- Run = each selected curve (LINE / LWPOLYLINE / ARC / SPLINE), measured along its whole length with `vlax-curve-*` (arcs and bulges exact). No ChwNet graph.
- Modes: `max` (N = ceil(L/S)), `count` (N given), both d_i = (i − 0.5)·L/N; `fixed` (d0, d0+S, … while ≤ L).
- Total count (`count` mode + `ctotal` "1", mode word `total` via `sd-mode-word`): `sd-make-plan` splits `count` over the non-zero lines by length (`sd-split-total`, largest remainder; leftover ties → longer line, then selection order; Andrew 2026-12-15), then each line lays out its share like `count`. A 0 share (total < lines) gives no positions and no fallback; the line stays in the plan so its old blocks are still replaced. Both sides: the total counts positions.
- Start at the line ends (`ends` "1", `endoff`; Andrew 2026-12-16, several rounds; `max` / `count` / `total`, never `fixed`, dialog toggle greyed): network layout in `src/sd_net.lsp`, called by `sd-make-plan` (else `sd-make-plan-lines`, the per-line code). Selected lines only, 1-unit touch tolerance. Line ends within 1 unit = one vertex; a vertex within 1 unit of another line's middle (more than 1 from its ends) cuts it (T); a T on the line's own middle is not detected; crossings without a touching end are not joined. Degree 1 free end, 2 continuous (end to end, straight or bent), 3+ junction. Stretch = run between non-degree-2 vertices; all-degree-2 run = closed (start: closed polyline start vertex, else the first line's start; a polyline back at its start without the closed flag is closed too). Layout per stretch (`sd-net-layout`): free–free d = e + i·(L − 2e)/(N − 1), max N = ceil((L − 2e)/S) + 1, N = 1 or L − 2e < 1 → L/2; free–junction (free at 0) d = e + i·g, g = (L − e)/(N − 0.5) (half gap before the junction), max N = ceil((L − e)/S + 0.5), N = 1 → e, L − e < 1 → L/2; junction–junction (i − 0.5)·L/N, max N = ceil(L/S); closed i·L/N, max N = ceil(L/S). Count: N per stretch. Total: 1 per free end, then (count − free ends) by `sd-split-total` over stretch lengths; count < free ends → `*sd-net-short*` (free-end count), no plan, `sd-run-pass` prints, logs `sd_total_short` and goes back to the dialog. Clearance corners (`sd-net-corners`): polyline corners inside the stretch, bends > 1° between its lines, the start bend of a closed run. Merge per stretch. Positions map back to their line (`sd-net-locate`); plan items stay per line (`n` = positions on the line, `slid` / `merged` 0 there, `spacing` = the stretch holding most of the line); poses per line with `sd-poses` (side per line as before). XDATA / CSV mode word unchanged.
- Nothing fits → one block at L/2 (XDATA mode `fallback`, `sd_line` WARN). Not in `total` mode.
- Corner clearance c: positions within c of a polyline corner (direction turn > 1°) slide to corner ± c, away from it, clamped to 0..L. Line ends are not corners; a closed polyline's start vertex is.
- Position `center` / `side` / `both`. Side: picked point, side per line by cross product at the nearest point. Side placement: block +Y points away from the line. Centered: angle normalized to (−90°, 90°]. Both: first side = left of drawn direction; 2nd side `rot180` (+Y away), `mirror` (rotation 2·ang − r1, Y scale negative) or `same`. Extra rotation 0/90/180/270 added.
- Block from the dialog list, or Pick < (effective name, |X scale|, layer). Layer "" = current.
- Re-run on a line erases only that line's old inserts of the same block name.
- Settings per drawing (`vlax-ldata` dictionary `CT_SIMPLEDIST`, key `settings`).
- Lines: model space only (inserts go to model space). Insert layer locked → `failed` `layer_locked` before anything is inserted; an insert whose XDATA `entmod` is refused is deleted and counted in `insert_failed`. Positions the curve can't resolve (nil point) are skipped.
- Stacked positions (within 1 unit after sliding, or at L on a closed curve that has one at 0) are dropped (`merged`). Both sides needs side offset > 0 (dialog). No cap on the block count (Andrew 2026-12-09).
- Later ideas, not built: attribute fill (number, airflow), hanger spacing by pipe size, lines in xrefs, break at junctions.

## Modules (`SimpleDistribution/`, `sd-` namespace)

| File | Responsibility |
| --- | --- |
| `SimpleDistribution.lsp` | Loader (marker `src/sd_state.lsp`), `sd-pick-block`, `sd-log-cfg`, `sd-run` (SDIST loop: dialog, then `sd-run-pass`), `sd-run-pass (cfg)` (one pass: lines → side point → plan → preview → Accept/Settings/Cancel/CMd → apply; works on sd-run's locals picked / sidePt / skipDlg / done by dynamic scope; `CMd` runs `ct-run-nested`, then `skipDlg` skips the dialog and the settings save, drops erased lines from `picked`, keeps `sidePt`, and re-plans; the zwcad_test command `ZWTSDPASS` calls it), `sd-export-run`, commands. |
| `src/sd_log.lsp` | Logger wrapper; `RUN_START` env `cmdecho`. |
| `src/sd_state.lsp` | `sd-ldata-get/put`, `sd-defaults`, `sd-settings-load` (defaults overlaid by stored values of the same type), `sd-settings-save`, `sd-cfg`, `sd-cfg-put`. |
| `src/sd_calc.lsp` | `sd-curve-len`, `sd-mode-word`, `sd-split-total` (+ `sd-list-inc`), `sd-run-dists`, `sd-spacing-used`, `sd-vertex-dists`, `sd-apply-clearance`, `sd-merge-dists`, `sd-closed-p`, `sd-line-dists` → `(dists L nRaw slid fallback spacing merged)`, `sd-side-sign`, `sd-upright`, `sd-poses` → `(point rot xs ys sideCode)`. |
| `src/sd_net.lsp` | Network layout for `ends` "1": `sd-net-vertex`, `sd-net-bbox`, `sd-net-graph` → `(segs vertexCount)`, segs `(li a b va vb)`; `sd-net-adj`, `sd-net-walk`, `sd-net-stretches` → `(tr type0 type1 closed L)`, tr `(li from to)`; `sd-net-layout` → `(dists . spacing)`, `sd-net-corners`, `sd-net-locate`, `sd-net-plan`; `*sd-net-short*`. |
| `src/sd_place.lsp` | `*sd-curve-filter*`, `sd-ss-list`, `sd-expand-by-layer`, `sd-make-plan` (network or `sd-make-plan-lines`) → items `(ename handle layer L nRaw slid fallback spacing merged poses)`, `sd-preview` (grvecs), `sd-old-inserts`, `sd-erase`, `sd-insert`, `sd-put-xdata`, `sd-apply-plan`. |
| `src/sd_dialog.lsp` / `.dcl` | `sd-block-names`, `sd-show-dialog cfg` → `(action . cfg)` with action `ok` / `pick` / `cancel`; callbacks use `*sd-dlg-cfg*`, `*sd-dlg-blocks*`. |
| `src/sd_export.lsp` | `*sd-export-fp*`, `sd-xd-parse`, `sd-export-collect`, `sd-export-csv`. |

## Settings keys (`sd-defaults`)

`block` "", `scale` 1.0, `layer` "", `mode` "max", `spacing` 3000.0, `count` 3, `ctotal` "0", `start` 1500.0, `ends` "0", `endoff` 0.0, `clear` 300.0, `pos` "center", `offset` 0.0, `orient2` "rot180", `xrot` 0, `bylayer` "0".

## XDATA `SDIST_DATA` (on each placed INSERT)

`(1000 srcHandle) (1000 blockName) (1000 mode) (1040 lineLength) (1040 spacingUsed) (1070 sideCode)`; mode `max` / `count` / `total` / `fixed` / `fallback`; sideCode 0 centered, 1 first side, 2 second side. `sd-xd-parse` rejects anything else.

## Commands

- `SDIST` — main command. `SDEXPORT` — count CSV (Totals: Block, Layer, Count; Lines: Line handle, Line layer, Length, Mode, Spacing, Block, Count). `SDDEBUG` — log toggle.

## Log events

| Event | Data |
| --- | --- |
| `sd_settings` | the whole settings alist after OK |
| `sd_selection` | `count`, `by_layer` |
| `sd_line` (INFO, WARN on fallback) | `handle`, `layer`, `length`, `n` (positions), `blocks` (inserts incl. 2nd side), `slid`, `merged`, `fallback`, `spacing` |
| `sd_line_skipped` (WARN) | `handle`, `reason` `zero_length` |
| `sd_network` (ends on) | `lines`, `stretches`, `free_ends`, `junctions`, `loops` |
| `sd_stretch` (ends on) | `lines` (handles, comma-joined), `length`, `ends` `free-free` / `free-junction` / `junction-junction` / `closed`, `n` (raw positions), `slid`, `merged`, `spacing` |
| `sd_total_short` (WARN, ends on) | `count`, `free_ends`: total refused, back to the dialog |
| `sd_replace` | `erased`, `failed` (locked layers) |
| `sd_insert` | `count`, `failed`, `planned` |
| `sd_export` | `path`, `inserts`, `totals`, `lines` |
| `DIALOG_ERROR` | `reason`, `path` |
| `NESTED_CMD` (common `ct-run-nested`) | `cmd`, `outcome` `done` / `cancelled` / `refused_lisp` / `refused` |

RUN_END outcomes: `applied`, `cancelled` (also `reason` `no_side_point`), `empty_selection`, `nothing_to_place`, `failed` (`block_missing` / `layer_locked` / `open_failed`), `exported`.

## Invariants

- `sd_insert.count + sd_insert.failed == sd_insert.planned` == sum of `sd_line.blocks` of the last plan before it (Settings re-plans: only the `sd_line` events after the last `sd_settings` count).
- `blocks == (n − merged)` for `pos` `center`/`side`, `2·(n − merged)` for `both` (minus positions the curve couldn't resolve). `max`: `n == ceil(length/spacing_setting)`; `spacing == length/n` for max/count/total (0 when `n == 0`).
- `total` mode (`sd_settings` `mode` count, `ctotal` "1"): sum of `sd_line.n` == `count`.
- `fallback` true ⇒ `n == 1`.
- Ends on (`sd_settings` `ends` "1", mode not fixed): every `sd_line` has `slid == 0`, `merged == 0`, `fallback` false, and the sum of `sd_line.n` == sum of `sd_stretch.n − merged` of that plan. `free-free` max: `n == ceil((length − 2·endoff)/spacing_setting) + 1` (1 when length − 2·endoff < 1); `free-junction` max: `n == ceil((length − endoff)/spacing_setting + 0.5)`; `junction-junction` / `closed` max: `n == ceil(length/spacing_setting)`. Total: sum of `sd_stretch.n` == `count`, except that a stretch too short for its offsets holds 1 whatever its share (`free-free` with length − 2·endoff < 1, `free-junction` with length − endoff < 1), so the run then places fewer, and `count ≥ free_ends`, else `sd_total_short` and no `sd_line`.
