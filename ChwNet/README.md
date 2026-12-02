# CadCustomTools — ChwNet (ZWCAD)

Chilled water network sizing for single-line CHW plans. ChwNet reads the supply and return pipes you drew, takes each terminal's flow from its HvacRoom room tag, sums the flows from the terminals back to the riser, sizes every run with the company table **EDRC-STD-H-PD-001** (the same table HvacRoom uses), and places a size tag such as `ϕ50mm - 35 gpm` on each run.

The dialog's **Branches...** button draws the branch tie-ins for you: supply and return branches from each unit to the headers, with the gate valve, BTU meter and balancing valve. `CHWNETEXPORT` writes the pipe and fitting BOQ to an Excel-compatible CSV.

## Structure

- `ChwNet.lsp` — Entry point, module loader, `CHWNET` and `CNDEBUG`
- `src/cn_state.lsp` — Session defaults and per-drawing storage (terminals, roots) in the `CT_CHWNET` dictionary
- `src/cn_graph.lsp` — Pipe graph: endpoint snapping, tees, gap bridging, tree from the root
- `src/cn_term.lsp` — Terminal picking and room-tag flow
- `src/cn_size.lsp` — Flow sum, sizing (`common/ct_pipe.lsp`) and size tags
- `src/cn_branch.lsp` — Branches...: header picks, branch geometry, fittings, labels, valve box
- `src/cn_export.lsp` — CHWNETEXPORT: BOQ CSV
- `blocks/` — fitting library (`CHW-FLOW-ARROW.dwg` (no wipeout), `Gate Valve.dwg`, `BTU Meter.dwg`, `Balancing Valve.dwg`) and `blocks.csv`, which maps each fitting to supply/return, its order and how it sits on the pipe
- `src/cn_dialog.lsp`, `src/cn_dialog.dcl` — Settings dialog

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to the **Support File Search Path**. Keep the repository together: ChwNet loads `common/`.
2. `APPLOAD` `ChwNet/ChwNet.lsp`.

## Drafting the network

- Draw supply and return as separate single lines (LINE or LWPOLYLINE) on their own layers (default `AC-CHW-PIPE-S-SD` and `AC-CHW-PIPE-R-SD`).
- Branches should end on the header (a tee) or touch it. Gaps up to the **Gap tolerance** (default 100 mm) are bridged automatically when the pipe ends face each other on one line (a valve symbol breaking the pipe) or a branch end points at a nearby pipe. A pipe drawn twice is counted once.
- Keep each service a tree: one path from every terminal to the riser. Loops are reported and drawn in yellow.

## Commands

- `CHWNET` — opens the dialog.
  - **Layers**: supply pipes, return pipes, pipe size tags, valve labels and valve boxes (GV/BM/BV; default `CHWValveTags`). A tag layer that doesn't exist yet is listed and created when it is first used.
  - **Network**: gap tolerance, and the terminal match radius (how far a terminal may sit from the open pipe end it feeds, default 1000 mm, which covers the supply/return offset).
  - **Sizing and tags**: mm / inch, minimum size, pipe tag height, GPM decimals, **Tag: Supply / Return** (default Supply) and **Tag tie-ins** (default off). Both services are sized, but only the chosen one gets size tags: Size + Tag erases any old tags on the other one. A tie-in is the run from a unit back to the first tee or header; its flow is already on the room tag, so with **Tag tie-ins** off it is sized (and counted in the BOQ) but not tagged, and an old tag on it is erased.
  - **Terminals...**: pick each terminal (the unit's supply connection), then its HvacRoom room tag, or type a flow with `Value`. `Remove` deletes a terminal. Terminals are saved in the drawing and marked on the marker layer (green X = room tag, yellow X = typed flow, with the room name and GPM beside it). Several terminals on one room tag share its GPM equally, but only those that reach a pipe end: a terminal left behind by an erased branch gets nothing and is marked with a magenta X (remove it with `Remove`). Each terminal feeds one open pipe end and each open end takes one terminal (nearest pairs first). The flow is read from the tag at each run, so updating a room tag updates the network.
  - **Markers** (layer popup, default `CHWMarkers`, created no-plot): terminals and problems are marked with real objects, so they stay through zoom and regen and never print. Each terminal gets an X and a label (`<room> <gpm> gpm`, or `<gpm> gpm (typed)`): green = room tag, yellow = typed flow, red = room tag missing. Each Size + Tag (and CHWNETEXPORT) replaces that service's problem markers: magenta X = terminal that reaches no pipe end, red X = open pipe end without a terminal, yellow line = loop edge. Freeze or turn off the layer to hide them; locking it is fine. It can't be `<Current>` or a pipe layer.
  - **Clear terminals...**: deletes every stored terminal after a `Yes/No` prompt (default No); the riser points are kept. Not covered by Undo, so answer Yes only when you mean it.
  - **Branches...**: draws branch tie-ins (see below), then returns to the dialog.
  - **Size + Tag**: pick the supply root and the return root (the riser end of each header; Enter reuses the last ones). ChwNet then sizes both networks and tags the chosen one. The command line reports the root flow, the run count and the tags placed / updated / erased, and any tag it could not write (for example on a locked layer). Problems are marked on the marker layer (see **Markers**).
- **Branches...** (button in the `CHWNET` dialog) — branch tie-ins. Settings come from the dialog's **Branches** box: return offset (480 mm: the distance along the header from the supply branch to the return branch), fitting scale (1.657: every valve is 200 mm along the pipe times this, so GV, BM and BV are always the same size), first fitting from the header (300 mm), gap between fittings (150 mm), valve label height, **Box valves** (on) and **Box padding** (0 mm = tight).
  1. Select the supply header, then the return header. A header broken at valves is several pieces: keep picking pieces, Enter when done. `Header` re-picks them later (e.g. for another corridor). Works in model space only.
  2. Click the unit's supply connection. The preview shows the supply branch (green) dropping perpendicular onto the supply header, and the return branch (red) starting 480 mm along the header and dropping onto the return header. `Flip` moves the return to the other side; `Skip` drops this unit.
  3. Accept, then pick the unit's room tag (or `Value` for a typed flow). ChwNet draws both branches as polylines on the pipe layers, places a `Gate Valve` on the supply branch and `BTU Meter` then `Balancing Valve` on the return branch, starting 300 mm off the header with 150 mm between them, each labelled `GV`, `BM`, `BV` on the valve-label layer, on the outer side of the pair so the valves sit between the labels (GV away from the return pipe, BM / BV away from the supply pipe; every label at the same distance from its pipe, so they line up whatever the symbol width), a rectangle round the valves and their labels on both pipes when **Box valves** is on (square to the branch, **Box padding** outside them, on the valve-label layer; the flow arrows stay outside), and a 200 mm flow arrow `CHW-FLOW-ARROW` at the unit end of each branch (supply: tip on the unit connection, pointing at the unit; return: tail on the unit end, pointing back to the header). The terminal is saved, so `CHWNET` sizes it without re-picking.
  4. `Undo` removes the last branch, its fittings, labels, box and terminal. Enter goes back to the dialog, where **Size + Tag** sizes the new branches.
  - A unit beyond the end of a header gets an L-bend (parallel to the header, then onto the header's end). If both headers end together the two L-bends would lie on one line, so Accept is refused: Skip and draw that branch by hand, or extend a header.
  - The return branch's start point is saved with the terminal, so CHWNET gives each return branch its own unit's flow even when units are close together.
  - Fittings missing from the drawing are inserted from `ChwNet/blocks/`. Edit `blocks.csv` (`svc,block,file,axis,length_mm,label`) to change blocks, their order, size or label; the file name must be `<block>.dwg`. `length_mm` is the symbol's fixed length along the pipe (blank = 200 mm × the dialog's fitting scale, the same for every blank row); `label` is the text placed beside it (blank = none). `axis`: `x-center` (or `x-center-rev`) = centred on the pipe, 300 mm off the header or after the previous fitting; `x-end` = the block's +X end on the unit end, +X pointing at the unit; `x-end-rev` = the block's -X end on the unit end, +X pointing back to the header (the library arrow's head is at -X, so supply uses `x-end-rev` and return `x-end`); `x-head` (`-rev`) = near edge on the header; `y-base` / `y-tip` = a symbol drawn along +Y from its base point, base (or tip) on the header.
- `CHWNETEXPORT` — pipe and fitting BOQ. It re-sizes both networks from the roots and terminals CHWNET stored (no tags are changed; it asks for a root only if none is stored), then saves `<drawing>_CHW_BOQ.csv` (you confirm the path) with two tables:
  - **Pipes**: service, size, length in metres, number of runs, and a `=SUM` total per service. Only drawn pipe counts (the bridged gaps at valve symbols are left out). Runs with no flow are listed as `no flow`; pipe not reached from the root, or in a loop, as `unsized`. Lengths are converted from the drawing units (INSUNITS in, ft, mm, cm, dm, m; unitless or other units are taken as mm, with a warning). A service with no root or no pipes is skipped with a message; if both are skipped no file is written. Loop and open-end warnings are printed, and the problem markers on the marker layer are updated.
  - **Fittings**: service, block, label, count of each `blocks.csv` fitting whose insertion point lies on the sized network (within the gap tolerance).
- `CNDEBUG` — debug log control `[On/Off/Path/Clear/Status]`.

Re-running `CHWNET` updates the existing tags in place (their position is kept) and erases tags whose run disappeared. One undo (`U`) removes a whole run's tag changes.

## Debug logging

`ChwNet/logs/chwnet_YYYYMMDD.jsonl` (gitignored). Events: `NET_READ`, `NET_TREE`, `RUN_SIZED`, `TERM_ADDED`, `TERM_REMOVED`, `DIALOG_CLOSE`, `HEADER_SET`, `BRANCH_ADDED`, `BRANCH_UNDONE`, `BRANCHES_DONE`, `TAGS_CLEARED`, `TERMS_CLEARED`, `EXPORT_COMPLETE`, `EXPORT_CANCELLED`, `EXPORT_ERROR`.
