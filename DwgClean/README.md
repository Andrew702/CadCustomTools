# CadCustomTools — DwgClean (ZWCAD)

Cleans a drawing's layers and blocks to one standard, and helps decide what each layer really holds.
DwgClean reads the drawing and moves objects; the judgement on messy layers comes from Claude, who
looks at a `DCLEXPORT` of the drawing (pictures and data per layer) and writes rules or per-object
moves for you to review in the `DWGCLEAN` preview.

## Structure

- `DwgClean.lsp` — entry point, module loader, `DWGCLEAN` / `DCLEXPORT` / `DCLDEBUG`
- `standards.csv` — the shared standard (example rows until the architectural standard is built)
- `viewer.html` — the export viewer, copied into every export
- `src/dcl_csv.lsp` — standards file, actions file, name wildcards
- `src/dcl_scan.lsp` — reads the drawing and builds the change plan (changes nothing)
- `src/dcl_blkcmp.lsp` — block copy names and content comparison (duplicates)
- `src/dcl_apply.lsp` — applies a plan (one command, one `U`)
- `src/dcl_flags.lsp` — geometry flags (likely wall / door / window / annotation / furniture)
- `src/dcl_svg.lsp`, `src/dcl_export.lsp` — `DCLEXPORT` pictures and profiles
- `src/dcl_dialog.lsp`, `src/dcl_dialog.dcl` — the preview dialog
- `src/dcl_log.lsp` — logger wrapper

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to the **Support File Search Path**. Keep the repository together:
   the tool loads shared code from `common/`.
2. `APPLOAD` `DwgClean/DwgClean.lsp`.

## Commands

- `DWGCLEAN` — reads the standard, scans the drawing, shows every change in a preview, applies on **Apply**.
- `DCLEXPORT` — writes per-layer pictures and data next to the drawing for Claude (the drawing is not changed).
- `DCLDEBUG` — debug log control: `On` / `Off` / `Path` / `Clear` / `Status`.

## The standard (`standards.csv` / `dwgclean.csv`)

`DwgClean/standards.csv` is the shared standard. A `dwgclean.csv` next to a drawing is used instead
(a project's own standard). Edit them in Excel; `,` or `;` separators both work; lines starting with `#`
are notes. The first row that matches wins, so put specific rows first.

| Column | Meaning |
| --- | --- |
| `Type` | `LAYER`, `BLOCK` or `OBJECT` |
| `Old` | the name now, with `*` and `?` wildcards (other characters are literal, case doesn't matter). For `OBJECT` rows: the layer the objects are on now |
| `Match` | `OBJECT` rows only: what to move. `INSERT:*DOOR*` (blocks by name), `TEXT,MTEXT,DIMENSION` (object types), `HATCH:AR-CONC` (hatch pattern), `COLOR:1` (ACI colour, `ByLayer`, `ByBlock`). `PLINE` covers both polyline types, `MLEADER` = multileader |
| `New` | the standard name (for `OBJECT` rows: the layer to move to) |
| `Color` | ACI `1`–`255` or `R,G,B` (in quotes in the CSV) |
| `Linetype` | loaded from `zwcadiso.lin` / `zwcad.lin` when missing |
| `Lineweight` | mm (`0.25`) or `Default` |
| `Plot` | `Y` / `N` |
| `Description` | layer description |

Empty property cells leave that property as it is. Several rows may share one `New` name; the layer's
properties come from the first of them.

## DWGCLEAN

The preview lists, in order:

1. **Object moves**: rows from Claude's actions file `<dwg>_dcl_actions.csv` (`Handle,Target,Reason`)
   first, then `OBJECT` rules. Rules also reach inside block definitions (every insert of that block
   changes). Objects on layer `0` and `Defpoints` are never moved by a rule.
2. **Layers**: a `LAYER` row renames the layer when the new name is free; otherwise its objects merge
   into the existing layer (model, layouts, inside blocks, attributes) and the old layer is deleted.
   Several old layers into one new name: the first is renamed, the rest merge in. A row whose target is
   itself renamed away is reported as a conflict and skipped. Xref layers, `0` and `Defpoints` are never
   touched.
3. **Mixed layers** (objects of more than one kind: annotation / blocks / geometry / other, counted after
   the object moves) keep their `LAYER` row off: select them in the **Mixed layers** list to apply it.
4. **Duplicate blocks**: copies named `Door_2`, `Door-2`, `Door(2)`, `Xref$0$Door` or pasted `A$C…`
   with the same contents (same base point, objects, layers inside, attribute tags; 0.001 tolerance;
   colours ignored) merge into one block, named `Door` (or the standard name). Inserts keep their handle.
5. **Block rows**: rename when the new name is free; when it already exists as another block, the inserts
   are pointed at it (handle and XDATA kept) and attribute values carry over by tag. Values whose tag
   the standard block doesn't have are listed as **LOST value** before you apply. Dynamic blocks are
   renamed only, never merged or redirected.
6. **Unmapped** layers are listed only.

**Apply** changes everything in one command: one `U` undoes it. Locked layers are unlocked while it
works; afterwards an existing layer keeps its own lock, a new layer takes the first old layer's state.
**Reset to ByLayer** (off by default) sets colour, linetype and lineweight overrides on the standard
layers' objects back to ByLayer. **Export list** saves the preview as `<dwg>_dcl_preview.csv`.

## DCLEXPORT and Claude

Run `DCLEXPORT` on a saved drawing. It writes `dwgclean\<dwg name>\` next to the drawing:
`profile.json` (per layer: counts by type, top blocks, colours, hatch patterns, text samples, mixed,
geometry flags with sample handles, the current CSV match), `background.svg`, `layers\L<n>.svg` and
`viewer.html` (open it in a browser: one layer at a time over the whole drawing, tiles for big layers).

Then tell Claude "map this export". Claude writes `<dwg>_dcl_proposed.csv` (rows with Confidence and
Reason: copy the ones you accept into `dwgclean.csv` or `standards.csv`) and, for objects no rule
describes, `<dwg>_dcl_actions.csv`, which `DWGCLEAN` shows in its preview. Run `DCLEXPORT` again
afterwards so Claude can check what is left.

Geometry flags are hints only (nothing moves on them): **wall** (parallel lines 100–400 mm apart over
500 mm), **door** (60–120° arc of radius 600–1200 mm with its leaf line, or a block holding one),
**window** (2–4 parallel lines of one length 300–3000 mm), **annotation** (text and dimensions on a
mostly non-annotation layer), **furniture** (the same block or closed shape 5 or more times).
Lengths follow the drawing units (`INSUNITS`).

## Debug logging

`DCLDEBUG On` writes `DwgClean/logs/dwgclean_YYYYMMDD.jsonl` (events `dcl_standard`, `dcl_scan`,
`dcl_apply`, `dcl_lost_value`, `dcl_export`).
