---
name: dwg-clean
description: Technical documentation and debugging reference for the ZWCAD DwgClean AutoLISP tool (DWGCLEAN, DCLEXPORT, DCLDEBUG), which cleans a drawing's layers and blocks to a CSV standard (rename / merge layers, OBJECT rules that split misused layers, duplicate block merge, block rename / redirect) and exports per-layer JSON profiles + SVG pictures for Claude to judge. Use when modifying, troubleshooting, or auditing DwgClean, standards.csv / dwgclean.csv, the actions file, DCLEXPORT output, or DwgClean JSONL debug logs, or when Andrew asks to map a DCLEXPORT export.
---

# DwgClean (ZWCAD AutoLISP Tool)

User docs: `DwgClean/README.md`. Prefix `dcl-`. Commands `DWGCLEAN`, `DCLEXPORT`, `DCLDEBUG`.

## Decisions (confirmed by Andrew 2026-12-16/17)
- The tool queries and moves; **Claude judges** each layer from a `DCLEXPORT` (JSON + SVG). Rules first (`<dwg>_dcl_proposed.csv`, Andrew copies accepted rows), per-handle moves for leftovers (`<dwg>_dcl_actions.csv`, read by DWGCLEAN, the preview is the review). Nothing Claude writes is applied without the preview.
- Standard = CSV (`standards.csv`, overridden by `dwgclean.csv` next to the DWG). Current drawing only. Preview then Apply, one undo.
- Unmapped layers: report only. ByLayer reset: dialog toggle, off. Purge only what the run emptied.
- Duplicates: copy-name pattern AND same contents (0.001, attribute tags, layers inside; colour ignored). Survivor: the base name / standard name.
- BLOCK row onto an existing different block: redirect, values by tag, lost values listed. Dynamic blocks: rename only.
- Skip xref-dependent layers/blocks, layer 0, Defpoints. OBJECT rules reach inside block definitions.
- Locked/frozen: processed; existing layer keeps its state, new layer takes the first old layer's.
- Mixed layers flagged, their LAYER row needs a tick. Geometry: flags only.
- Naming: AIA/NCS. First standard: architectural background, built with Andrew.
- Choices made while building (2026-12-17, to confirm): mixed = >1 of annotation / block / geometry (hatch counts as geometry) / other; OBJECT rules skip layer 0 / Defpoints; window flag doesn't check the wall gap; two `A$C` paste copies alone don't merge; the ByLayer reset keeps ByBlock values.
- Safety rules (review 2026-12-17): `dcl-apply` runs its steps in `vl-catch-all-apply` and always relocks (`*dcl-lock-states*`, also from DWGCLEAN's `*error*`); a BLOCK redirect whose target is itself sent elsewhere, or that holds the source (nested), is a conflict; a failed layer rename leaves its whole group; redirects run in one pass per batch, ATTSYNC right after its batch.

## Modules
| File | Role |
| --- | --- |
| `dcl_csv.lsp` | `dcl-std-path` (project `dwgclean.csv` else shared), `dcl-std-load` -> `(rows errors)`, row accessors `dcl-row-*` (row = `(type old match new color ltype lw plot desc line)`), `dcl-name-match-p` (only `*` `?` wild; exact compare without them), `dcl-valid-name-p` (`\U+XXXX` allowed), `dcl-actions-load`, `dcl-first-row`, `dcl-props-row` |
| `dcl_blkcmp.lsp` | `dcl-blk-base` (strip `X$0$`, `_N`, `-N`, `(N)`), `dcl-blk-paste-p`, `dcl-blk-sig` (base point + sorted entity sigs), `dcl-blk-same-p`, `dcl-blk-tags`, `dcl-blk-dup-groups` |
| `dcl_scan.lsp` | `dcl-scan rows actions` -> plan alist (`moves`, `layers`, `blocks`, `lost`, `attsync`, `skipped`, `inserts`); `dcl-layer-plan layers ticked` -> groups `rename` / `merge` / `case` / `conflict`; enumeration `dcl-space-ents` (ssget _X), `dcl-all-blocks` (anonymous incl., xref excl.), `dcl-block-ents`, `dcl-subents`, `dcl-ins-name` (EffectiveName for `*U`) |
| `dcl_apply.lsp` | `dcl-apply plan rows ticked byLayer` -> result alist; `dcl-rename` checks the target name first |
| `dcl_flags.lsp` | `dcl-layer-flags ents` -> `((flag count handles) ...)`; `dcl-mm-per-unit` |
| `dcl_svg.lsp` | `dcl-svg-ent`, `dcl-svg-write`, `dcl-xml`, `dcl-plain-text` |
| `dcl_export.lsp` | `dcl-export rows errs std`, `dcl-layer-profile`, `dcl-group-by-layer`, `dcl-ascii` |
| `dcl_dialog.lsp` | `dcl-dialog plan errs std` -> `(status ticked byLayer)`, `dcl-preview-rows`, `dcl-preview-export` |

Plan `moves` entry: `(ename target how lineOrReason where oldLayer)`, how `handle`/`rule`, where `Model` / `Paper:<layout>` / `Block:<name>` / `""`. `layers` entry: `(name target kind rowLine mixed cats count)`, kind `map` / `keep` / `none`. `blocks` op: `("dup" survivor finalName members)`, `("rename" src new note)`, `("redirect" src target "")`, `("conflict" src target why)`. `lost`: `(handle block tag value)`.

## ZWCAD 2024 facts (probe 2026-12-17, `tools/zwcad_test/probe_dwgclean*.py`)
- Renaming a block onto a taken name (even case-only) makes a DUPLICATE; a layer rename onto a taken name silently does nothing. Always check names first (`dcl-rename`).
- Objects on a locked layer can't be relayered (vla error / entmod nil): unlock first. Frozen is fine. A layer used inside a block, or the current layer, can't be deleted.
- `entmod` group 2 on an INSERT keeps handle, XDATA and old ATTRIBs; `ATTSYNC _N <block>` keeps values by tag, adds missing tags, drops extra ones.
- A `c:` command is one undo step. Non-ASCII names reach LISP as `\U+XXXX` text; `tblsearch` accepts that form (any hex case); `wcmatch` matches on the characters, so `*\U+062C*` works. TEXT stores `\U+00E7` as the ANSI byte. `open` has no UTF-8 mode: export files are ASCII (`&#x..;` in SVG, `\u00XX` in JSON).
- `entlast` after an INSERT's SEQEND returns the INSERT.
- Big drawings: never `(apply 'append ...)` / `(apply 'strcat ...)` over a list that grows with the drawing (a ~15k-argument call is suspected of crashing ZWCAD); never a running alist (`dcl-bump`, `subst`) per object, never pairwise loops over a layer. Count with one sort (`dcl-count-keys`), pair with sorted sweeps / cells (`dcl-flag-wall` / `-window` / `-door`). The first real export (40k objects, 2026-12-17) took 6 min 17 s before these fixes. `dcl_export` logs `ms` per stage (scan, group, profiles, flags, pictures, json; flags is part of profiles, not added to it).

## Mapping a DCLEXPORT (Claude's procedure)
1. Read `<dwg folder>/dwgclean/<dwg>/profile.json`: `standard` (what applies now), `layers[]` (`types`, `blocks`, `colors`, `hatch_patterns`, `text_samples`, `categories`, `mixed`, `flags` with `handles`, `csv`, `object_rule_moves`, `actions_moves`, `extents`, `tiles`, `objects` {handle: [type, point]} when <= 300), `blocks[]` (`inserts`, `dynamic`, `tags`, `duplicate_of`).
2. Look at the pictures: open `viewer.html?layer=<n>` (1-based, in `layers` order) in the browser pane and screenshot; `&view=x0,y0,x1,y1` zooms to a window in drawing units, `&bg=0` hides the background; use the tile buttons for big layers. The pane shows `file://` pages only as static snapshots and headless Edge writes nothing here, so serve the export folder over localhost: a `.claude/launch.json` entry running `python -I -m http.server 8765 --bind 127.0.0.1 --directory "<export folder>"`, then `preview_start` by name (delete the entry afterwards; it is machine-specific). Screenshots come back about 700-800 px wide: zoom to one floor at a time. Layer extents (and `objects` points) show where the floors sit; stray objects far away make the whole-drawing view useless. For a closer look at specific handles, read-only COM queries of Andrew's open drawing are allowed (never write).
3. Decide per layer what it holds (AIA/NCS names, e.g. `A-WALL`, `A-DOOR`, `A-GLAZ`, `A-FURN`, `A-ANNO-TEXT`, `A-ANNO-DIMS`). Prefer rules (`LAYER` for a clean layer, `OBJECT` with `Match` to split a mixed one) so the next drawing from the same architect cleans itself.
4. Write `<dwg folder>/<dwg>_dcl_proposed.csv`: the standards columns plus `Confidence` (High/Medium/Low) and `Reason`. Write it in the ANSI code page (cp1252); keep names exactly as in the JSON (`\U+XXXX` form).
5. Objects no rule can describe: `<dwg folder>/<dwg>_dcl_actions.csv` with `Handle,Target,Reason`.
6. Tell Andrew to copy accepted rows into `dwgclean.csv` / `standards.csv` and run `DWGCLEAN`; after Apply, ask for a new `DCLEXPORT` and check what is left (unmapped, mixed, flags on the wrong layers).

## Log events (`DwgClean/logs/dwgclean_YYYYMMDD.jsonl`)
| Event | Data |
| --- | --- |
| `dcl_standard` (WARN if errors) | `path`, `source` (project / shared / none), `rows`, `actions`, `errors` |
| `dcl_scan` | `moves`, `layers_mapped`, `layers_mixed`, `layers_unmapped`, `block_ops`, `lost_values` |
| `dcl_lost_value` (WARN) | `handle`, `block`, `tag`, `value` |
| `dcl_apply` (WARN if problems) | `ticked`, `bylayer_on`, `moved`, `layers_renamed`, `objects_relayered`, `layers_deleted`, `blocks_renamed`, `inserts_redirected`, `blocks_deleted`, `attsync`, `props_set`, `bylayer` (objects reset), `problems` |
| `dcl_export` | `folder`, `layers`, `objects`, `ms` (per stage: scan, group, profiles, flags, pictures, json; flags is part of profiles, not added to it) |
RUN_END outcomes: `applied`, `cancelled`, `no_standard`, `exported`, `failed`.

## Tests
Suite `tools/zwcad_test/cases/dwgclean.py` (25 cases, 25/25 on 2026-12-17; `speed_flags` compares the sweep flags with the old pairwise ones kept in `tools/zwcad_test/probe_dcl_flags_old.lsp` (same counts, ~20x faster; 15k segments in 2-4 s) and the native-sort counter with the alist one (15 ms vs 6.4 s on 50k keys), timings in `out/dwgclean_timing.txt`; `defs_cache` checks block <defs> render once per export. Earlier, after the autolisp-reviewer fixes: error-safe relock, BLOCK chain / cycle conflicts, nested-block duplicates, case-only block rename through a temp name, lost values of merged copies, UTF-8 BOM header). Not covered: the dialog (DCL), a full `dcl-export` (needs a saved drawing), dynamic blocks, xref layers.
