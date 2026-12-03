# Plan: MEP shaft placement (FloorModel + shaft optimizer)

Status: **Phase 0 in progress** (2026-12-03). Phase 1 waits for Phase 0. Started 2026-12-03.

Goal: propose shaft openings for CHW risers on a typical floor, the way a mechanical MEP engineer would, using room types, geometry and heights. Prototype first, improvable later (ML learns from Andrew's corrections).

The work has four phases. Phase 0 and Phase 1 are fully specified below. Phase 2 and Phase 3 still have open questions.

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
8. **Element roles (all in v1):** column, shear wall, core, stair, lift, existing shaft, beam, door, exterior wall, no-shaft zone.
9. **How elements are recognised:**
   - A **layer map** (xref layer → role) stored as a CSV next to the DWG.
   - **FMROLE** gives a role to individual polylines the layer map doesn't capture.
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
20a. XDATA app names for FloorModel follow the `<NAME>_DATA` pattern: `FMCONFIG_DATA`, `FMROLE_DATA`.
21. `floor_model.json` is written with the existing JSON helpers in `common/ct_log.lsp` (`ct-log-json-obj`, `ct-log-json-val`, `ct-log-json-escape`). The CSV layer map is written with `ct-csv-escape` (`common/ct_export.lsp`).
22. Riser pipe sizing (Phase 2) uses `ct-pipe-size` (the EDRC table) on the LISP side, so Python never holds a copy of the table.

### Proposed, to confirm
23. **Shaft count mode** in the `.ini`: `count_mode = auto | fixed | coverage` with `fixed_n`, `min_n`, `max_n`, overridable in the dialog. (Andrew left the place to Claude.)
24. ~~Default room-type list~~ confirmed (item 12).
25. **FMCHECK error / warning split:** the draft list in Phase 1 below (to confirm before Phase 1).
26. ~~FireSprinkler outside Phase 0~~ replaced by item 14d.
27. ~~HVACAPPEND tags matched by containment~~ replaced by items 14a/14b.
28. **File location:** this plan lives in `docs/plans/`.

### Open (Phase 2; must be answered before any Phase 2 code)
- A. Shaft tool name and prefix (proposed: `ShaftPlan`, `sp-`, with SHAFTPLAN, SHAFTFEEDBACK, SPDEBUG).
- B. How ZWCAD starts Python (proposed: hidden `python.exe`, waits for it to finish, standard library only), and where the Python code lives.
- C. Where a shaft may sit (proposed: grid spots against walls of allowed rooms, clear of fixed elements).
- D. Shaft size (proposed: a size table in the CSV, riser pipe size → W × D).
- E. Distance measure (proposed: rectilinear; along corridors later).
- F. Default values: max horizontal run, cost per shaft, clearances (Claude drafts the `.ini`, Andrew corrects it).
- G. AGENTS.md "Runtime" says Python never runs in ZWCAD. A Python optimizer run from a ZWCAD command needs that rule updated, plus a `python-worker` / `python-reviewer` pair (see Agent kit changes).

---

## Delegation (Phase 0 and Phase 1)

| Task | Owner | Check | Why safe |
|---|---|---|---|
| Draft `common/room_types.csv` (Type, Category) | orchestrator | Andrew's review | design decision |
| `ct-` room-type reader in `common/` | orchestrator | hook + autolisp-reviewer | `common/` is orchestrator only |
| HVACROOM / ROOMTAG type picked from the list (dialog behaviour) | orchestrator | hook + autolisp-reviewer | dialog with behaviour |
| `BNDRY` / `TAGLINK_DATA` link written by HvacRoom and RoomTag | orchestrator | hook + autolisp-reviewer | XDATA schema change read by other tools |
| HVACEDIT / ROOMTAGEDIT type picker for off-list tags | orchestrator | hook + autolisp-reviewer | dialog with behaviour |
| hvac-room / room-tag / common-runtime skill and README updates | lisp-worker | hook | docs only, from the final diff |
| FloorModel loader + `fm_log.lsp` + FMDEBUG copied from SmartFilter | lisp-worker | hook | mechanical copy + rename |
| FMCONFIG static DCL layout from a sketch | lisp-worker | hook + autolisp-reviewer | static layout |
| FMCONFIG command logic (outline pick or draw, XDATA write/read) | orchestrator | hook + autolisp-reviewer | geometry + XDATA |
| FMROLE (pick polylines, choose a role, write `FMROLE_DATA`) from a written spec | lisp-worker | hook + autolisp-reviewer | small specified function |
| FMLAYERS (list xref layers, role dialog, CSV read/write) | orchestrator | hook + autolisp-reviewer | dialog with behaviour |
| Geometry reader: xref walk, hatch loops, line segments, units → m | orchestrator | hook + autolisp-reviewer | geometry decisions |
| FMCHECK rules + dialog with Zoom | orchestrator | hook + autolisp-reviewer | rule logic |
| FMEXPORT JSON writer | orchestrator | hook + autolisp-reviewer | schema contract |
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
| `FMLAYERS` | Lists the layers of the attached xrefs and assigns a role to each (or none). Writes `<dwg>_layers.csv` next to the DWG and reloads it if it already exists. |
| `FMCONFIG` | Pick or draw the floor outline (closed polyline), then fill in the dialog. The data is stored in `FMCONFIG_DATA` with a visible label. Picking an existing one edits it. |
| `FMROLE` | Pick polylines, choose a role, and store it in `FMROLE_DATA`. This overrides the layer map for that object. |
| `FMCHECK` | Builds the model in memory and lists its errors and warnings in a dialog, with Zoom. Also logged. |
| `FMEXPORT` | Runs the check. If there are errors, it stops and shows the list. Otherwise it writes `<dwg>_<level>.floor_model.json` next to the DWG. |
| `FMDEBUG` | Debug logging, same as the other tools. |

### Reading the drawing
- **Rooms:** HvacRoom (`ROOMTAG_DATA`) and RoomTag (`ROOMAREA_DATA`) tags inside the floor outline.
  - The boundary comes from the `BNDRY` link, or else from which kept boundary contains the tag.
  - CHW GPM is read from HvacRoom tags (item 4, when item 3 = 1). RoomTag rooms have zero load.
- **Xref geometry:** walk each xref's entities on mapped layers and apply the insert transform. Because xrefs are expected at identity, FMCHECK warns when one isn't.
  - Closed polyline → polygon.
  - Hatch → its boundary loops become polygons; curved edges become short straight segments.
  - Line / open polyline → segments (walls, beams).
  - Block on a mapped layer (e.g. doors) → insertion point + bounding box.
- **Exterior walls:** taken from the layer map. If exterior and interior walls share a layer, the wall segments lying along the floor outline count as exterior.
- **Stair / lift / core:** from FMROLE polylines, the layer map, or rooms whose category is stair / lift / core.
- **Units:** every coordinate is converted to metres using the FMCONFIG drawing units.

### FMCHECK draft list (to confirm)
**Errors (block export):**
- no Floor Config, or more than one inside the selection;
- drawing units or a required height missing;
- a room tag inside no boundary;
- two tags linked to the same boundary;
- a room outside the floor outline;
- overlapping room boundaries;
- an unreadable tag (bad XDATA).

**Warnings (exported, listed in the JSON):**
- room type not on the list;
- room with no CHW load (RoomTag or CHW off);
- a mapped layer with no objects;
- an xref not at identity;
- a hatch boundary that couldn't be read;
- floor area not covered by any room greater than a set percentage.

### `floor_model.json` (schema v1, all lengths in metres, origin = drawing origin)
```json
{
  "schema": "floor_model", "version": 1,
  "source": { "dwg": "Tower_L03.dwg", "exported": "2026-12-03T10:00:00", "units_in": "mm" },
  "floor": { "level": "L03", "typical_count": 8, "plant": "roof",
             "floor_to_floor": 3.6, "ceiling": 2.8, "beam_depth": 0.6,
             "outline": [[0,0],[42,0],[42,25],[0,25]] },
  "rooms": [ { "handle": "1A2F", "bndry": "1A30", "name": "Office#3", "type": "Office",
               "category": "office", "area": 32.5, "chw_gpm": 9.6,
               "polygon": [[2,2],[8,2],[8,7.4],[2,7.4]] } ],
  "elements": [ { "role": "column", "source": "layer:S-COLS", "polygon": [[...]] },
                { "role": "wall", "source": "layer:A-WALL", "segments": [[[0,0],[42,0]]] },
                { "role": "core", "source": "fmrole:2B11", "polygon": [[...]] } ],
  "warnings": [ { "code": "type_not_in_list", "handle": "1A2F", "message": "..." } ]
}
```
Every room and element keeps its source handle or layer, so any result can be traced back to the drawing.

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
