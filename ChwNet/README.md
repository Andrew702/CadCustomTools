# CadCustomTools — ChwNet (ZWCAD)

Chilled water network sizing for single-line CHW plans. ChwNet reads the supply and return pipes you drew, takes each terminal's flow from its HvacRoom room tag, sums the flows from the terminals back to the riser, sizes every run with the company table **EDRC-STD-H-PD-001** (the same table HvacRoom uses), and places a size tag such as `ϕ50mm - 35 gpm` on each run.

`CHWBRANCH` draws the branch tie-ins for you: supply and return branches from each unit to the headers, with the gate valve, BTU meter and balancing valve. `CHWNETEXPORT` writes the pipe and fitting BOQ to an Excel-compatible CSV.

## Structure

- `ChwNet.lsp` — Entry point, module loader, `CHWNET` and `CNDEBUG`
- `src/cn_state.lsp` — Session defaults and per-drawing storage (terminals, roots) in the `CT_CHWNET` dictionary
- `src/cn_graph.lsp` — Pipe graph: endpoint snapping, tees, gap bridging, tree from the root
- `src/cn_term.lsp` — Terminal picking and room-tag flow
- `src/cn_size.lsp` — Flow sum, sizing (`common/ct_pipe.lsp`) and size tags
- `src/cn_branch.lsp` — CHWBRANCH: header picks, branch geometry, fittings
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
  - **Layers**: supply pipes, return pipes, pipe size tags, valve labels (CHWBRANCH's GV/BM/BV; default `CHWValveTags`). A tag layer that doesn't exist yet is listed and created when CHWNET / CHWBRANCH runs.
  - **Network**: gap tolerance, and the terminal match radius (how far a terminal may sit from the open pipe end it feeds, default 1000 mm, which covers the supply/return offset).
  - **Sizing and tags**: mm / inch, minimum size, pipe tag height, GPM decimals, tag supply / tag return.
  - **Terminals...**: pick each terminal (the unit's supply connection), then its HvacRoom room tag, or type a flow with `Value`. `Remove` deletes a terminal. Terminals are saved in the drawing; green X = room tag, yellow X = typed flow. Several terminals on one room tag share its GPM equally. Each terminal feeds one open pipe end and each open end takes one terminal (nearest pairs first). The flow is read from the tag at each run, so updating a room tag updates the network.
  - **Size + Tag**: pick the supply root and the return root (the riser end of each header; Enter reuses the last ones). ChwNet then sizes and tags both networks. The command line reports the root flow, the run count and the tags placed / updated / erased, and any tag it could not write (for example on a locked layer). Red X = open pipe end with no terminal; yellow line = loop edge.
- `CHWBRANCH` — branch tie-ins. Settings come from the CHWNET dialog's **Branches** box: return offset (480 mm), fitting scale (1.657), first fitting from the header (300 mm), gap between fittings (150 mm), valve label height.
  1. Select the supply header, then the return header. A header broken at valves is several pieces: keep picking pieces, Enter when done. `Header` re-picks them later (e.g. for another corridor). Works in model space only.
  2. Click the unit's supply connection. The preview shows the supply branch (green) dropping perpendicular onto the supply header, and the return branch (red) starting 480 mm along the header and dropping onto the return header. `Flip` moves the return to the other side; `Skip` drops this unit.
  3. Accept, then pick the unit's room tag (or `Value` for a typed flow). ChwNet draws both branches as polylines on the pipe layers, places a `Gate Valve` (250 mm) on the supply branch and `BTU Meter` then `Balancing Valve` on the return branch, starting 300 mm off the header with 150 mm between them, each labelled `GV`, `BM`, `BV` beside it on the valve-label layer, and a 200 mm flow arrow `CHW-FLOW-ARROW` at the unit end of each branch (supply: tip on the unit connection, pointing at the unit; return: tail on the unit end, pointing back to the header). The terminal is saved, so `CHWNET` sizes it without re-picking.
  4. `Undo` removes the last branch, its fittings and its terminal. Enter finishes.
  - A unit beyond the end of a header gets an L-bend (parallel to the header, then onto the header's end). If both headers end together the two L-bends would lie on one line, so Accept is refused: Skip and draw that branch by hand, or extend a header.
  - The return branch's start point is saved with the terminal, so CHWNET gives each return branch its own unit's flow even when units are close together.
  - Fittings missing from the drawing are inserted from `ChwNet/blocks/`. Edit `blocks.csv` (`svc,block,file,axis,length_mm,label`) to change blocks, their order, size or label; the file name must be `<block>.dwg`. `length_mm` is the symbol's length along the pipe (blank = the dialog's fitting scale); `label` is the text placed beside it (blank = none). `axis`: `x-center` (or `x-center-rev`) = centred on the pipe, 300 mm off the header or after the previous fitting; `x-end` = drawn along +X, tip on the unit end, pointing at the unit; `x-end-rev` = tail on the unit end, pointing back to the header; `x-head` (`-rev`) = near edge on the header; `y-base` / `y-tip` = a symbol drawn along +Y from its base point, base (or tip) on the header.
- `CHWNETEXPORT` — pipe and fitting BOQ. It re-sizes both networks from the roots and terminals CHWNET stored (no tags are changed; it asks for a root only if none is stored), then saves `<drawing>_CHW_BOQ.csv` (you confirm the path) with two tables:
  - **Pipes**: service, size, length in metres, number of runs, and a `=SUM` total per service. Only drawn pipe counts (the bridged gaps at valve symbols are left out). Runs with no flow are listed as `no flow`; pipe not reached from the root, or in a loop, as `unsized`. Lengths are converted from the drawing units (INSUNITS in, ft, mm, cm, dm, m; unitless or other units are taken as mm, with a warning). A service with no root or no pipes is skipped with a message; if both are skipped no file is written. Loop and open-end warnings are printed and stay marked on screen until a regen.
  - **Fittings**: service, block, label, count of each `blocks.csv` fitting whose insertion point lies on the sized network (within the gap tolerance).
- `CNDEBUG` — debug log control `[On/Off/Path/Clear/Status]`.

Re-running `CHWNET` updates the existing tags in place (their position is kept) and erases tags whose run disappeared. One undo (`U`) removes a whole run's tag changes.

## Debug logging

`ChwNet/logs/chwnet_YYYYMMDD.jsonl` (gitignored). Events: `NET_READ`, `NET_TREE`, `RUN_SIZED`, `TERM_ADDED`, `TERM_REMOVED`, `DIALOG_CLOSE`, `HEADER_SET`, `BRANCH_ADDED`, `BRANCH_UNDONE`, `EXPORT_COMPLETE`, `EXPORT_CANCELLED`, `EXPORT_ERROR`.
