---
name: zwcad-test
description: Run and extend the automated ZWCAD 2024 test harness in tools/zwcad_test (zwtest.py over COM, zwt.lsp helpers, cases/<suite>.py). Use after changing a tool that has a suite, when Andrew asks to test a tool in ZWCAD, or when adding test cases for a new or changed command.
---

# ZWCAD test harness

Read `tools/zwcad_test/README.md` for how it works and how to write a suite.

## Rules (confirmed by Andrew)
- **Ask Andrew before every run.** Say which suite and cases will run, and that ZWCAD will be busy for about a minute. The run drives his live ZWCAD.
- The harness opens a new blank drawing and closes it without saving. Never point it at, or save, one of his drawings.
- Run: `python -I tools/zwcad_test/zwtest.py <suite> [--case id]`. For long suites, run it in the background.
- After the run, read the terminal table. For failures, read `tools/zwcad_test/out/<suite>-<stamp>.json` (dumps per case) and the tool log with the `cad-debug-analyzer` skill.
- A FAIL can be a tool bug or a wrong case. Check the dump before changing tool code. If a fix would change tool behaviour, ask Andrew.
- If the driver prints a WARNING about drawings or reactivation, tell Andrew.

## Probe findings (ZWCAD 2024)
- `SendCommand` blocks until the command ends, which is why the driver uses a worker thread. ESC from a second COM connection cancels the command.
- `chr(27)` embedded in the input string cancels too. `entsel` accepts typed points.
- `entsel` **misses** a typed point that lands in a linetype gap. On dashed sources, pick on a dash (first run 2026-12-01: `line_general` and `arc_linetype` failed this way). It also misses TEXT between glyph strokes; for text, preselect with `(sssetfirst nil (ssadd *zwt-src*))` before `CS`.
- `entsel` also misses a typed point that is **off screen**. The blank test drawing's view depends on which drawing was active before, so a suite that picks far from the origin zooms to a fixed window in `COMMON_SETUP` (chwnet: `vla-ZoomWindow` -1000,-3000 .. 16000,4000; 2026-12-02 the L-bend picks at x 12000 failed without it). The harness also needs every case's setup to create at least one entity ("source fixture missing").

Dumps include `vla_<Prop>` keys (`*zwt-vla-props*` in zwt.lsp) for overrides that plain DXF groups don't show, e.g. `vla_ArrowheadSize`, `vla_DimensionLineColor`.

## Suites
| Suite | Tool | Cases |
| --- | --- | --- |
| `createsimilar` | CreateSimilar | general props, LWPOLYLINE width/plinegen, CIRCLE thickness, ARC, ELLIPSE, ByLayer/ByBlock, locked layer, XDATA None/ThirdParty/All, TEXT Left/MC/Left-after-MC/Aligned, MTEXT, block with attribute (normal, mirrored, uniform scale), REGION → COPY, DIMLINEAR/DIMALIGNED/DIMRADIUS/DIMORDINATE with style ZWT_DS + DIMCLRD override, LEADER, MULTILEADER (+ non-current style), LEADER with MTEXT, override leak, DIMDIAMETER/DIMANGULAR/DIMARC/DIMJOGGED, old 2D POLYLINE, HATCH pattern/solid, gradient skip, TABLE, WIPEOUT |
| `chwnet` | ChwNet | CHWNET can't be driven (DCL), so cases set terminals + `*cn-*` globals and call `cn-size-network` inside a CHWNET log run: tee, polyline vertex, 72 mm gap pair, 72 mm gap tee, cross tee, 60 mm end stub, duplicate pipe, one Rooms room shared by terminals on its tag and its boundary, stale terminal on a shared room, terminal on an old HvacRoom tag counted as missing, persistent markers (`*cn-mark-on*` is "0" in every other case), Clear terminals (test command `ZWTCNCLR`), tie-ins untagged, loop warning, re-run updates tags in place; Branches... (test-only command `ZWTCNBR` = `cn-branch-loop` inside a CHWNET log run): basic branch (arrows + BTU box 600x400 insert, no guide), Flip (box variant B), guide between header and unit (straight, box on the guide), guide behind the headers (nested U, exact polyline vertices), guide too close (fallback + note), unit past the header ends (`cn-end-plan`: `ext` box on the extensions, `ext_legs` box on the legs into the unit, Flip ignored, `ext_guide`, `ll_guide` "90 into 90", return header running on refused; 32/32 on 2026-12-09), header in two pieces, return sizing with units 500 mm apart, Undo (removes the box), branches then sizing; CHWNETEXPORT core (`cn-export-boq` to `out/chwnet_boq.csv`): lengths per size, totals, arrows, BTU box valves and box rows. `cn-erase-tags` (untagged service). `check_dump` checks size/gpm per tag against EDRC, branch polylines, and insert points/rotations of the arrows and boxes. Needs `ChwNet/blocks/BTU-BOX-600x400-A/B.dwg` (`make_btu_boxes.py`) |
| `floormodel` | FloorModel | FMCONFIG/FMROLE/FMLAYERS/FMCHECK can't be driven (DCL), so cases call the `fm-` functions and fail through `zwt-fm-chk` (`zwt-fail` on nil): loaded, polygon area, overlap (crossing / touching / nested / same), config value checks, JSON numbers, xref prefix strip, exterior-wall rule, and a Floor Config polyline built into a model with no errors and an `uncovered_area` warning |
| `rooms` | Rooms | ROOMS/ROOMSTAG/ROOMSEDIT/ROOMSDELETE open dialogs or prompts, so cases set the `*rm-*` session globals in `COMMON_SETUP` and call the functions, failing through `zwt-rm-chk` / `zwt-rm-try` (`zwt-fail` on nil or on a LISP error): room data round trip (full, room named "HVAC"), calc values and manual GPM / count kept, `rm-new-room` views (types, label text, links), numbering, refuse existing room, `rm-undo-new`, `rm-refresh-room` after a stretch, `rm-check-all` stale then clean, `rm-delete-room`; ROOMSMIGRATE (`rm-mig-run` on old HVAC tags made with entmake + ROOMTAG_DATA): linked tag converted in place, two HVAC tags stopped, manual GPM, Min Dia, constant text single / multi-line, unlinked tag left, joins an existing room, Report unchanged, locked layer stopped (Report and Migrate); numbering and start numbers, floors (v3 round trip, v2 read, prefix label, per-floor numbering, duplicates by floor), ROOMSMASS via `rm-mass-apply` / `rm-mass-run` (floor only-unassigned, tag swap, GPM manual / Recompute / ton factor, section-off refusal, type keeps number); each case ends with `(zwt-rm-clean)`; match tag text with `vl-string-search` (in `wcmatch` `#` is any digit). 28/28 on 2026-12-08 |
| `simpledist` | SimpleDistribution | SDIST opens a dialog, so cases call the `sd-` functions and fail through `zwt-sd-chk` (`zwt-fail` on nil); test blocks `ZWT_GRL` / `ZWT_HGR` defined in `COMMON_SETUP`: run distances (max, count, fixed, start past the end), short-line fallback, corner clearance on an L polyline, closed-curve merge, poses (both sides rot180 / mirror, centered upright on a reversed line, one side by point), apply + re-run replace + other block + `sd-export-csv` counts. 7/7 on 2026-12-09 (Mirrored inserts not exercised: poses only) |

New tool or command: add or extend `cases/<suite>.py`, and add a row here.
