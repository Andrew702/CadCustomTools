# CadCustomTools — SimpleDistribution (ZWCAD)

Places a block along single lines at a spacing, rotated to each line. First use: grilles on duct
centerlines. The same command works for diffusers, hangers, flow arrows, labels, sprinklers on a
branch line, luminaires on a row line, and so on.

## Structure

- `SimpleDistribution.lsp` — entry point, module loader, `SDIST` / `SDEXPORT` / `SDDEBUG`
- `src/sd_state.lsp` — dialog settings saved in the drawing (`vlax-ldata`, dictionary `CT_SIMPLEDIST`)
- `src/sd_calc.lsp` — positions along a curve: spacing modes, corner clearance, side and rotation
- `src/sd_place.lsp` — line selection, preview, inserts, `SDIST_DATA` XDATA, re-run replace
- `src/sd_dialog.lsp`, `src/sd_dialog.dcl` — the SDIST dialog
- `src/sd_export.lsp` — the SDEXPORT count CSV
- `src/sd_log.lsp` — logger wrapper

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to the **Support File Search Path**. Keep the repository together:
   the tool loads shared code from `common/`.
2. `APPLOAD` `SimpleDistribution/SimpleDistribution.lsp`.

## Commands

- `SDIST` — dialog, select lines (model space only), (pick a side), preview, insert.
- `SDEXPORT` — writes a count CSV of every block placed by `SDIST`.
- `SDDEBUG` — debug log control: `On` / `Off` / `Path` / `Clear` / `Status`.

## SDIST

1. **Block**: choose from the blocks defined in the drawing, or **Pick <** an inserted block (takes its
   name, scale and layer). Without Pick the blocks go on the current layer.
2. **Spacing** (each selected line is one run, measured along its whole length, arcs included):
   - **Max spacing (equal)**: the fewest blocks that keep the spacing, spaced equally, half a gap at
     each end. 9000 line, 3000 → blocks at 1500, 4500, 7500.
   - **Count**: N blocks, same half gaps at the ends.
     With **Count is the total over all lines** on, N is split over all the selected lines by length,
     so the spacing is about the same everywhere: 20 on three equal lines → 7 + 7 + 6. Leftover blocks
     go to the lines with the largest share left (on a tie, the longer line). A total below the line
     count leaves the shortest lines empty (their old blocks are still replaced). With Both sides the
     total counts positions (20 → 40 blocks). The total is counted before corner clearance: two
     positions that slide onto the same spot become one, so you can end up with a few blocks fewer.
   - **Fixed spacing**: first block at the start offset, then every spacing while it stays on the line.
   - **Corner clearance**: a block closer than this to a polyline corner slides away to that distance
     (0 = off). Line ends are not corners; a closed polyline's start vertex is.
   - A line too short for anything gets one block at its middle (not with a total count).
   - Two positions that end up on the same spot (closed polylines, sliding near a corner) become one.
3. **Position**:
   - **Centered**: on the line; the angle is turned so blocks are never upside down.
   - **One side**: offset by the side offset; after OK you pick a point, and on each line the block goes
     to the side where that point is. The block's +Y points away from the line.
   - **Both sides** (needs a side offset above 0): the 2nd side is **Rotated 180 deg** (back to back, +Y away), **Mirrored** across the
     line, or the **Same rotation**.
   - **Extra rotation**: 0 / 90 / 180 / 270 added to every block.
4. **Also every line on the selected lines' layers**: adds every LINE / polyline / ARC / SPLINE on those
   layers in model space.
5. A preview shows each position (cross, yellow tick = block X axis, cyan tick = block +Y; green crosses
   are the 2nd side). **Accept** inserts, **Settings** returns to the dialog with the same lines,
   **Cancel** stops, **CMd** (type `CM`) runs ZWCAD commands without leaving (`Command to run <back>:`
   asks again after each one, Enter comes back; Esc ends only that command; LISP commands such as `ROOMS`,
   `U` / `UNDO` and commands that open or close drawings are refused), then plans the same lines again (erased ones dropped, same side point) and shows the
   preview. One UNDO undoes the whole insert.

Running SDIST again on a line replaces that line's earlier blocks **of the same name** only, so grilles
and hangers can share a duct. Old blocks on locked layers are kept and reported; SDIST refuses to
run when the insert layer itself is locked. Copying a line together
with its blocks: the copies still point at the original line.

Settings are saved in the drawing. Defaults: max spacing 3000, count 3 (per line), start offset 1500, clearance 300,
scale 1, centered, side offset 0, 2nd side rotated 180, extra rotation 0.

## SDEXPORT

CSV with two tables: **Totals** (block, layer, count) and **Lines** (line handle, line layer, length,
mode — `max`, `count`, `total`, `fixed` or `fallback` —, spacing used, block, count). A line erased since shows `(deleted)`.

## Debug Logging

Every run is written to `SimpleDistribution/logs/simpledistribution_YYYYMMDD.jsonl` (gitignored). Logging
is on by default; `SDDEBUG` turns it off, shows the path or clears old files. Events: `sd_settings`,
`sd_selection`, `sd_line` (per line), `sd_line_skipped`, `sd_replace`, `sd_insert`, `sd_export`, `NESTED_CMD`.
