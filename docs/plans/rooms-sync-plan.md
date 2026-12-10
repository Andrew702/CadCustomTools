# Shared room file: one master rooms DWG synced into CHW / FF drawings

## Context
Andrew wants to define rooms once (Rooms V2: boundary + ROOM_DATA, with AREA/HVAC/FF tags) in
a dedicated master DWG, and reuse them in the discipline drawings: CHW piping (ChwNet reads
room GPM) and fire fighting (FF tags). Today none of that crosses a file:
- a room's only identity is its boundary handle (common/ct_room.lsp, ct_bndry.lsp),
- a tag must sit in the same DWG as its boundary (handle pair TAGBNDRY_DATA / BNDRYTAGS_DATA),
- ChwNet picks rooms with `entsel` and resolves stored handles with `handent`
  (ChwNet/src/cn_term.lsp:236-284), so rooms inside an xref can't be used,
- nothing in the repo reads another DWG; ROOMSEXPORT writes a CSV with no ID; no import.

Outcome: a `ROOMSSYNC` command in the discipline drawing copies the master's rooms in as
read-only local copies keyed by a stable room ID. Tags and ChwNet then work on the copies as
they do today.

## Assumptions
- [confirmed] Synced copy via a sync command (not a live xref).
- [confirmed] HVAC / FF tags live in each discipline DWG, on the local copies.
- [confirmed] Room data is edited in the master only; sync overwrites copies (one-way).
- [confirmed] Master is a separate rooms DWG (arch plan xref'd in), same origin as the discipline DWGs.
- [confirmed] Stable room ID: a new field in ROOM_DATA (v3 -> v4). Duplicates from copied boundaries are detected and re-issued.
- [confirmed] Sync reads the master DWG directly (ObjectDBX if ZWCAD has it, else a temporary block insert + purge). A ZWCAD probe comes first.
- [confirmed] Rooms gone from the master: listed, then one Yes/No (default No) to delete the copies and their tags.
- [confirmed] Scope: chosen floors, asked on the first sync, saved in the drawing and reused.
- [confirmed] Rooms edit commands refuse synced rooms and name the master. ROOMSTAG and tag styling stay local.
- [confirmed] Synced boundaries keep the master's layer (created with its colour if missing).
- [confirmed] CHWNET and ROOMSCHECK warn (without blocking) when the master was saved after the last sync.
- [confirmed] A changed boundary is updated in place (same handle). Tags aren't moved; sync lists tags that end up outside their room.
- [confirmed] The master path is stored relative to the discipline DWG, plus the absolute path. If neither is found, sync asks with a file dialog.
- [confirmed] Local and synced rooms can coexist. Sync never touches local rooms.
- [confirmed] First sync: local rooms whose floor + name match a master room are listed, then one Yes/No to adopt them (keep the handle, replace data and geometry).
- [follows from master-only] Synced rooms are never recomputed locally: ROOMSREFRESH and the discipline DWG's area settings don't touch them, and tags refresh from the copied data.
- [follows from read-only master] Sync can't write IDs into the master. If master rooms have no ID, sync stops: "open <master> and run ROOMSREFRESH" (or let Rooms assign IDs on load). IDs are assigned in the master on room create, ROOMSREFRESH and ROOMSCHECK.
- [follows code] rm- / ct- namespaces, loader pattern, JSONL log envelope, commands named in four places, `*error*` handler per command, zwcad_test cases ship with the change.
- [proposed, approve with plan] Format: ROOM_DATA v4 header = v3 header + `(1000 . id)` + `(1070 . synced)`. The sync link (master rel/abs path, floors, last-sync time, master file time at sync) goes in ldata "CT_ROOMS" "sync". The ID is a GUID (Scriptlet.TypeLib if the probe shows it works, else FINGERPRINTGUID + creation handle).
- [proposed] A synced copy never carries the master's BNDRYTAGS_DATA tag handles: sync strips them and the copy keeps only its own local tag links.

## Delegation
| Task | Owner | Check | Why safe |
|---|---|---|---|
| ZWCAD probe script (ObjectDBX ProgID, open-doc DB access, GUID source) | orchestrator | run with Andrew | decides the read method |
| ROOM_DATA v4 parse/build, ct-room-id, synced flag, stale check (common/ct_room.lsp) | orchestrator | hook + autolisp-reviewer | common/ |
| ID assignment + duplicate re-issue (rm_room.lsp, ROOMSREFRESH) | orchestrator | hook + autolisp-reviewer | data identity rules |
| rm_sync.lsp: read master, match by ID, create/update in place, delete/adopt prompts | orchestrator | hook + autolisp-reviewer | geometry + handle relinking |
| Read-only guards in ROOMSEDIT / ROOMSMASS / UPdate / ROOMSDELETE / ROOMSREFRESH | orchestrator | hook + autolisp-reviewer | touches many commands |
| ROOMSCHECK rules + CHWNET stale warning | orchestrator | hook + autolisp-reviewer | small, cross-tool |
| c:ROOMSSYNC command shell (log run, `*error*`, loader line) copied from an existing Rooms command | lisp-worker | hook | mechanical copy, named files |
| Docs (Rooms README, rooms skill, root README, cad-debug-analyzer events, chwnet skill note) and zwcad_test suite | orchestrator | hook | low-token mode |

## Steps
1. **Probe (ask Andrew before running, blank drawings only):** in ZWCAD 2024, test `vla-getinterfaceobject` with "ZwCAD.AxDbDocument.<ver>" (open a saved temp DWG, read modelspace XDATA, CopyObjects into the active doc). Test reading a master that is open in the editor (Documents collection) and a GUID from Scriptlet.TypeLib. The result fixes the read method and the ID source.
2. **IDs in the master** (common/ct_room.lsp, Rooms/src/rm_room.lsp, rm_check.lsp):
   - Parse v2/v3/v4 and build v4.
   - Assign an ID when a room is created; fill missing IDs on ROOMSREFRESH.
   - ROOMSCHECK adds `missing_id` and `duplicate_id`. A duplicate is re-issued on the newer copy.
3. **ROOMSSYNC** (new Rooms/src/rm_sync.lsp + c:ROOMSSYNC in Rooms/Rooms.lsp):
   - Resolve the master path (rel, then abs, then file dialog). On the first sync, choose floors.
   - Read the master's rooms. If any has no ID, stop and say why.
   - Match them against local synced copies by ID. Offer adoption for local floor+name matches (first sync).
   - Create missing copies on the master's layer.
   - Update changed copies in place: data via `ct-room-set`, geometry via vla props (Coordinates/Closed/Elevation, Center/Radius). Recreate and relink tags only if the entity type changed.
   - List rooms gone from the master and ask once.
   - Refresh the views of changed rooms and list tags now outside their room.
   - Save the sync state.
   - Log SYNC_START / SYNC_ROOM / SYNC_END.
4. **Read-only guards:**
   - Rooms edit commands skip synced rooms with "This room comes from <master>.dwg - edit it there and run ROOMSSYNC".
   - ROOMSREFRESH only re-renders the tags of synced rooms.
5. **Stale warning:** `ct-sync-stale` (common, reads the CT_ROOMS "sync" ldata and `vl-file-systime` of the master), called from CHWNET and ROOMSCHECK.
6. **Docs:** ROOMSSYNC in the Rooms.lsp header, Rooms README, root README table and rooms skill. Add the new log events and invariants to the cad-debug-analyzer skill, and a note in the chwnet skill.

7. **Record the plan:** after approval, copy this plan to `docs/plans/rooms-sync-plan.md` and add a project memory note pointing to it. Commit only when Andrew asks.

## Probe result (2026-12-10, ZWCAD 2024, ACADVER 20.0)
- ObjectDBX works. `ZwCAD.AxDbDocument.2024`, `ZWCAD.AxDbDocument.24`, `ObjectDBX.AxDbDocument.24` and `.25` all open a closed DWG; the unversioned `ZwCAD.AxDbDocument` fails. Use `ZwCAD.AxDbDocument.<vla-get-version>`, falling back to `ObjectDBX.AxDbDocument.24`.
- XDATA reads through `vla-getxdata`. `vla-CopyObjects` from the DBX document into the active modelspace keeps the XDATA and brings the layer with it.
- The block-insert fallback also works (block definition entities keep XDATA; the block purges cleanly). It's kept only as a fallback.
- GUID: `Scriptlet.TypeLib` returns one. `FINGERPRINTGUID` and `VERSIONGUID` are nil in ZWCAD, so room IDs use Scriptlet.TypeLib.
- `vl-file-systime` works on the master (for the stale warning).
- Not tested: opening with DBX a master that is open in the editor.
- [confirmed 2026-12-10] If the master is open in ZWCAD, sync reads that open document's database (unsaved changes included) instead of the file, and records that. The stale warning then compares against the master's next save.

## Verification
- `python tools/hooks/check_lsp.py .` reports 0 problems.
- New `tools/zwcad_test/cases/rooms_sync.py`. Run it only after asking Andrew:
  1. Build a master in a temp DWG (3 rooms, 2 floors) and save it.
  2. In a new drawing, run ROOMSSYNC with 1 floor. Expect 2 copies, synced flags set, IDs matching.
  3. Change a room's GPM and shape in the master, save, resync. Expect the same handle, new data and geometry, and the HVAC tag text updated.
  4. Delete a room in the master and resync, answering No and then Yes.
  5. Draw a local room with the same name before the first sync and check that it's adopted.
  6. Check that ROOMSEDIT refuses a synced room.
  7. Place a ChwNet terminal on a synced tag. After a master change and resync, CHWNET picks up the new GPM. With the master saved after the last sync, CHWNET prints the stale warning.
- Andrew does a manual run on a real project: a master rooms DWG plus a CHW drawing.

## Decisions during the ROOMSSYNC build (2026-12-10)
- [confirmed] Locked layers: sync unlocks the layers it writes (synced copies, their tags, adopted rooms, master layers of new copies) and locks them again at the end, also on Esc.
- [confirmed] A local non-synced room that carries a wanted master room's ID (Save As from the master, or adoption declined): that master room is skipped and listed; the local room is never touched.
- Review fixes: with unreadable master rooms nothing is deleted; extra synced copies of one ID are listed as gone (tags first, then oldest, stays); Esc at the delete question = No; default-able property groups (colour, linetype...) are compared and reset; `ct-sync-join` refuses to climb above the drive / UNC share, `ct-sync-rel-path` treats `\server\share` as the root.
