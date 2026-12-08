# ChwNet Branches: BTU meter box as one dynamic block, guide alignment, U tie-ins, clean-up

Status: **approved 2026-12-08; built and committed the same day (plain blocks instead of a dynamic block, below). chwnet suite 29/29 in ZWCAD; two autolisp-reviewer passes.**

## Change (Andrew, 2026-12-08): one plain block file per size, no dynamic block
This replaces C7, C8, C12 and the dynamic block spec. Everything else stands.
- **Sizes** are listed in `ChwNet/blocks/box_sizes.csv`: `size,length,width,spacing,gap`. It starts with `600x400`, `500x400` and `800x500`.
  - Pipe spacing = half the width (200, 200, 250). The dialog's Return offset follows the chosen size.
  - Gap = length / 6 (100, 83.33, 133.33).
- **Two files per size**, written by a generator: `ChwNet/blocks/BTU-BOX-<size>-A.dwg` (supply on +Y) and `-B.dwg` (supply on −Y). Flip uses B, so labels never come out mirrored. ChwNet loads them with `cn-ensure-block` (block name = file name).
- **Block layout:**
  - +X runs along the branch, from the header toward the unit. The base point is the box centre, midway between the pipe axes.
  - Rectangle ±L/2 × ±W/2. Supply axis at ±spacing/2, return axis on the other side.
  - Valve length = (L − 3 × gap) / 2, using today's rule. BM then BV on the return axis, one gap at each end and one between them. GV centred on the supply axis.
  - Nested GV / BM / BV symbols come from the existing `ChwNet/blocks/*.dwg`.
  - Labels GV / BM / BV sit on the outer side of each pipe (widest valve half-thickness + label height off the axis). They are W/8 high, shrunk so they end at the box edge (Andrew, after the first generator run). Results: 600x400 → 18.3, 500x400 → 26.4, 800x500 → 18.9.
  - Everything is on layer 0, so the box takes the insert's layer. No pipe lines inside.
- **Generator:** `tools/zwcad_test/make_btu_boxes.py`.
  - It reads `box_sizes.csv` and drives ZWCAD over COM in a new blank drawing, the same way as `zwtest.py`.
  - It loads ChwNet for `cn-ensure-block` / `cn-block-ext`, builds each block with entmake, and writes it with `-WBLOCK`.
  - It closes the drawing without saving. Ask before each run.
- **Dialog:**
  - A **Box size** popup filled from `box_sizes.csv`. Return offset is shown from the chosen size and is no longer typed.
  - The Gap / Fitting scale / label height / box length / width fields go (C11).
- **Paired L-bend (Andrew 2026-12-08, after review):** when the supply L-bends past its header end, the return follows as a paired L. It steps one spacing toward the header, runs under the supply, and drops one spacing before the header end, so the drops sit side by side and the box goes on them.
  - Refused (Flip / Skip) when the return would start on the header-end side, or when the return header doesn't reach the drop.
  - A return alone past its header end keeps its own L-bend, with no box and a warning.
  - A box that runs past the straight part of its legs is drawn with a warning (this restores the old "doesn't fit" check).
- **BOQ (CHWNETEXPORT), Andrew 2026-12-08:** each BTU box near the sized network adds 1 GV to the supply fittings and 1 BM + 1 BV to the return fittings, as before. A `BTU meter box <size>` row per size is added too. Boxes are found by block name `BTU-BOX-*` on the box layer, within (box half-width + gap tolerance) of a pipe of that service.

## Context
After several rounds of changes, the Branches tool (CHWNET → Branches...) still models each valve on its own: GV, BM and BV inserts from `blocks/blocks.csv`, labels made one by one, and a rectangle around them. On top of that sit two placement rules (box on / box off).

Andrew wants three things:
1. **One BTU meter box block.** A dynamic block with saved sizes (600x400, 500x400, ...) and parameters, instead of modelling each valve.
2. **Guide alignment.** The boxes line up on a polyline he picks, like the red line in his screenshot. Tie-ins run straight from the box. When the guide is on the far side of the headers from the unit, the pipes make a **U**: header → box on the guide → U turn → unit.
3. **Clean-up.** Remove the branch logic that no longer applies.

Nothing below is built yet. Phase 3 (ChwNet reading Rooms data) and the two BTU meter box changes are still uncommitted, with chwnet 30/30.

## Assumptions
| # | Decision | Status |
|---|---|---|
| C1 | The box is centred where the branch crosses the guide polyline | confirmed |
| C2 | Guide is optional: a `Guide` keyword at `Terminal point [Header/Guide/Undo/Done]`, kept for the session like the headers. Enter at the guide prompt clears it. No guide = today's rule (near edge `First fitting from header` from the nearer header) | confirmed |
| C3 | Guide on the far side of the headers from the unit: header → straight out through the box on the guide → U → back past the headers to the unit | confirmed |
| C4 | Two U's are nested so they never cross. New dialog field **U width**, default 600 mm, is the gap between the box legs and the unit legs | confirmed (default proposed) |
| C5 | Branch polylines run through the box: still one continuous polyline from header to unit, so Size + Tag reads them as now. The block only draws the box, the valves and the labels | confirmed |
| C6 | The box is always on. The box toggle, the per-valve placement (blocks.csv valve rows, Fitting scale for valves, Gap between valves) and the valve label code are removed. blocks.csv keeps only the flow arrows (`x-end`, `x-end-rev`) | confirmed |
| C7 | Box sizes come from the block: a **Box size** popup filled from the block's saved sizes. A new size is added by editing the block, with no code change | confirmed |
| C8 | Andrew draws the dynamic block in ZWCAD from the spec below. ChwNet inserts it and sets its properties over COM | confirmed |
| C9 | Guide between the headers and the unit, or the unit beyond the guide on the same side: a straight branch with the box centred on the guide crossing. Branch doesn't cross the guide: today's rule plus a note | proposed |
| C10 | U geometry, with the box on the header-side legs (which keep the return offset spacing): the U turns sit past the box's far edge, at **U width / 2** clearance. The outer U (the pipe farther from the unit legs) turns **U width / 2** beyond the inner one. Unit legs are at P and P ± return offset, as now. Flip swaps the side the U opens to | proposed |
| C11 | Dialog after clean-up: Branches section = Return offset, First fitting from header (box distance with no guide), U width, Box size popup, Box layer (the old valve-label layer setting, renamed). Removed: Fitting scale, Gap between fittings, Valve label height, Box padding/length/width fields, Box toggle | proposed |
| C12 | First step: probe whether ZWCAD 2024 lets LISP read and set dynamic block properties (`vla-get-IsDynamicBlock`, `vla-GetDynamicBlockProperties`, put Value), using Andrew's block. If it can't, stop and ask (the fallback is plain blocks, one per size) | proposed |
| C13 | Follows existing patterns: `cn-` prefix, `*error*` rollback via `*cn-pending*`, one undo group per branch, JSONL events listed in `cad-debug-analyzer`, four-place docs (no new command) | confirmed (AGENTS.md) |

## BTU meter box block spec (for Andrew to draw)
- File `ChwNet/blocks/BTU Meter Box.dwg`, block name `BTU Meter Box`. ChwNet loads it with `cn-ensure-block` (ChwNet/src/cn_branch.lsp).
- Drawn along +X = along the branch, from the header toward the unit. Base point = box centre, midway between the two pipe axes.
- Contents: the rectangle, GV on the supply pipe axis, BM + BV on the return pipe axis, the labels GV / BM / BV. No pipe lines inside (C5).
- Dynamic properties, names exact:
  - **`Size`**: lookup or visibility list. Values `600x400`, `500x400`, ...; each sets the rectangle length × width and the valve layout.
  - **`Pipe spacing`**: linear, the distance between the two pipe axes. ChwNet sets it to Return offset.
  - **`Flip`**: flip state, 0 = supply on +Y, 1 = supply on −Y. ChwNet sets it from the side.

## Approach
1. **Probe (C12).** A small `tools/zwcad_test` probe or LISP snippet inserts the block and lists its dynamic properties and allowed values. It then sets `Size`, `Pipe spacing` and `Flip` and reads them back. Ask before running. If it fails, stop and ask Andrew.
2. **Routing (`cn_branch.lsp`).**
   - `cn-branch-plan` grows a guide branch: `cn-guide-cross` (where a header-perpendicular line through the terminal meets the guide polyline, reusing `cn-header-foot`-style segment maths and `cn-ent-segs` from `cn_graph.lsp`) and `cn-route-u` (C10).
   - It returns `(sPath rPath boxCentre boxAng side route)`, where route is `"straight"` / `"u"` / `"no_guide"`.
   - The L-bend rule stays for header ends (replaced by the paired L, see below; `cn-paths-overlap-p` was removed as it can no longer fire).
3. **Box (`cn_branch.lsp`).**
   - `cn-box-insert`: insert `BTU Meter Box` at the box centre, rotated along the header-side leg, on the box layer.
   - Then set `Size`, `Pipe spacing`, `Flip` through `vla-GetDynamicBlockProperties` and add the insert to `*cn-pending*`.
   - `cn-box-sizes` reads the `Size` allowed values for the dialog popup.
   - The preview draws the planned paths and the box outline (size parsed from the `LxW` value) with `grdraw`, as now.
4. **Clean-up (C6).** Remove:
   - x-center / x-head / y-base / y-tip handling in `cn-place-fittings` (it keeps only the x-end arrows);
   - `cn-label-geom`, `cn-make-label`, `cn-label-offset`, `cn-fit-halfw`, `cn-valve-count`, `cn-box-valve-len`, `cn-vtag-h`, `cn-box-frame`, `cn-box-fits-p`, `cn-make-box`;
   - the valve rows in `blocks/blocks.csv`;
   - the unused `cn-fit-len` / Fitting scale for valves;
   - the dialog tiles and state globals in C11;
   - the matching `BRANCH_ADDED` fields.
5. **Wiring (`ChwNet.lsp` `cn-branch-loop`).**
   - `Guide` keyword (`cn-pick-guide`, highlighted like the headers; `cn-unhilite` clears it).
   - Accept draws both polylines, the box insert and the arrows in one undo group.
   - The terminal record is unchanged `(x y tag gpm rx ry)`.
   - Log `BRANCH_ADDED` with `route`, `box_size`, `box_handle`, `guide`; `HEADER_SET`-like `GUIDE_SET`.
6. **Dialog / state (`cn_dialog.dcl/.lsp`, `cn_state.lsp`).** The C11 fields: U width > 0, Box size popup from `cn-box-sizes` (a warning if the block is missing).
7. **Docs.** ChwNet README, `.claude/skills/chwnet/SKILL.md`, the `cad-debug-analyzer` ChwNet events and invariants, the zwcad-test row, and the block spec in the README.

## Delegation
| Task | Owner | Check | Why |
|---|---|---|---|
| Probe, routing, box insert, wiring, dialog, clean-up | orchestrator | hook + autolisp-reviewer | geometry and design decisions, cross-module wiring |
| Docs, chwnet.py cases | orchestrator | hook | low-token rule: worker would re-read the tool |

## Critical files
`ChwNet/src/cn_branch.lsp`, `ChwNet/ChwNet.lsp` (`cn-branch-loop`, `cn-pick-headers`), `ChwNet/src/cn_dialog.dcl` / `.lsp`, `ChwNet/src/cn_state.lsp`, `ChwNet/blocks/blocks.csv`, `ChwNet/blocks/BTU Meter Box.dwg` (Andrew), `tools/zwcad_test/cases/chwnet.py`, docs above.

## Verification
- `python tools/hooks/check_lsp.py .` reports 0 problems; `autolisp-reviewer` reviews the whole diff.
- chwnet.py (ask before running): the old non-branch cases unchanged, plus these branch cases:
  - no guide (box near edge 300 from the nearer header);
  - guide between the headers and the unit (straight, box centred on the guide);
  - guide beyond the headers (nested U, U width 600, legs not crossing, polylines continuous);
  - Flip;
  - Box size property set (e.g. 500x400) and Pipe spacing = Return offset;
  - Undo removes the box insert;
  - branches then Size + Tag still sizes through the box.
- Andrew in ZWCAD: the screenshot layout, with both units aligned on the red guide, one straight and one U. Check the preview first.

## Before starting
Ask Andrew to commit the current uncommitted work (Rooms phase 3 + BTU meter box v1/v2, chwnet 30/30) so this rework starts from a clean tree.
