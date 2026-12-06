# Plan: MEP shaft placement (FloorModel + shaft optimizer)

Status: **Phase 0 done** (commits `84301db`, `6840a38`, `5060011`). **Phase 1 approved 2026-12-06 and in progress.** Started 2026-12-03.

Goal: propose shaft openings for CHW risers on a typical floor, the way a mechanical MEP engineer would, using room types, geometry and heights. Prototype first, improvable later (ML learns from Andrew's corrections).

The work has four phases. Phase 0 is built and Phase 1 is fully specified below. Phase 2 and Phase 3 still have open questions.

| Phase | What | Touches |
|---|---|---|
| 0. Clean room data | Fixed room-type list, tag ↔ boundary link, no tag ↔ tag links | `common/`, HvacRoom, RoomTag, FireSprinkler, CreateSimilar |
| 1. FloorModel (`fm-`) | Translate a drawing into `floor_model.json` | New tool `FloorModel/` |
| 2. Shaft optimizer | Read `floor_model.json`, propose shafts, draw them | New tool + Python |
| 3. Feedback → ML | Record Andrew's edits, learn rule weights | Shaft tool |

---

## Assumptions

### Confirmed by Andrew
1. **Architecture:** ZWCAD AutoLISP ↔ Python optimizer, exchanging JSON files.
2. **Approach:** engineering-rule scoring plus an optimization search first. Every accept / move / reject is logged, so a model can learn the rule weights later.
3. **Scope v1:** one typical floor. CHW supply/return only. FCUs in each room.
4. **Translate first:** before any optimization, the drawing is translated into unambiguous data by a **separate tool, FloorModel** (prefix `fm-`). The shaft tool reads only `floor_model.json`, never the raw DWG.
5. **Source drawings:** architectural and structural xrefs only (no reflected ceiling plans, no sections), so all heights are typed in FMCONFIG.
6. **Xref drawing style:**
   - Columns and shear walls are closed polylines or hatches.
   - Walls are pairs of lines.
   - Xrefs are attached at the same origin, scale 1, no rotation.
7. **Floor Config polyline (FMCONFIG):** floor outline plus level name, drawing units (mm / cm / m, default mm), floor-to-floor height, false ceiling height, deepest beam depth, typical floor count, plant location (roof / basement).
8. **Element roles (v1):** column, shear wall, wall, exterior wall, core, stair, lift, existing shaft, beam, no-shaft zone. (2026-12-06: `wall` added; `door` dropped from v1.)
9. **How elements are recognised:**
   - A **layer map** (xref layer → role) stored as a CSV next to the DWG.
   - **FMROLE** gives a role to individual shapes the layer map doesn't capture (details in items 29–40).
10. **FMCHECK** shows a dialog list of errors and warnings, with Zoom to each problem; it also writes them to the JSONL log.
11. **FMEXPORT** stops on errors, allows warnings (listed inside the JSON), and writes `floor_model.json` next to the DWG.
12. **Room types** become a fixed list in `common/room_types.csv` (Type, Category; Claude's draft accepted, Andrew edits it later), picked from that list in HVACROOM, ROOMTAG and FFSPRINKLER.
13. **Old tags** with a type that isn't on the list keep working. FMCHECK flags them, and HVACEDIT / ROOMTAGEDIT show the type as a list to pick from; nothing changes until Andrew picks.
14. **Phase order:** Phase 0 is built before Phase 1 (2026-12-03).
14a. **No tag ↔ tag links.** HVACAPPEND / FFAPPEND still build one tag from another's values, but no tag stores another tag's handle. A tag's only link is to its boundary.
14b. **The boundary is the hub.** Append copies the source tag's boundary link to the new tag; re-running finds the tag of that kind on the same boundary and updates it in place. A source with no boundary always gets a new tag.
14c. **Keep Boundary is always on** in all three tag tools (toggle removed; the boundary layer choice stays).
14d. **FireSprinkler is fully in Phase 0** (type list + boundary link).
14e. **Old tag ↔ tag links** (`1005` in HvacRoom item 8 / FireSprinkler item 9) are ignored and dropped the next time the tag is rewritten. No migration command.
14f. **Pick inside a room that already has a linked boundary**: `-boundary` always runs (so rooms inside rooms get their own outline); a linked boundary at the click with the same outline (area within 2%, extents within 0.5%) is reused and the fresh one erased (changed 2026-12-03 after review). Update mode always re-measures.
14g. **One tag per tool per room:** a second tag of the same kind on a boundary is refused with a message ("use UPdate").
14h. **Update re-measures:** every tag linked to the old boundary moves to the new one, then the old polyline is deleted.
14i. **A tag with no boundary** is an FMCHECK error (no preference given; recommendation applied).

#### Phase 1 review (2026-12-06)
29. **A space is a boundary.** Each linked boundary is one space in `floor_model.json`, listing all its tags (HvacRoom, RoomTag, FireSprinkler). A boundary inside another boundary is not normal.
30. **Tag priority:** the space's name and type come from the HvacRoom tag, else the RoomTag tag, else the FireSprinkler tag. If tags on one space give different names or types, that's an **error**. CHW GPM comes only from the HvacRoom tag.
31. **Any overlap between spaces is an error**, nested or crossing. *Changes item 14f in effect:* the tag tools still let you tag a room inside a room, but FMEXPORT won't export that floor until it's fixed.
32. **Untagged spaces:** a closed polyline inside the outline, on a layer that holds linked boundaries, but with no tag, is a warning ("untagged space") and isn't exported.
33. **Space area:** computed from the boundary polygon in m² using the FMCONFIG units, with each tag's area kept beside it. A difference over 2% is a warning (it catches wrong units or a wrong area factor).
34. **Xref scope:** only geometry inside or crossing the floor outline plus a 1.0 m margin is exported. XCLIP is ignored.
35. **Layer map keys** are layer names without the `XREF|` prefix. FMLAYERS lists both xref layers and the drawing's own layers (bound or pasted architecture), each with its object count, and hides the tools' own layers. If two xrefs use the same layer name, FMLAYERS warns.
36. **Several floors per DWG:** FMEXPORT asks you to pick a Floor Config, or press Enter to export every one, each to `<dwg>_<level>.floor_model.json`. Spaces and elements belong to the floor whose outline contains them.
37. **FMCONFIG fields start from the last Floor Config made in this drawing.** The first one starts blank except units = mm. OK is refused while a field is blank.
38. **The outline is traced on the outer face of the façade.** Lines on a `wall` layer inside the outline, parallel to an outline edge and within 0.5 m of it, become `exterior wall`. A layer mapped to `exterior wall` always wins.
39. **Floor Config look:** the outline is on layer `FM-FLOOR` (created if missing). An MTEXT label at the outline's top-left (e.g. `L03 · FTF 3.6 · CH 2.8 · Beam 0.6 · ×8 · Roof`) is linked to it and rewritten whenever FMCONFIG edits it.
40. **FMROLE:** draw a shape, or pick a closed polyline (in the drawing or nested inside an xref). A **copy** goes on layer `FM-ROLE` with a role label (e.g. `CORE`). Consultant objects are never changed. Re-running FMROLE on an FM-ROLE shape changes its role.
41. **FloorModel defaults** live in a `FloorModel/floormodel.ini` file you can edit: clip margin 1.0 m · area mismatch warning > 2% · uncovered floor area warning > 15% · arcs and curved hatch edges split into segments of at most 0.1 m · vertices closer than 1 mm merged · exterior wall distance 0.5 m.

15. **Shaft optimizer output:** shaft rectangles with tags, link lines from each shaft to the rooms it serves, and a CSV report explaining every score.
16. **Design principles:** settings in a `.ini`, room-type rules in a `.csv`, and a README explaining each principle. All of them can be overridden in the dialog for one run.

### Follows from the repo (not asked)
17. FloorModel follows the `new-cad-tool` skill:
    - inline loader bootstrap copied from SmartFilter;
    - `fm_log.lsp` over `ct-log-*`, JSONL logs in `FloorModel/logs/`, `FMDEBUG`;
    - an `*error*` handler in every command;
    - every new command named in four places (entry-file header, tool README, root README table, tool skill).
18. The room-type list is used by two tools, so it lives in `common/` with a `ct-` reader, which takes the file path as an argument and never reads a tool's globals.
19. The link is stored in two XDATA apps of its own, so no tool's tag layout changes and every existing reader keeps working:
    - on the tag: `TAGBNDRY_DATA` = `(1005 . boundaryHandle)`;
    - on the boundary: `BNDRYTAGS_DATA` = `(1005 . tagHandle)` per linked tag.
    A link counts only when both sides agree, so a copied tag or boundary (COPY, CreateSimilar) never steals a room. CreateSimilar's ThirdParty mode skips both apps.
20. Boundary-link helpers live in a new `common/ct_bndry.lsp`; the room-type reader in `common/ct_rtypes.lsp`. App names are passed in as arguments (common reads no tool globals).
20a. XDATA app names for FloorModel follow the `<NAME>_DATA` pattern: `FMCONFIG_DATA`, `FMROLE_DATA`, and `FMLABEL_DATA` on each label MTEXT. The label ↔ shape link uses FloorModel's own apps (handle stored on both sides, a link counts only when both agree, like `ct_bndry`), **not** `TAGBNDRY_DATA`. Otherwise a Floor Config outline or role shape would look like a room boundary to the tag tools.
20b. The `.ini` reader is FloorModel-only (`fm_ini.lsp`) for now. It moves to `common/` when the shaft tool needs one too (repo rule: code used by two tools goes in `common/`).
20c. Phase 1 reuses Phase 0's `common/` helpers: `ct-tag-bndry`, `ct-bndry-tags`, `ct-pline-pts`, `ct-pt-in-poly-p`, `ct-rtype-category`, `ct-rtype-allowed-p`. Phase 1 makes no planned change to `common/`. Any change found to be needed is orchestrator-only and gets reviewed.
21. `floor_model.json` is written with the existing JSON helpers in `common/ct_log.lsp` (`ct-log-json-obj`, `ct-log-json-val`, `ct-log-json-escape`). The CSV layer map is written with `ct-csv-escape` (`common/ct_export.lsp`).
22. Riser pipe sizing (Phase 2) uses `ct-pipe-size` (the EDRC table) on the LISP side, so Python never holds a copy of the table.

### Proposed, to confirm
23. **Shaft count mode** in the `.ini`: `count_mode = auto | fixed | coverage` with `fixed_n`, `min_n`, `max_n`, overridable in the dialog. (Andrew left the place to Claude.)
24. ~~Default room-type list~~ confirmed (item 12).
25. **FMCHECK error / warning split:** the revised list in Phase 1 below. **Confirmed by Andrew 2026-12-06.**
26. ~~FireSprinkler outside Phase 0~~ replaced by item 14d.
27. ~~HVACAPPEND tags matched by containment~~ replaced by items 14a/14b.
28. **File location:** this plan lives in `docs/plans/`.
43. **Text encoding** (confirmed 2026-12-06): room, type and level names are kept in English (ASCII); the JSON is written in the Windows code page.
44. **Shared helpers** (confirmed 2026-12-06): `fm-make-pline` / `fm-ensure-layer` duplicate ChwNet's `cn-` versions; they move to `common/` in a separate change later.
42. **Blocks inside xrefs** (confirmed by Andrew 2026-12-06) (e.g. a column block or a core block): read the objects inside each block insert, at any depth, with the insert transform applied. An object on layer `0` inside a block takes the insert's layer, the usual CAD rule. Without this, columns drawn as blocks are missed silently.

### Open (Phase 2; must be answered before any Phase 2 code)
- A. Shaft tool name and prefix (proposed: `ShaftPlan`, `sp-`, with SHAFTPLAN, SHAFTFEEDBACK, SPDEBUG).
- B. How ZWCAD starts Python (proposed: hidden `python.exe`, waits for it to finish, standard library only), and where the Python code lives.
- C. Where a shaft may sit (proposed: grid spots against walls of allowed rooms, clear of fixed elements).
- D. Shaft size (proposed: a size table in the CSV, riser pipe size → W × D).
- E. Distance measure (proposed: rectilinear; along corridors later).
- F. Default values: max horizontal run, cost per shaft, clearances (Claude drafts the `.ini`, Andrew corrects it).
- G. AGENTS.md "Runtime" says Python never runs in ZWCAD. A Python optimizer run from a ZWCAD command needs that rule updated, plus a `python-worker` / `python-reviewer` pair (see Agent kit changes).

---

## Delegation (Phase 1; the Phase 0 rows are done)

| Task | Owner | Check | Why safe |
|---|---|---|---|
| FloorModel loader + `fm_log.lsp` + FMDEBUG copied from SmartFilter | lisp-worker | hook | mechanical copy + rename |
| `FloorModel/floormodel.ini` with the item 41 values + `fm_ini.lsp` reader from a written spec (key = value, `;` comments, missing key → built-in default + log WARN) | lisp-worker | hook + autolisp-reviewer | small specified function |
| FMCONFIG static DCL layout from a sketch | lisp-worker | hook + autolisp-reviewer | static layout |
| FMCONFIG command logic (outline pick/draw, `FM-FLOOR`, last-used fields, `FMCONFIG_DATA`, linked label) | orchestrator | hook + autolisp-reviewer | geometry + XDATA + label link |
| FMROLE (draw or pick incl. nested xref pick, copy to `FM-ROLE`, role label, re-role) | orchestrator | hook + autolisp-reviewer | nested-entity transform + label link |
| FMLAYERS (xref + drawing layers, prefix stripped, counts, role dialog, CSV read/write, duplicate-name warning) | orchestrator | hook + autolisp-reviewer | dialog with behaviour |
| Geometry reader: xref walk, clip to outline + margin, hatch loops, arc splitting, units → m, exterior-wall split | orchestrator | hook + autolisp-reviewer | geometry decisions |
| Space builder: boundaries → spaces, tag priority, geometry area vs tag area | orchestrator | hook + autolisp-reviewer | rule logic |
| FMCHECK rules (incl. space overlap) + dialog with Zoom | orchestrator | hook + autolisp-reviewer | rule logic |
| FMEXPORT (pick / Enter = all) + JSON writer | orchestrator | hook + autolisp-reviewer | schema contract |
| FloorModel README, skill, root README row, AGENTS.md prefix / debug lists, `cad-debug-analyzer` rows | lisp-worker | hook | docs; hook checks command lists |
| `tools/zwcad_test/cases/floormodel.py` boilerplate | lisp-worker | hook | test boilerplate |

## Agent kit changes (Phase 2: approve with Phase 2, not now)

| Agent | Kind | Model | Tools | Scope | Automated check |
|---|---|---|---|---|---|
| python-worker | worker | sonnet | Read, Grep, Glob, Edit, Write, Bash | `<ShaftTool>/**/*.py` | hook (py syntax) |
| python-reviewer | reviewer | session | Read, Grep, Glob, Bash | read-only | hook + checklist |

---

## Phase 0: clean room data

1. **`common/room_types.csv`** (`Type,Category`) and **`common/ct_rtypes.lsp`**: reads it on each dialog open (so Excel edits apply without reloading). Categories are what the shaft rules use; types are what tags show and number (`Cafe#1`). If the file is missing, dialogs show only the current type, warn, and allow it.
2. **HVACROOM / ROOMTAG / FFSPRINKLER dialogs:** Room Type is a list. Choosing a type sets Start Number from its counter. A type not on the list can't be used for new tags. The Keep Area Polyline toggle is removed; Polyline Layer stays.
3. **HVACEDIT / ROOMTAGEDIT:** Room type is a list; an off-list type is shown as `<type> (not on list)` and kept unless another is picked.
4. **Boundary link (`common/ct_bndry.lsp`):**
   - New tag, Pick mode: run `-boundary`; reuse a linked boundary at the click with the same outline (area within 2%, extents within 0.5%). Select mode: the selected closed object is the boundary.
   - A boundary that already has a tag of this tool's kind refuses the new tag (`TAG_REFUSED`).
   - The tag and its boundary are linked both ways right after the tag is placed.
   - A boundary is kept only while a tag links to it (a refused or failed pick leaves no stray polyline).
   - Undo of a new tag unlinks it before erasing it.
   - Update (HVACROOM / ROOMTAG): the re-measured boundary replaces the tag's old one for every tag on it; the old polyline is erased. Undo restores the old boundary and links.
5. **Append (HVACAPPEND / FFAPPEND):** source tag → its boundary → the tag of the target kind on that boundary is updated, else a new tag is created and linked to the source's boundary. A selected tag of the tool's own kind refreshes from its own XDATA. No `1005` tag link is written; old ones are dropped on rewrite.
6. **CreateSimilar:** ThirdParty mode also skips `TAGBNDRY_DATA` / `BNDRYTAGS_DATA`.
7. Existing readers are unchanged (`rt-parse-xdata`, `rt-xdata-walls`, ChwNet `cn-roomtag-gpm`, `rg-parse-xdata`, FireSprinkler export): tag XDATA layouts only lose the optional trailing `1005`.

8. **After review (2026-12-03, confirmed by Andrew):**
   - Pick always runs `-boundary`; a linked boundary at the click is reused only when it has the same outline (area within 2%, extents within 0.5%), so rooms inside rooms get their own outline. (Replaces item 14f's "no -boundary run".)
   - Update erases the old boundary only if the tools made it (`(1070 . 1)` mark in `BNDRYTAGS_DATA`); a user's Select-mode outline is kept, just unlinked. (Narrows item 14h.)
   - A boundary on a locked layer refuses new tags (`TAG_REFUSED` reason `bndry_layer_locked`).
   - CreateSimilar ThirdParty also skips `ROOMAREA_DATA`.
   - **`TAGMIGRATE`** (`HvacRoom/TagMigrate.lsp`, loaded separately like FFUNAPPEND): links every unlinked HvacRoom / RoomTag / FireSprinkler tag via `-boundary` at the tag; drops the old 1005 item once linked; lists and selects what it can't link. (Partly replaces item 14e: old links are now migrated, not only ignored.)
   - **After the first ZWCAD test (2026-12-03)**: a zero-area `-boundary` result (self-crossing outline) counts as no boundary in every tool; the reuse match is area within 2% and extents within 0.5% (was 0.5% / 0.5%; -boundary at the sprinkler tag traced extra vertices); no fallback when TAGMIGRATE's -boundary fails (the tag is skipped); TAGMIGRATE ends by merging stacked boundaries (same extents, tags of different tools).

## Phase 1: FloorModel (`fm-`)

### Commands
| Command | What it does |
|---|---|
| `FMLAYERS` | Lists xref layers (without the `XREF\|` prefix) and the drawing's own layers, each with its object count, and assigns a role to each (or none). Writes `<dwg>_layers.csv` next to the DWG and reloads it if it already exists. |
| `FMCONFIG` | Pick or draw the floor outline (closed polyline, outer face of the façade), then fill in the dialog. The outline moves to `FM-FLOOR`; the data goes in `FMCONFIG_DATA`; a linked MTEXT label is written. Picking an existing Floor Config edits it. |
| `FMROLE` | Draw a shape or pick a closed polyline (nested xref picks allowed). A copy goes on `FM-ROLE` with `FMROLE_DATA` and a role label. Picking an FM-ROLE shape changes its role. Role shapes are added next to the layer-map objects (nothing is removed); the shaft tool (Phase 2) gives FM-ROLE shapes priority. (Changed 2026-12-06 after review, confirmed by Andrew.) |
| `FMCHECK` | Pick a Floor Config (Enter = all). Builds the model in memory and lists its errors and warnings in a dialog, with Zoom. Also logged. |
| `FMEXPORT` | Pick a Floor Config (Enter = all). Runs the check; a floor with errors isn't exported and its list is shown. Each clean floor is written to `<dwg>_<level>.floor_model.json` next to the DWG. |
| `FMDEBUG` | Debug logging, same as the other tools. |

### Reading the drawing
- **Spaces** (one per linked boundary whose polygon is inside the outline):
  - Tags come from `ct-bndry-tags`: HvacRoom (`ROOMTAG_DATA`), RoomTag (`ROOMAREA_DATA`), FireSprinkler (`FFSPRINKLER_DATA`).
  - Name and type follow the tag priority (item 29): HvacRoom, then RoomTag, then FireSprinkler. Category comes from `ct-rtype-category`.
  - CHW GPM comes from the HvacRoom tag (item 4, when item 3 = 1), else 0.
  - Area is from the polygon (item 33).
  - Tag-only checks: any tag inside the outline is checked with `ct-tag-bndry` (no containment fallback).
- **Xref and drawing geometry** on mapped layers, clipped to outline + margin (item 34), each xref's insert transform applied (FMCHECK warns if it isn't identity):
  - closed polyline → polygon;
  - hatch → its boundary loops become polygons; curved edges are split into segments (item 41);
  - line / open polyline / arc → segments (walls, beams).
  - Blocks inside the xref: item 42 (proposed).
- **Exterior walls:** item 38.
- **Stair / lift / existing shaft:** from FM-ROLE shapes, the layer map, or spaces whose type is `Stair` → stair, `Lift` → lift, `Shaft` → existing shaft (all three have category `core` in `room_types.csv`). A `core` FM-ROLE shape is the core outline.
- **Units:** every coordinate is converted to metres using the FMCONFIG drawing units.

### FMCHECK list (confirmed 2026-12-06, item 25)
**Errors (block that floor's export):**
- Floor Config: a field is missing or unreadable (possible after a hand edit), or two Floor Config outlines overlap.
- *(Added after review, confirmed 2026-12-06)* Two Floor Configs with the same level name (`level_duplicate`): they would write the same JSON file.
- A tag inside the outline with no linked boundary ("run TAGMIGRATE or re-tag the room").
- Two tags of the same tool on one boundary.
- Tags on one space give different names or types (item 30).
- Two spaces overlap, nested or crossing (item 31).
- A space crosses the floor outline.
- A boundary that isn't closed, or has zero area.
- Unreadable tag XDATA.

**Warnings (exported, listed in the JSON):**
- Room type not on the list (item 13).
- Space with no CHW load (no HvacRoom tag, or CHW off).
- Polygon area differs from a tag's area by more than 2%.
- Untagged space (item 32).
- Floor area not covered by any space is more than 15%.
- A mapped layer has no objects inside the clip area.
- The same layer name in two xrefs (layer map is keyed by name only).
- An xref not at identity (moved, rotated or scaled).
- A hatch boundary that couldn't be read.
- *(Added after review, confirmed by Andrew 2026-12-06)* No layer map (`no_layer_map`); layer map rows with an unknown role (`layermap_bad_role`); objects of a type FloorModel can't read on a mapped layer (`unsupported_objects`, per layer). Old-style 2D POLYLINE and SOLID fills are read. A hatch's inner loops become the element's `holes`.

### `floor_model.json` (schema v1, all lengths in metres, origin = drawing origin)
```json
{
  "schema": "floor_model", "version": 1,
  "source": { "dwg": "Tower_L03.dwg", "exported": "2026-12-06T10:00:00", "units_in": "mm",
              "config_handle": "2A01", "layer_map": "Tower_L03_layers.csv" },
  "floor": { "level": "L03", "typical_count": 8, "plant": "roof",
             "floor_to_floor": 3.6, "ceiling": 2.8, "beam_depth": 0.6,
             "outline": [[0,0],[42,0],[42,25],[0,25]] },
  "spaces": [ { "id": "1A30", "name": "Office#3", "type": "Office", "category": "office",
                "area": 32.5, "chw_gpm": 9.6,
                "tags": [ { "tool": "HvacRoom", "handle": "1A2F", "area": 32.4 },
                          { "tool": "RoomTag",  "handle": "1A41", "area": 32.5 } ],
                "polygon": [[2,2],[8,2],[8,7.4],[2,7.4]] } ],
  "elements": [ { "role": "column", "source": "layer:S-COLS", "polygon": [[0,0],[0.4,0],[0.4,0.4],[0,0.4]] },
                { "role": "wall", "source": "layer:A-WALL", "segments": [[[5,3],[5,9]]] },
                { "role": "exterior wall", "source": "layer:A-WALL", "segments": [[[0,0.2],[42,0.2]]] },
                { "role": "core", "source": "fmrole:2B11", "polygon": [[18,9],[24,9],[24,16],[18,16]] },
                { "role": "stair", "source": "space:1B07", "polygon": [[18,9],[21,9],[21,13],[18,13]] } ],
  "warnings": [ { "code": "type_not_in_list", "handles": ["1A2F"], "pt": null, "message": "..." } ]
}
```
A space's `id` is its boundary handle. Every space and element keeps its source handle or layer, so any result can be traced back to the drawing.

## Phase 2: shaft optimizer (outline; blocked on open items A–G)
1. SHAFTPLAN reads `floor_model.json` and the `.ini` / `.csv`, opens a dialog for overrides, writes `run.json` and runs Python.
2. Python:
   - **Candidates:** spots allowed by the room categories, clear of fixed elements.
   - **Scoring:** each candidate gets a per-term score (room preference, closeness to the core, etc.).
   - **Selection:** greedy pick, then swap improvement. The objective is GPM × horizontal run + cost per shaft − placement score, with every room kept within the max run.
   - **Output:** `result.json` with the score breakdown.
3. LISP:
   - Riser GPM = served GPM × typical floor count, which gives the pipe size through `ct-pipe-size`, which gives the shaft size.
   - Draws the shafts, tags and link lines, and writes the CSV report.

## Phase 3: feedback → ML (outline)
- SHAFTFEEDBACK records proposed vs final shafts (moved / deleted / added) as JSONL. This is the training data.
- With enough feedback, a ranking model (e.g. logistic regression over the candidate scores) learns the rule weights. The optimizer then loads those weights in place of the `.ini` defaults. Scores stay explainable.
