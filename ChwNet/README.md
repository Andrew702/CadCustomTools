# CadCustomTools — ChwNet (ZWCAD)

Chilled water network sizing for single-line CHW plans. ChwNet reads the supply and return pipes you drew, takes each terminal's flow from its Rooms room (the HVAC section's CHW GPM), sums the flows from the terminals back to the riser, sizes every run with the company table **EDRC-STD-H-PD-001** (the same table Rooms uses), and places a size tag such as `ϕ50mm - 35 gpm` on each run.

The dialog's **Branches...** button draws the branch tie-ins for you: supply and return branches from each unit to the headers, with the gate valve, BTU meter and balancing valve. `CHWNETEXPORT` writes the pipe and fitting BOQ to an Excel-compatible CSV.

## Structure

- `ChwNet.lsp` — Entry point, module loader, `CHWNET` and `CNDEBUG`
- `src/cn_state.lsp` — Session defaults and per-drawing storage (terminals, roots, dialog settings) in the `CT_CHWNET` dictionary
- `src/cn_graph.lsp` — Pipe graph: endpoint snapping, tees, gap bridging, tree from the root
- `src/cn_term.lsp` — Terminal picking and room-tag flow
- `src/cn_size.lsp` — Flow sum, sizing (`common/ct_pipe.lsp`) and size tags
- `src/cn_branch.lsp` — Branches...: header picks, branch geometry (guide, straight and U tie-ins), BTU meter box insert, flow arrows
- `src/cn_export.lsp` — CHWNETEXPORT: BOQ CSV
- `blocks/` — the BTU meter box blocks `BTU-BOX-<size>-A.dwg` / `-B.dwg` (one pair per size in `box_sizes.csv`, written by `tools/zwcad_test/make_btu_boxes.py`), the valve symbols they are built from (`Gate Valve.dwg`, `BTU Meter.dwg`, `Balancing Valve.dwg`), the flow arrow `CHW-FLOW-ARROW.dwg` (no wipeout) and `blocks.csv` (the flow arrows per service)
- `src/cn_dialog.lsp`, `src/cn_dialog.dcl` — Settings dialog

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to the **Support File Search Path**. Keep the repository together: ChwNet loads `common/`.
2. `APPLOAD` `ChwNet/ChwNet.lsp`.

## Drafting the network

- Draw supply and return as separate single lines (LINE or LWPOLYLINE) on their own layers (default `AC-CHW-PIPE-S-SD` and `AC-CHW-PIPE-R-SD`).
- Branches should end on the header (a tee) or touch it. Gaps up to the **Gap tolerance** (default 100 mm) are bridged automatically when the pipe ends face each other on one line (a valve symbol breaking the pipe) or a branch end points at a nearby pipe. A pipe drawn twice is counted once.
- Keep each service a tree: one path from every terminal to the riser. Loops are reported and drawn in yellow.

## Commands

- `CHWNET` — opens the dialog. Its settings (layers, tolerances, sizing and tag options, Branches box) are saved in the drawing whenever a button other than Cancel is pressed (Apply included), and loaded again by `CHWNET` and `CHWNETEXPORT` in that drawing. A drawing that has none saved uses the last values of this session.
  - **Layers**: supply pipes, return pipes, pipe size tags, BTU meter boxes (default `CHWValveTags`). A tag layer that doesn't exist yet is listed and created when it is first used.
  - **Network**: gap tolerance, and the terminal match radius (how far a terminal may sit from the open pipe end it feeds, default 1000 mm, which covers the supply/return offset).
  - **Sizing and tags**: mm / inch, minimum size, pipe tag height, GPM decimals, **Tag: Supply / Return** (default Supply) and **Tag tie-ins** (default off). Both services are sized, but only the chosen one gets size tags: Size + Tag erases any old tags on the other one. A tie-in is the run from a unit back to the first tee or header; its flow is already on the room tag, so with **Tag tie-ins** off it is sized (and counted in the BOQ) but not tagged, and an old tag on it is erased.
  - **Terminals...**: pick each terminal (the unit's supply connection), then its room (any of the room's Rooms tags, or its boundary), or type a flow with `Value`. A picked boundary is stored as one of the room's tags (HVAC, else AREA, else FF), because a tag stays with the room when `ROOMS` UPdate moves it onto a new outline; the boundary itself is stored only when the room has no tags. Old HvacRoom tags aren't accepted: convert them with `ROOMSMIGRATE` first (Rooms). `Remove` deletes a terminal. Terminals are saved in the drawing and marked on the marker layer (green X = room, yellow X = typed flow, with the room name and GPM beside it). Several terminals of one room share its GPM equally, whichever of its tags or its boundary each was picked on, but only those that reach a pipe end: a terminal left behind by an erased branch gets nothing and is marked with a magenta X (remove it with `Remove`). Each terminal feeds one open pipe end and each open end takes one terminal (nearest pairs first). The flow is read from the room at each run, so editing the room (`ROOMSEDIT`, `ROOMSREFRESH`) updates the network. A room with no HVAC section, or with CHW off, gives 0 gpm. A terminal whose room was deleted, whose stored tag was removed (`ROOMSTAG`), whose stored boundary was replaced (a room with no tags re-measured by UPdate), or that still points at an old HvacRoom tag, counts as missing (0 gpm, red marker, a warning at Size + Tag); a tag converted by `ROOMSMIGRATE` keeps its handle, so its terminals work again.
  - **Markers** (layer popup, default `CHWMarkers`, created no-plot; the **Show markers** check box turns that layer on or off, saved with the drawing): terminals and problems are marked with real objects, so they stay through zoom and regen and never print. Each terminal gets an X and a label (`<room> <gpm> gpm`, or `<gpm> gpm (typed)`): green = room, yellow = typed flow, red = room missing. Each Size + Tag (and CHWNETEXPORT) replaces that service's problem markers: magenta X = terminal that reaches no pipe end, red X = open pipe end without a terminal, yellow line = loop edge. Freeze or turn off the layer to hide them; locking it is fine. It can't be `<Current>` or a pipe layer.
  - **Clear terminals...**: deletes every stored terminal after a `Yes/No` prompt (default No); the riser points are kept. Not covered by Undo, so answer Yes only when you mean it.
  - **Branches...**: draws branch tie-ins (see below), then returns to the dialog.
  - **Apply**: saves the dialog values (and turns the marker layer on / off) and keeps the dialog open; nothing is sized.
  - **Unsize...**: erases the size tags of the service chosen under **Tag:** (Supply / Return) after a `Yes/No` prompt with the tag count (default No), then returns to the dialog. Pipes are not changed, sizing only writes tags. One Undo step.
  - **Size + Tag**: pick the supply root and the return root (the riser end of each header; Enter reuses the last ones). ChwNet then sizes both networks and tags the chosen one. The command line reports the root flow, the run count and the tags placed / updated / erased, and any tag it could not write (for example on a locked layer). Problems are marked on the marker layer (see **Markers**).
- **Branches...** (button in the `CHWNET` dialog) — branch tie-ins. Settings come from the dialog's **Branches** box:
  - **BTU meter box**: the box size (`600x400`, `500x400`, `800x500`, ... from `blocks/box_sizes.csv`). The size also sets the **return offset**, the distance between the supply and return pipes (200 mm for 600x400 and 500x400, 250 mm for 800x500). It is shown next to the size.
  - **Box from header, no guide** (300 mm): with no guide, the box's near edge sits this far from the header nearer the unit.
  - **U width** (600 mm): for U tie-ins, the gap between the box legs and the unit legs.
  1. Select the supply header, then the return header. A header broken at valves is several pieces: keep picking pieces, Enter when done. `Header` re-picks them later (e.g. for another corridor). `Guide` picks a line or polyline (any layer) that the boxes line up on; Enter at that prompt clears it. Works in model space only.
  2. Click the unit's supply connection. The preview shows the supply branch (green), the return branch (red) one return offset along the header, and the BTU meter box (yellow). `Flip` moves the return to the other side; `Skip` drops this unit. Where the box goes:
     - **No guide:** box centred between the pipes, near edge *Box from header* from the nearer header.
     - **Guide between the headers and the unit:** both branches run straight to the unit, and the box is centred where they cross the guide.
     - **Guide behind the headers** (on the far side from the unit): each pipe runs from its header out to the box on the guide, makes a U, and comes back past the headers to the unit. The two U's are nested (U width apart) so they never cross.
     - Otherwise (the guide is between the headers, too close to one for the box, beyond the unit, or a U would be needed on an L-bend), the box uses the no-guide position. The command line says why.
     - A box that runs past the straight part of its legs (into the flow arrows at the unit, or past a bend) is still drawn, with a warning.
  3. Accept, then pick the unit's room, a tag or its boundary (or `Value` for a typed flow). ChwNet draws both branches as polylines on the pipe layers. They run straight through the box, so sizing reads them as one pipe each. It also places the BTU meter box block on the box layer, square to the branch, holding the rectangle, the `Gate Valve` (GV) on the supply pipe, and the `BTU Meter` (BM) then `Balancing Valve` (BV) on the return pipe with their labels. Flipped tie-ins use the box's B version, so the labels always read correctly. Finally, a 200 mm flow arrow `CHW-FLOW-ARROW` goes at the unit end of each branch (supply: tip on the unit connection, pointing at the unit; return: tail on the unit end, pointing back to the header). The terminal is saved, so `CHWNET` sizes it without re-picking.
  4. `Undo` removes the last branch, its arrows, its box and its terminal. Enter goes back to the dialog, where **Size + Tag** sizes the new branches.
  - **Unit past the header ends:** both pipes carry on straight out of their header ends, then turn up once into the unit. The pipe from the header nearer the unit turns up first, so the tool sets the return side and `Flip` has no effect. Where the box goes:
    - **No guide:** on the two extensions, near edge *Box from header* past the header end that sticks out farther. If the headers aren't one return offset apart, or the extensions are too short for the box, it goes on the two legs into the unit instead, *Box from header* from the header line. The command line says why.
    - **Guide that the legs into the unit cross:** the box is centred there.
    - **Guide they don't cross** (e.g. it ends before the unit): "90 into 90". The pipes go up from the header ends, one spacing apart (one extends a spacing first if needed), with the box on the guide, then run over to the unit.
    - Refused (Skip, draw it by hand) when the return header runs on past where the return turns up to the unit, when the unit isn't beyond both headers, or when the headers aren't parallel at their ends.
  - A return that alone runs past its header end still gets its own L-bend; the pipes are then not side by side, so no box is drawn and a warning says to place it by hand.
  - The return branch's start point is saved with the terminal, so CHWNET gives each return branch its own unit's flow even when units are close together.
  - **Box sizes:** add a line to `blocks/box_sizes.csv` (`size,length,width,spacing,gap`), then run `python -I tools/zwcad_test/make_btu_boxes.py` (it opens a blank drawing in ZWCAD, writes the two block files per size, and closes it without saving). Inside each box the valves are `(length - 3 x gap) / 2` long, BM and BV with a gap at each end and between them, GV centred. The labels sit on the outer side of each pipe and are shrunk to end at the box edge.
  - **Flow arrows:** `blocks.csv` (`svc,block,file,axis,length_mm,label`) lists them; only `x-end` (the block's +X end on the unit end, +X pointing at the unit) and `x-end-rev` (the -X end on the unit end, +X pointing back to the header) are used. The library arrow's head is at -X, so supply uses `x-end-rev` and return `x-end`. `length_mm` is the size along the pipe (blank = 200 mm).
- `CHWNETEXPORT` — pipe and fitting BOQ. It re-sizes both networks from the roots and terminals CHWNET stored (no tags are changed; it asks for a root only if none is stored), then saves `<drawing>_CHW_BOQ.csv` (you confirm the path) with two tables:
  - **Pipes**: service, size, length in metres, number of runs, and a `=SUM` total per service. Only drawn pipe counts (the bridged gaps at valve symbols are left out). Runs with no flow are listed as `no flow`; pipe not reached from the root, or in a loop, as `unsized`. Lengths are converted from the drawing units (INSUNITS in, ft, mm, cm, dm, m; unitless or other units are taken as mm, with a warning). A service with no root or no pipes is skipped with a message; if both are skipped no file is written. Loop and open-end warnings are printed, and the problem markers on the marker layer are updated.
  - **Fittings**: service, block, label and count of each flow arrow whose insertion point lies on the sized network (within the gap tolerance). Each BTU meter box whose centre lies within half its pipe spacing (plus the gap tolerance) of the network adds 1 `Gate Valve` (GV) to supply and 1 `BTU Meter` (BM) + 1 `Balancing Valve` (BV) to return. Supply also gets a `BTU meter box <size>` row per size.
- `CNDEBUG` — debug log control `[On/Off/Path/Clear/Status]`.

Re-running `CHWNET` updates the existing tags in place (their position is kept) and erases tags whose run disappeared. One undo (`U`) removes a whole run's tag changes.

## Debug logging

`ChwNet/logs/chwnet_YYYYMMDD.jsonl` (gitignored). Events: `NET_READ`, `NET_TREE`, `RUN_SIZED`, `TERM_ADDED`, `TERM_REMOVED`, `DIALOG_CLOSE`, `HEADER_SET`, `GUIDE_SET`, `BRANCH_ADDED`, `BRANCH_REFUSED`, `BRANCH_UNDONE`, `BRANCHES_DONE`, `TAGS_CLEARED`, `TERMS_CLEARED`, `EXPORT_COMPLETE`, `EXPORT_CANCELLED`, `EXPORT_ERROR`.
