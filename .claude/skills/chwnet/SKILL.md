---
name: chwnet
description: Technical documentation and debugging reference for the ZWCAD ChwNet AutoLISP tool (CHWNET, CHWNETEXPORT, CNDEBUG): pipe/fitting BOQ CSV (CHWNETEXPORT), branch tie-ins with fittings, aligned valve labels and a valve box from a block library (CHWNET's Branches... button), CHW network graph from single-line supply/return pipes, terminal flows from HvacRoom ROOMTAG_DATA tags, leaf-to-root flow sum, EDRC-STD-H-PD-001 sizing (common/ct_pipe.lsp), CHWNET_DATA size tags. Use when modifying, troubleshooting, or auditing ChwNet, its gap bridging/tee detection, terminal matching, sizing, or ChwNet JSONL debug logs.
---

# ChwNet (ZWCAD AutoLISP Tool)

Prefix `cn-` / `*cn-*`. All three phases are built and tested (2026-12-02). The plan, confirmed with Andrew 2026-12-01: 1) sizing + tags on drawn pipes, 2) auto branch tie-ins (perpendicular to header, L-bend fallback, Accept/Flip/Skip preview) with fittings from a block library `ChwNet/blocks/` (Gate Valve on supply; BTU meter + Balancing valve on return, at the header tie-in), return point = supply point + offset along the header, 3) BOQ CSV + zwtest suite.

## Modules

| File | Responsibility |
| --- | --- |
| `ChwNet/ChwNet.lsp` | Loader, `cn-pick-root`, `cn-report`, `c:CHWNET`, `cn-pick-headers`, `cn-branch-loop` (Branches...), `c:CHWNETEXPORT`, `c:CNDEBUG` |
| `src/cn_log.lsp` | `ct-log-register "ChwNet" "cn" "chwnet"`; `RUN_START` adds `clayer`, `insunits` |
| `src/cn_state.lsp` | Globals; `cn-ldata-get/put` (`"CT_CHWNET"`), `cn-get/set-terminals`, `cn-get/set-root` |
| `src/cn_graph.lsp` | `cn-collect-segs` (LINE/LWPOLYLINE on a layer, model space, OCS->WCS), `cn-foot`, `cn-cluster` (x-sweep), `cn-build-graph`, `cn-adjacency`, `cn-nearest-node`, `cn-tree` (BFS) |
| `src/cn_term.lsp` | `cn-roomtag-gpm` (ROOMTAG_DATA item 4 if item 3 = 1), `cn-terminal-flows`, `cn-pick-terminals`, markers |
| `src/cn_size.lsp` | `cn-size-network` (match, sum, runs, size, tag), `cn-old-tags`, `cn-erase-tags`, `cn-tag-pose`, `cn-make-tag` |
| `src/cn_branch.lsp` | `cn-load-fittings` (`blocks/blocks.csv`), `cn-ensure-block` (InsertBlock from `blocks/<file>`), `cn-block-ext`, `cn-pick-header(s)`, `cn-header-foot`, `cn-branch-path` (L-bend), `cn-branch-plan`, `cn-make-pline`, `cn-fit-geom`, `cn-fit-halfw`, `cn-label-offset`, `cn-make-label`, `cn-make-box`, `cn-place-fittings` |
| `src/cn_export.lsp` | `cn-unit-m` (INSUNITS -> m), `cn-boq-pipe-rows`, `cn-boq-fittings`, `cn-export-boq path rootS rootR` (no UI; the command adds getfiled) |
| `src/cn_dialog.lsp/.dcl` | `chwnet_dlg`; rc 1 Size + Tag, 2 Terminals, 3 Branches, 4 Clear terminals (`cn-clear-terminals`: Yes/No, default No; roots kept), 0 Cancel |

## Globals and storage

Session: `*cn-vtag-layer*` (`CHWValveTags`), `*cn-vtag-height*` (TEXTSIZE), `*cn-s-layer*` (`AC-CHW-PIPE-S-SD`), `*cn-r-layer*` (`AC-CHW-PIPE-R-SD`), `*cn-tag-layer*` (`CHWTags`), `*cn-gap-tol*` (100), `*cn-match-rad*` (1000), `*cn-height*` (TEXTSIZE), `*cn-prec*` (1), `*cn-pipe-unit*` (`mm`), `*cn-pipe-min-idx*` (0), `*cn-tag-svc*` (`"S"`: the one service that gets size tags), `*cn-tag-tiein*` (`"0"`: tag tie-in runs?), `*cn-ret-offset*` (480), `*cn-fit-scale*` (1.657), `*cn-fit-start*` (300), `*cn-fit-gap*` (150), `*cn-box*` (`"1"`), `*cn-box-pad*` (0.0), constant `*cn-snap-tol*` 1.0.

Drawing (`vlax-ldata "CT_CHWNET"`): `terminals` = list of `(x y tagHandle gpmOverride)` (`""` / `-1.0` when unused); `root_S`, `root_R` = `(x y)`.

## Algorithm

1. Segments: every LINE and every LWPOLYLINE span (arcs as chords) on the layer.
2. Endpoint clusters within snap tol are connected. Every cluster (also a cross: 2+ branch ends meeting on a header's interior) within snap tol of the interior of a segment that owns none of its endpoints is a tee (that segment is split in memory).
3. Single-endpoint clusters without a tee are open ends. Bridging (`gapTol`):
   - `bridged_pairs`: two open ends of different segments, nearest pairs first, each end's direction within 15 deg of the gap vector (facing each other on one line: a pipe broken at an inline symbol).
   - `bridged_tees`: an open end whose direction is within 30 deg of the way to a segment's nearest point; segments sharing a node with the end's own segment are skipped, so short end stubs and terminal ends stay leaves.
   - the rest are `open_ends`.
4. Edges = split pieces + virtual edges; nodes = clusters of edge endpoints. A second edge between the same two nodes (pipe drawn twice) is dropped (`duplicates`).
5. BFS tree from the node nearest the picked root. Non-tree edges between reached nodes = loops (not sized, yellow).
6. Matching per service is one-to-one: (terminal, reached open end) pairs within the match radius, nearest first, each terminal and each open end used once. Terminal flow = typed value, or tag GPM / number of terminals on that tag *matched in this network* (`cn-terminal-flows` returns the whole tag GPM and the tag key; Andrew, 2026-12-02: a terminal left by an erased branch must not halve the room's flow). Unmatched terminals get a magenta X (color 6, persistent marker kind U).
7. Edge flow = sum of loads below it. Runs = chains between break nodes (root, tree degree != 2, loaded). Size = `ct-pipe-index flow minIdx` -> `ct-pipe-label`.
8. Tie-in run = a run whose child end is a loaded leaf (unit back to the first tee / break). With `*cn-tag-tiein*` "0" (default, Andrew 2026-12-02: the flow is already on the room tag) tie-in runs are sized but not tagged (`RUN_SIZED` action `tiein_no_tag`, old tags on them erased). A branch on a header END merges with the header tail into one run, so that tail is untagged too: kept on purpose (Andrew, 2026-12-02).
9. Tag per run with flow > 0 on its longest real edge: MTEXT attach 8, readable rotation, half a text height above the pipe, text `\U+03D5<size> - <gpm> gpm`.

## XDATA `CHWNET_DATA` (size tags)

`(1000 svc "S"/"R")`, `(1040 gpm)`, `(1000 size)`, `(1070 edgeCount)`, `(1005 pipeHandle)`, `(1010 anchor)` (midpoint of the tagged edge). Re-run: an old tag with the same svc and pipe handle whose anchor is within half the edge length + gap tol is updated in place (`ct-update-tag`); old tags on this network's pipes that match no run are erased. Only `*cn-tag-svc*` is tagged (Andrew, 2026-12-02: tagging both is redundant); Size + Tag erases every tag of the other svc (`cn-erase-tags`, `TAGS_CLEARED`), but only when the tagged svc was sized (root picked, pipes found).

## Branches... (Phase 2, confirmed 2026-12-02)

Was the CHWBRANCH command; Andrew moved it into the CHWNET dialog (2026-12-02): the **Branches...** button (rc 3) runs `cn-branch-loop` inside the CHWNET run, then reopens the dialog, so Size + Tag can follow. CHWNET's `*error*` erases `*cn-pending*` and un-highlights headers.

- Headers are picked once (`Header` re-picks): supply on `*cn-s-layer*`, return on `*cn-r-layer*`, LINE or LWPOLYLINE, several pieces each (Enter ends). Model space only (TILEMODE 1 or inside a viewport).
- Terminal P = unit supply connection. Supply path = P -> nearest point on the supply header; return start = P + side * `*cn-ret-offset*` * (unit direction of the supply header segment), side +1 / -1 via Flip. When the perpendicular foot is off the header, path = P -> P + (clampedFoot - rawFoot) -> clampedFoot (L-bend). When both paths are L-bends whose parallel legs lie on one line and overlap (`cn-paths-overlap-p`), Accept is refused.
- `blocks.csv` rows `svc,block,file,axis[,length_mm[,label]]`, placed in file order. `label` -> `cn-make-label`: MTEXT on `*cn-vtag-layer*` (default `CHWValveTags`), height `*cn-vtag-height*`, attach 5, reading along the pipe, centred to the left of the pipe from the symbol centre computed from the block extents (attributes don't shift it) and projected onto the pipe axis, on the outer side of the pair (`outAng`: judged where the header legs meet their headers, supply away from the return leg and vice versa, because an L-bend can swap the start points; Andrew 2026-12-02: valves between the labels), all at one distance `cn-label-offset` = the widest labelled symbol's half thickness * scale (over all labelled rows, both services) + one label height, so labels line up (Andrew, 2026-12-02: "labels only": valves keep their positions); labels are part of the branch's entities (Undo removes them). Scale = length_mm / block length along the pipe (x axes: maxX - minX, y axes: maxY) when length_mm is set, else `*cn-fit-len*` (200 mm, constant in cn_state) * `*cn-fit-scale*` / block length, so every blank-length row (the valves) is the same length along the pipe. Header-side axes go along the first leg from the header:
  - `y-base`: insert at the header point, rotation = leg angle - pi/2 (local +Y along the branch); occupies maxY * scale.
  - `x-center`: near edge at max(cursor, `*cn-fit-start*`), insert at near edge - minX * scale, rotation = leg angle; cursor = far edge + `*cn-fit-gap*`.
  - `y-tip`: insert at header point + maxY * scale along the leg, rotation = leg angle + pi/2 (local +Y tip on the header, pointing into it); occupies maxY * scale.
  - `x-head` / `x-head-rev`: near edge at the cursor (0 at the header), not pushed to `*cn-fit-start*`. Any `-rev` axis rotates by pi: insert at near edge + maxX * scale.
  - `x-end` / `x-end-rev` (unit end, leg path[0] -> path[1], angEnd = angle from path[1] to path[0]): `x-end` rotation angEnd, tip (maxX) at the unit end; `x-end-rev` rotation angEnd + pi, tail (minX) at the unit end. A second x-end row for the same svc follows toward the header after `*cn-fit-gap*`. They don't move the header cursor. Warnings: header-side + gap + unit-end fittings longer than a straight branch; unit-end fittings longer than an L-bend's unit-end leg.
  - Rows are validated on load (svc, 4-6 columns, known axis, length_mm a number > 0, file name = block name); a bad row is skipped with a message. A block with no measurable length is skipped with a warning.
  - Defaults (Andrew, 2026-12-02): S `CHW-FLOW-ARROW` (x-end-rev, 200 mm), `Gate Valve` (x-center, label GV; was fixed at 250 mm until Andrew asked for all valves the same size, scaled by the dialog, 2026-12-02); R `CHW-FLOW-ARROW` (x-end, 200 mm) (the arrow rows were swapped after Andrew saw both arrows pointing the wrong way: the library arrow's head is at its -X end), `BTU Meter` (label BM), `Balancing Valve` (label BV) (x-center, fit scale).
  - Missing tag layers are created up front (`cn-ensure-layer`: `*cn-tag-layer*` in `cn-size-network`, `*cn-vtag-layer*` when Branches... starts), so `ct-update-tag` never falls back to CLAYER. The dialog's tag popups (`*cn-dlg-tlayers*`) list them even before they exist; the pipe popups list existing layers only.
  - Header pieces are highlighted while picking (`*cn-hilite*`) and un-highlighted by `cn-unhilite` after `cn-pick-headers` and in `*error*` (otherwise the highlight stays until REGEN). The arrow has no wipeout (removed from the library file and from the NOVA drawing's definition).
  - Block history: the NOVA drawing's arrow block `CHW-GV-TIEIN` (vertical, base at one end, 52 inserts) was renamed `CHW-TIEIN-ARROW` there. Andrew's library file `CHW-GV-TIEIN.dwg` held a different, cleaned-up arrow (along X, centred, wipeout); it is now `CHW-FLOW-ARROW.dwg`, a different name so it never clashes with the drawing's old block. `Gate Valve.dwg` was copied from the NOVA `Gate Valve` block. Fittings go on their pipe layer; wipeouts mask the pipe, which is not broken.
- Valve box (Andrew, 2026-12-02): with `*cn-box*` = "1", `cn-make-box` draws one closed 4-vertex LWPOLYLINE on the label layer round the header-side fittings (every axis except `x-end*`) and their labels of both branches: block-extent corners (`cn-xform`) and label outlines (`textbox` width x label height), in the frame of the supply branch's header leg, `*cn-box-pad*` outside (0 = tight). Arrows stay outside.
- Accepted branch: one undo group (plines + fittings + labels + box); terminal `(x y tag gpm rx ry)` appended to ldata `terminals`, where (rx ry) is the return branch start: CHWNET's return network matches that point instead of (x y). Entities are tracked in `*cn-pending*` while being built, and `*error*` erases them. `Undo` erases the last branch's entities and removes only the last equal terminal record (`cn-remove-last`); `BRANCH_UNDONE.left` counts objects it couldn't erase.
- `cn-block-ext` measures extents relative to the BLOCK base point (group 10), without ATTDEFs. `blocks.csv` rows whose file base name differs from the block name are skipped with a message (InsertBlock names a definition after its file).

## CHWNETEXPORT (Phase 3, confirmed 2026-12-02)

- Recompute, not tags: `cn-size-network` with doTag nil per service from the stored roots (picked only when missing) and terminals. Its result carries `run_info` ((size gpm drawnLen) per run, size "" = no flow), `net_segs` (drawn segments of the sized tree) and `unsized_len` (drawn length not in the tree: unreached or loop edges).
- Pipes table: drawn pipe only (virtual/bridged edges excluded), grouped by size in EDRC table order, then overflow labels, `no flow`, `unsized`; length in m via `cn-unit-m` (INSUNITS 1/2/4/5/6/14; others -> mm with a warning); runs with no drawn length (bridged only) are not counted; `=SUM(C<first>:C<last>)` total row per service. DIMZIN is forced to 0 while writing (`*cn-dimzin*`, restored in `*error*`), so lengths keep 2 decimals. The open file is `*cn-export-fp*`, closed by the command's `*error*`. `cn-export-boq` returns an alist with an `error` key (`no_services` / `open_failed`) when nothing was written.
- Fittings table: one row per distinct `blocks.csv` block of the service (csv order, label from csv), counting INSERTs (EffectiveName) on the service layer whose insertion point is within `*cn-gap-tol*` of a `net_segs` segment.
- File: one CSV, `<dwgname>_CHW_BOQ.csv` in DWGPREFIX by default (getfiled).

## Log events

- `NET_READ`: `svc`, `layer`, `snap_tol`, `gap_tol`, `segments`, `tees`, `bridged_pairs`, `bridged_tees`, `open_ends`, `duplicates`, `edges`, `nodes` (WARN with `segments: 0` when the layer is empty)
- `NET_TREE`: `svc`, `root_node`, `root_dist`, `reached_nodes`, `reached_edges`, `loop_edges`, `unreached_edges`, `leaves`, `leaves_loaded`, `terminals`, `terminals_unmatched`, `loaded_gpm`, `root_gpm`, `runs`, `unloaded_runs`, `tiein_runs`, `tags_placed`, `tags_updated`, `tags_erased`, `tags_failed` (WARN on loops, unmatched terminals or failed tags)
- `RUN_SIZED`: `svc`, `gpm`, `size`, `edges`, `length`, `pipe_handle`, `tag_handle`, `action` (`placed`/`updated`/`update_failed`/`unloaded`/`no_tag`/`tiein_no_tag`/`virtual_only`/`failed`)
- `TERM_ADDED` (`x`, `y`, `tag_handle`, `room`, `tag_gpm`, `typed_gpm`), `TERM_REMOVED`, `TERMS_CLEARED` (`count`), `DIALOG_CLOSE`, `DIALOG_VALIDATION_FAIL`, `DIALOG_ERROR`
- `RUN_END`: `terminals`, `missing_tags`, `branches` (added - undone over all Branches... rounds); outcome `done` / `cancelled` / `no_terminals` / `no_root`
- CHWNETEXPORT: `RUN_START` (+ `s_layer`, `r_layer`, `pipe_unit`, `pipe_min_idx`), the sizing events per service (`NET_READ`, `RUN_SIZED` with action `no_tag`, `NET_TREE` with tags 0), `EXPORT_COMPLETE` (WARN when a service was skipped; `csv_path`, `unit_m`, `services`, `skipped` e.g. `["R:no_root"]`, `terminals`, `missing_tags`, `s_length_m`, `s_sizes` (size rows, without `no flow`/`unsized`), `r_length_m`, `r_sizes`, `s_fittings`, `r_fittings`), `EXPORT_CANCELLED`, `EXPORT_ERROR` (`reason` `no_services` / `open_failed`, `csv_path`, `skipped`); outcome `done` / `cancelled` / `no_terminals` / `error`
- `DIALOG_CLOSE` also carries `tag_svc`, `tag_tiein`, `ret_offset`, `fit_scale`, `fit_start`, `fit_gap`, `box`, `box_pad`. `TAGS_CLEARED` (`svc`, `erased`, `failed`; WARN when failed > 0) when Size + Tag erased the untagged service's old tags.
- Branches... (inside the CHWNET run): `HEADER_SET` (`svc`, `pieces`, `segments`), `TERM_ADDED`, `BRANCH_ADDED` (`x`, `y`, `side`, `tag_handle`, `typed_gpm`, `s_handle`, `r_handle`, `s_vertices`, `r_vertices`, `s_fittings`, `r_fittings` (block inserts only), `labels` (valve label MTEXTs), `label_offset`, `box_handle` ("" when no box), `warning`; WARN when `warning` is not empty), `BRANCH_UNDONE` (`x`, `y`, `left`; WARN when `left` > 0), `BRANCHES_DONE` (`outcome` `done` / `no_header`, `added`, `undone`, `skipped`, `box`, `box_pad`) when the loop returns to the dialog (none when Esc ends CHWNET inside the loop: then `RUN_END` cancelled carries `branches`). Accept / Undo also update CHWNET's local `branches` (dynamic scope). `cn-place-fittings` adds each insert and label to `*cn-pending*` as it is made

## Persistent markers (Andrew, 2026-12-02)

Real LINE / TEXT objects on `*cn-mark-layer*` (default `CHWMarkers`, dialog popup "Markers:", created no-plot by `cn-mark-lay`), each with XDATA `CHWNET_MARK` `(1000 kind) (1000 svc)`. They replaced `grdraw` marks, which vanished on zoom/regen. Only objects carrying that XDATA are ever erased (`cn-mark-erase kinds svc`).
- kind `T` (svc ""): X (half size 0.5 * pipe tag height) + TEXT label (`<room> <gpm> gpm` with the tag's whole GPM, `<gpm> gpm (typed)`, or `room tag missing`); green / yellow / red. `cn-mark-terminals` rebuilds them all after every terminal change (Terminals... loop, branch Accept / Undo, Size + Tag start); Clear terminals erases T and U.
- kinds `U` (magenta X, unmatched terminal), `O` (red X, open end without load), `L` (yellow line, loop edge), per svc: `cn-size-network` erases that svc's U/O/L first, then draws the new ones (CHWNET and CHWNETEXPORT).
- Safety: markers are always in model space (`67 . 0`) and never on the current layer (`<Current>` / "" falls back to `CHWMarkers`); the dialog refuses `<Current>` or a pipe layer for markers; `cn-collect-segs` skips any entity with `CHWNET_MARK` XDATA, so a marker can never be read as pipe. `cn-mark-erase` unlocks a locked marker layer for the erase and locks it again (otherwise markers would pile up). Terminals... rebuilds T markers only after an add / remove. Size + Tag rebuilds them inside its undo group; CHWNETEXPORT wraps its marker changes in one undo group.
- `*cn-mark-on*` "0" disables drawing (the zwtest suite sets it; only its `markers` case turns it on).

## Debugging recipes (from Andrew's NOVA tests, 2026-12-02)

- **Room flow halved (3.3 -> 1.7 gpm):** look for several `TERM_ADDED` with the same `tag_handle` across runs. Branches erased by hand leave their terminal records behind. Since the fix, only matched terminals share a tag's GPM, and the stale ones show as a magenta X plus `terminals_unmatched`. To clean up: Clear terminals... or `Remove`.
- **Return network 0 gpm** (`NET_TREE` svc R: `terminals_unmatched == terminals`, `leaves_loaded` 0): the stored return root is on a header piece that isn't connected to the branches (check `root_dist`, `reached_nodes`), or the terminals have no return point (made with Terminals..., not Branches...).
- **Arrows pointing the wrong way:** the arrow direction comes only from the blocks.csv axis. `CHW-FLOW-ARROW.dwg` has its head at -X, so supply is `x-end-rev` and return is `x-end`. Fix a different library block in blocks.csv, not in code.
- **A header pick does nothing in a test case:** `entsel` needs the point on screen; see the zwcad-test skill.

## Tests

`python -I tools/zwcad_test/zwtest.py chwnet` (ask Andrew first). Cases call `cn-size-network` and `cn-branch-loop` directly inside a CHWNET log run, since the dialog can't be scripted. A change to the graph, matching or tag logic needs a case there.

## Invariants

- `NET_TREE`: `root_gpm == loaded_gpm` (within 1e-6); `reached_edges == reached_nodes - 1`; `leaves_loaded <= leaves`; `terminals_unmatched <= terminals`; `tags_placed + tags_updated + tags_failed <= runs - unloaded_runs` (minus `tiein_runs` when `DIALOG_CLOSE.tag_tiein` is false); `leaves_loaded == terminals - terminals_unmatched` (one-to-one).
- `NET_READ`: `edges >= segments + bridged_pairs + bridged_tees` minus zero-length pieces; `open_ends` large with `bridged_* == 0` suggests the gap tolerance is too small.
- `RUN_SIZED`: `size` is the smallest EDRC entry with `gpm <= maxGpm` (clamped by min size); `action` `placed`/`updated` has a non-empty `tag_handle`.
- `root_dist` much larger than gap tol: the root pick missed the header.
- `EXPORT_COMPLETE`: `services` + length of `skipped` == 2; `s_length_m` ~= the supply NET_TREE's drawn length in m; `s_fittings` <= inserts of blocks.csv blocks on the supply layer. A CHWNETEXPORT run never has `tags_placed`/`tags_updated`/`tags_erased` > 0.
- `BRANCHES_DONE`: `added` == count of `BRANCH_ADDED` since the previous `BRANCHES_DONE`; `box_handle` non-empty on every `BRANCH_ADDED` when `box` is true and the branch has header-side fittings; `s_fittings` / `r_fittings` == rows for that svc in `blocks.csv` unless `warning` says why not; `s_vertices`, `r_vertices` in {2, 3}.
